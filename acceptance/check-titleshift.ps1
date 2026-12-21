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

    RE-MEASURED 2026-12-21, because the library had changed under it. A-Team, Knight Rider, Die
    Bill Cosby Show and DuckTales (1987) - the bulk of the 265 - were fixed on 2026-09-24, so
    the tab rightly showed 48. The same three breaks were applied again, one at a time and all
    together, each time on the Debug build with the source put back from git afterwards:

                        healthy   marker   hyphen   umlaut   all three
        rows               48        48       48       38        38
        Die Jetsons        33        33       33       24        24
        neighbour group     5         5        5        5         5

    Two things follow, and both are written into the guards below. Today's library has no case
    that the marker or the hyphen break touches, so this check cannot see either of them any
    more - it only catches the transliteration. And the umlaut break did NOT only under-report:
    it added a row that is wrong (Mission Erde S03E20, "ausser kontrolle" read as S01E09, because
    without the transliteration the file no longer matches its own "Außer Kontrolle"). So the
    paragraph above is true for the three guards it was written about, not in general, and one
    "must not be reported" guard is back - this time measured to fire.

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

# 1. The whole list. 48 measured on 2026-12-21; without the transliteration it gave 38.
#    (265 and 203 on 2026-08-26, before four series were fixed.)
if ($real.Count -ge 44) { '  ok      {0} rows (48 measured 2026-12-21, a broken transliteration gave 38)' -f $real.Count }
else { '  FAILED  only {0} rows, expected at least 44 - the extractor has regressed' -f $real.Count; $fail++ }

# 2. The block that carries the list: Die Jetsons season 2, where release and catalogue order
#    the episodes differently, so file titles name episodes many slots away. 33 measured; the
#    broken transliteration dropped it to 24 (titles like "Die Mondfloehe" against "Die
#    Mondflöhe"). A-Team, Knight Rider and Bill Cosby stood here until they were fixed.
foreach ($paar in @(, @('Die Jetsons', 29, 33))) {
    $n = @($series | Where-Object { $_ -like ($paar[0] + ' S*') }).Count
    if ($n -ge $paar[1]) { '  ok      {0}: {1} rows (measured {2})' -f $paar[0], $n, $paar[2] }
    else { '  FAILED  {0}: {1} rows, expected at least {2}' -f $paar[0], $n, $paar[1]; $fail++ }
}

# 3. Both groups. Counted by group rather than by the wording of the finding, so it holds in
#    either language. The guard that stood here next - "the neighbour group carries the bulk,
#    at least 180" - is gone: the neighbour group is 5 rows healthy and 5 broken, so no bound
#    on it could fire, and the bulk is in the other group now.
$groups = @(@($real | ForEach-Object { $_.Group }) | Select-Object -Unique)
if ($groups.Count -eq 2) { '  ok      both groups present' }
else { '  FAILED  expected two groups, found {0}' -f $groups.Count; $fail++ }

# 3a. The over-report the broken transliteration produced. The file is named
#     "...S03E20.ausser.kontrolle...", Jellyfin calls the episode "Außer Kontrolle", and S01E09
#     of the same series carries the same title. Normalised both ways the file matches its own
#     episode and is no finding; without the umlaut step it matches S01E09 instead. Measured to
#     fire on 2026-12-21. If that file is ever renamed, this guard goes quiet rather than red.
$wrongRow = @($series | Where-Object { $_ -like 'Mission Erde* S03E20' })
if ($wrongRow.Count -eq 0) { '  ok      Mission Erde S03E20 is not reported (its title is its own)' }
else { '  FAILED  reported Mission Erde S03E20, whose title matches its own episode'; $fail++ }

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
