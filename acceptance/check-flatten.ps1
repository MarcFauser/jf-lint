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
$dll = Join-Path $root 'JfLint\bin\Debug\net10.0-windows\jf-lint.dll'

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

function Run($stage) {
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
if (@($route.Rows).Count -eq 0 -or @($own.Rows).Count -eq 0) {
    '  FAILED  one of the two stages returned no rows at all ({0} / {1}) -' -f @($route.Rows).Count, @($own.Rows).Count
    '          the comparison would be empty and green all the same.'
    exit 1
}

'  via the plugin route : {0,3} row(s) in {1,5:N1} s   (fallbacks {2})' -f @($route.Rows).Count, $route.Seconds, $route.Fallbacks
'  computed here        : {0,3} row(s) in {1,5:N1} s   (fallbacks {2})' -f @($own.Rows).Count, $own.Seconds, $own.Fallbacks
''

$onlyRoute = @(@($route.Rows) | Where-Object { $_ -notin @($own.Rows) })
$onlyOwn = @(@($own.Rows) | Where-Object { $_ -notin @($route.Rows) })

'  only from the route  : {0}' -f $onlyRoute.Count
'  only computed here   : {0}' -f $onlyOwn.Count
@($onlyRoute + $onlyOwn) | Select-Object -First 6 | ForEach-Object { '    ' + $_ }
''
'  both ways agree      : {0}' -f $(if ($onlyRoute.Count -eq 0 -and $onlyOwn.Count -eq 0) { 'OK' } else { '!! they contradict each other' })
'  the route reports no fallback : {0}' -f $(if ($route.Fallbacks -eq 0) { 'OK' } else { '!! the plugin did not answer' })
'  stage 3 reports one           : {0}' -f $(if ($own.Fallbacks -gt 0) { 'OK' } else { '!! then the measurement did not measure stage 3' })

# The finding is only worth something if it still finds something. Floors rather than exact
# numbers, because flattening one series is supposed to make them drop.
function Tally($rows, $rank) {
    $series = 0
    $folders = 0
    foreach ($line in @($rows)) {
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
# A floor of 1, not of 10/200 as when this was written. The two groups age in opposite
# directions and only one of them is a promise worth keeping.
#
# Rank 0 is "Jellyfin read the episodes wrong", and that is a METADATA state: it goes away when
# the entries are identified properly, without a single folder moving. Measured 2026-08-23 it
# was 14 series / 261 folders and rank 1 was 90 / 4,002; on 2026-08-24, after the metadata
# sweeps, it is 2 / 45 against 100 / 4,172. Twelve series moved from the first group to the
# second - the library got better, and the old floor would have called that a failure.
#
# Rank 1 is the structure on disk and does not move unless somebody flattens folders, so its
# floor stays where it was and keeps its meaning.
#
# When rank 0 reaches 0 this control has nothing left to prove and should be replaced by a
# made-up case rather than lowered again: a floor of 0 cannot fail.
'  rank 0, Jellyfin got it wrong : {0,3} series, {1,4} folders   {2}' -f $loud.Series, $loud.Folders,
    $(if ($loud.Series -ge 1 -and $loud.Folders -ge 1) { 'OK' } else { '!! at least 1 series and 1 folder expected' })
'  rank 1, merely untidy         : {0,3} series, {1,4} folders   {2}' -f $quiet.Series, $quiet.Folders,
    $(if ($quiet.Series -ge 50 -and $quiet.Folders -ge 2000) { 'OK' } else { '!! at least 50 series and 2000 folders expected' })

# The one that breaks quietly: a series must be in exactly ONE group. The rank 0 releases
# have the structure as well, so they are excluded from rank 1 by hand - and nothing else
# would notice if that stopped working.
$ranksBySeries = @{}
foreach ($line in @($route.Rows)) {
    $parts = @($line -split '\|')
    $name = $parts[1]
    if (-not $ranksBySeries.ContainsKey($name)) { $ranksBySeries[$name] = @() }
    $ranksBySeries[$name] += [int]$parts[0]
}
$inBoth = @($ranksBySeries.Keys | Where-Object { @($ranksBySeries[$_] | Sort-Object -Unique).Count -gt 1 })
'  no series in both groups      : {0}' -f $(if ($inBoth.Count -eq 0) { 'OK' } else { '!! ' + ($inBoth -join ', ') })
