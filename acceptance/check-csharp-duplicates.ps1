#Requires -Version 7.0
<#
    Acceptance test for the duplicates check: run the PowerShell $scanDuplicatesScript and
    the C# DuplicatesScan against the same server and compare every field of every row.

    This one matters more than the log comparison did. The scan has three stages that return
    DIFFERENT fields, and the row code used to assume they did not - which is how the tabs
    came to be dead from the day the plugin was installed while every endpoint check passed.
    Comparing endpoints proves nothing about the rows.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'powershell\jf-lint-config.ps1')
$cfg = GetConfig

$en = Get-Content (Join-Path $root 'lang\en.json') -Raw | ConvertFrom-Json
$lang = @{}
foreach ($p in $en.PSObject.Properties) { $lang[$p.Name] = [string]$p.Value }

$src = Get-Content (Join-Path $root 'powershell\jf-lint.ps1') -Raw
$m = [regex]::Match($src, "(?s)\`$scanDuplicatesScript = \{\r?\n(.*?)\r?\n        \}\r?\n")
if (-not $m.Success) { throw 'scriptblock $scanDuplicatesScript not found in jf-lint.ps1' }
$sb = [scriptblock]::Create($m.Groups[1].Value)

'=== PowerShell $scanDuplicatesScript ==='
$state = [hashtable]::Synchronized(@{ Done = 0; Total = -1; Phase = $null })
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$ps = @(& $sb $cfg.ServerUrl.TrimEnd('/') $cfg.ApiKey $null $state $null $lang)
$sw.Stop()
'  {0:N1} s, {1} row(s)' -f $sw.Elapsed.TotalSeconds, $ps.Count
'  fallbacks: {0}' -f $(if ($state.Fallbacks.Count) { ($state.Fallbacks | ForEach-Object { "$($_.Kind)->stage $($_.Stage)" }) -join '; ' } else { 'none, the plugin answered both' })

'=== C# DuplicatesScan ==='
# The JSON is scratch, not a result: it is large, it says nothing once the comparison
# below has been read, and this directory is versioned while tmp\ is ignored. A fresh
# clone has no tmp\ yet, so it is created rather than assumed.
$tmp = Join-Path $root 'tmp'
if (-not (Test-Path -LiteralPath $tmp)) { $null = New-Item -ItemType Directory -Path $tmp }
$out = Join-Path $tmp 'csharp-duplicates.json'
if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Force }
$sw = [System.Diagnostics.Stopwatch]::StartNew()
& (Join-Path $root 'jf-lint.cmd') --scan duplicates --lang en --out $out |
    ForEach-Object { '  {0}' -f $_ }
$sw.Stop()
if (-not (Test-Path -LiteralPath $out)) { throw 'the C# run wrote no output file' }
$cs = @(Get-Content -LiteralPath $out -Raw | ConvertFrom-Json)
'  {0:N1} s wall clock, {1} row(s)' -f $sw.Elapsed.TotalSeconds, $cs.Count

'=== comparison ==='
'  rows: PowerShell {0}, C# {1}{2}' -f $ps.Count, $cs.Count,
    $(if ($ps.Count -eq $cs.Count) { '  OK' } else { '  !! DIFFERENT' })

foreach ($tab in 'DupEpisode', 'DupMovie')
{
    $a = @($ps | Where-Object { $_.TabKey -eq $tab }).Count
    $b = @($cs | Where-Object { $_.TabKey -eq $tab }).Count
    '  {0,-12} PowerShell {1,5}, C# {2,5}{3}' -f $tab, $a, $b, $(if ($a -eq $b) { '  OK' } else { '  !!' })
}

# One divergence is deliberate and has to be counted apart, not treated as a defect: the
# "not the same cut" distinction went into the C# tool on 2026-08-21 (commit 9757353, lang
# keys TabDupEpisodeFindingAlt / TabDupEpisodeGroupAlt) and the PowerShell tool never got
# it - checked, neither key appears in powershell\jf-lint.ps1. So the C# says "version 2 of
# 2" and "whose files are not all the same cut" where the old one says "copy" and "with
# copies", on the rows where the files really do differ.
#
# Counted apart rather than normalised away, because a check that rewrites its input can no
# longer find what it is looking for: an accidental wording change would be normalised into
# agreement together with this one. The pairs are listed, the rest still has to be identical.
#
# .Replace, not -replace: the right-hand side of -replace is a substitution PATTERN, and a
# '$' in one of these strings would be read as a group reference.
$expected = @(
    @{ From = ' — copy '; To = ' — version ' },
    @{ From = ' episode(s) with copies'; To = ' episode(s) whose files are not all the same cut' })

function IsKnownDivergence([string]$old, [string]$new)
{
    foreach ($p in $expected) { if ($old.Replace($p.From, $p.To) -ceq $new) { return $true } }
    return $false
}

# -cne, not -ne: string comparison in PowerShell is case-INSENSITIVE by default and would
# hide exactly the kind of difference this is looking for.
$fields = 'TabKey', 'Group', 'Series', 'Finding', 'SortKey', 'JellyfinFolder', 'IsPlaceholder', 'Shade'
$diffs = 0
$known = 0
for ($i = 0; $i -lt [Math]::Min($ps.Count, $cs.Count); $i++)
{
    foreach ($f in $fields)
    {
        $x = [string]$ps[$i].$f
        $y = [string]$cs[$i].$f
        if ($x -ceq $y) { continue }

        if (IsKnownDivergence $x $y) { $known++; continue }

        $diffs++
        if ($diffs -le 12)
        {
            '  row {0} field {1}:' -f $i, $f
            '    ps: {0}' -f $x
            '    cs: {0}' -f $y
        }
    }
}
'  the "not the same cut" wording, C# only : {0} field(s)' -f $known
if ($diffs -eq 0) { '  every other field of every row identical  OK' }
else { '  !! {0} differing field(s)' -f $diffs }

'  groups: PowerShell {0}, C# {1}' -f
    @($ps | Group-Object Group).Count, @($cs | Group-Object Group).Count
'  shaded rows: PowerShell {0}, C# {1}' -f
    @($ps | Where-Object { $_.Shade }).Count, @($cs | Where-Object { $_.Shade }).Count
