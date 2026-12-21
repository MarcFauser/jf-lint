#Requires -Version 7.0
<#
    "Load slow tabs", and what a Refresh does to the tabs it deliberately leaves out.

    A run started with --skip-slow-tabs opens with six checks unstarted. The button beside
    the two refreshes runs them; pressing Refresh afterwards must put them BACK to unstarted
    instead of leaving yesterday's rows beside today's.

    Three things could go wrong, and two of them look fine from the outside:

      the BLANKET wipe    resetting every page instead of the slow ones would throw away
                          the twelve tabs that were just measured. The fast control page is
                          bound by hand for exactly this reason - without it, "the slow ones
                          were cleared" proves nothing about the rest.
      the RUNNING tab     one whose check is still going already says "loading". Calling
                          that "not measured" is untrue for as long as it takes, so one slow
                          key is planted in _running and must come through untouched.
      the SILENT empty    rows gone, HasRun gone, and nothing said. A tab that quietly goes
                          from nine findings to none reads as "fixed".

    Nothing here waits for a scan. Every "has run" state is bound by hand, so the probe is
    the same length whether the server answers in one second or sixty - and the reset it
    measures happens before RefreshAll starts anything, on this very thread.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'

# Refuse to test a stale build, and - the one that bites here - a config cache older than it.
# Session.Open would then compile the .csx with Roslyn inside a PowerShell that already holds
# a different Microsoft.CodeAnalysis, and die with a version message that names neither.
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

$sb = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll

    $flags = [System.Reflection.BindingFlags]'Public,NonPublic,Instance'

    function Pump($w)
    {
        $f = [System.Windows.Threading.DispatcherFrame]::new()
        $null = $w.Dispatcher.BeginInvoke(
            [System.Windows.Threading.DispatcherPriority]::Background, [action]{ $f.Continue = $false })
        [System.Windows.Threading.Dispatcher]::PushFrame($f)
    }
    function Field($o, $name)
    {
        $f = $o.GetType().GetField($name, [System.Reflection.BindingFlags]'Public,NonPublic,Instance')
        if (-not $f) { throw ("no field '" + $name + "' on " + $o.GetType().FullName) }
        $f.GetValue($o)
    }
    function Prop($o, $name)
    {
        $p = $o.GetType().GetProperty($name, [System.Reflection.BindingFlags]'Public,NonPublic,Instance')
        if (-not $p) { throw ("no property '" + $name + "' on " + $o.GetType().FullName) }
        $p.GetValue($o)
    }
    function Call($o, $name, $argList)
    {
        $m = $o.GetType().GetMethod($name, [System.Reflection.BindingFlags]'Public,NonPublic,Instance')
        if (-not $m) { throw ("no method '" + $name + "' on " + $o.GetType().FullName) }
        $m.Invoke($o, $argList)
    }

    # The message a reset tab shows. Found by walking the page's TextBlock fields, because a
    # captured primary-constructor parameter lands in a compiler-named field and "message" is
    # not always there under its own name.
    function MessageShown($page, [string]$wanted)
    {
        $hit = $page.GetType().GetFields([System.Reflection.BindingFlags]'NonPublic,Instance') |
            Where-Object { $_.FieldType -eq [System.Windows.Controls.TextBlock] } |
            ForEach-Object { $_.GetValue($page) } |
            Where-Object { $_ -and $_.Text -eq $wanted -and $_.Visibility -eq 'Visible' } |
            Select-Object -First 1
        return [bool]$hit
    }

    $session = [JfLint.Session]::Open('en')
    $notLoaded = $session.Lang.T('StNotLoaded')

    $window = [JfLint.Ui.MainWindow]::new($session)

    # BEFORE Show, and that is the whole point: RefreshAll runs at the end of OnLoaded, not
    # in the constructor, so this is the same order Program.cs uses.
    $window.SkipSlowScans = $true
    $window.MaySaveState = $false
    $window.Left = -10000; $window.Top = -10000
    $window.Show(); Pump $window

    $pages = Field $window '_pages'
    $running = Field $window '_running'

    $all = @([JfLint.Ui.TabRegistry]::All)
    $slow = @($all | Where-Object { $_.Slow -and $_.ScanKey -and -not $_.OnDemand })
    $fast = @($all | Where-Object { -not $_.Slow -and $_.ScanKey -and -not $_.OnDemand })
    $slowKeys = @($slow | ForEach-Object { $_.ScanKey } | Sort-Object -Unique)
    $fastKeys = @($fast | ForEach-Object { $_.ScanKey } | Sort-Object -Unique)

    $out = [ordered]@{}
    $out.SlowTabs = $slow.Count
    $out.SlowKeys = $slowKeys -join ', '

    # --- 1. the state --skip-slow-tabs opens in: the button is pressable -----------------
    $out.PendingAtStart = @(Call $window 'PendingSlowScans' @()).Count
    $out.LoadSlowEnabledAtStart = [bool]((Field $window '_buttons')['LoadSlow'].IsEnabled)

    # --- 2. as if the button had been pressed and every check had come back --------------
    function FakeRows([string]$series)
    {
        $list = [System.Collections.Generic.List[JfLint.IScanRow]]::new()
        $r = [JfLint.Row]::new()
        $r.Series = $series; $r.Group = 'probe'; $r.Rank = 0
        $list.Add($r)
        # The leading comma, or the return unrolls the list and Bind is handed one Row.
        return , $list
    }

    foreach ($t in $slow) { Call $pages[$t.Key] 'Bind' @(, (FakeRows 'probe slow')) }

    # The control. A fast tab that WAS measured has to survive the refresh with its rows -
    # otherwise a reset that wipes everything would pass every check below.
    $controlKey = $fast[0].Key
    Call $pages[$controlKey] 'Bind' @(, (FakeRows 'probe fast'))
    Pump $window

    $out.SlowRanAfterLoad = @($slow | Where-Object { Prop $pages[$_.Key] 'HasRun' }).Count
    $out.PendingAfterLoad = @(Call $window 'PendingSlowScans' @()).Count
    $out.HeaderAfterLoad = "$($window.FindName('Tabs_Main').Items[[array]::IndexOf($all, $slow[0])].Header)"

    # The control has to be REACHABLE by a wipe, or it proves nothing. Measured 2026-08-30:
    # with a reset that took every tab instead of the slow ones, this probe still passed -
    # the control tab's own check happened to be running, so the "still running" guard saved
    # it, and the blanket wipe went unnoticed. Taking it out of _running is what makes the
    # control a control; the refresh starts it again a few lines later anyway.
    $null = $running.Remove($fast[0].ScanKey)

    # --- 3. one slow check still going --------------------------------------------------
    $planted = $slowKeys[0]
    $out.PlantedKey = $planted
    $running[$planted] = [JfLint.ScanState]::new()
    $plantedTabs = @($slow | Where-Object { $_.ScanKey -eq $planted })

    # --- 4. Refresh ---------------------------------------------------------------------
    # No Pump between here and the readings: the reset is synchronous and runs before
    # anything is started, so nothing a finished scan does can creep in and colour them.
    Call $window 'RefreshAll' @()

    $reset = @($slow | Where-Object { $_.ScanKey -ne $planted })
    $out.ResetCount = $reset.Count
    $out.ResetNoLongerRun = @($reset | Where-Object { -not (Prop $pages[$_.Key] 'HasRun') }).Count
    $out.ResetEmptied = @($reset | Where-Object { @(Prop $pages[$_.Key] 'Rows').Count -eq 0 }).Count
    $out.ResetSaySo = @($reset | Where-Object { MessageShown $pages[$_.Key] $notLoaded }).Count
    $out.ResetHeaders = @($reset | Where-Object {
        "$($window.FindName('Tabs_Main').Items[[array]::IndexOf($all, $_)].Header)" -notmatch '\(' }).Count

    $out.PlantedStillRun = @($plantedTabs | Where-Object { Prop $pages[$_.Key] 'HasRun' }).Count
    $out.PlantedTabs = $plantedTabs.Count
    $out.ControlStillRun = [bool](Prop $pages[$controlKey] 'HasRun')
    $out.ControlRows = @(Prop $pages[$controlKey] 'Rows').Count

    $out.FastStarted = @($fastKeys | Where-Object { $running.ContainsKey($_) }).Count
    $out.FastKeys = $fastKeys.Count
    $out.SlowStarted = @($slowKeys | Where-Object { $running.ContainsKey($_) }) -join ', '
    $out.PendingAfterRefresh = @(Call $window 'PendingSlowScans' @()).Count
    $out.LoadSlowEnabledAfter = [bool]((Field $window '_buttons')['LoadSlow'].IsEnabled)

    $window.Close()
    [pscustomobject]$out
}

$rs = [runspacefactory]::CreateRunspace()
$rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
$ps = [powershell]::Create(); $ps.Runspace = $rs
$null = $ps.AddScript($sb.ToString()).AddArgument($dll)
$r = @($ps.Invoke())[-1]
foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
$ps.Dispose(); $rs.Close()

if ($null -eq $r) { '  FAILED  the probe returned nothing'; exit 1 }

$fail = 0
function Check([string]$what, [bool]$ok, [string]$saw)
{
    if ($ok) { '  ok      {0}' -f $what }
    else { '  FAILED  {0} - saw: {1}' -f $what, $saw; $script:fail++ }
}

'  slow tabs: {0} over {1}' -f $r.SlowTabs, $r.SlowKeys
''
Check 'skipped checks are pending at start' ($r.PendingAtStart -gt 0) "$($r.PendingAtStart)"
Check 'and the button is on' ($r.LoadSlowEnabledAtStart) "$($r.LoadSlowEnabledAtStart)"
Check 'once they have run, nothing is pending' ($r.PendingAfterLoad -eq 0) "$($r.PendingAfterLoad)"
Check 'and their header carries a count' ($r.HeaderAfterLoad -match '\(') $r.HeaderAfterLoad
''
Check 'refresh puts every idle slow tab back to not-run' `
    ($r.ResetCount -gt 0 -and $r.ResetNoLongerRun -eq $r.ResetCount) "$($r.ResetNoLongerRun) of $($r.ResetCount)"
Check 'their rows are gone' ($r.ResetEmptied -eq $r.ResetCount) "$($r.ResetEmptied) of $($r.ResetCount)"
Check 'and each one SAYS it was not measured' ($r.ResetSaySo -eq $r.ResetCount) "$($r.ResetSaySo) of $($r.ResetCount)"
Check 'their headers lose the count' ($r.ResetHeaders -eq $r.ResetCount) "$($r.ResetHeaders) of $($r.ResetCount)"
''
Check 'a slow check still running is left alone' `
    ($r.PlantedTabs -gt 0 -and $r.PlantedStillRun -eq $r.PlantedTabs) "$($r.PlantedStillRun) of $($r.PlantedTabs)"
Check 'a fast tab keeps what it measured' ($r.ControlStillRun -and $r.ControlRows -eq 1) `
    "HasRun=$($r.ControlStillRun) rows=$($r.ControlRows)"
''
Check 'every fast check is running again' ($r.FastStarted -eq $r.FastKeys) "$($r.FastStarted) of $($r.FastKeys)"
Check 'no slow check was started by the refresh' ($r.SlowStarted -eq $r.PlantedKey) `
    "running: '$($r.SlowStarted)', planted: '$($r.PlantedKey)'"
Check 'the button is pressable again' ($r.PendingAfterRefresh -gt 0 -and $r.LoadSlowEnabledAfter) `
    "pending=$($r.PendingAfterRefresh) enabled=$($r.LoadSlowEnabledAfter)"

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
