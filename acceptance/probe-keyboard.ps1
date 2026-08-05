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
    $window.MaySaveState = $false
    $window.WindowStartupLocation = 'Manual'
    $window.Left = 100; $window.Top = 100; $window.Width = 1000; $window.Height = 650
    $window.Topmost = $true
    $window.Show()
    $null = $window.Activate()
    $window.UpdateLayout(); Pump $window 600

    if (-not $window.IsActive) { $window.Close(); throw 'the window did not come to the front - not sending keys anywhere' }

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
            Press $true $false
            Pump $window 200
            $rows.Add([pscustomobject]@{ Key = 'Ctrl+Tab'; From = $before; To = $tabs.SelectedIndex })
        }
        foreach ($n in 1, 2, 3, 4)
        {
            $before = $tabs.SelectedIndex
            Press $true $true
            Pump $window 200
            $rows.Add([pscustomobject]@{ Key = 'Ctrl+Shift+Tab'; From = $before; To = $tabs.SelectedIndex })
        }

        # Plain Tab must NOT change the tab - it moves the focus on instead.
        $null = $grid.Focus(); Pump $window 150
        $before = $tabs.SelectedIndex
        Press $false $false
        Pump $window 200
        $after = [System.Windows.Input.Keyboard]::FocusedElement
        $rows.Add([pscustomobject]@{ Key = 'Tab'; From = $before; To = $tabs.SelectedIndex })
        $movedTo = if ($after) { $after.GetType().Name } else { '(none)' }
    }
    finally
    {
        $window.Close()
    }

    [pscustomobject]@{ Runs = $rows.ToArray(); FocusWas = $focusName; FocusAfterTab = $movedTo }
}

try
{
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $null = $ps.AddScript($sb.ToString()).AddArgument($dll)
    $r = @($ps.Invoke())[-1]
    foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
    $ps.Dispose(); $rs.Close()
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
'  Ctrl+Tab moves on           : {0}' -f $(if (@($fwd | Where-Object { $_.To -ne $_.From }).Count -eq $fwd.Count) { 'OK' } else { '!! stuck' })
'  Ctrl+Shift+Tab moves back   : {0}' -f $(if (@($back | Where-Object { $_.To -ne $_.From }).Count -eq $back.Count) { 'OK' } else { '!! stuck' })
'  plain Tab keeps the tab     : {0}' -f $(if ($plain.To -eq $plain.From) { 'OK' } else { '!! it switched tabs' })
