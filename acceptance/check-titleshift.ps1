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

    Thresholds between those two columns stood here until 2026-12-21, tied to the library.

    WHY THEY ARE GONE. The library was tidied under them: A-Team, Knight Rider, Die Bill Cosby
    Show and DuckTales (1987) - the bulk of the 265 - were fixed on 2026-09-24, and the check went
    red for the one reason a check must never go red. The same three breaks applied again on
    2026-12-21, one at a time and all together, showed the second problem:

                        healthy   marker   hyphen   umlaut   all three
        rows               48        48       48       38        38
        Die Jetsons        33        33       33       24        24
        neighbour group     5         5        5        5         5

    Today's library has no case the marker or the hyphen break touches, so no bound on it could
    see either. And the umlaut break did NOT only under-report: it added a wrong row (Mission
    Erde S03E20, "ausser kontrolle" read as S01E09, because without the transliteration the file
    no longer matches its own "Außer Kontrolle"). The paragraph above holds for the three guards
    it was written about, not in general.

    So the RULE is judged on an invented library and the live numbers are only reported - the
    same cut check-filetitle and check-flatten made on 2026-09-02, for the same reason. An
    invented name cannot be fixed, renamed or deleted. The scan runs end to end on it: the
    invented episodes go in as the sweep's shared fetch (LibrarySnapshot's constructor for
    rows that are already there), so extraction, transliteration, the lookup, the self-exclusion
    and the ranking are all the shipped code. Each invented case was seen to fail against the
    break it is there for.

    What stays judged on the live rows can only go red on a fault, never by tidying: no row
    names itself, every row links to its item, and Mission Erde S03E20 is not reported.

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

if (-not (Test-Path -LiteralPath $out))
{
    '  FAILED  the scan wrote no output at all'
    foreach ($line in @($scanSaid -split "`r?`n" | Where-Object { $_.Trim().Length -gt 0 }))
    {
        '          {0}' -f $line.Trim()
    }
    exit 1
}

$rows = @(ConvertFrom-Json ([System.IO.File]::ReadAllText($out)))
$real = @($rows | Where-Object { -not $_.IsPlaceholder })

'  {0} rows in {1:N1} s' -f $real.Count, $w.Elapsed.TotalSeconds
foreach ($g in (@($real | ForEach-Object { $_.Group }) | Group-Object | Sort-Object Count -Descending))
{
    '    {0,-62} {1,4}' -f $g.Name, $g.Count
}
''

$fail = 0
$series = @($real | ForEach-Object { $_.Series })

# 1. Reported, not judged: the rows per series. 48 on 2026-12-21 (Die Jetsons 33, DuckTales
#    (2017) 13, Becker 2); fixing any of them is what the tab is for.
foreach ($g in (@($series | ForEach-Object { $_ -replace ' S\d+E\d+$', '' }) | Group-Object | Sort-Object Count -Descending))
{
    '  live    {0,4}  {1}' -f $g.Count, $g.Name
}
''

# 2. The over-report the broken transliteration produced. The file is named
#     "...S03E20.ausser.kontrolle...", Jellyfin calls the episode "Außer Kontrolle", and S01E09
#     of the same series carries the same title. Normalised both ways the file matches its own
#     episode and is no finding; without the umlaut step it matches S01E09 instead. Measured to
#     fire on 2026-12-21. If that file is ever renamed, this guard goes quiet rather than red.
$wrongRow = @($series | Where-Object { $_ -like 'Mission Erde* S03E20' })
if ($wrongRow.Count -eq 0) { '  ok      Mission Erde S03E20 is not reported (its title is its own)' }
else { '  FAILED  reported Mission Erde S03E20, whose title matches its own episode'; $fail++ }

# 3. A row must never name ITSELF as the owner of its title. It fires on a logic fault rather
#    than on under-reporting: it breaks the moment the self-exclusion or the "titles already
#    agree" exit is removed.
$selbst = 0
foreach ($r in $real)
{
    $eigen = [regex]::Match($r.Series, 'S\d\dE\d\d$')
    $fremd = [regex]::Matches($r.Finding, 'S\d\dE\d\d')
    if (-not $eigen.Success -or $fremd.Count -eq 0) { continue }
    if ($fremd[$fremd.Count - 1].Value -ceq $eigen.Value) { $selbst++ }
}
if ($selbst -eq 0) { '  ok      no row names itself as the owner of its title' }
else { '  FAILED  {0} row(s) point at themselves' -f $selbst; $fail++ }

# 4. The link has to point somewhere - the row is useless without a way to open the item.
$noId = @($real | Where-Object { [string]::IsNullOrEmpty($_.ItemId) }).Count
if ($noId -eq 0) { '  ok      every row links to its item' }
else { '  FAILED  {0} row(s) have no item id' -f $noId; $fail++ }

''
'--- the rule on an invented library ---'
# Every case says which rows it must produce - all of them together are compared as a set, so
# a row too many fails as surely as a row too few. The comment on each names the break or the
# rule it is there for; each was seen to fail against that break on 2026-12-21.
$synthetic = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll

    # id, series, season, episode, Jellyfin's name, file name
    $s1 = 'Erfundene Serie'
    $s2 = 'Lange Serie'
    $cases = @(
        # Its own title in the file: no row. Two lines keep it out, the "titles already agree"
        # exit and the self-exclusion, and either alone is enough - removing one changes
        # nothing, removing both was seen to fail here and in the live guard above.
        @('e01', $s1, 1, 1, 'Der Anfang', 'Erfundene.Serie.S01E01.Der.Anfang.German.1080p.WEB.x264-GRP.mkv'),
        # The neighbour's title: rank 0, owner S01E03.
        @('e02', $s1, 1, 2, 'Ein Irrtum', 'Erfundene.Serie.S01E02.Der.Abschied.German.1080p.WEB.x264-GRP.mkv'),
        @('e03', $s1, 1, 3, 'Der Abschied', 'Erfundene.Serie.S01E03.Der.Abschied.German.1080p.WEB.x264-GRP.mkv'),
        # Hyphens as separators: rank 1, owner S01E09. Without the split on the hyphen the
        # whole rest of the name is one word and matches nothing.
        @('e04', $s1, 1, 4, 'Vierter Fall', 'erfundene-serie-s01e04-der-lange-weg-1080p.mkv'),
        # ae/oe/ue in the file, the umlaut at the provider: rank 1, owner S01E11.
        @('e05', $s1, 1, 5, 'Fünfter Fall', 'Erfundene.Serie.S01E05.Die.Mondfloehe.German.1080p.WEB.x264-GRP.mkv'),
        # ss in the file, ß in its own name, and ANOTHER episode spelled with ss: no row.
        # Without the transliteration the file stops matching its own name and is pinned on
        # S01E12 - the wrong row Mission Erde S03E20 got.
        @('e06', $s1, 1, 6, 'Außer Kontrolle', 'Erfundene.Serie.S01E06.Ausser.Kontrolle.German.1080p.WEB.x264-GRP.mkv'),
        # A title two episodes share identifies nothing: no row.
        @('e08', $s1, 1, 8, 'Achter Fall', 'Erfundene.Serie.S01E08.Doppelt.German.1080p.WEB.x264-GRP.mkv'),
        # A title only ANOTHER series has: no row - the lookup is per series.
        @('e10', $s1, 1, 10, 'Zehnter Fall', 'Erfundene.Serie.S01E10.Fremder.Titel.German.1080p.WEB.x264-GRP.mkv'),
        # No title in the file at all: no row.
        @('e15', $s1, 1, 15, 'Fünfzehnter Fall', 'Erfundene.Serie.S01E15.German.1080p.WEB.x264-GRP.mkv'),
        # The owners, named so that their files carry no title of their own.
        @('e09', $s1, 1, 9, 'Der lange Weg', 'Erfundene.Serie.S01E09.German.1080p.WEB.x264-GRP.mkv'),
        @('e11', $s1, 1, 11, 'Die Mondflöhe', 'Erfundene.Serie.S01E11.German.1080p.WEB.x264-GRP.mkv'),
        @('e12', $s1, 1, 12, 'Ausser Kontrolle', 'Erfundene.Serie.S01E12.German.1080p.WEB.x264-GRP.mkv'),
        @('e13', $s1, 1, 13, 'Doppelt', 'Erfundene.Serie.S01E13.German.1080p.WEB.x264-GRP.mkv'),
        @('e14', $s1, 1, 14, 'Doppelt', 'Erfundene.Serie.S01E14.German.1080p.WEB.x264-GRP.mkv'),
        # A three-digit double episode: rank 1, owner S02E103. With a two-digit marker the "1"
        # and the "E102" are left in front of the title, and it matches nothing.
        @('l101', $s2, 2, 101, 'Falscher Name', 'Lange.Serie.S02E101-E102.Ein.weiter.Weg.German.1080p.WEB.x264-GRP.mkv'),
        @('l103', $s2, 2, 103, 'Ein weiter Weg', 'Lange.Serie.S02E103.German.1080p.WEB.x264-GRP.mkv'),
        @('l104', $s2, 2, 104, 'Fremder Titel', 'Lange.Serie.S02E104.German.1080p.WEB.x264-GRP.mkv'))

    $made = [System.Collections.Generic.List[JfLint.Scans.SnapshotItem]]::new()
    foreach ($c in $cases)
    {
        $made.Add([JfLint.Scans.SnapshotItem]@{
            Id = $c[0]; Type = 'Episode'; SeriesName = $c[1]; ParentIndexNumber = $c[2]; IndexNumber = $c[3]
            Name = $c[4]; Path = '/m/' + $c[1].Replace(' ', '.') + '/' + $c[5]
        })
    }

    $items = [System.Collections.Generic.IReadOnlyList[JfLint.Scans.SnapshotItem]]
    $ctor = [JfLint.Scans.LibrarySnapshot].GetConstructor([System.Reflection.BindingFlags]'NonPublic,Instance', $null, [type[]]@($items), $null)
    if (-not $ctor) { throw 'LibrarySnapshot has no constructor taking rows' }
    $snapshot = $ctor.Invoke(@(, $made))

    $session = [JfLint.Session]::Open('en')
    foreach ($row in @($session.Run('titleshift', [JfLint.ScanState]::new(), $null, $snapshot)))
    {
        if ($row.IsPlaceholder) { continue }
        $owner = [regex]::Matches($row.Finding, 'S\d+E\d+')
        '{0}|{1}|{2}' -f $row.Rank, $row.ItemId, $owner[$owner.Count - 1].Value
    }
}

$rs = [runspacefactory]::CreateRunspace()
$rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
$ps = [powershell]::Create(); $ps.Runspace = $rs
$null = $ps.AddScript($synthetic.ToString()).AddArgument($dll)
$got = @($ps.Invoke() | ForEach-Object { [string]$_ })
$errors = @($ps.Streams.Error)
$ps.Dispose(); $rs.Close()
foreach ($e in $errors) { "  ERROR: $e" }

$want = @('0|e02|S01E03', '1|e04|S01E09', '1|e05|S01E11', '1|l101|S02E103')
$missing = @($want | Where-Object { $_ -notin $got })
$extra = @($got | Where-Object { $_ -notin $want })
foreach ($line in $got) { '    rank|item|owner  {0}' -f $line }
if ($errors.Count -eq 0 -and $missing.Count -eq 0 -and $extra.Count -eq 0)
{
    '  ok      the invented library gives exactly the {0} expected rows' -f $want.Count
}
else
{
    '  FAILED  the invented library: {0} missing, {1} too many, {2} error(s)' -f $missing.Count, $extra.Count, $errors.Count
    foreach ($m in $missing) { '          missing  {0}' -f $m }
    foreach ($x in $extra) { '          too many {0}' -f $x }
    $fail++
}

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
