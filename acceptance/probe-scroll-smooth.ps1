#Requires -Version 7.0
<#
    Does the wheel EASE over its distance, or still jump?

    ScrollUnit=Pixel took the row snapping out; SmoothScroll adds the easing on top. This
    measures the easing on the real window, by raising a real wheel event on a real grid and
    sampling the offset while the animation runs.

    Five things, and two of them are controls:

      the shipped XAML        must switch the behaviour on by itself
      without the behaviour   one sample and it is already at the end - a jump
      the visible span        10 % to 90 % of the way must take at least 90 ms
      two notches in a row    the target ADDS UP instead of restarting from the current spot
      five spun notches       must travel further than five deliberate ones, which must not

    Two of these exist because the first version of this file was green while the user could
    see no difference at all, and both holes are worth naming:

      1. It enabled the behaviour itself before measuring, so it proved the class works and
         said nothing about whether the tool ever uses it.
      2. It checked that intermediate values EXIST. Cubic ease-out produces plenty of them
         while covering 79 % of the distance in the first 60 ms - a jump with a settle, and
         indistinguishable from a jump to the eye. Measured, the same trace gives a visible
         span of 33 ms against 116 ms for the curve that shipped.

    The span is measured as a SPAN rather than as "how far along after 60 ms" on purpose. The
    stopwatch starts after the wheel event, the animation started inside it, and the first
    sample lands whenever the dispatcher gets round to it - 33 to 46 ms apart across runs. A
    fraction-at-a-moment inherits all of that: the same build measured 21 % in one run and
    51 % in the next.

    What this does NOT measure is how it FEELS. The curve and the 250 ms are choices.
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
    # Samples the offset while the animation runs, WITH the time each sample was taken.
    # The times are the point: "there are intermediate values" is satisfied by a curve that
    # jumps 80 % of the way and then trails, which is exactly what the first version did and
    # what nobody could see. What separates a glide from a jump is WHEN the distance is
    # covered, not that it was covered in pieces.
    function Trace($window, $viewer, $ms) {
        $seen = @([pscustomobject]@{ Ms = 0.0; V = [math]::Round($viewer.VerticalOffset, 1) })
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        while ($sw.Elapsed.TotalMilliseconds -lt $ms) {
            Start-Sleep -Milliseconds 4
            Pump $window
            $v = [math]::Round($viewer.VerticalOffset, 1)
            if ($seen[-1].V -ne $v) {
                $seen += [pscustomobject]@{ Ms = [math]::Round($sw.Elapsed.TotalMilliseconds, 0); V = $v }
            }
        }
        $sw.Stop()
        return $seen
    }
    # How long the motion is actually visible: from the first sample past a tenth of the way
    # to the first past nine tenths.
    #
    # Deliberately a SPAN and not "how far along is it after 60 ms". The stopwatch here starts
    # after the wheel event, the animation started inside it, and the first sample lands
    # whenever the dispatcher gets round to it - measured between 33 and 46 ms across runs.
    # A fraction-at-a-moment inherits all of that: the same build measured 21 % in one run and
    # 51 % in the next, which says more about the probe than about the curve. The span does not
    # care when the observation started.
    function SpanMs($trace, $ende) {
        if ($ende -le 0) { return 0.0 }
        $t10 = $null; $t90 = $null
        foreach ($s in $trace) {
            if ($null -eq $t10 -and $s.V -ge 0.10 * $ende) { $t10 = $s.Ms }
            if ($null -eq $t90 -and $s.V -ge 0.90 * $ende) { $t90 = $s.Ms }
        }
        if ($null -eq $t10 -or $null -eq $t90) { return 0.0 }
        return [double]($t90 - $t10)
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

    # Does the SHIPPED XAML switch this on? Read before anything here touches it. The first
    # version of this probe enabled the behaviour itself and so proved the class works while
    # saying nothing about whether the tool ever uses it - a green run over a setter that
    # might not have been applied at all.
    $ausXaml = [JfLint.Ui.SmoothScroll]::GetEnabled($grid)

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

    # --- five notches SPUN, and five notches placed deliberately ----------------------
    # The second is the control. "Five fast notches went further" is also true of a run that
    # simply counted more notches, so the same five have to be measured slowly as well: those
    # must land on exactly five plain notches, and the fast ones on more.
    Rewind $window $sv
    for ($i = 0; $i -lt 5; $i++) { Wheel $grid $sv -120; Start-Sleep -Milliseconds 40; Pump $window }
    $schnell = @(Trace $window $sv 700)

    Rewind $window $sv
    for ($i = 0; $i -lt 5; $i++) { Wheel $grid $sv -120; Start-Sleep -Milliseconds 320; Pump $window }
    $langsam = @(Trace $window $sv 700)

    $ende = $eased[-1].V
    [pscustomobject]@{
        FastEnd = $schnell[-1].V
        SlowEnd = $langsam[-1].V
        EnabledFromXaml = [bool]$ausXaml
        WheelLines = [System.Windows.SystemParameters]::WheelScrollLines
        PlainSteps = $plain.Count
        PlainEnd = $plain[-1].V
        EasedSteps = $eased.Count
        EasedEnd = $ende
        EasedTrace = (($eased | ForEach-Object { '{0}ms:{1}' -f $_.Ms, $_.V }) -join '  ')
        SpanMs = [math]::Round((SpanMs $eased $ende), 0)
        TwiceEnd = $twice[-1].V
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

'  aus dem XAML eingeschaltet : {0}' -f $r.EnabledFromXaml
'  WheelScrollLines           : {0}' -f $r.WheelLines
'  ohne Behaviour: Stufen     : {0}   Ende {1}' -f $r.PlainSteps, $r.PlainEnd
'  mit  Behaviour: Stufen     : {0}   Ende {1}' -f $r.EasedSteps, $r.EasedEnd
'  Verlauf                    : {0}' -f $r.EasedTrace
'  sichtbare Bewegung (10-90%) : {0} ms' -f $r.SpanMs
'  zwei Rasten: Ende          : {0}' -f $r.TwiceEnd
'  5 Rasten schnell / langsam : {0} / {1}' -f $r.FastEnd, $r.SlowEnd
''

$erwartet = $r.WheelLines * 16.0
$fail = 0
function Check([string]$what, [bool]$ok, [string]$saw) {
    if ($ok) { '  ok      {0}' -f $what }
    else { '  FAILED  {0} - saw: {1}' -f $what, $saw; $script:fail++ }
}

Check 'the shipped XAML switches the behaviour on' $r.EnabledFromXaml 'the setter did not reach the grid'
Check 'the control scrolls at all' ($r.PlainEnd -gt 0) ('{0}' -f $r.PlainEnd)
Check 'without the behaviour it arrives in one step' ($r.PlainSteps -le 2) ('{0} steps' -f $r.PlainSteps)
Check 'with the behaviour it passes through an intermediate offset' ($r.EasedSteps -ge 3) ('{0} steps' -f $r.EasedSteps)
Check 'the distance per notch is unchanged' ([math]::Abs($r.EasedEnd - $erwartet) -le 2) `
    ('{0} against {1} expected' -f $r.EasedEnd, $erwartet)
# Two notches 30 ms apart, so the second one is accelerated: 1 + 1.6 notches of distance.
# The constants are SpeedStep from SmoothScroll, spelled out here on purpose - if somebody
# changes the acceleration this check fails and has to be given a new intent rather than
# quietly following along. A version that RESTARTED instead of adding up would land near the
# second step alone, well under this.
$zweiRasten = $erwartet * 2.6
Check 'two notches add up instead of restarting' ([math]::Abs($r.TwiceEnd - $zweiRasten) -le 6) `
    ('{0} against {1} expected' -f $r.TwiceEnd, $zweiRasten)

# Acceleration, and its control. Five notches placed slowly must land on exactly five plain
# notches - if they did not, "the fast run went further" would only be saying that five
# notches beat two, which is true of every version of this file.
Check 'five deliberate notches are not accelerated' ([math]::Abs($r.SlowEnd - 5 * $erwartet) -le 6) `
    ('{0} against {1} expected' -f $r.SlowEnd, (5 * $erwartet))
Check 'five spun notches travel further than five deliberate ones' ($r.FastEnd -gt $r.SlowEnd * 1.5) `
    ('{0} against {1}' -f $r.FastEnd, $r.SlowEnd)

# The check the first version did not have, and the reason it was green while the user saw no
# difference: cubic ease-out covered 58 % of the distance in the first quarter of the time and
# 88 % in the first half, which the eye reads as a jump with a settle. "There are intermediate
# values" cannot tell those apart. This can.
Check 'the motion is spread over at least 90 ms (10 % to 90 % of the way)' ($r.SpanMs -ge 90) `
    ('{0} ms' -f $r.SpanMs)

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
