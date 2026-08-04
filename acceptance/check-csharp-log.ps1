#Requires -Version 7.0
<#
    Acceptance test for the first ported check: run the PowerShell $scanLogScript and the
    C# ServerLogScan against the same server, minutes apart, and compare every field of
    every row.

    Reading the C# and deciding it looks equivalent proves nothing - that is how most of
    the bugs this rewrite exists to remove were written. Only the rows count.

    One honest caveat: the server keeps logging between the two runs, so a difference in
    the newest rows can be a race rather than a defect. The script says which rows differ
    and how, so that is distinguishable; run it twice if a single newest-timestamp row
    moves.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'powershell\jf-lint-config.ps1')
$cfg = GetConfig

# English on both sides: the comparison is about rows, not about which language file the
# system happens to pick.
$en = Get-Content (Join-Path $root 'lang\en.json') -Raw | ConvertFrom-Json
$lang = @{}
foreach ($p in $en.PSObject.Properties) { $lang[$p.Name] = [string]$p.Value }

# Pull the scriptblock out of the shipping source, so this never tests a copy that drifted.
$src = Get-Content (Join-Path $root 'powershell\jf-lint.ps1') -Raw
$m = [regex]::Match($src, "(?s)\`$scanLogScript = \{\r?\n(.*?)\r?\n        \}\r?\n")
if (-not $m.Success) { throw 'scriptblock $scanLogScript not found in jf-lint.ps1' }
$sb = [scriptblock]::Create($m.Groups[1].Value)

'=== PowerShell $scanLogScript ==='
$state = [hashtable]::Synchronized(@{ Done = 0; Total = -1; Phase = $null })
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$ps = @(& $sb $cfg.ServerUrl.TrimEnd('/') $cfg.ApiKey $null $state @{ Days = 7 } $lang)
$sw.Stop()
'  {0:N1} s, {1} row(s), state {2}/{3}' -f $sw.Elapsed.TotalSeconds, $ps.Count, $state.Done, $state.Total

'=== C# ServerLogScan ==='
# The JSON is scratch, not a result: it is large, it says nothing once the comparison
# below has been read, and this directory is versioned while tmp\ is ignored. A fresh
# clone has no tmp\ yet, so it is created rather than assumed.
$tmp = Join-Path $root 'tmp'
if (-not (Test-Path -LiteralPath $tmp)) { $null = New-Item -ItemType Directory -Path $tmp }
$out = Join-Path $tmp 'csharp-log.json'
if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Force }
$sw = [System.Diagnostics.Stopwatch]::StartNew()
& (Join-Path $root 'jf-lint.cmd') --scan log --days 7 --lang en --out $out |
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
        # -ne on strings is case-insensitive in PowerShell, which would hide exactly the
        # kind of difference this is looking for. -cne compares the characters.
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

# The findings, separately from the placeholders that only hold an empty group open.
$psReal = @($ps | Where-Object { -not $_.IsPlaceholder }).Count
$csReal = @($cs | Where-Object { -not $_.IsPlaceholder }).Count
'  real findings: PowerShell {0}, C# {1}' -f $psReal, $csReal
'  groups:'
$cs | Group-Object Group | ForEach-Object { '    {0,-20} {1} row(s)' -f $_.Name, $_.Count }
