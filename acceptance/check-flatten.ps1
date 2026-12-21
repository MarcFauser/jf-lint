#Requires -Version 7.0
<#
    The "one folder per episode" tab, and the thing worth checking about a three-stage
    check: that the stages agree.

    The plugin route and the computation here are meant to be two answers to one question -
    that is the entire argument for trusting the fast one. So this runs BOTH and compares
    them, rather than running one and believing it.

    The tab reports two kinds since 2026-08-22, and they are checked apart:

      rank 0   Jellyfin turned the per-episode folders into seasons - the loud kind, and the
               only one the check used to find
      rank 1   the same structure, but the file names carry SxxExx so Jellyfin copes - found
               from the episode paths, not from the symptom

    Rank 1 is the half that is easy to break silently: a bug in the de-duplication would put
    the rank 0 series into both groups, and a floor on the total would not notice.

    Read-only. Costs about fifteen seconds, most of it the episode query.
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
    $w = [System.Diagnostics.Stopwatch]::StartNew()
    $rows = @($s.Run('flatten', $st, $o)) | Where-Object { -not $_.IsPlaceholder }
    $w.Stop()
    [pscustomobject]@{
        Seconds = [math]::Round($w.Elapsed.TotalSeconds, 1)
        Rows = @($rows | ForEach-Object { '{0}|{1}|{2}' -f $_.Rank, $_.Series, $_.Finding }) | Sort-Object
        Fallbacks = @($st.Fallbacks).Count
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
    $out[-1]
}

$route = Run 1
$own = Run 3

# The comparison below is trivially true when both sides are empty, and so is every check
# that follows. A control on the VERDICT proves the judgement works; it says nothing about
# whether data was put in front of it. So the line is checked before anything is judged.
if (@($route.Rows).Count -eq 0 -or @($own.Rows).Count -eq 0)
{
    '  FAILED  one of the two stages returned no rows at all ({0} / {1}) -' -f @($route.Rows).Count, @($own.Rows).Count
    '          the comparison would be empty and green all the same.'
    exit 1
}

'  via the plugin route : {0,3} row(s) in {1,5:N1} s   (fallbacks {2})' -f @($route.Rows).Count, $route.Seconds, $route.Fallbacks
'  computed here        : {0,3} row(s) in {1,5:N1} s   (fallbacks {2})' -f @($own.Rows).Count, $own.Seconds, $own.Fallbacks
''

# Two questions, not one, and they used to be asked as one: WHICH series are reported, and
# HOW MANY folders each has. Comparing the whole line answers them together and reports a
# count that is off by one as if a series had appeared out of nowhere.
#
# The split is not a way of passing: the set of series has to agree exactly, and a count that
# drifts is still printed with both numbers. What it buys is that the one KNOWN counting
# difference cannot hide a new series turning up, and does not leave this check permanently
# red - a check that is always red teaches its reader to skip it.
function Ident($line)
{
    $parts = @($line -split '\|')
    return '{0}|{1}' -f $parts[0], $parts[1]
}

$routeIdent = @(@($route.Rows) | ForEach-Object { Ident $_ })
$ownIdent = @(@($own.Rows) | ForEach-Object { Ident $_ })
$onlyRoute = @($routeIdent | Where-Object { $_ -notin $ownIdent })
$onlyOwn = @($ownIdent | Where-Object { $_ -notin $routeIdent })

'  only from the route  : {0}' -f $onlyRoute.Count
'  only computed here   : {0}' -f $onlyOwn.Count
@($onlyRoute + $onlyOwn) | Select-Object -First 6 | ForEach-Object { '    ' + $_ }
''
'  the same series both ways     : {0}' -f $(if ($onlyRoute.Count -eq 0 -and $onlyOwn.Count -eq 0) { 'OK' } else { '!! they contradict each other' })

# FolderCount is counted on database rows by the route and on episode items by the walk, so a
# folder holding two files stacked into ONE episode counts as two there and as one here. Known
# on 2026-09-16: Royal Pains S01, 11 against 12, the only case in 215 releases. Reported to the
# plugin; until it is settled this is a difference to watch, not a contradiction.
#
# The allowance is on how many series may differ, not on which - a new one shows up in the list
# below even while the number stays inside it.
$ownByIdent = @{}
foreach ($line in @($own.Rows)) { $ownByIdent[(Ident $line)] = $line }
$countDiff = @()
foreach ($line in @($route.Rows))
{
    $id = Ident $line
    if ($ownByIdent.ContainsKey($id) -and $ownByIdent[$id] -ne $line)
    {
        $countDiff += '{0}  route "{1}"  here "{2}"' -f
            @($id -split '\|')[1], @($line -split '\|')[-1], @($ownByIdent[$id] -split '\|')[-1]
    }
}
'  series counted differently    : {0}  {1}' -f $countDiff.Count,
    $(if ($countDiff.Count -le 1) { 'OK (stacked versions, known)' } else { '!! more than the one known case' })
$countDiff | Select-Object -First 5 | ForEach-Object { '    ' + $_ }
'  the route reports no fallback : {0}' -f $(if ($route.Fallbacks -eq 0) { 'OK' } else { '!! the plugin did not answer' })
'  stage 3 reports one           : {0}' -f $(if ($own.Fallbacks -gt 0) { 'OK' } else { '!! then the measurement did not measure stage 3' })

# The finding is only worth something if it still finds something. Floors rather than exact
# numbers, because flattening one series is supposed to make them drop.
function Tally($rows, $rank)
{
    $series = 0
    $folders = 0
    foreach ($line in @($rows))
    {
        $parts = @($line -split '\|')
        if ([int]$parts[0] -ne $rank) { continue }
        $series++

        # Only the FINDING half. Matching the whole line took the first number anywhere in it,
        # and "Persona 5 The Animation" contributed a 5 instead of its 26 - the sum came out
        # 235 against 261 and still passed the floor, which is how a wrong number survives.
        if ($parts[-1] -match '(\d+)') { $folders += [int]$Matches[1] }
    }
    return [pscustomobject]@{ Series = $series; Folders = $folders }
}

$loud = Tally $route.Rows 0
$quiet = Tally $route.Rows 1
''
# The two groups age in opposite directions and only one of them is a promise worth keeping.
#
# Rank 0 is "Jellyfin read the episodes wrong", and that is a METADATA state: it goes away when
# the entries are identified properly, without a single folder moving. Measured 2026-08-23 it
# was 14 series / 261 folders and rank 1 was 90 / 4,002; on 2026-08-24, after the metadata
# sweeps, 2 / 45 against 100 / 4,172; on 2026-09-02, after Star Trek TNG was flattened, it
# reached 0 - and the floor of 1 went red for the one reason a check must never go red.
#
# The instruction for that day was written down when the floor was last lowered: "replaced by a
# made-up case rather than lowered again: a floor of 0 cannot fail." That is the block below;
# the live number is reported here and judged nowhere.
#
# Rank 1 kept its floor that day, on the reasoning that "the structure on disk does not move
# unless somebody flattens folders". True, and beside the point: flattening folders is what this
# tab is FOR, and it has been going on ever since - 2026-09-19 sixty-six releases, 2026-09-20 ten
# more. The floor of 50/2000 came due on 2026-09-20 at 36 series / 1,347 folders, for the one
# reason a check must never go red. It is the same bet on a defect as rank 0, one day slower.
#
# So both are reported and neither is judged. What judges the rule is the invented library below,
# which nobody can tidy away.
'  rank 0, Jellyfin got it wrong : {0,3} series, {1,4} folders   (reported, no floor)' -f $loud.Series, $loud.Folders
'  rank 1, merely untidy         : {0,3} series, {1,4} folders   (reported, no floor)' -f $quiet.Series, $quiet.Folders

''
'--- the two ranks on an invented library ---'
# Finish() is where the split happens and it is a pure function: candidate seasons in, releases
# in, rows out. So the rank 0 branch can be exercised without the library holding a broken
# series - and the de-duplication with it, which is the part the file header calls "easy to
# break silently".
#
# The made-up release deliberately sits at the PARENT of the made-up season, which is the exact
# shape that made the rule necessary: that release has the per-episode structure too, so
# without the exclusion the same series would be reported in both groups.
$synthetic = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll

    $scan = [JfLint.Scans.PerEpisodeFolderScan]
    $bind = [System.Reflection.BindingFlags]'NonPublic,Static,Public'
    $finish = $scan.GetMethod('Finish', $bind)
    $candType = $scan.GetNestedType('Candidate', 'NonPublic')
    $relType = $scan.GetNestedType('Release', 'NonPublic')
    if (-not $finish) { throw 'Finish not found' }
    if (-not $candType -or -not $relType) { throw 'Candidate/Release not found' }

    # The open generic by NAME, in a single-quoted string: a type literal would need the
    # backtick escaped, and this scriptblock is passed through ToString() where that is one
    # more place for it to be eaten. Built inline rather than in a helper - a function defined
    # in here does not see the enclosing $script: scope, and the only symptom was "you cannot
    # call a method on a null-valued expression" from Invoke, which names nothing.
    $listOpen = [System.Type]::GetType('System.Collections.Generic.List`1')

    $seasons = [Activator]::CreateInstance($listOpen.MakeGenericType($candType))
    # Two seasons in ONE release, then a third in a SECOND - so the row has to list the second
    # folder AND must not list the first one twice.
    $null = $seasons.Add([Activator]::CreateInstance($candType, @('Erfundene Serie', 'Season 1', '/m/Erfundene.S01.Release/Season 1', 'id-1')))
    $null = $seasons.Add([Activator]::CreateInstance($candType, @('Erfundene Serie', 'Season 2', '/m/Erfundene.S01.Release/Season 2', 'id-2')))
    $null = $seasons.Add([Activator]::CreateInstance($candType, @('Erfundene Serie', 'Season 3', '/m/Erfundene.S02.Release/Season 3', 'id-3')))

    $releases = [Activator]::CreateInstance($listOpen.MakeGenericType($relType))
    # The same folder the broken season sits in - must NOT be reported a second time.
    $null = $releases.Add([Activator]::CreateInstance($relType, @('Erfundene Serie', '/m/Erfundene.S01.Release', [int]9)))
    # TWO releases of one series - the ordinary case for a show with several seasons. They are
    # one row, because the tab is a per-series overview; but the row's number is their SUM, so
    # it has to carry BOTH folders or the number stands next to a folder that does not hold it.
    $null = $releases.Add([Activator]::CreateInstance($relType, @('Andere Serie', '/m/Andere.S02.Release', [int]7)))
    $null = $releases.Add([Activator]::CreateInstance($relType, @('Andere Serie', '/m/Andere.S03.Release', [int]4)))

    $lang = [JfLint.Session]::Open('en').Lang
    $out = @($finish.Invoke($null, @($seasons, $releases, $lang)))
    $out | Where-Object { -not $_.IsPlaceholder } | ForEach-Object {
        # More as a joined string: it crosses a runspace boundary, and a list that arrives as
        # one wrapped object would compare equal to nothing without saying why.
        [pscustomobject]@{
            Rank = $_.Rank; Series = $_.Series; Folder = $_.JellyfinFolder; Finding = $_.Finding
            More = (@($_.MoreFolders) -join ';')
        }
    }
}

$rs3 = [runspacefactory]::CreateRunspace()
$rs3.ApartmentState = 'STA'; $rs3.ThreadOptions = 'ReuseThread'; $rs3.Open()
$ps3 = [powershell]::Create(); $ps3.Runspace = $rs3
$null = $ps3.AddScript($synthetic.ToString()).AddArgument($dll)
$made = @($ps3.Invoke())
foreach ($e in $ps3.Streams.Error) { "  ERROR: $e" }
$ps3.Dispose(); $rs3.Close()

$madeLoud = @($made | Where-Object { $_.Rank -eq 0 })
$madeQuiet = @($made | Where-Object { $_.Rank -eq 1 })
foreach ($m in $made) { '    rank {0}  {1,-16} {2}' -f $m.Rank, $m.Series, $m.Folder }
'  a broken series reaches rank 0 : {0}' -f $(if ($madeLoud.Count -eq 1 -and $madeLoud[0].Series -eq 'Erfundene Serie') { 'OK' } else { '!! ' + $madeLoud.Count + ' row(s)' })
'  its folder is the release      : {0}' -f $(if ($madeLoud.Count -eq 1 -and $madeLoud[0].Folder -eq '/m/Erfundene.S01.Release') { 'OK' } else { '!! ' + (($madeLoud | ForEach-Object { $_.Folder }) -join ', ') })
'  an untidy release reaches rank 1: {0}' -f $(if (@($madeQuiet | Where-Object { $_.Series -eq 'Andere Serie' }).Count -ge 1) { 'OK' } else { '!! ' + (($madeQuiet | ForEach-Object { $_.Series }) -join ', ') })
'  and the broken one is NOT there : {0}' -f $(if (@($madeQuiet | Where-Object { $_.Series -eq 'Erfundene Serie' }).Count -eq 0) { 'OK' } else { '!! reported in both groups' })

# Two releases of one series stay ONE row - the tab is a per-series overview and a reader
# wants "this show is untidy" once. But the row's number is their SUM, and a sum next to a
# single path is a plausible number about a folder that holds seven of eleven. So the row has
# to carry every folder it added up; the diagnosis prints them as Path, Path2, Path3.
$andere = @($madeQuiet | Where-Object { $_.Series -eq 'Andere Serie' })
'  two releases = one summed row  : {0}' -f $(
    if ($andere.Count -eq 1 -and $andere[0].Finding -match '\b11\b') { 'OK' }
    else { '!! ' + (($andere | ForEach-Object { '{0} -> {1}' -f (Split-Path $_.Folder -Leaf), $_.Finding }) -join ' | ') })
'  and it carries BOTH folders    : {0}' -f $(
    if ($andere.Count -eq 1 -and $andere[0].Folder -eq '/m/Andere.S02.Release' -and
        $andere[0].More -eq '/m/Andere.S03.Release') { 'OK' }
    else { '!! ' + (($andere | ForEach-Object { '{0} + [{1}]' -f $_.Folder, $_.More }) -join ' | ') })

# The same shape one group up, where the folders are the seasons' PARENTS: the second release
# has to appear, and the first must not appear twice just because two seasons sit in it.
'  rank 0 lists the 2nd release   : {0}' -f $(
    if ($madeLoud.Count -eq 1 -and $madeLoud[0].More -eq '/m/Erfundene.S02.Release') { 'OK' }
    else { '!! ' + (($madeLoud | ForEach-Object { '{0} + [{1}]' -f $_.Folder, $_.More }) -join ' | ') })

# The one that breaks quietly: a series must be in exactly ONE group. The rank 0 releases
# have the structure as well, so they are excluded from rank 1 by hand - and nothing else
# would notice if that stopped working.
$ranksBySeries = @{}
foreach ($line in @($route.Rows))
{
    $parts = @($line -split '\|')
    $name = $parts[1]
    if (-not $ranksBySeries.ContainsKey($name)) { $ranksBySeries[$name] = @() }
    $ranksBySeries[$name] += [int]$parts[0]
}
$inBoth = @($ranksBySeries.Keys | Where-Object { @($ranksBySeries[$_] | Sort-Object -Unique).Count -gt 1 })
'  no series in both groups      : {0}' -f $(if ($inBoth.Count -eq 0) { 'OK' } else { '!! ' + ($inBoth -join ', ') })
