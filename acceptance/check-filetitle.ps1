#Requires -Version 7.0
<#
    The "title is the file name" rule, against the families that decide it.

    Two of them must be ABSENT and four must be PRESENT, and both directions matter equally:
    a rule that reports everything and a rule that reports nothing both look like a pass if
    only one direction is checked.

    The two false-positive families were found by the plugin side reviewing the spec, not by
    this library complaining - which is why they are written down here rather than trusted to
    stay fixed.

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

$sb = {
    param($dll, $stage)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll
    $s = [JfLint.Session]::Open('en')
    $st = [JfLint.ScanState]::new()
    $o = [JfLint.ScanOptions]::new()
    $o.FirstStage = $stage
    @($s.Run('filetitle', $st, $o)) | Where-Object { -not $_.IsPlaceholder } |
        ForEach-Object {
            [pscustomobject]@{ Id = $_.ItemId; Name = $_.Series; Finding = $_.Finding; Path = $_.JellyfinFolder }
        }
}

function Run($stage)
{
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $null = $ps.AddScript($sb.ToString()).AddArgument($dll).AddArgument($stage)
    $out = @($ps.Invoke())
    foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
    $ps.Dispose(); $rs.Close()
    $out
}

$rows = Run 1

'  findings in total : {0}' -f $rows.Count
''

# The plugin runs the same predicate, ported by hand. That is the arrangement's strength and
# its exposure: the day one side changes a token - `4k` is being ported as this is written -
# the two answers can drift apart while both still look plausible. So the two stages are
# compared BY ID, not by count. 837 against 837 with different members would pass a count.
$own = Run 3
'--- the two stages against each other ---'
'  route {0}, computed here {1}' -f $rows.Count, $own.Count

# BEFORE the comparison, not after it, and that placement was measured rather than reasoned.
# Two empty sets compare equal, so a comparison that never happened would print OK - the hole
# the plugin session found in seven of its ten pairs on 2026-09-03. Putting the guard after
# the set arithmetic looked equivalent and is not: forcing one side empty made the script die
# on `@($own.Id)` at the line above, because member access on an empty array is a StrictMode
# error. It never reached the guard at all, and the operator would have seen a property
# message instead of the reason.
if ($rows.Count -eq 0 -or $own.Count -eq 0)
{
    '  !! one side returned nothing - the comparison proves nothing and is NOT a pass'
}
else
{
    $onlyRoute = @(@($rows.Id) | Where-Object { $_ -notin @($own.Id) })
    $onlyOwn = @(@($own.Id) | Where-Object { $_ -notin @($rows.Id) })
    '  only from the route {0}, only here {1}' -f $onlyRoute.Count, $onlyOwn.Count
    '  identical row by row    : {0}' -f $(if ($onlyRoute.Count -eq 0 -and $onlyOwn.Count -eq 0) { 'OK' } else { '!! they contradict each other' })

    $all = @($rows) + @($own)
    foreach ($id in @($onlyRoute + $onlyOwn) | Select-Object -First 6)
    {
        $hit = @($all | Where-Object { $_.Id -eq $id })[0]
        '    {0}  {1}' -f $id, $(if ($hit) { $hit.Name } else { '' })
    }
}
''

function Count($pattern) { @($rows | Where-Object { $_.Name -like $pattern }).Count }

'--- must be ABSENT (false-alarm families) ---'
$checks = @(
    @{ t = 'Mr. Robot real titles (eps*)       '; n = (Count 'eps*'); want = 0 },
    @{ t = 'series in a folder of that name    '; n = @($rows | Where-Object { $_.Name -in 'The Sarah Jane Adventures', 'KontaktLos' }).Count; want = 0 },
    @{ t = 'acronym titles, no release words   '; n = @($rows | Where-Object {
            $_.Name -match '^([A-Za-z]\.){2,}' -and
            $_.Name -notmatch '\d{3,4}p|BluRay|WEB|German|x26[45]|HDTV' }).Count; want = 0
    })
foreach ($c in $checks)
{
    '  {0} {1,4}   {2}' -f $c.t, $c.n, $(if ($c.n -eq $c.want) { 'OK' } else { '!! expected ' + $c.want })
}

''
'--- the rule has to still FIRE, and on names that cannot be repaired ---'
# This was four families of real titles, and the comment above them already said what went
# wrong with that idea twice: "a check must never go red for the one reason it did, which is
# the library getting better". On 2026-09-02 the remaining four went to zero as well, and the
# reason was the same both times. Measured that day, with 175 findings still coming back:
#
#   DuckTales 0   He-Man 0   Tenjo.Tenge 0   Starfire 0   Lost.S 0   die.planeten 5
#
# The last family passed its floor of 5 on one of its two names alone, so it was one repair
# away from red as well. Lowering the numbers again would buy weeks; pinning them to other
# titles buys the same weeks a second time.
#
# So the control moved off the library and onto the RULE, the way check-evidence.ps1 already
# does it for the sibling predicate. An invented name cannot be renamed, repaired or deleted,
# and a failure names the part of the rule that broke instead of saying that a number fell.
# The three families above stay as they are: they can only go red on a real false alarm, never
# on a repair.
$flagVectors = @(
    @{ n = 'DuckTales.Neues.aus.Entenhausen';               e = $true;  w = 'dotted, with no release evidence at all' },
    @{ n = 'He-Man.and.the.Masters.of.the.Universe.S01E05'; e = $true;  w = 'dotted with an episode code' },
    @{ n = 'Tenjo.Tenge.2004.German.AC3.DVDRip.x264-iND';   e = $true;  w = 'a full release name' },
    @{ n = 'die.planeten.e02';                              e = $true;  w = 'three pieces, the shortest that counts' },
    @{ n = 'S.W.A.T.';                                      e = $false; w = 'an acronym - every piece one letter' },
    @{ n = 'C.R.E.A.M.';                                    e = $false; w = 'the same, longer' },
    @{ n = 'Codename U.N.C.L.E.';                           e = $false; w = 'a space anywhere clears it' },
    @{ n = 'The Sarah Jane Adventures';                     e = $false; w = 'an ordinary title' },
    @{ n = 'KontaktLos';                                    e = $false; w = 'no dots' },
    @{ n = 'Mr. Robot';                                     e = $false; w = 'one dot and a space' },

    # The hyphen half, added 2026-09-03. Every one of these was measured on the library before
    # the rule was widened: hyphens alone add 85 rows of which 19 are real German titles, and
    # case separates the two sets without a single exception.
    @{ n = 'tvr-lots-s02e01';                               e = $true;  w = 'hyphenated release, lower case' },
    @{ n = 'tmsf-highscore-s01e01';                         e = $true;  w = 'the row that found the gap' },
    @{ n = 'ver-sherlock-s03e04-hevc-1080';                 e = $true;  w = 'more pieces, still lower case' },
    @{ n = 'Gute-Nacht-Geschichten';                        e = $false; w = 'a German compound - CASE is what saves it' },
    @{ n = 'Kopf-An-Kopf-Rennen';                           e = $false; w = 'the same with four pieces' },
    @{ n = 'Spider-Man';                                    e = $false; w = 'one hyphen is never enough' },
    @{ n = 'ai-mai-mi';                                     e = $true;  w = 'ACCEPTED false alarm: a lower-case title would read as a release' },

    # 2026-09-23: the case test stops at the first dot. A one-word episode title behind a
    # lower-case release part used to fall through both halves - one dot, and a capital letter.
    @{ n = 'ind-storagewarscanada-s01e04.Ueberlistet';      e = $true;  w = 'one-word title behind a lower-case release' },
    @{ n = 'ind-storagewarscanada-s01e30.Mini-Roy';         e = $true;  w = 'the same, and the title has a hyphen of its own' },
    @{ n = 'Kopf-An-Kopf-Rennen.Teil.2';                    e = $false; w = 'capitalised BEFORE the dot - still a title' },
    @{ n = 'Mr.Robot.S03E02.German.AC3.DL.1080p.BluRay.x265-FuN'
                                                            e = $true;  w = 'dotted AND capitalised - the dotted half must stay case-blind'
    })

# The second half of the rule: which dotted names are cleared again. Four parameters, and each
# vector holds exactly one of them wrong, so a failure says which fact stopped counting.
$clearVectors = @(
    @{ t = 'Mr. Robot: a real title that reads like a file'
       n = 'eps3.1_undo.gz'; p = '/m/Mr.Robot.S03E02.German.AC3.DL.1080p.BluRay.x265-FuN.mkv'
       l = 'Mr.Robot.S03E02.German.AC3.DL.1080p.BluRay.x265-FuN.mkv'; i = $true;  e = $true
    },
    @{ t = 'the same, but not identified                 '
       n = 'eps3.1_undo.gz'; p = '/m/Mr.Robot.S03E02.German.AC3.DL.1080p.BluRay.x265-FuN.mkv'
       l = 'Mr.Robot.S03E02.German.AC3.DL.1080p.BluRay.x265-FuN.mkv'; i = $false; e = $false
    },
    @{ t = 'a name carrying release evidence             '
       n = 'Lost.S01E01.German.DL.1080p.BluRay.x264-iND'; p = '/m/x/y.mkv'; l = 'y.mkv'; i = $true; e = $false
    },
    @{ t = 'a film whose FOLDER is the release           '
       n = 'Starfire.aka.Solar.Crisis'
       p = '/m/Movies/Starfire.aka.Solar.Crisis.1990.German.1080p/bhd-starf-720p.mkv'
       l = 'bhd-starf-720p.mkv'; i = $true; e = $false
    },
    @{ t = 'a title that IS its file                     '
       n = 'Burn.Notice.The.Fall.of.Sam.Axe'; p = '/m/Burn.Notice.The.Fall.of.Sam.Axe.mkv'
       l = 'Burn.Notice.The.Fall.of.Sam.Axe.mkv'; i = $true; e = $false
    })

# Halves B and C with their shared gate, added 2026-09-24 for 3.0.0: an unidentified entry whose
# title is its leaf, or the START of it, cut where Jellyfin cuts (NamingOptions.cs line 154,
# tag v12.1). The first four are the families measured that day; the rest each hold one
# property of the rule - the gate, the cut characters, case, and where in the name the title sits.
$namedVectors = @(
    @{ n = 'black'; l = 'black-1080p.divorce.s01e01.Der.Scheidungswunsch.mkv'; i = $false; e = $true
       w = 'the stub Jellyfin keeps: a group prefix (Divorce S01)'
    },
    @{ n = 'Futurama'; l = 'Futurama.1999.S08E11.German.DL.EAC3.1080p.DSNP.WEB.H264-ZeroTwo.mkv'; i = $false; e = $true
       w = 'the series name, cut at the year'
    },
    @{ n = 'Archer.S03E11'; l = 'Archer.S03E11.German.DD+20.DL.1080p.NetflixHD.x264-4SF.mkv'; i = $false; e = $true
       w = 'one dot - half A needs two'
    },
    @{ n = 'rwp-detectorists.s02e07'; l = 'rwp-detectorists.s02e07.720p.mkv'; i = $false; e = $true
       w = 'one hyphen - half A needs two'
    },
    @{ n = 'Futurama'; l = 'Futurama.1999.S08E11.German.DL.EAC3.1080p.DSNP.WEB.H264-ZeroTwo.mkv'; i = $true; e = $false
       w = 'the same, identified - the gate'
    },
    @{ n = 'A Quiet Place'; l = 'A Quiet Place (2018).mkv'; i = $true; e = $false
       w = 'a well named film - why the gate exists'
    },
    @{ n = 'A Quiet Place'; l = 'A Quiet Place (2018).mkv'; i = $false; e = $true
       w = 'the same unidentified - cut at the space'
    },
    @{ n = 'Time'; l = 'Timeless.S01E01.German.1080p.mkv'; i = $false; e = $false
       w = 'goes on with a letter - no cut there'
    },
    @{ n = 'Pilot'; l = "Pilot's.Revenge.mkv"; i = $false; e = $false
       w = 'an apostrophe is not one of the cuts'
    },
    @{ n = 'Pilot'; l = 'Pilot[1080p].mkv'; i = $false; e = $true
       w = 'a bracket is'
    },
    @{ n = 'Ohio'; l = 'tvr-divorce-s02e04.Ohio-1080p.mkv'; i = $false; e = $false
       w = 'a title from the MIDDLE of the name is not this half'
    },
    @{ n = 'futurama'; l = 'FUTURAMA.1999.S08E11.mkv'; i = $false; e = $true
       w = 'case-blind, like half B'
    },
    @{ n = 'Mein Film'; l = 'Mein Film.mkv'; i = $false; e = $true
       w = 'half B as before: the leaf without its extension'
    },
    @{ n = 'Mein Film.mkv.x'; l = 'Mein Film.mkv'; i = $false; e = $false
       w = 'longer than the leaf'
    })

$predicates = {
    param($dll, $flags, $clears, $named)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -Path $dll
    $bind = [System.Reflection.BindingFlags]'NonPublic,Static,Public'
    $looks = [JfLint.Scans.FileTitleScan].GetMethod('LooksLikeAFileName', $bind)
    $cleared = [JfLint.Scans.FileTitleScan].GetMethod('Cleared', $bind)
    $afterFile = [JfLint.Scans.FileTitleScan].GetMethod('IsNamedAfterItsFile', $bind)
    if (-not $looks) { throw 'LooksLikeAFileName not found' }
    if (-not $cleared) { throw 'Cleared not found' }
    if (-not $afterFile) { throw 'IsNamedAfterItsFile not found' }
    foreach ($n in $flags) { [bool]$looks.Invoke($null, @([string]$n)) }
    foreach ($c in $clears) { [bool]$cleared.Invoke($null, @([string]$c[0], [string]$c[1], [string]$c[2], [bool]([int]$c[3] -eq 1))) }
    foreach ($v in $named) { [bool]$afterFile.Invoke($null, @([string]$v[0], [string]$v[1], [bool]([int]$v[2] -eq 1))) }
}

$rs2 = [runspacefactory]::CreateRunspace()
$rs2.ApartmentState = 'STA'; $rs2.ThreadOptions = 'ReuseThread'; $rs2.Open()
$ps2 = [powershell]::Create(); $ps2.Runspace = $rs2
$null = $ps2.AddScript($predicates.ToString()).
    AddArgument($dll).
    AddArgument([string[]]($flagVectors.n)).
    AddArgument([object[]]@($clearVectors | ForEach-Object { , @($_.n, $_.p, $_.l, [int][bool]$_.i) })).
    AddArgument([object[]]@($namedVectors | ForEach-Object { , @($_.n, $_.l, [int][bool]$_.i) }))
$verdicts = @($ps2.Invoke())
foreach ($e in $ps2.Streams.Error) { "  ERROR: $e" }
$ps2.Dispose(); $rs2.Close()

$vectorCount = $flagVectors.Count + $clearVectors.Count + $namedVectors.Count
if ($verdicts.Count -ne $vectorCount)
{
    '  !! the predicates returned {0} answers for {1} vectors' -f $verdicts.Count, $vectorCount
}
else
{
    $bad = 0
    '  reads as a file name:'
    foreach ($i in 0..($flagVectors.Count - 1))
    {
        $ok = $verdicts[$i] -eq $flagVectors[$i].e
        if (-not $ok) { $bad++ }
        '    {0,-46} want {1,-6} got {2,-6} {3}{4}' -f $flagVectors[$i].n, $flagVectors[$i].e, $verdicts[$i], $flagVectors[$i].w,
            $(if ($ok) { '' } else { '   !! DIFFERS' })
    }

    '  cleared again:'
    foreach ($i in 0..($clearVectors.Count - 1))
    {
        $got = $verdicts[$flagVectors.Count + $i]
        $ok = $got -eq $clearVectors[$i].e
        if (-not $ok) { $bad++ }
        '    {0} want {1,-6} got {2,-6}{3}' -f $clearVectors[$i].t, $clearVectors[$i].e, $got,
            $(if ($ok) { '' } else { '   !! DIFFERS' })
    }

    '  named after its file (unidentified only):'
    foreach ($i in 0..($namedVectors.Count - 1))
    {
        $got = $verdicts[$flagVectors.Count + $clearVectors.Count + $i]
        $v = $namedVectors[$i]
        $ok = $got -eq $v.e
        if (-not $ok) { $bad++ }
        '    {0,-24} {1,-5} want {2,-6} got {3,-6} {4}{5}' -f $v.n, $(if ($v.i) { 'ids' } else { 'none' }), $v.e, $got, $v.w,
            $(if ($ok) { '' } else { '   !! DIFFERS' })
    }

    '  {0} of {1} vectors as expected   {2}' -f ($vectorCount - $bad), $vectorCount,
        $(if ($bad -eq 0) { 'OK' } else { '!! ' + $bad + ' differing' })
}

''
'--- what the library holds today (reported, no floor) ---'
# Numbers, not judgements. They are meant to fall, and the day one of them reaches zero is a
# repair rather than a regression - which is exactly what a threshold here could not express.
'  seasons with release names         {0,4}' -f @($rows | Where-Object { $_.Finding -like '*Staffel*' -or $_.Finding -like '*Season*' }).Count
'  DuckTales / He-Man                 {0,4}' -f ((Count 'DuckTales*') + (Count 'He-Man*'))
'  Tenjo Tenge / Starfire             {0,4}' -f ((Count 'Tenjo.Tenge*') + (Count 'Starfire*'))
'  Lost / die.planeten                {0,4}' -f ((Count 'Lost.S*') + (Count 'die.planeten*'))
