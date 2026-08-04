#Requires -Version 7.0
<#
    One acceptance harness for several ported checks, because they only differ in which
    scriptblock to pull and which fields to hold against which.

    Same bar as the single-check scripts: run the PowerShell scan and the C# one against the
    same server, compare every field of every row with -cne, and say which differ. -ne on
    strings is case-insensitive in PowerShell and would hide exactly what this looks for.

    Usage:  pwsh -File check-csharp-batch.ps1 [name ...]     (default: all of them)
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'powershell\jf-lint-config.ps1')
$cfg = GetConfig

# The JSON each run writes is scratch, not a result: it is large, it says nothing once the
# comparison has been read, and this directory is versioned while tmp\ is ignored. A fresh
# clone has no tmp\ yet, so it is created rather than assumed.
$tmp = Join-Path $root 'tmp'
if (-not (Test-Path -LiteralPath $tmp)) { $null = New-Item -ItemType Directory -Path $tmp }

$en = Get-Content (Join-Path $root 'lang\en.json') -Raw | ConvertFrom-Json
$lang = @{}
foreach ($p in $en.PSObject.Properties) { $lang[$p.Name] = [string]$p.Value }

# Assign the response FIRST, then filter. Piped straight into Where-Object,
# Invoke-RestMethod hands the whole array along as one object: the filter then sees one
# element, member enumeration makes the condition truthy, and .Id comes back as every
# administrator's id at once. Measured, and Jellyfin answers that with a 400.
$headers = @{ 'Authorization' = "MediaBrowser Token=`"$($cfg.ApiKey)`"" }
$u = $cfg.ServerUrl.TrimEnd('/')
$users = Invoke-RestMethod "$u/Users" -Headers $headers
$userId = if ($cfg.UserId) { $cfg.UserId }
          elseif ($cfg.UserName) { @($users | Where-Object { $_.Name -eq $cfg.UserName })[0].Id }
          else { @($users | Where-Object { $_.Policy.IsAdministrator })[0].Id }
if ($userId.Length -ne 32) { throw "that is not one user id: [$userId]" }

$cases = [ordered]@{
    unknown = @{
        Block  = 'scanEpisodesScript'
        Fields = [ordered]@{ SeriesLabel = 'Group'; Series = 'Series'; SeriesId = 'SeriesId'
                             EpisodeLabel = 'EpisodeLabel'; EpisodeNo = 'EpisodeNo'; Title = 'Title'
                             File = 'File'; Path = 'Path'; SeriesCount = 'SeriesCount' }
    }
    extras = @{
        Block  = 'scanExtrasScript'
        Fields = [ordered]@{ SeriesLabel = 'Group'; Series = 'Series'; ExtraType = 'ExtraType'
                             Title = 'Title'; File = 'File'; Path = 'Path'; SeriesCount = 'SeriesCount' }
    }
    mismatch = @{
        Block  = 'scanMismatchScript'
        Fields = [ordered]@{ Overlap = 'Overlap'; OverlapVal = 'OverlapVal'; Kind = 'Kind'; Type = 'Type'
                             JellyfinName = 'JellyfinName'; JellyfinNameUser = 'JellyfinNameUser'
                             Folder = 'Folder'; Path = 'Path'; FolderPath = 'FolderPath'
                             Series = 'Series'; SeriesId = 'SeriesId' }
    }
    noid = @{
        Block  = 'scanNoIdScript'
        Fields = [ordered]@{ Kind = 'Kind'; Type = 'Type'; JellyfinName = 'JellyfinName'
                             Year = 'Year'; Folder = 'Folder'; Path = 'Path'
                             FolderPath = 'FolderPath'; Series = 'Series'; SeriesId = 'SeriesId' }
    }
    subtitles = @{
        Block  = 'scanSubsScript'
        Extra  = @{ Mappings = @(GetPathMappings); BaseFolders = $cfg.MediaFolders }
        Fields = [ordered]@{ Group = 'Group'; Series = 'Series'; Finding = 'Finding'
                             SortKey = 'SortKey'; JellyfinFolder = 'JellyfinFolder'
                             IsPlaceholder = 'IsPlaceholder' }
    }
    unassigned = @{
        Block  = 'scanOrphanDirsScript'
        Extra  = @{ Mappings = @(GetPathMappings); BaseFolders = $cfg.MediaFolders }
        Fields = [ordered]@{ Group = 'Group'; Level = 'Level'; Drive = 'Drive'; Folder = 'Folder'
                             JellyfinFolder = 'JellyfinFolder'; SubFolders = 'SubFolders'
                             Videos = 'Videos'; Sort1 = 'Rank'; IsPlaceholder = 'IsPlaceholder' }
    }
}

$wanted = if ($args.Count) { @($args) } else { @($cases.Keys) }
$src = Get-Content (Join-Path $root 'powershell\jf-lint.ps1') -Raw

foreach ($name in $wanted)
{
    if (-not $cases.Contains($name)) { "  unknown case '$name'"; continue }
    $case = $cases[$name]
    ''
    '=== {0} ===' -f $name

    $m = [regex]::Match($src, "(?s)\`$$($case.Block) = \{\r?\n(.*?)\r?\n        \}\r?\n")
    if (-not $m.Success) { throw "scriptblock $($case.Block) not found" }
    $sb = [scriptblock]::Create($m.Groups[1].Value)

    $state = [hashtable]::Synchronized(@{ Done = 0; Total = -1; Phase = $null; WarnKey = $null; WarnArg = $null })
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $extra = if ($case.ContainsKey('Extra')) { $case.Extra } else { $null }
    $ps = @(& $sb $u $cfg.ApiKey $userId $state $extra $lang)
    $sw.Stop()
    '  PowerShell: {0:N1} s, {1} row(s)' -f $sw.Elapsed.TotalSeconds, $ps.Count

    $out = Join-Path $tmp "csharp-$name.json"
    if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Force }
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $log = & (Join-Path $root 'jf-lint.cmd') --scan $name --lang en --out $out
    $sw.Stop()
    $log | Where-Object { $_ -match 'finished|warn|err ' } | ForEach-Object { '  {0}' -f $_ }
    if (-not (Test-Path -LiteralPath $out)) { throw "the C# run for '$name' wrote no output file" }
    $cs = @(Get-Content -LiteralPath $out -Raw | ConvertFrom-Json)
    '  C#        : {0:N1} s wall clock, {1} row(s)' -f $sw.Elapsed.TotalSeconds, $cs.Count

    if ($ps.Count -ne $cs.Count) { '  !! ROW COUNT DIFFERS' }

    $diffs = 0
    for ($i = 0; $i -lt [Math]::Min($ps.Count, $cs.Count); $i++)
    {
        foreach ($f in $case.Fields.Keys)
        {
            $a = [string]$ps[$i].$f
            $b = [string]$cs[$i].($case.Fields[$f])
            if ($a -cne $b)
            {
                $diffs++
                if ($diffs -le 8)
                {
                    '  row {0} field {1}:' -f $i, $f
                    '    ps: {0}' -f $a
                    '    cs: {0}' -f $b
                }
            }
        }
    }

    if ($diffs -eq 0 -and $ps.Count -eq $cs.Count) { '  every field of every row identical  OK' }
    else { '  !! {0} differing field(s)' -f $diffs }
}
