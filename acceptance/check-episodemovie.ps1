#Requires -Version 7.0
<#
    The "films that are really episodes" rule, against the forms that decide it.

    The predicate is a hand-carried copy of the plugin's - one side owns the text, the other
    takes it verbatim - and a library where a form happens not to occur cannot tell a correct
    copy from a broken one. So the vectors are invented, not counted: an invented name cannot
    be renamed, moved or repaired, and a failure names the part of the rule that broke instead
    of saying that a number fell.

    Both directions, because a rule that matches everything and one that matches nothing both
    pass a one-sided check. And both path separators, because the scan takes the leaf itself.

    The two Gintama rows are in here as ACCEPTED non-findings rather than left out. They are
    what a folder criterion would have added - real films, correctly filed, where S00 is the
    release convention for a special - and the measurement that rejected that criterion was
    2 false against 0 right. Written down so the folder does not come back by feel.

    Read-only: one query, no writes.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'

# Refuse to test a stale build - the checks load the dll directly, so the tool's own
# warning about newer sources never reaches them.
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

'--- the rule, on invented names ---'

$vectors = @(
    @{ n = 'die.planeten.s01e01.venus.german.dl.doku.1080p.bluray.x264-awards.mkv'
       e = $true;  w = 'the plain case, dotted'
    },
    @{ n = 'tmsf-highscore-s01e01-1080p.mkv';        e = $true;  w = 'hyphenated release' },
    @{ n = 'Show.S01.E01.Title.mkv';                 e = $true;  w = 'separated with a dot - the short token misses this' },
    @{ n = 'Show.S01-E01.Title.mkv';                 e = $true;  w = 'separated with a hyphen - likewise' },
    @{ n = 'Show S01 E01 Title.mkv';                 e = $true;  w = 'separated with a space' },
    @{ n = 'x.s1e1.y.mkv';                           e = $true;  w = 'one digit each, still a marker' },
    @{ n = 'show.s01e123.mkv';                       e = $true;  w = 'three-digit episode' },
    @{ n = 's01e01.mkv';                             e = $true;  w = 'at the very start' },

    @{ n = 'abcS01E01xyz.mkv';                       e = $false; w = 'embedded without boundaries - where false alarms start' },
    @{ n = 'Season1Episode1.mkv';                    e = $false; w = 'spelled out, not a marker' },
    @{ n = 'Gintama.S00.The.Movie.1.2010.German.DL.1080p.BluRay.x264-STARS.mkv'
       e = $false; w = 'ACCEPTED non-finding: S00 without an episode is a special, not a season'
    },
    @{ n = 'Gintama.S00.The.Movie.2.2013.German.DL.1080p.BluRay.x264-STARS.mkv'
       e = $false; w = 'the same, and the pair a folder criterion would have cost'
    },
    @{ n = 'Blade.Runner.2049.2017.German.DL.1080p.BluRay.x264-ENCOUNTERS.mkv'
       e = $false; w = 'an ordinary film with four-digit numbers everywhere'
    },
    @{ n = 'Se7en.1995.German.DL.1080p.BluRay.x264.mkv'
       e = $false; w = 'a digit inside the title, no marker'
    })

$sb = {
    param($dll, $names)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -Path $dll
    $bind = [System.Reflection.BindingFlags]'NonPublic,Static,Public'
    $m = [JfLint.Scans.EpisodeShapedMovieScan].GetMethod('ReadsAsEpisode', $bind)
    if (-not $m) { throw 'ReadsAsEpisode not found' }
    foreach ($n in $names) { [bool]$m.Invoke($null, @([string]$n)) }
}

$rs = [runspacefactory]::CreateRunspace()
$rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
$ps = [powershell]::Create(); $ps.Runspace = $rs
$null = $ps.AddScript($sb.ToString()).AddArgument($dll).AddArgument([string[]]($vectors.n))
$verdicts = @($ps.Invoke())
foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
$ps.Dispose(); $rs.Close()

$bad = 0
if ($verdicts.Count -ne $vectors.Count)
{
    '  !! the predicate returned {0} answers for {1} vectors' -f $verdicts.Count, $vectors.Count
    $bad++
}
else
{
    foreach ($i in 0..($vectors.Count - 1))
    {
        $ok = $verdicts[$i] -eq $vectors[$i].e
        if (-not $ok) { $bad++ }
        '  {0,-70} want {1,-6} got {2,-6} {3}{4}' -f $vectors[$i].n, $vectors[$i].e, $verdicts[$i],
            $vectors[$i].w, $(if ($ok) { '' } else { '   !! DIFFERS' })
    }
}

'  {0} of {1} vectors as expected   {2}' -f
    ($vectors.Count - $bad), $vectors.Count, $(if ($bad -eq 0) { 'OK' } else { '!! ' + $bad + ' differing' })

# The three stages against each other. This is the part that carries: the plugin computed its
# rows from its own port of the pattern, the walk from the copy here, so agreement is two
# implementations checking each other on every run - and disagreement says which one moved.
'--- the three stages must agree ---'
$scan = {
    param($dll, $stage)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll
    $s = [JfLint.Session]::Open('en')
    $o = [JfLint.ScanOptions]::new()
    $o.FirstStage = $stage
    @($s.Run('episodemovie', [JfLint.ScanState]::new(), $o)) |
        Where-Object { -not $_.IsPlaceholder } |
        ForEach-Object { [pscustomobject]@{ Id = $_.ItemId; Group = $_.Group; Name = $_.Series; Finding = $_.Finding } }
}

function Stage($n)
{
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $null = $ps.AddScript($scan.ToString()).AddArgument($dll).AddArgument($n)
    $out = @($ps.Invoke())
    foreach ($e in $ps.Streams.Error) { "  ERROR stage ${n}: $e" }
    $ps.Dispose(); $rs.Close()
    return , $out
}

$byStage = @{}
foreach ($n in 1, 2, 3)
{
    $byStage[$n] = Stage $n
    '  stage {0}: {1,3} row(s) in {2} folder(s)' -f $n, $byStage[$n].Count, (@($byStage[$n] | Group-Object Group).Count)
}

$keys = @{}
foreach ($n in 1, 2, 3) { $keys[$n] = (($byStage[$n] | ForEach-Object { $_.Id }) -join ',') }
foreach ($pair in @(@(1, 2), @(1, 3)))
{
    $same = $keys[$pair[0]] -eq $keys[$pair[1]]
    if (-not $same) { $bad++ }
    '  stage {0} = stage {1}: {2}{3}' -f $pair[0], $pair[1], $same, $(if ($same) { '' } else { '   !! DIFFERS' })
}
# Without this the line above passes on two empty strings - which is exactly how a comparison
# written against the wrong field name looked when this check was first measured by hand.
if ($keys[1].Length -eq 0) { '  !! the keys are empty - the comparison proved nothing'; $bad++ }
else { '  keys are populated ({0} chars)   OK' -f $keys[1].Length }

# What the library holds today, REPORTED and not asserted. The four folders are a repair
# waiting to happen, so a floor here would turn a fix into a red run - the lesson the other
# four checks learned on 2026-09-02.
'--- what the library holds today (reported, no floor) ---'
$byStage[1] | Group-Object Group | Sort-Object Count -Descending |
    ForEach-Object { '    {0,2}x  {1}' -f $_.Count, $_.Name }

if ($bad -ne 0) { exit 1 }
