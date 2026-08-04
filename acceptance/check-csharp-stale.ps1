#Requires -Version 7.0
<#
    Acceptance test for the stale-path check: run the PowerShell $scanStaleScript and the C#
    StalePathScan against the same server and disks, and compare every field of every row -
    including the Victims list, which is the one thing here that has teeth. Those ids are
    what a removal would delete, in that order, so a difference in them is not cosmetic.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'powershell\jf-lint-config.ps1')
$cfg = GetConfig
$maps = @(GetPathMappings)

$en = Get-Content (Join-Path $root 'lang\en.json') -Raw | ConvertFrom-Json
$lang = @{}
foreach ($p in $en.PSObject.Properties) { $lang[$p.Name] = [string]$p.Value }

$src = Get-Content (Join-Path $root 'powershell\jf-lint.ps1') -Raw
$m = [regex]::Match($src, "(?s)\`$scanStaleScript = \{\r?\n(.*?)\r?\n        \}\r?\n")
if (-not $m.Success) { throw 'scriptblock $scanStaleScript not found in jf-lint.ps1' }
$sb = [scriptblock]::Create($m.Groups[1].Value)

'=== PowerShell $scanStaleScript ==='
'  {0} path mapping(s) from the config' -f $maps.Count
$state = [hashtable]::Synchronized(@{ Done = 0; Total = -1; Phase = $null })
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$ps = @(& $sb $cfg.ServerUrl.TrimEnd('/') $cfg.ApiKey $null $state @{ Mappings = $maps } $lang)
$sw.Stop()
'  {0:N1} s, {1} row(s)' -f $sw.Elapsed.TotalSeconds, $ps.Count

'=== C# StalePathScan ==='
# The JSON is scratch, not a result: it is large, it says nothing once the comparison
# below has been read, and this directory is versioned while tmp\ is ignored. A fresh
# clone has no tmp\ yet, so it is created rather than assumed.
$tmp = Join-Path $root 'tmp'
if (-not (Test-Path -LiteralPath $tmp)) { $null = New-Item -ItemType Directory -Path $tmp }
$out = Join-Path $tmp 'csharp-stale.json'
if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Force }
$sw = [System.Diagnostics.Stopwatch]::StartNew()
& (Join-Path $root 'jf-lint.cmd') --scan stale --lang en --out $out |
    ForEach-Object { '  {0}' -f $_ }
$sw.Stop()
if (-not (Test-Path -LiteralPath $out)) { throw 'the C# run wrote no output file' }
$cs = @(Get-Content -LiteralPath $out -Raw | ConvertFrom-Json)
'  {0:N1} s wall clock, {1} row(s)' -f $sw.Elapsed.TotalSeconds, $cs.Count

'=== comparison ==='
'  rows: PowerShell {0}, C# {1}{2}' -f $ps.Count, $cs.Count,
    $(if ($ps.Count -eq $cs.Count) { '  OK' } else { '  !! DIFFERENT' })

# Sort1 on the PowerShell rows is called Rank on the C# ones: the old name said only "the
# first sort key", which is the habit that also produced Grid4 and Split4Top. Mapped here
# rather than renamed over there - the PowerShell tool is going away, and churning the file
# the user runs daily for a name nobody outside the scans ever sees is a bad trade.
$fields = [ordered]@{ Group = 'Group'; Series = 'Series'; Finding = 'Finding'; SortKey = 'SortKey'
                     JellyfinFolder = 'JellyfinFolder'; Sort1 = 'Rank'; IsPlaceholder = 'IsPlaceholder' }
$diffs = 0
for ($i = 0; $i -lt [Math]::Min($ps.Count, $cs.Count); $i++)
{
    foreach ($f in $fields.Keys)
    {
        # -cne: PowerShell's -ne on strings is case-insensitive and would hide the very
        # thing this is looking for.
        $a = [string]$ps[$i].$f
        $b = [string]$cs[$i].($fields[$f])
        if ($a -cne $b)
        {
            $diffs++
            if ($diffs -le 10) { '  row {0} field {1}:'; '    ps: {0}' -f $a; '    cs: {0}' -f $b }
        }
    }

    # The victims, in order. This is the list a removal walks, children before parents, so
    # both the SET and the ORDER matter.
    $pv = @($ps[$i].Victims)
    $cv = @($cs[$i].Victims)
    if ($pv.Count -ne $cv.Count)
    {
        $diffs++
        '  row {0}: {1} victim(s) vs {2}' -f $i, $pv.Count, $cv.Count
        continue
    }

    for ($k = 0; $k -lt $pv.Count; $k++)
    {
        foreach ($f in 'Id', 'Type', 'Name', 'Path', 'WinPath')
        {
            if ([string]$pv[$k].$f -cne [string]$cv[$k].$f)
            {
                $diffs++
                if ($diffs -le 10)
                {
                    '  row {0} victim {1} field {2}:' -f $i, $k, $f
                    '    ps: {0}' -f [string]$pv[$k].$f
                    '    cs: {0}' -f [string]$cv[$k].$f
                }
            }
        }
    }
}
if ($diffs -eq 0) { '  every field of every row and every victim identical  OK' }
else { '  !! {0} differing field(s)' -f $diffs }

'  victims in total: PowerShell {0}, C# {1}' -f
    (($ps | ForEach-Object { @($_.Victims).Count } | Measure-Object -Sum).Sum),
    (($cs | ForEach-Object { @($_.Victims).Count } | Measure-Object -Sum).Sum)
$ps | Group-Object Group | ForEach-Object { '    {0,-46} {1} row(s)' -f $_.Name, $_.Count }
