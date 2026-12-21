#Requires -Version 7.0
<#
    What do the two Everything buttons hand to Everything?

    The complaint: it searched the name in the row, which is the title Jellyfin displays -
    translated on most tabs. "Dark Matter - Der Zeitenlaeufer" exists nowhere on disk, where
    the folders are called Dark.Matter.2015.Sxx and Dark.Matter.2024.S01. ARCHITECTURE.md
    says the PowerShell tool took the term from the release FOLDER name; the port swapped the
    source.

    Every path below is real, taken from the library on 2026-08-22, and every expectation was
    checked against the folders that actually sit on the disk. Two cases carry the weight:

      Star Trek TNG   one folder per episode inside the season folder. The inner one gives
                      Star.Trek.TNG, and not one of the seven season folders is named that -
                      they are all Star.Trek.The.Next.Generation.TNG.Remastered.Sxx. So the
                      rule has to climb out of the per-episode folder.
      Parker Lewis    episodes in a bare S01 folder, which names nothing at all.

    The control is the first case: it also carries a Series name, and the term must NOT be it.
    Without that, a rule that ignored the path entirely could still pass everything else.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# NOT Split-Path -LiteralPath .. -Parent: that combination is not a valid parameter set, and
# the error it throws names neither parameter.
$root = [System.IO.Path]::GetDirectoryName($PSScriptRoot)
$dllPath = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'
$dll = @(if (Test-Path -LiteralPath $dllPath) { Get-Item -LiteralPath $dllPath })

if ($dll.Count -eq 0) { '  FAILED  no jf-lint.dll - build first'; exit 1 }

# Refuse to test a stale build: this loads the assembly directly, so the tool's own
# "a source file is newer than this" warning never runs - that one fires when the EXE
# starts, and this never starts it.
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll[0].FullName
Add-Type -Path $dll[0].FullName

$cases = @(
    @{ What = 'translated title, file in a release folder'
       Path = '/_jellyfin.example/library-mnt/nas-example/Disk 1 - 18 TB/Series/1080p/Dark.Matter.2015.S01.German.AC3D.DL.1080p.BDRip.x265.Repack-FuN/Dark.Matter.S01E01.German.AC3D.DL.1080p.BDRip.x265-FuN.mkv'
       Name = 'Dark Matter - Der Zeitenlaeufer'
       Want = 'Dark.Matter'
    }
    @{ What = 'anime series, year in the folder'
       Path = '/_jellyfin.example/library-mnt/nas-example/Disk 4 - 6 TB/Anime Series/1080p/Devil.May.Cry.2007.S01.German.DTS.5.1.DL.1080p.BluRay.x264-AST4u/Devil.May.Cry.S01E01.German.DTS.5.1.DL.1080p.BluRay.x264-AST4u.mkv'
       Name = 'Devil May Cry'
       Want = 'Devil.May.Cry'
    }
    @{ What = 'bare S01 folder - has to climb one'
       Path = '/_jellyfin.example/library-mnt/nas-example/Disk 2 - 18 TB/Series/430p/Parker.Lewis.Der.coole.von.der.Schule.1990.S01-S03.German.AC3.DVDRip.x264-iND/S01/S01E00 - Bonus (english).mkv'
       Name = 'Parker Lewis - Der Coole von der Schule'
       Want = 'Parker.Lewis.Der.coole.von.der.Schule'
    }
    @{ What = 'one folder per episode - has to climb out of it'
       Path = '/_jellyfin.example/library-mnt/nas-example/Disk 1 - 18 TB/Series/1080p/Star.Trek.The.Next.Generation.TNG.Remastered.S01.German.DD20.DL.FS.1080p.BluRay.x264-TVS/Star.Trek.TNG.S01E01E02.Der.Maechtige.Mission.Farpoint.REPACK.READNFO.German.DD20.DL.1080p.FS.BD.x264-TVS/tvs-sttng-dd20-dl-18p-bd-x264-10102-rp.mkv'
       Name = 'Raumschiff Enterprise - Das naechste Jahrhundert'
       Want = 'Star.Trek.The.Next.Generation.TNG.Remastered'
    }
    @{ What = 'Exx without a season number'
       Path = '/_jellyfin.example/library-mnt/nas-example/Disk 3 - 10 TB/Anime Series/1080p/Es.war.einmal.der.Mensch.1980.German.1080p.BluRay.x264-TV4A/Es.war.einmal.der.Mensch.E01.Eine.neue.Welt.entsteht.German.1080p.BluRay.x264-TV4A/tv4a-eswareinmale01-1080p.mkv'
       Name = 'Es war einmal... der Mensch'
       Want = 'Es.war.einmal.der.Mensch'
    }
    @{ What = 'folder naming no episode at all - left whole'
       Path = '/_jellyfin.example/library-mnt/nas-example/Disk 3 - 10 TB/Anime Series/1080p/Wolfs.Rain.German.DTS.DL.1080p.BluRay.x264-AST4u/Wolfs Rain - S00E01.mkv'
       Name = "Wolf's Rain"
       Want = 'Wolfs.Rain.German.DTS.DL.1080p.BluRay.x264-AST4u'
    }
    @{ What = 'row pointing at a folder, not a file'
       Path = '/_jellyfin.example/library-mnt/nas-example/Disk 2 - 18 TB/Series/1080p/JAG.Im.Auftrag.der.Ehre.1995.S06.German.DL.720p.HDTV.x264-ATAX'
       Name = 'JAG - Im Auftrag der Ehre'
       Want = 'JAG.Im.Auftrag.der.Ehre'
    }
)

$fail = 0

# Before judging anything: was there anything to judge? An empty case list walks through every
# loop below without a word and prints PASSED. A control on the comparison proves the verdict
# works, not that data reached it.
if ($cases.Count -lt 7)
{
    '  FAILED  the case list is short ({0} of 7) - the run below would pass on nothing' -f $cases.Count
    exit 1
}

foreach ($c in $cases)
{
    $row = [JfLint.Row]::new()
    $row.Series = $c.Name
    $row.JellyfinFolder = $c.Path
    $got = [JfLint.Ui.RowFacts]::SeriesSearchTerm($row)
    $ok = $got -ceq $c.Want
    '  {0}  {1}' -f $(if ($ok) { 'ok     ' } else { 'FAILED ' }), $c.What
    if (-not $ok) { '            want: {0}' -f $c.Want; '            got : {0}' -f $got; $fail++ }
}

# The control. The first case has a display name that appears nowhere on disk; a rule reading
# the row instead of the path would return it, and every path-shaped expectation above would
# be meaningless.
$row = [JfLint.Row]::new()
$row.Series = 'Dark Matter - Der Zeitenlaeufer'
$row.JellyfinFolder = $cases[0].Path
$got = [JfLint.Ui.RowFacts]::SeriesSearchTerm($row)
if ($got -eq $row.Series) { '  FAILED  the term is still the displayed name'; $fail++ }
else { '  ok      the term does not come from the displayed name' }

# And the other way round: with no path there is nothing but the name, and the button must
# still hand over something rather than going dead.
$row2 = [JfLint.Row]::new()
$row2.Series = 'Dark Matter'
$row2.JellyfinFolder = ''
$got2 = [JfLint.Ui.RowFacts]::SeriesSearchTerm($row2)
if ($got2 -ceq 'Dark Matter') { '  ok      without a path it falls back to the name' }
else { '  FAILED  fallback gave: {0}' -f $got2; $fail++ }


# --- and the "Everything: season" button, which picks the SAME folder untrimmed -------------
#
# It used to hand over the last part of the path. On every tab whose rows point at a file that
# is the file, so the button searched one exact file name and found the file already on screen.

$seasonCases = @(
    @{ What = 'file in a release folder -> the folder, not the file'
       Path = $cases[0].Path
       Want = 'Dark.Matter.2015.S01.German.AC3D.DL.1080p.BDRip.x265.Repack-FuN'
    }
    @{ What = 'one folder per episode -> the season above it'
       Path = $cases[3].Path
       Want = 'Star.Trek.The.Next.Generation.TNG.Remastered.S01.German.DD20.DL.FS.1080p.BluRay.x264-TVS'
    }
    @{ What = 'bare S01 folder -> the folder that has a name'
       Path = $cases[2].Path
       Want = 'Parker.Lewis.Der.coole.von.der.Schule.1990.S01-S03.German.AC3.DVDRip.x264-iND'
    }
    @{ What = 'row already pointing at a folder -> unchanged'
       Path = $cases[6].Path
       Want = 'JAG.Im.Auftrag.der.Ehre.1995.S06.German.DL.720p.HDTV.x264-ATAX'
    }
)

if ($seasonCases.Count -lt 4)
{
    '  FAILED  the season case list is short ({0} of 4)' -f $seasonCases.Count
    exit 1
}

foreach ($c in $seasonCases)
{
    $row = [JfLint.Row]::new()
    $row.JellyfinFolder = $c.Path
    $got = [JfLint.Ui.RowFacts]::ReleaseFolderName($row)
    $ok = $got -ceq $c.Want
    '  {0}  season: {1}' -f $(if ($ok) { 'ok     ' } else { 'FAILED ' }), $c.What
    if (-not $ok) { '            want: {0}' -f $c.Want; '            got : {0}' -f $got; $fail++ }
}

# The control for this half: the old behaviour was the leaf of the path, so on a row pointing
# at a file the term must not be a file name. Without this a rule that returned the leaf could
# still pass the folder case above.
$row3 = [JfLint.Row]::new()
$row3.JellyfinFolder = $cases[0].Path
$got3 = [JfLint.Ui.RowFacts]::ReleaseFolderName($row3)
if ($got3 -like '*.mkv') { '  FAILED  the season term is still a file name'; $fail++ }
else { '  ok      the season term is not a file name' }

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
