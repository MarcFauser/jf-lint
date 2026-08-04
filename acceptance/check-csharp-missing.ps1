#Requires -Version 7.0
<#
    Acceptance test for the missing-episode check - the one the tool exists for, and the
    first with a row shape of its own: an episode code, a title and an air date under TWO
    levels of grouping rather than a finding under one.

    Two things here that the earlier checks did not have, and both can be quietly wrong:
    the query runs through a USER, and the group headings carry counts that come from a
    second query running alongside the first.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'powershell\jf-lint-config.ps1')
$cfg = GetConfig

$en = Get-Content (Join-Path $root 'lang\en.json') -Raw | ConvertFrom-Json
$lang = @{}
foreach ($p in $en.PSObject.Properties) { $lang[$p.Name] = [string]$p.Value }

# The user the PowerShell scan would use, and this took two goes to get right.
#
# Invoke-RestMethod piped STRAIGHT into Where-Object hands the whole array along as ONE
# object. $_.Policy.IsAdministrator is then member enumeration, an array of six booleans,
# which is truthy - so everything passes, [0] is the array itself, and .Id is six ids glued
# into "System.Object[]". Measured: 1 element through Where-Object piped directly, 2 when
# the response is assigned first. Jellyfin answers that userId with a 400, the scan's catch
# turns it into "0 rows", and 0 rows looks exactly like a library with nothing missing.
#
# So: assign, THEN filter. And the length check below stays, because this is precisely the
# kind of mistake that produces a plausible answer.
$headers = @{ 'Authorization' = "MediaBrowser Token=`"$($cfg.ApiKey)`"" }
$u = $cfg.ServerUrl.TrimEnd('/')
$users = Invoke-RestMethod "$u/Users" -Headers $headers
$userId = ''
if ($cfg.UserId) { $userId = $cfg.UserId }
elseif ($cfg.UserName) { $userId = @($users | Where-Object { $_.Name -eq $cfg.UserName })[0].Id }
else { $userId = @($users | Where-Object { $_.Policy.IsAdministrator })[0].Id }
'  user id: {0} ({1} chars - a Guid without dashes is 32)' -f $userId, $userId.Length
if ($userId.Length -ne 32) { throw "that is not one user id - see the comment above" }

$src = Get-Content (Join-Path $root 'powershell\jf-lint.ps1') -Raw
$m = [regex]::Match($src, "(?s)\`$scanMissingScript = \{\r?\n(.*?)\r?\n        \}\r?\n")
if (-not $m.Success) { throw 'scriptblock $scanMissingScript not found in jf-lint.ps1' }
$sb = [scriptblock]::Create($m.Groups[1].Value)

'=== PowerShell $scanMissingScript ==='
$state = [hashtable]::Synchronized(@{ Done = 0; Total = -1; Phase = $null })
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$ps = @(& $sb $u $cfg.ApiKey $userId $state $false $lang)
$sw.Stop()
'  {0:N1} s, {1} row(s)' -f $sw.Elapsed.TotalSeconds, $ps.Count

'=== C# MissingScan ==='
# The JSON is scratch, not a result: it is large, it says nothing once the comparison
# below has been read, and this directory is versioned while tmp\ is ignored. A fresh
# clone has no tmp\ yet, so it is created rather than assumed.
$tmp = Join-Path $root 'tmp'
if (-not (Test-Path -LiteralPath $tmp)) { $null = New-Item -ItemType Directory -Path $tmp }
$out = Join-Path $tmp 'csharp-missing.json'
if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Force }
$sw = [System.Diagnostics.Stopwatch]::StartNew()
& (Join-Path $root 'jf-lint.cmd') --scan missing --lang en --out $out |
    ForEach-Object { '  {0}' -f $_ }
$sw.Stop()
if (-not (Test-Path -LiteralPath $out)) { throw 'the C# run wrote no output file' }
$cs = @(Get-Content -LiteralPath $out -Raw | ConvertFrom-Json)
'  {0:N1} s wall clock, {1} row(s)' -f $sw.Elapsed.TotalSeconds, $cs.Count

'=== comparison ==='
'  rows: PowerShell {0}, C# {1}{2}' -f $ps.Count, $cs.Count,
    $(if ($ps.Count -eq $cs.Count) { '  OK' } else { '  !! DIFFERENT' })

# SeriesLabel/SeasonLabel are the two group headings; the C# calls them Group and Group2,
# because which property a tab groups by is the tab's business and not the scan's.
$fields = [ordered]@{
    Series = 'Series'; SeriesId = 'SeriesId'; SeasonId = 'SeasonId'; Season = 'Season'
    Episode = 'Episode'; Code = 'Code'; Title = 'Title'; Aired = 'Aired'
    SeriesLabel = 'Group'; SeasonLabel = 'Group2'
    SeriesMissing = 'SeriesMissing'; SeriesTotal = 'SeriesTotal'
}
$diffs = 0
for ($i = 0; $i -lt [Math]::Min($ps.Count, $cs.Count); $i++)
{
    foreach ($f in $fields.Keys)
    {
        $a = [string]$ps[$i].$f
        $b = [string]$cs[$i].($fields[$f])
        if ($a -cne $b)
        {
            $diffs++
            if ($diffs -le 12)
            {
                '  row {0} field {1}:' -f $i, $f
                '    ps: {0}' -f $a
                '    cs: {0}' -f $b
            }
        }
    }
}
if ($diffs -eq 0) { '  every field of every row identical  OK' }
else { '  !! {0} differing field(s)' -f $diffs }

'  distinct series: PowerShell {0}, C# {1}' -f
    @($ps | Group-Object Series).Count, @($cs | Group-Object Series).Count
'  headings carrying a total (x / y): {0} of {1}' -f
    @($cs | Where-Object { $_.Group -match '/' }).Count, $cs.Count
'  top five series:'
$cs | Group-Object Group | Sort-Object Count -Descending | Select-Object -First 5 |
    ForEach-Object { '    {0,-58} {1} row(s)' -f $_.Name, $_.Count }
