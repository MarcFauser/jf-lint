#Requires -Version 7.0
<#
    The "title belongs elsewhere" tab.

    WHY EVERY GUARD HERE IS A LOWER BOUND, and why there is no "must not be reported" guard.

    The first version of this file had three of them - Mila Superstar, EUReKA and a plain
    transliteration were each asserted to be absent - and all three were worthless. Measured on
    2026-08-26 by breaking the scan on purpose in three places at once (two-digit episode
    marker, no split on the hyphen, no umlaut transliteration): the suite still reported
    PASSED. Every one of those guards was structurally unable to fire.

    The reason is a property of the design rather than an oversight. A broken extractor does
    not produce WRONG titles that slip through; it produces rubbish ones - "1", "hevc-1080" -
    and rubbish then fails the "this title belongs to another episode of this series" lookup,
    so it never becomes a row at all. The lookup is itself the filter.

    So a regression here shows up as UNDER-reporting, never as over-reporting, and the only
    guards that can catch it are lower bounds. The same three breaks that left the old guards
    green moved the numbers plainly:

                        healthy   all three broken
        rows              265           203
        Das A-Team         67            45
        Knight Rider       65            44
        neighbour group   210           162

    The thresholds below sit between those two columns. They are tied to this library and will
    need raising or lowering when it changes - when that happens, move the number and update
    the measured figure beside it rather than deleting the line.

    Read-only. About 20 s, one library query over every episode.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'

. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

$out = Join-Path $root 'tmp\check-titleshift.json'
if (Test-Path -LiteralPath $out) { [System.IO.File]::Delete($out) }

$w = [System.Diagnostics.Stopwatch]::StartNew()
$scanSaid = & (Join-Path $root 'jf-lint.cmd') --scan titleshift --out $out 2>&1 | Out-String
$w.Stop()

if (-not (Test-Path -LiteralPath $out)) {
    '  FAILED  the scan wrote no output at all'
    foreach ($line in @($scanSaid -split "`r?`n" | Where-Object { $_.Trim().Length -gt 0 })) {
        '          {0}' -f $line.Trim()
    }
    exit 1
}

$rows = @(ConvertFrom-Json ([System.IO.File]::ReadAllText($out)))
$real = @($rows | Where-Object { -not $_.IsPlaceholder })

'  {0} rows in {1:N1} s' -f $real.Count, $w.Elapsed.TotalSeconds
foreach ($g in (@($real | ForEach-Object { $_.Group }) | Group-Object | Sort-Object Count -Descending)) {
    '    {0,-62} {1,4}' -f $g.Name, $g.Count
}
''

$fail = 0
$series = @($real | ForEach-Object { $_.Series })

# 1. The whole list. 265 measured; the three-way break gave 203.
if ($real.Count -ge 240) { '  ok      {0} rows (265 measured 2026-08-26, a broken extractor gave 203)' -f $real.Count }
else { '  FAILED  only {0} rows, expected at least 240 - the extractor has regressed' -f $real.Count; $fail++ }

# 2. The two blocks that were read row by row and are genuine off-by-one shifts: the catalogue
#    counts the pilot as a double episode, the release does not, so everything after it sits
#    one slot early. 67 and 65 measured; broken they fell to 45 and 44.
foreach ($paar in @(@('Das A-Team', 60, 67), @('Knight Rider', 60, 65), @('Die Bill Cosby Show', 40, 46))) {
    $n = @($series | Where-Object { $_ -like ($paar[0] + '*') }).Count
    if ($n -ge $paar[1]) { '  ok      {0}: {1} rows (measured {2})' -f $paar[0], $n, $paar[2] }
    else { '  FAILED  {0}: {1} rows, expected at least {2}' -f $paar[0], $n, $paar[1]; $fail++ }
}

# 3. Both groups, and the severe one carries the bulk. Counted by group rather than by the
#    wording of the finding, so it holds in either language.
$groups = @(@($real | ForEach-Object { $_.Group }) | Select-Object -Unique)
if ($groups.Count -eq 2) { '  ok      both groups present' }
else { '  FAILED  expected two groups, found {0}' -f $groups.Count; $fail++ }

$severe = @($real | Where-Object { $_.Group -eq $real[0].Group }).Count
if ($severe -ge 180) { '  ok      {0} neighbour-shift rows (210 measured, 162 when broken)' -f $severe }
else { '  FAILED  {0} neighbour-shift rows, expected at least 180' -f $severe; $fail++ }

# 4. A row must never name ITSELF as the owner of its title. That is the one guard here that
#    can fire on a logic fault rather than on under-reporting: it breaks the moment the
#    self-exclusion or the "titles already agree" exit is removed.
$selbst = 0
foreach ($r in $real) {
    $eigen = [regex]::Match($r.Series, 'S\d\dE\d\d$')
    $fremd = [regex]::Matches($r.Finding, 'S\d\dE\d\d')
    if (-not $eigen.Success -or $fremd.Count -eq 0) { continue }
    if ($fremd[$fremd.Count - 1].Value -ceq $eigen.Value) { $selbst++ }
}
if ($selbst -eq 0) { '  ok      no row names itself as the owner of its title' }
else { '  FAILED  {0} row(s) point at themselves' -f $selbst; $fail++ }

# 5. The link has to point somewhere - the row is useless without a way to open the item.
$noId = @($real | Where-Object { [string]::IsNullOrEmpty($_.ItemId) }).Count
if ($noId -eq 0) { '  ok      every row links to its item' }
else { '  FAILED  {0} row(s) have no item id' -f $noId; $fail++ }

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
