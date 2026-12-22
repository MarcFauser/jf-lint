#Requires -Version 7.0
<#
    The "bad release" tab.

    THE RULE IS JUDGED ON AN INVENTED LIBRARY, the live rows only reported - since 2026-12-22. Until
    then the positive control was four real films by name, and the check went red the day one of
    them was replaced by a better release, which is what the tab is for. An invented name cannot
    be replaced. The scan runs end to end on it (invented-library.ps1): query, rule, grouping and
    order are the shipped code.

    Half of the invented cases must NOT be reported, because a matcher that reported every film
    would pass the other half perfectly. Two of them were REAL false positives during development:

      - Cherry.2000.1987...h264-msd.ts and Wing.Commander.1999...h264-msd.ts are HDTV recordings
        stored as MPEG transport streams. The .ts EXTENSION made them look like telesyncs.
      - "LiNE" was very nearly added next to LD, and it matches the TITLES High Lane and
        Horizon Line.

    On the live rows, only what can go red on a fault and never by tidying: those four films are
    still not reported, both groups keep their heading, every row links to its item and none
    offers to delete anything.

    Read-only. One library query.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'

. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
. (Join-Path $PSScriptRoot 'invented-library.ps1')
Assert-FreshBuild $dll

$fail = 0

'--- the rule on an invented library ---'
Import-InventedLibrary $dll
$made = New-InventedSession -Items @(
    # Reported. No year sorts first, and the path is the FOLDER: cutting at the last dot instead of
    # at a known extension would shed "TS-GRP" here and leave it in the wrong group.
    @{ Id = 'noyear'; Type = 'Movie'; Name = 'Ohne Jahr'; Path = '/m/Ohne.Jahr.LD.German.1080p.TS-GRP' },
    # The long tag is the one that is named, not a TS inside it.
    @{ Id = 'telesync'; Type = 'Movie'; Name = 'Langes Wort'; ProductionYear = 2024; Path = '/m/Langes.Wort.2024.TELESYNC.German.1080p.x264-GRP/grp-lw.mkv' },
    # In the file only: the folder is clean.
    @{ Id = 'fileonly'; Type = 'Movie'; Name = 'Nur Datei'; ProductionYear = 2022; Path = '/m/Nur.Datei.2022.German.1080p.x264-GRP/grp-nur.datei-hdcam-1080p.mkv' },
    # In folder AND file, in two spellings: named once. And a tag that ends in a digit.
    @{ Id = 'twice'; Type = 'Movie'; Name = 'Zweimal'; ProductionYear = 2010; Path = '/m/Zweimal.2010.R5.German.XviD-GRP/grp-zweimal.r5.avi' },
    # An episode goes under its series.
    @{ Id = 'episode'; Type = 'Episode'; Name = 'Folge 3'; SeriesName = 'Erfundene Serie'; ProductionYear = 2009; Path = '/m/Erfundene.Serie.S01.SCREENER.German-GRP/erfundene.serie.s01e03.mkv' },
    # Only the audio, so the second group.
    @{ Id = 'mic'; Type = 'Movie'; Name = 'Mikrofon'; ProductionYear = 2021; Path = '/m/Mikrofon.2021.German.MD.1080p.x264-GRP/grp-m.mkv' },
    # A film in a collection: without collapseBoxSetItems=false the server leaves it out.
    @{ Id = 'boxed'; Type = 'Movie'; Name = 'In Sammlung'; ProductionYear = 2018; BoxSet = 'set'; Path = '/m/In.Sammlung.2018.LD.German.1080p.x264-GRP/grp-is.mkv' },

    # Not reported: .ts as an extension.
    @{ Id = 'ext'; Type = 'Movie'; Name = 'Alter Film'; ProductionYear = 1987; Path = '/m/Alter.Film.1987.German.DL.720p.HDTV.h264-GRP/alter.film.1987.german.dl.720p.hdtv.h264-grp.ts' },
    # The word LINE in a title, properly delimited, and the ordinary DUBBED.
    @{ Id = 'line'; Type = 'Movie'; Name = 'Hohe Line'; ProductionYear = 2009; Path = '/m/Hohe.Line.2009.German.DUBBED.DL.1080p.BluRay.x264-GRP/grp-hohe.line.1080p.mkv' },
    # Tags inside words, and one glued to what follows.
    @{ Id = 'inside'; Type = 'Movie'; Name = 'Camelot'; ProductionYear = 2011; Path = '/m/Camelot.Ghosts.2011.German.1080p.R5x264-GRP/grp-camelot.mkv' },
    # A folder ending in T and a file starting with S do not make a TS.
    @{ Id = 'join'; Type = 'Movie'; Name = 'Fuge'; ProductionYear = 2013; Path = '/m/Fuge.2013.German.1080p.x264-T/S.mkv' },
    # A missing episode has no path at all.
    @{ Id = 'virtual'; Type = 'Episode'; Name = 'TS'; SeriesName = 'Erfundene Serie' })

$lang = $made.Session.Lang
$text = { param($tags, $year) $lang.T('TabBadReleaseFinding', $tags, $year) }
$got = @(Get-InventedRow $made 'badrelease' | ForEach-Object { '{0} of {1}|{2}|{3}|{4}' -f $_.Rank, $_.GroupTotal, $_.ItemId, $_.Series, $_.Finding })
Compare-Invented 'worst group first, newest first in it' -Invented $made -Fail ([ref]$fail) -Got $got -Want @(
    '0 of 5|noyear|Ohne Jahr|' + (& $text 'TS, LD' $lang.T('TabBadReleaseNoYear'))
    '0 of 5|telesync|Langes Wort|' + (& $text 'TELESYNC' '2024')
    '0 of 5|fileonly|Nur Datei|' + (& $text 'HDCAM' '2022')
    '0 of 5|twice|Zweimal|' + (& $text 'R5' '2010')
    '0 of 5|episode|Erfundene Serie|' + (& $text 'SCREENER' '2009')
    '1 of 2|mic|Mikrofon|' + (& $text 'MD' '2021')
    '1 of 2|boxed|In Sammlung|' + (& $text 'LD' '2018'))

''
'--- the real library ---'
$out = Join-Path $root 'tmp\check-badrelease.json'
if (Test-Path -LiteralPath $out) { [System.IO.File]::Delete($out) }

$w = [System.Diagnostics.Stopwatch]::StartNew()
# Kept rather than discarded: when the scan fails, this text IS the diagnosis - it names the
# server and says it could not be reached.
$scanSaid = & (Join-Path $root 'jf-lint.cmd') --scan badrelease --out $out 2>&1 | Out-String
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

# Read the raw text and convert here rather than trusting a helper: @(Invoke-...) style wrapping
# is what once turned an empty result into a count of one.
$rows = @(ConvertFrom-Json ([System.IO.File]::ReadAllText($out)))
$real = @($rows | Where-Object { -not $_.IsPlaceholder })

'  live    {0} rows in {1:N1} s (reported, not judged)' -f $real.Count, $w.Elapsed.TotalSeconds
foreach ($g in (@($real | ForEach-Object { $_.Group }) | Group-Object | Sort-Object Count -Descending))
{
    '    {0,-46} {1,4}' -f $g.Name, $g.Count
}
''

# Folder AND file, because the scan reads both - a guard that only looked at the file name would
# pass while the scan matched on the folder.
$haystacks = @($real | ForEach-Object {
    $windows = $_.JellyfinFolder.Replace([char]47, [char]92)
    [System.IO.Path]::GetFileName([System.IO.Path]::GetDirectoryName($windows)) + '|' +
    [System.IO.Path]::GetFileName($windows)
})

# 1. The four real false positives. Should one of them ever leave the library, its line proves
#    nothing any more - the invented cases above carry the rule either way.
foreach ($name in 'Cherry.2000', 'Wing.Commander', 'High.Lane', 'Horizon.Line')
{
    $wrong = @($haystacks | Where-Object { $_ -like "*$name*" })
    if ($wrong.Count -eq 0) { '  ok      {0} is not reported' -f $name }
    else { '  FAILED  reported a film that is none: {0}' -f $wrong[0]; $fail++ }
}

# 2. Both groups keep their heading, an emptied one through its placeholder - so this counts over
#    all rows. It stays true when the user has replaced every bad release there was.
$groups = @(@($rows | ForEach-Object { $_.Group }) | Select-Object -Unique)
if ($groups.Count -eq 2) { '  ok      both groups have a heading' }
else { '  FAILED  expected two groups, found {0}' -f $groups.Count; $fail++ }

# 3. The link has to point somewhere, and nothing here may offer a deletion: the fix for a bad
#    release is a better file, and dropping the library entry would change nothing while the
#    next scan brings it straight back.
$noId = @($real | Where-Object { [string]::IsNullOrEmpty($_.ItemId) }).Count
if ($noId -eq 0) { '  ok      every row links to its item' }
else { '  FAILED  {0} row(s) have no item id' -f $noId; $fail++ }

$victims = @($real | Where-Object { @($_.Victims).Count -gt 0 }).Count
if ($victims -eq 0) { '  ok      no row offers to delete anything' }
else { '  FAILED  {0} row(s) carry victims' -f $victims; $fail++ }

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
