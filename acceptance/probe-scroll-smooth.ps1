#Requires -Version 7.0
<#
    Does the wheel EASE over its distance, or still jump?

    ScrollUnit=Pixel took the row snapping out; SmoothScroll adds the easing on top. This
    measures the easing on the real window, by raising a real wheel event on a real grid and
    sampling the offset while the animation runs.

    Three things, and the first is the control:

      without the behaviour   one sample and it is already at the end - a jump
      with the behaviour      the offset passes through INTERMEDIATE values on the way
      two notches in a row    the target ADDS UP instead of restarting from the current spot

    The third is the one that cannot be talked into place. Accumulation is the whole reason
    this is a class rather than three lines of BeginAnimation: without it a fast scroll
    restarts from wherever the last animation had got to, and the view crawls while the wheel
    spins. It is also the part that silently breaks first, because a single notch looks
    perfect either way.

    A note on resolution: off screen the animation clock only advances when this script pumps
    the dispatcher, so the trace is coarse - two or three distinct offsets rather than the
    dozen a real render loop would produce. That is enough for the question asked here, which
    is whether there is ANY position between start and end. It is not a frame rate.

    What this does NOT measure is how it FEELS. Easing curves are a matter of taste and 180 ms
    is a choice, not a measurement.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net10.0-windows\jf-lint.dll'

. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

$sb = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll

    function Pump($w) {
        $f = [System.Windows.Threading.DispatcherFrame]::new()
        $null = $w.Dispatcher.BeginInvoke(
            [System.Windows.Threading.DispatcherPriority]::ContextIdle, [action]{ $f.Continue = $false })
        [System.Windows.Threading.Dispatcher]::PushFrame($f)
    }
    function Descend($node, $type) {
        $found = @()
        $q = [System.Collections.Generic.Queue[object]]::new(); $q.Enqueue($node)
        while ($q.Count -gt 0) {
            $n = $q.Dequeue()
            if ($n.GetType().Name -eq $type) { $found += $n }
            for ($i = 0; $i -lt [System.Windows.Media.VisualTreeHelper]::GetChildrenCount($n); $i++) {
                $q.Enqueue([System.Windows.Media.VisualTreeHelper]::GetChild($n, $i))
            }
        }
        return $found
    }
    # Both halves, and each on the element Windows would deliver it to. Two corrections went
    # into this, both found because the control stayed at 0:
    #
    #   1. The tunnelling Preview is what SmoothScroll listens to. Raising only that measures
    #      the behaviour against nothing.
    #   2. The ScrollViewer scrolls on the BUBBLING event - but it sits INSIDE the grid's
    #      template, so an event raised on the grid bubbles away from it and never arrives.
    #      The bubbling half has to start at the viewer, which is where a real wheel event
    #      would pass through on its way up from the row under the pointer.
    function Wheel($grid, $viewer, $delta) {
        $pre = [System.Windows.Input.MouseWheelEventArgs]::new(
            [System.Windows.Input.Mouse]::PrimaryDevice, 0, $delta)
        $pre.RoutedEvent = [System.Windows.UIElement]::PreviewMouseWheelEvent
        $grid.RaiseEvent($pre)
        if ($pre.Handled) { return }

        $e = [System.Windows.Input.MouseWheelEventArgs]::new(
            [System.Windows.Input.Mouse]::PrimaryDevice, 0, $delta)
        $e.RoutedEvent = [System.Windows.UIElement]::MouseWheelEvent
        $viewer.RaiseEvent($e)
    }
    # Samples the offset while the animation runs. Returns every distinct value seen, which
    # is what separates a glide from a jump.
    function Trace($window, $viewer, $ms) {
        $seen = @($viewer.VerticalOffset)
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        while ($sw.Elapsed.TotalMilliseconds -lt $ms) {
            Start-Sleep -Milliseconds 4
            Pump $window
            $v = [math]::Round($viewer.VerticalOffset, 1)
            if ($seen[-1] -ne $v) { $seen += $v }
        }
        $sw.Stop()
        return $seen
    }

    $session = [JfLint.Session]::Open('en')
    $window = [JfLint.Ui.MainWindow]::new($session)
    $window.SkipSlowScans = $true
    $window.MaySaveState = $false
    $window.Left = -10000; $window.Top = -10000
    $window.Show(); Pump $window

    $grid = @(Descend $window 'DataGrid')[0]
    $props = @()
    foreach ($c in $grid.Columns) {
        if ($c.PSObject.Properties['Binding'] -and $c.Binding -and $c.Binding.Path) {
            $p = $c.Binding.Path.Path
            if ($p -and $props -notcontains $p) { $props += $p }
        }
    }
    $rows = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    1..400 | ForEach-Object {
        $h = [ordered]@{}
        foreach ($p in $props) { $h[$p] = ('{0} {1}' -f $p, $_) }
        $rows.Add([pscustomobject]$h)
    }
    $grid.ItemsSource = $rows
    Pump $window; $grid.UpdateLayout()

    $sv = @(Descend $grid 'ScrollViewer')[0]

    # --- control: behaviour off, the same wheel event ---------------------------------
    [JfLint.Ui.SmoothScroll]::SetEnabled($grid, $false)
    $sv.ScrollToVerticalOffset(0); $grid.UpdateLayout(); Pump $window
    Wheel $grid $sv -120
    $plain = @(Trace $window $sv 400)

    # Back to the top between runs, and then let everything in flight finish. The guard in
    # SmoothScroll notices that the viewer is no longer where it last put it and starts the
    # next notch from the real position, so no test hatch is needed - only patience.
    function Rewind($window, $viewer) {
        $viewer.ScrollToVerticalOffset(0)
        for ($i = 0; $i -lt 20; $i++) { Start-Sleep -Milliseconds 20; Pump $window }
        $viewer.ScrollToVerticalOffset(0)
        Pump $window
    }

    # --- with the behaviour, one notch ------------------------------------------------
    [JfLint.Ui.SmoothScroll]::SetEnabled($grid, $true)
    Rewind $window $sv
    Wheel $grid $sv -120
    $eased = @(Trace $window $sv 500)

    # --- two notches in quick succession ----------------------------------------------
    Rewind $window $sv
    Wheel $grid $sv -120
    Start-Sleep -Milliseconds 30
    Pump $window
    Wheel $grid $sv -120
    $twice = @(Trace $window $sv 600)

    [pscustomobject]@{
        WheelLines = [System.Windows.SystemParameters]::WheelScrollLines
        PlainSteps = $plain.Count
        PlainEnd = $plain[-1]
        EasedSteps = $eased.Count
        EasedEnd = $eased[-1]
        EasedTrace = ($eased -join ' ')
        TwiceEnd = $twice[-1]
    }
}

$rs = [runspacefactory]::CreateRunspace()
$rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
$ps = [powershell]::Create(); $ps.Runspace = $rs
$null = $ps.AddScript($sb.ToString()).AddArgument($dll)
$out = @($ps.Invoke())
foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
$ps.Dispose(); $rs.Close()
$r = $out[-1]

'  WheelScrollLines        : {0}' -f $r.WheelLines
'  ohne Behaviour: Stufen  : {0}   Ende {1}' -f $r.PlainSteps, $r.PlainEnd
'  mit  Behaviour: Stufen  : {0}   Ende {1}' -f $r.EasedSteps, $r.EasedEnd
'  Verlauf                 : {0}' -f $r.EasedTrace
'  zwei Rasten: Ende       : {0}' -f $r.TwiceEnd
''

$erwartet = $r.WheelLines * 16.0
$fail = 0
function Check([string]$what, [bool]$ok, [string]$saw) {
    if ($ok) { '  ok      {0}' -f $what }
    else { '  FAILED  {0} - saw: {1}' -f $what, $saw; $script:fail++ }
}

Check 'the control scrolls at all' ($r.PlainEnd -gt 0) ('{0}' -f $r.PlainEnd)
Check 'without the behaviour it arrives in one step' ($r.PlainSteps -le 2) ('{0} steps' -f $r.PlainSteps)
Check 'with the behaviour it passes through an intermediate offset' ($r.EasedSteps -ge 3) ('{0} steps' -f $r.EasedSteps)
Check 'the distance per notch is unchanged' ([math]::Abs($r.EasedEnd - $erwartet) -le 2) `
    ('{0} against {1} expected' -f $r.EasedEnd, $erwartet)
Check 'two notches add up instead of restarting' ([math]::Abs($r.TwiceEnd - 2 * $erwartet) -le 4) `
    ('{0} against {1} expected' -f $r.TwiceEnd, (2 * $erwartet))

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
