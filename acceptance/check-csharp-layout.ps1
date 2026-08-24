#Requires -Version 7.0
<#
    Acceptance test for the layout check: five questions, three tabs, one pass. Run the
    PowerShell $scanLayoutScript and the C# LayoutScan against the same server and compare
    every field of every row.

    Worth more attention than the earlier two. This scan has the most branches of any of
    them - five kinds x three stages - and the two that produce almost nothing on this
    library (DupSeason, DeadEnd) are exactly the ones a difference could hide in.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# The seconds and row counts below leave this process - they get read, pasted and compared
# against an earlier run - and on a de-DE machine "{0:N1}" writes 273,7. The comma is a
# thousands separator on the way back in. Pinned here rather than per format string, which also
# takes the several timings that were already printing it.
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture

$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'powershell\jf-lint-config.ps1')
$cfg = GetConfig

$en = Get-Content (Join-Path $root 'lang\en.json') -Raw | ConvertFrom-Json
$lang = @{}
foreach ($p in $en.PSObject.Properties) { $lang[$p.Name] = [string]$p.Value }

$src = Get-Content (Join-Path $root 'powershell\jf-lint.ps1') -Raw
$m = [regex]::Match($src, "(?s)\`$scanLayoutScript = \{\r?\n(.*?)\r?\n        \}\r?\n")
if (-not $m.Success) { throw 'scriptblock $scanLayoutScript not found in jf-lint.ps1' }
$sb = [scriptblock]::Create($m.Groups[1].Value)

'=== PowerShell $scanLayoutScript ==='
$state = [hashtable]::Synchronized(@{ Done = 0; Total = -1; Phase = $null })
$sw = [System.Diagnostics.Stopwatch]::StartNew()
# The legacy scriptblock has no idea what to do with an empty answer: under StrictMode it dies
# on a property access somewhere down its own pipeline, and the message that comes out - "the
# property 'Properties' cannot be found on this object" - says nothing about why. Measured
# 2026-08-24 with the server down: 274 s of waiting and six lines of log, none of which
# mentioned the network. That is a check reporting a symptom, and the reader is left to guess.
#
# Catching it here rather than teaching the legacy block to cope: the block is shared with the
# shipped PowerShell tool and is not what this file is for. One TCP connect answers the only
# question the reader actually has.
try
{
    $ps = @(& $sb $cfg.ServerUrl.TrimEnd('/') $cfg.ApiKey $null $state $null $lang)
}
catch
{
    $sw.Stop()
    $uri = [Uri]$cfg.ServerUrl
    $probe = [System.Net.Sockets.TcpClient]::new()
    $answered = $false
    try { $answered = $probe.ConnectAsync($uri.Host, $uri.Port).Wait(5000) } catch { }
    finally { $probe.Dispose() }

    '  FAILED  the PowerShell scan threw after {0:N1} s: {1}' -f $sw.Elapsed.TotalSeconds, $_.Exception.Message
    if ($answered) { '          {0}:{1} did answer, so this is not the server' -f $uri.Host, $uri.Port }
    else { '          could not reach {0}:{1} - nothing was measured here' -f $uri.Host, $uri.Port }
    exit 1
}
$sw.Stop()
'  {0:N1} s, {1} row(s)' -f $sw.Elapsed.TotalSeconds, $ps.Count
'  fallbacks: {0}' -f $(if ($state.Fallbacks.Count) { ($state.Fallbacks | ForEach-Object { "$($_.Kind)->stage $($_.Stage)" }) -join '; ' } else { 'none' })

'=== C# LayoutScan ==='
# The JSON is scratch, not a result: it is large, it says nothing once the comparison
# below has been read, and this directory is versioned while tmp\ is ignored. A fresh
# clone has no tmp\ yet, so it is created rather than assumed.
$tmp = Join-Path $root 'tmp'
if (-not (Test-Path -LiteralPath $tmp)) { $null = New-Item -ItemType Directory -Path $tmp }
$out = Join-Path $tmp 'csharp-layout.json'
if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Force }
$sw = [System.Diagnostics.Stopwatch]::StartNew()
& (Join-Path $root 'jf-lint.cmd') --scan layout --lang en --out $out |
    ForEach-Object { '  {0}' -f $_ }
$sw.Stop()
if (-not (Test-Path -LiteralPath $out)) { throw 'the C# run wrote no output file' }
$cs = @(Get-Content -LiteralPath $out -Raw | ConvertFrom-Json)
'  {0:N1} s wall clock, {1} row(s)' -f $sw.Elapsed.TotalSeconds, $cs.Count

'=== comparison ==='
'  rows: PowerShell {0}, C# {1}{2}' -f $ps.Count, $cs.Count,
    $(if ($ps.Count -eq $cs.Count) { '  OK' } else { '  !! DIFFERENT' })

foreach ($tab in 'Layout', 'DupSeason', 'DeadEnd')
{
    $a = @($ps | Where-Object { $_.TabKey -eq $tab })
    $b = @($cs | Where-Object { $_.TabKey -eq $tab })
    '  {0,-10} PowerShell {1,4} ({2} real), C# {3,4} ({4} real){5}' -f $tab,
        $a.Count, @($a | Where-Object { -not $_.IsPlaceholder }).Count,
        $b.Count, @($b | Where-Object { -not $_.IsPlaceholder }).Count,
        $(if ($a.Count -eq $b.Count) { '  OK' } else { '  !!' })
}

# Sort1/Rank is not in this scan's rows at all - it has no ranked groups. Victims are, on
# the orphan rows, and those are the ones a removal would delete.
$fields = 'TabKey', 'Group', 'Series', 'Finding', 'SortKey', 'JellyfinFolder', 'IsPlaceholder'
$diffs = 0
for ($i = 0; $i -lt [Math]::Min($ps.Count, $cs.Count); $i++)
{
    foreach ($f in $fields)
    {
        # -cne: -ne on strings is case-insensitive and would hide what this is looking for.
        $a = [string]$ps[$i].$f
        $b = [string]$cs[$i].$f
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

    $pv = @($ps[$i].PSObject.Properties['Victims'] ? $ps[$i].Victims : @())
    $cv = @($cs[$i].Victims)
    if ($pv.Count -ne $cv.Count)
    {
        $diffs++
        '  row {0}: {1} victim(s) vs {2}' -f $i, $pv.Count, $cv.Count
    }
    else
    {
        for ($k = 0; $k -lt $pv.Count; $k++)
        {
            foreach ($f in 'Id', 'Type', 'Name', 'Path')
            {
                if ([string]$pv[$k].$f -cne [string]$cv[$k].$f)
                {
                    $diffs++
                    if ($diffs -le 12) { '  row {0} victim {1} field {2}: ps=[{3}] cs=[{4}]' -f $i, $k, $f, [string]$pv[$k].$f, [string]$cv[$k].$f }
                }
            }
        }
    }
}
if ($diffs -eq 0) { '  every field of every row identical  OK' }
else { '  !! {0} differing field(s)' -f $diffs }

'  groups:'
$cs | Group-Object TabKey, Group | ForEach-Object { '    {0,-70} {1}' -f $_.Name, $_.Count }
