#Requires -Version 7.0
<#
    Does "Year does not fit" read the right folder - above all for a movie that is a DISC rather
    than a video file, a BDMV/VIDEO_TS folder or a disc image?

    Such a movie's path does not end in a video file but in the disc's own folder or image,
    and that leaf is often a label with no year: .../Blackout.2007.BluRay.../BLACKOUT, or
    .../Naufragos...2002.PAL.DVDR.../lod-naufragos_dvdr.img. Until 3.1.7 the scan read that
    leaf, found no year and skipped the movie, so a folder year four years off the match never
    showed. Found 2026-09-27 when a replay of the rule listed Blackout and the tab did not.

    THE RULE IS JUDGED ON AN INVENTED LIBRARY since 2026-12-22 (invented-library.ps1), end to end
    through the shipped scan. Until then it was five real entries by name and distance, and it went
    red when they were repaired. The live rows are reported, and one real case that must stay out
    is still judged: Naufragos, whose release folder fits its match.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$exe = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.exe'
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
. (Join-Path $PSScriptRoot 'invented-library.ps1')
Assert-FreshBuild $dll

$fail = 0

'--- the rule on an invented library ---'
Import-InventedLibrary $dll
$made = New-InventedSession -Items @(
    # Discs. The label and the image carry no year, so the folder above them counts: 4 and 5 apart.
    @{ Id = 'label'; Type = 'Movie'; Name = 'Stromausfall'; ProductionYear = 2012; Path = '/m/Stromausfall.2007.BluRay.DL.1080p-GRP/STROMAUSFALL' },
    @{ Id = 'image'; Type = 'Movie'; Name = 'Insel'; ProductionYear = 2008; Path = '/m/Insel.2002.PAL.DVDR-GRP/grp-insel_dvdr.img' },
    # A disc that fits, read from the same place: no row.
    @{ Id = 'fits'; Type = 'Movie'; Name = 'Gestrandet'; ProductionYear = 2002; Path = '/m/Gestrandet.2002.PAL.DVDR-GRP/grp-gestrandet_dvdr.img' },
    # BDMV straight in the release folder: the leaf IS that folder, and the one above it carries
    # another year that must not be read.
    @{ Id = 'straight'; Type = 'Movie'; Name = 'Direkt'; ProductionYear = 2015; Path = '/m/Sammlung.2015/Direkt.2001.BluRay-GRP' },
    # A film in a collection: without collapseBoxSetItems=false the server leaves it out.
    @{ Id = 'boxed'; Type = 'Movie'; Name = 'In Sammlung'; ProductionYear = 2000; BoxSet = 'set'; Path = '/m/In.Sammlung.2007.German-GRP/grp-is.mkv' },

    # Files. The year in the FILE name is no year - "blade2049.2160p-spectre.mkv" was the case. And a
    # folder that carries two is judged on the one that fits best: one of them is in the title.
    @{ Id = 'file'; Type = 'Movie'; Name = 'Zukunft 2049'; ProductionYear = 2017; Path = '/m/Zukunft.2049.2017.German.2160p-GRP/zukunft.2049.2160p-grp.mkv' },
    # Three years apart after the year of tolerance: not worth showing, four is.
    @{ Id = 'three'; Type = 'Movie'; Name = 'Knapp'; ProductionYear = 2014; Path = '/m/Knapp.2010.German-GRP/grp-knapp.mkv' },

    # Series, against their whole RUN: a season released in its last year fits, a show that ended
    # in 1972 does not become one from 2026, and a folder above a series is never read.
    @{ Id = 'run'; Type = 'Series'; Name = 'Raumstation'; ProductionYear = 1993; EndDate = '1998-11-25T00:00:00.0000000Z'; Path = '/m/Raumstation.S05.1998.German-GRP' },
    @{ Id = 'wrong'; Type = 'Series'; Name = 'Er und Sie'; ProductionYear = 1970; EndDate = '1972-05-01T00:00:00.0000000Z'; Path = '/m/Er.und.Sie.2026.S01.German-GRP' },
    @{ Id = 'above'; Type = 'Series'; Name = 'Ohne Jahr'; ProductionYear = 2010; Path = '/m/Serien.1990/Ohne.Jahr.S01.German-GRP' },

    # Nothing to compare: no year at the provider, no path.
    @{ Id = 'noyear'; Type = 'Movie'; Name = 'Unerkannt'; Path = '/m/Unerkannt.1950.German-GRP/grp-u.mkv' },
    @{ Id = 'nopath'; Type = 'Movie'; Name = 'Virtuell 1950'; ProductionYear = 2020 })

$lang = $made.Session.Lang
$movie = $lang.T('KindMovie')
$series = $lang.T('KindSeries')
$got = @(Get-InventedRow $made 'yearmatch' | ForEach-Object { '{0} of {1}|{2}|{3}' -f $_.Rank, $_.GroupTotal, $_.ItemId, $_.Finding })
Compare-Invented 'ten years and more first, the widest gap on top' -Invented $made -Fail ([ref]$fail) -Got $got -Want @(
    '0 of 2|wrong|' + $lang.T('TabYearFinding', $series, '2026', ('1970' + [char]0x2013 + '1972'), '53')
    '0 of 2|straight|' + $lang.T('TabYearFinding', $movie, '2001', '2015', '13')
    '1 of 3|boxed|' + $lang.T('TabYearFinding', $movie, '2007', '2000', '6')
    '1 of 3|image|' + $lang.T('TabYearFinding', $movie, '2002', '2008', '5')
    '1 of 3|label|' + $lang.T('TabYearFinding', $movie, '2007', '2012', '4'))

''
'--- the real library ---'
$tmp = Join-Path $root 'tmp'
if (-not (Test-Path -LiteralPath $tmp)) { $null = New-Item -ItemType Directory -Path $tmp }
$out = Join-Path $tmp 'probe-year-disc.rows.json'
if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out }

# a WinExe returns before it has worked unless its output is piped - see the csproj notes
$scanSaid = & $exe --scan yearmatch --lang en --out $out | Out-String
if (-not (Test-Path -LiteralPath $out)) { throw "the scan wrote no rows: $scanSaid" }
$rows = @([System.IO.File]::ReadAllText($out) | ConvertFrom-Json | Where-Object { -not $_.IsPlaceholder })

'  live    {0} rows (reported, not judged)' -f $rows.Count
$rows | ForEach-Object { '    {0}  |  {1}' -f $_.Series, $_.Finding }

# The real disc image whose folder says 2002 and whose match fits. It can only be listed by a
# fault; should it leave the library, the invented one above still asks the question.
$naufragos = @($rows | Where-Object { $_.JellyfinFolder -like '*/Naufragos.Gestrandet.German.DTS.2002.PAL.DVDR*' })
if ($naufragos.Count -eq 0) { '  ok      Naufragos is not listed (its folder fits)' }
else { '  FAILED  Naufragos is listed: {0}' -f $naufragos[0].Finding; $fail++ }

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
