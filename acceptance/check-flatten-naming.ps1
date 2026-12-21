#Requires -Version 7.0
<#
    What Flatten-EpisodeFolders.ps1 PLANS to call each file, measured on real folders.

    The run that made this necessary, on 2026-09-18: a release whose files already carried
    s01e01 was planned as

        tribes.of.europa.2021.s01e01.german…  ->  tribes.of.europa.20s01e01.german…

    The episode-token regex may start with an optional "(\d{1,2})\." that swallows a
    redundant season marker (…live.2.e05 -> …s02e05), and its lookbehind barred a letter but
    not a DIGIT - so the match began inside the year, read "21." as that marker and cut 2021
    in half. Fifteen files, and the run reported no problem whatsoever.

    So the cases below are the two halves of that one rule pulling against each other: a
    number that must be left alone, and a number that must be removed. A probe with only one
    of them passes with the regex in either state.

    Nothing is applied and no server is touched: the script is run WITHOUT -Apply, which
    prints the plan and moves nothing. The folders are made up under tmp\ and removed again.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$script = Join-Path $root 'Flatten-EpisodeFolders.ps1'
if (-not (Test-Path -LiteralPath $script)) { throw "not found: $script" }

$stage = Join-Path $root 'tmp\flatten-naming-probe'
if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
$null = New-Item -ItemType Directory -Path $stage -Force

# Each case: a release folder, the episode folders in it, and what the video must END UP
# called. Sizes do not matter for a dry run, so the videos are empty files.
$cases = @(
    @{
        Name = 'year in the name survives'
        Release = 'Tribes.Of.Europa.S01.German.DL.HDR.2160p.WEBRiP.x265-CTFOH'
        Folders = @{
            'Tribes.Of.Europa.S01E01.German.DL.HDR.2160p.WEBRiP.x265-CTFOH' =
                'tribes.of.europa.2021.s01e01.german.dl.hdr.2160p.webrip.x265-ctfoh.mkv'
        }
        Expect = 'tribes.of.europa.2021.s01e01.german.dl.hdr.2160p.webrip.x265-ctfoh.mkv'
    },
    @{
        # The other half of the same rule. Without this case the fix above could be "never
        # strip anything", which would pass the case above and break the documented one.
        Name = 'redundant season marker still goes'
        Release = 'Date.A.Live.S02.German.2013.ANiME.DL.1080p.BluRay.x264-STARS'
        Folders = @{
            'Date.A.Live.2.E05.Diva.German.2013.ANiME.DL.1080p.BluRay.x264-STARS' =
                'stars-date.a.live.2.e05.1080p.mkv'
        }
        Expect = 'stars-date.a.live.s02e05.Diva.1080p.mkv'
    },
    @{
        # Four-digit year in a name that has NO season marker of its own: the season has to
        # be inserted, and the year must still survive it.
        Name = 'year survives an inserted season'
        Release = 'Some.Show.S03.German.DL.1080p.WEB.x264-GRP'
        Folders = @{
            'Some.Show.S03E07.The.Title.German.DL.1080p.WEB.x264-GRP' =
                'some.show.1999.e07.german.dl.1080p.web.x264-grp.mkv'
        }
        Expect = 'some.show.1999.s03e07.The.Title.german.dl.1080p.web.x264-grp.mkv'
    },
    @{
        # A season marker SEPARATED from the episode by one character. Without it being part
        # of the match, the old "s01." survives next to the new "S01E01" and the name carries
        # the season twice. Measured on Aldnoah.Zero, 2026-09-19.
        Name = 'split season marker is absorbed'
        Release = 'Aldnoah.Zero.2014.S01.German.DL.AC3.ANiME.1080p.BluRay.x264-3MiNA'
        Folders = @{
            'Aldnoah.Zero.S01E01.Prinzessin.von.Vers.German.2015.ANiME.DL.1080p.BluRay.x264-3MiNA' =
                '3MiNA-Aldnoah.Zero-s01.e01_BluRay1080p.mkv'
        }
        Expect = '3MiNA-Aldnoah.Zero-S01E01.Prinzessin.von.Vers_BluRay1080p.mkv'
    },
    @{
        # The limit of the above, and it has to be asserted or "absorb the season marker"
        # quietly grows into "absorb anything before the episode". Here the s01 and the e01
        # are not a pair - something else sits between them - so only the e01 is the token
        # and the name keeps its s01.
        Name = 'but not across a word'
        Release = 'Other.Show.S04.German.DL.1080p.WEB-GRP'
        Folders = @{
            'Other.Show.S04E01.Title.German.DL.1080p.WEB-GRP' =
                'other.show.s01.extra.e01.1080p.mkv'
        }
        Expect = 'other.show.s01.extra.s04e01.Title.1080p.mkv'
    }
)

function PlannedVideo($releasePath)
{
    $out = & $script -Path $releasePath 2>&1 | Out-String
    $m = [regex]::Match($out, '(?m)^\s*video\s+(.+?)\s*$')
    if (-not $m.Success) { return '<no video line>  ::  ' + ($out -replace '\s+', ' ').Trim() }
    return $m.Groups[1].Value
}

$fail = 0
try
{
    foreach ($case in $cases)
    {
        $releasePath = Join-Path $stage $case.Release
        foreach ($folder in $case.Folders.Keys)
        {
            $dir = Join-Path $releasePath $folder
            $null = New-Item -ItemType Directory -Path $dir -Force
            $null = New-Item -ItemType File -Path (Join-Path $dir $case.Folders[$folder])
        }

        $got = PlannedVideo $releasePath
        $ok = $got -eq $case.Expect
        if (-not $ok) { $fail++ }
        '  {0,-34}: {1}' -f $case.Name, $(if ($ok) { 'OK  ' + $got } else { "!! $got`n{0,-38}expected {1}" -f '', $case.Expect })
    }

    # The probe must be able to fail. This is the defect itself, re-created by hand: if the
    # first case is asserted against the BROKEN spelling and still reports OK, the assertion
    # is not looking at what it claims to.
    $brokenExpect = 'tribes.of.europa.20s01e01.german.dl.hdr.2160p.webrip.x265-ctfoh.mkv'
    $got = PlannedVideo (Join-Path $stage $cases[0].Release)
    '  {0,-34}: {1}' -f 'and it can go red', $(if ($got -ne $brokenExpect) { 'OK  the old, cut-in-half name is not what comes out' } else { '!! the defect is back' })
    if ($got -eq $brokenExpect) { $fail++ }
}
finally
{
    # In the finally, because a throw above would otherwise leave made-up releases lying in
    # tmp\ that look like real ones to the next person who opens it.
    if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
    '  {0,-34}: {1}' -f 'staging removed', $(if (Test-Path -LiteralPath $stage) { '!! still there' } else { 'OK' })
}

if ($fail -gt 0) { "  $fail case(s) failed" }
