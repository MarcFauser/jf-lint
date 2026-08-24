#Requires -Version 7.0
<#
    Ctrl+Tab, with the Ctrl key really held down.

    Raising a KeyDown for LeftCtrl does NOT set Keyboard.Modifiers - that comes from the
    device, not from the event - so the first attempt measured "nothing happens" and would
    have sent me looking for a fault in the handler. This one presses the keys for real,
    which means the window has to be on the desktop and in front.

    It checks that it IS in front before sending anything: keys go to whatever has focus, and
    a stray Ctrl+Tab in someone's browser is not a measurement.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net10.0-windows\jf-lint.dll'

$stateFile = Join-Path $root 'Jellyfin-Lint-WpfState.json'
$tmp = Join-Path $root 'tmp'
if (-not (Test-Path -LiteralPath $tmp)) { $null = New-Item -ItemType Directory -Path $tmp }
$backup = Join-Path $tmp 'WpfState.keyboard-backup.json'
$hadState = Test-Path -LiteralPath $stateFile
if ($hadState) { Copy-Item -LiteralPath $stateFile -Destination $backup -Force }

$sb = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll
    Add-Type -Namespace Probe -Name Keys -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("user32.dll")]
public static extern void keybd_event(byte vk, byte scan, uint flags, System.IntPtr extra);

[System.Runtime.InteropServices.DllImport("user32.dll")]
public static extern System.IntPtr GetForegroundWindow();
'@

    $VK_TAB = 0x09; $VK_CTRL = 0x11; $VK_SHIFT = 0x10; $KEYUP = 2

    function Pump($w, $ms = 0)
    {
        $end = [datetime]::UtcNow.AddMilliseconds($ms)
        do
        {
            $f = [System.Windows.Threading.DispatcherFrame]::new()
            $null = $w.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Background,
                [action]{ $f.Continue = $false })
            [System.Windows.Threading.Dispatcher]::PushFrame($f)
            Start-Sleep -Milliseconds 15
        }
        while ([datetime]::UtcNow -lt $end)
    }

    function Find-Grid($el)
    {
        if ($el -is [System.Windows.Controls.DataGrid]) { return $el }
        for ($i = 0; $i -lt [System.Windows.Media.VisualTreeHelper]::GetChildrenCount($el); $i++)
        {
            $hit = Find-Grid ([System.Windows.Media.VisualTreeHelper]::GetChild($el, $i))
            if ($hit) { return $hit }
        }
        return $null
    }

    $session = [JfLint.Session]::Open('en')
    $window = [JfLint.Ui.MainWindow]::new($session)
    # The four expensive checks are not what this probe is about - measured, they are
    # 72 % of a sweep's scan time. Their tabs are still built and still empty; a tab
    # that never ran is left out of the history rather than written as a zero.
    $window.SkipSlowScans = $true
    $window.MaySaveState = $false
    $window.WindowStartupLocation = 'Manual'
    $window.Left = 100; $window.Top = 100; $window.Width = 1000; $window.Height = 650
    $window.Topmost = $true
    $window.Show()
    $null = $window.Activate()

    # Wait for the scans even though this half needs no rows. It used to start straight away
    # and reported "Ctrl+Tab is stuck" once, on a run where nothing was wrong: rows arriving
    # mid-test move the focus about. A check that fails at random is worse than no check.
    $script:done = $false
    $window.add_AllScansFinished({ $script:done = $true })
    $deadline = [datetime]::UtcNow.AddMinutes(5)
    while (-not $script:done -and [datetime]::UtcNow -lt $deadline) { Pump $window 50 }
    $window.UpdateLayout(); Pump $window 400

    if (-not $window.IsActive) { $null = $window.Activate(); Pump $window 400 }

    # IsActive is not the question, and trusting it made this probe lie for as long as it has
    # existed. keybd_event puts a key into the queue of the FOREGROUND window; WPF's IsActive
    # only says the window thinks it is active. Measured 2026-08-24 from an automation session:
    # IsActive True while GetForegroundWindow() returned 0 - no foreground window at all, so
    # every key went nowhere. The probe then read "focus unchanged" and printed "plain Tab keeps
    # the tab OK" and "Ctrl+Tab !! stuck", neither of which it had measured.
    #
    # So the handle has to match. It cannot go on without it: a probe that cannot deliver a key
    # has nothing to say about what a key does.
    $ours = ([System.Windows.Interop.WindowInteropHelper]::new($window)).Handle
    $fore = [Probe.Keys]::GetForegroundWindow()
    if ($ours -ne $fore)
    {
        $window.Close()

        # Built in a variable first: -f binds TIGHTER than +, so "'a{0}' + 'b' -f $x" formats
        # only the second string and the first keeps its placeholders. Measured - the first
        # version of this throw printed "the foreground window is {0}".
        $msg = 'keys cannot be delivered here: the foreground window is {0}, this window is {1}. Run this probe on an unlocked, interactive desktop - nothing below would be measured.' -f $fore, $ours
        throw $msg
    }

    $tabs = $window.FindName('Tabs_Main')
    $tabs.SelectedIndex = 3
    $window.UpdateLayout(); Pump $window 300

    # Focus inside the GRID, which is the case that was reported: Ctrl+Tab did nothing there.
    $grid = Find-Grid $tabs
    $null = $grid.Focus()
    Pump $window 200
    $focused = [System.Windows.Input.Keyboard]::FocusedElement
    $focusName = if ($focused) { $focused.GetType().Name } else { '(none)' }

    function Press($ctrl, $shift)
    {
        if ($ctrl) { [Probe.Keys]::keybd_event($VK_CTRL, 0, 0, [IntPtr]::Zero) }
        if ($shift) { [Probe.Keys]::keybd_event($VK_SHIFT, 0, 0, [IntPtr]::Zero) }
        Start-Sleep -Milliseconds 40
        [Probe.Keys]::keybd_event($VK_TAB, 0, 0, [IntPtr]::Zero)
        Start-Sleep -Milliseconds 40
        [Probe.Keys]::keybd_event($VK_TAB, 0, $KEYUP, [IntPtr]::Zero)
        if ($shift) { [Probe.Keys]::keybd_event($VK_SHIFT, 0, $KEYUP, [IntPtr]::Zero) }
        if ($ctrl) { [Probe.Keys]::keybd_event($VK_CTRL, 0, $KEYUP, [IntPtr]::Zero) }
        Start-Sleep -Milliseconds 60
    }

    $rows = [System.Collections.Generic.List[object]]::new()
    try
    {
        foreach ($n in 1, 2)
        {
            $before = $tabs.SelectedIndex
            $f = [System.Windows.Input.Keyboard]::FocusedElement
            $onBefore = if ($f) { $f.GetType().Name } else { '(none)' }
            Press $true $false
            Pump $window 200
            $f2 = [System.Windows.Input.Keyboard]::FocusedElement
            $rows.Add([pscustomobject]@{
                Key = 'Ctrl+Tab'; From = $before; To = $tabs.SelectedIndex
                FocusBefore = $onBefore
                FocusAfter = $(if ($f2) { $f2.GetType().Name } else { '(none)' })
                Active = $window.IsActive })
        }
        foreach ($n in 1, 2, 3, 4)
        {
            $before = $tabs.SelectedIndex
            $f = [System.Windows.Input.Keyboard]::FocusedElement
            $onBefore = if ($f) { $f.GetType().Name } else { '(none)' }
            Press $true $true
            Pump $window 200
            $f2 = [System.Windows.Input.Keyboard]::FocusedElement
            $rows.Add([pscustomobject]@{
                Key = 'Ctrl+Shift+Tab'; From = $before; To = $tabs.SelectedIndex
                FocusBefore = $onBefore
                FocusAfter = $(if ($f2) { $f2.GetType().Name } else { '(none)' })
                Active = $window.IsActive })
        }

        # Plain Tab must NOT change the tab - it moves the focus on instead.
        $null = $grid.Focus(); Pump $window 150
        $before = $tabs.SelectedIndex
        Press $false $false
        Pump $window 200
        $after = [System.Windows.Input.Keyboard]::FocusedElement
        $rows.Add([pscustomobject]@{ Key = 'Tab'; From = $before; To = $tabs.SelectedIndex
                                 FocusBefore = ''; FocusAfter = ''; Active = $window.IsActive })
        $movedTo = if ($after) { $after.GetType().Name } else { '(none)' }
    }
    finally
    {
        $window.Close()
    }

    [pscustomobject]@{ Runs = $rows.ToArray(); FocusWas = $focusName; FocusAfterTab = $movedTo }
}

# --- and WHERE the focus lands once it is in a grid ----------------------------------------
# A DataGrid focuses its current cell, which starts at the first row and stays there: tabbing
# in put a focus rectangle on row one with nothing selected, and tabbing back in after picking
# row twenty landed on row one again.
$sb2 = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll
    Add-Type -Namespace Probe2 -Name Keys -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("user32.dll")]
public static extern void keybd_event(byte vk, byte scan, uint flags, System.IntPtr extra);
'@
    $VK_TAB = 0x09; $VK_SHIFT = 0x10; $VK_DOWN = 0x28; $KEYUP = 2

    function Pump($w, $ms = 0)
    {
        $end = [datetime]::UtcNow.AddMilliseconds($ms)
        do
        {
            $f = [System.Windows.Threading.DispatcherFrame]::new()
            $null = $w.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Background,
                [action]{ $f.Continue = $false })
            [System.Windows.Threading.Dispatcher]::PushFrame($f)
            Start-Sleep -Milliseconds 15
        }
        while ([datetime]::UtcNow -lt $end)
    }

    function Find-Grid($el, $name)
    {
        if ($el -is [System.Windows.Controls.DataGrid] -and $el.Name -eq $name) { return $el }
        for ($i = 0; $i -lt [System.Windows.Media.VisualTreeHelper]::GetChildrenCount($el); $i++)
        {
            $hit = Find-Grid ([System.Windows.Media.VisualTreeHelper]::GetChild($el, $i)) $name
            if ($hit) { return $hit }
        }
        return $null
    }

    function Inside($node, $ancestor)
    {
        while ($node)
        {
            if ([object]::ReferenceEquals($node, $ancestor)) { return $true }
            $node = [System.Windows.Media.VisualTreeHelper]::GetParent($node)
        }
        return $false
    }

    function Tap($vk, $shift)
    {
        if ($shift) { [Probe2.Keys]::keybd_event($VK_SHIFT, 0, 0, [IntPtr]::Zero) }
        Start-Sleep -Milliseconds 35
        [Probe2.Keys]::keybd_event($vk, 0, 0, [IntPtr]::Zero)
        Start-Sleep -Milliseconds 35
        [Probe2.Keys]::keybd_event($vk, 0, $KEYUP, [IntPtr]::Zero)
        if ($shift) { [Probe2.Keys]::keybd_event($VK_SHIFT, 0, $KEYUP, [IntPtr]::Zero) }
        Start-Sleep -Milliseconds 50
    }

    $session = [JfLint.Session]::Open('en')
    $window = [JfLint.Ui.MainWindow]::new($session)
    # The four expensive checks are not what this probe is about - measured, they are
    # 72 % of a sweep's scan time. Their tabs are still built and still empty; a tab
    # that never ran is left out of the history rather than written as a zero.
    $window.SkipSlowScans = $true
    $window.MaySaveState = $false
    $window.WindowStartupLocation = 'Manual'
    $window.Left = 100; $window.Top = 100; $window.Width = 1000; $window.Height = 650
    $window.Topmost = $true
    $window.Show()
    $null = $window.Activate()

    # This half needs rows, so it waits for the scans - the first half does not.
    $script:done = $false
    $window.add_AllScansFinished({ $script:done = $true })
    $deadline = [datetime]::UtcNow.AddMinutes(5)
    while (-not $script:done -and [datetime]::UtcNow -lt $deadline) { Pump $window 50 }
    if (-not $window.IsActive) { $null = $window.Activate(); Pump $window 400 }
    if (-not $window.IsActive) { $window.Close(); throw 'the window is not in front - not sending keys anywhere' }

    $tabs = $window.FindName('Tabs_Main')
    $tabs.SelectedIndex = [array]::IndexOf([JfLint.Ui.MainWindow]::TabKeys, 'NoId')
    $window.UpdateLayout(); Pump $window 400
    $grid = Find-Grid $tabs 'Grid_NoId'
    if (-not $grid) { $window.Close(); throw 'no Grid_NoId - the probe is broken, not the window' }
    $grid.UnselectAll()
    $window.UpdateLayout(); Pump $window 200

    $out = [ordered]@{}
    try
    {
        # In from the search box, the way a person gets there.
        $null = $window.FindName('Search_Global').Focus()
        Pump $window 250
        for ($i = 0; $i -lt 25; $i++)
        {
            Tap $VK_TAB $false
            Pump $window 60
            if (Inside ([System.Windows.Input.Keyboard]::FocusedElement) $grid) { break }
        }
        $out.ReachedGrid = Inside ([System.Windows.Input.Keyboard]::FocusedElement) $grid
        $out.SelectedOnEntry = $grid.SelectedItems.Count
        $out.EntryIndex = $grid.Items.IndexOf($grid.CurrentItem)
        $out.CurrentIsSelected = [object]::ReferenceEquals($grid.CurrentItem, $grid.SelectedItem)

        # Walk down, then leave and come back: the row picked must still be the row focused.
        for ($i = 0; $i -lt 4; $i++) { Tap $VK_DOWN $false }
        Pump $window 250
        $picked = $grid.SelectedItem
        $out.PickedIndex = $grid.Items.IndexOf($picked)

        Tap $VK_TAB $true
        Pump $window 250
        $out.LeftTheGrid = -not (Inside ([System.Windows.Input.Keyboard]::FocusedElement) $grid)

        Tap $VK_TAB $false
        Pump $window 300
        $out.BackInGrid = Inside ([System.Windows.Input.Keyboard]::FocusedElement) $grid
        $out.BackIndex = $grid.Items.IndexOf($grid.CurrentItem)
        $out.BackOnPicked = [object]::ReferenceEquals($grid.CurrentItem, $picked)
        $out.StillSelected = [object]::ReferenceEquals($grid.SelectedItem, $picked)
    }
    finally
    {
        $window.Close()
    }

    [pscustomobject]$out
}

try
{
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $null = $ps.AddScript($sb.ToString()).AddArgument($dll)
    $r = @($ps.Invoke())[-1]
    foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
    $ps.Dispose()

    $ps2 = [powershell]::Create(); $ps2.Runspace = $rs
    $null = $ps2.AddScript($sb2.ToString()).AddArgument($dll)
    $r2 = @($ps2.Invoke())[-1]
    foreach ($e in $ps2.Streams.Error) { "  ERROR: $e" }
    $ps2.Dispose(); $rs.Close()
}
finally
{
    if ($hadState) { Copy-Item -LiteralPath $backup -Destination $stateFile -Force }
}

if (-not $r) { throw 'the probe returned nothing' }
@($r.Runs) | Format-Table -AutoSize
'  focus started on   : {0}' -f $r.FocusWas
'  after plain Tab on : {0}' -f $r.FocusAfterTab
$fwd = @($r.Runs | Where-Object { $_.Key -eq 'Ctrl+Tab' })
$back = @($r.Runs | Where-Object { $_.Key -eq 'Ctrl+Shift+Tab' })
$plain = @($r.Runs | Where-Object { $_.Key -eq 'Tab' })[0]

# The Active column is not decoration. The foreground check at the top is done ONCE, and
# activation can be lost while the probe steps - something else takes focus, and from then on
# the keys go elsewhere again. Measured 2026-08-24: the last two Ctrl+Shift+Tab steps recorded
# Active=False and a focus of "(none)", and the verdict read "!! stuck" off a step where no key
# had arrived. The value was in the table the whole time and nothing looked at it.
#
# A step without activation is not a failure and not a pass - it is not a measurement, and the
# count of them is printed so "OK" never quietly means "one step out of three".
function Verdict($steps)
{
    $live = @($steps | Where-Object { $_.Active })
    if ($live.Count -eq 0) { return '!! the window was not active for a single step - nothing measured' }

    $note = if ($live.Count -lt $steps.Count) {
        ' ({0} of {1} steps skipped, the window was not active)' -f ($steps.Count - $live.Count), $steps.Count
    } else { '' }

    if (@($live | Where-Object { $_.To -ne $_.From }).Count -eq $live.Count) { return 'OK' + $note }
    return '!! stuck' + $note
}

'  Ctrl+Tab moves on           : {0}' -f (Verdict $fwd)
'  Ctrl+Shift+Tab moves back   : {0}' -f (Verdict $back)
'  plain Tab keeps the tab     : {0}' -f $(
    if (-not $plain.Active) { '!! the window was not active - nothing measured' }
    elseif ($plain.To -eq $plain.From) { 'OK' }
    else { '!! it switched tabs' })

''
'  --- where the focus lands in a grid ---'
if (-not $r2) { throw 'the second half returned nothing' }
$r2 | Format-List
'  tabbing in reached the grid   : {0}' -f $(if ($r2.ReachedGrid) { 'OK' } else { '!! never got there - everything below is meaningless' })
'  ... and picks a row           : {0}' -f $(if ($r2.SelectedOnEntry -ge 1 -and $r2.CurrentIsSelected) { 'OK' } else { '!! focused with nothing selected' })
'  leaving works                 : {0}' -f $(if ($r2.LeftTheGrid) { 'OK' } else { '!! stuck in the grid' })
'  coming back lands on the row  : {0}' -f $(if ($r2.BackInGrid -and $r2.BackOnPicked -and $r2.StillSelected) { 'OK' } else { '!! back on row {0} instead of {1}' -f $r2.BackIndex, $r2.PickedIndex })
