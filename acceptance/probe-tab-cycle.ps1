#Requires -Version 7.0
<#
    One whole trip round the window with Tab: does it come back to where it started, and can
    the toolbar still be walked with the arrow keys once Tab only enters it once?

    Both halves are there because the trap they replace was real. A WPF ToolBar navigates
    Cycle by default - measured - so Tab that reached one went round its buttons for ever and
    never came back; the right-hand tray with its single button trapped the keyboard just as
    completely. Setting Once on the ToolBar is only half the cure: the buttons live in the
    template panel, which holds Continue as a local value, so the panel has to be told too.

    NOTE it takes the keyboard for a moment: the window is put in front and real keys are
    sent, which is the only way Keyboard.Modifiers and the focus visuals behave as they do
    for a person. It refuses to send anything if the window did not come to the front.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'

# Refuse to test a stale build, and - the one that bites here - a config cache older than it.
# Session.Open would then compile the .csx with Roslyn inside a PowerShell that already holds a
# different Microsoft.CodeAnalysis, and die with a version message that names neither.
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll
$stateFile = Join-Path $root 'Jellyfin-Lint-WpfState.json'
$tmp = Join-Path $root 'tmp'
if (-not (Test-Path -LiteralPath $tmp)) { $null = New-Item -ItemType Directory -Path $tmp }
$backup = Join-Path $tmp 'WpfState.cycle-backup.json'
$hadState = Test-Path -LiteralPath $stateFile
if ($hadState) { Copy-Item -LiteralPath $stateFile -Destination $backup -Force }

$sb = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll
    Add-Type -Namespace P5 -Name K -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("user32.dll")]
public static extern void keybd_event(byte vk, byte scan, uint flags, System.IntPtr extra);

[System.Runtime.InteropServices.DllImport("user32.dll")]
public static extern System.IntPtr GetForegroundWindow();
'@
    $VK_TAB = 0x09; $VK_RIGHT = 0x27; $KEYUP = 2

    function Pump($w, $ms = 0)
    {
        $end = [datetime]::UtcNow.AddMilliseconds($ms)
        do
        {
            $f = [System.Windows.Threading.DispatcherFrame]::new()
            $null = $w.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Background, [action]{ $f.Continue = $false })
            [System.Windows.Threading.Dispatcher]::PushFrame($f)
            Start-Sleep -Milliseconds 15
        } while ([datetime]::UtcNow -lt $end)
    }

    function Tap($vk)
    {
        # Checked before EVERY key, not once at the start. Activation can be lost mid-run -
        # anything else taking focus does it - and from that moment the keys land in someone
        # else's window while this probe goes on recording "the focus did not move". Measured
        # 2026-08-24 during a full sweep: ONE tab stop instead of five, "right arrow does not
        # move" as a false failure, and "back in the search box OK after 1 tab(s)" as a false
        # pass out of the same silence.
        if ([P5.K]::GetForegroundWindow() -ne $ours)
        {
            throw ('keys cannot be delivered here: the window lost the foreground part-way ' +
                   'through - nothing below would be measured.')
        }

        [P5.K]::keybd_event($vk, 0, 0, [IntPtr]::Zero)
        Start-Sleep -Milliseconds 35
        [P5.K]::keybd_event($vk, 0, $KEYUP, [IntPtr]::Zero)
        Start-Sleep -Milliseconds 35
    }

    function Describe($el)
    {
        if (-not $el) { return '(none)' }
        $name = ''
        $node = $el
        while ($node)
        {
            if ($node -is [System.Windows.FrameworkElement] -and $node.Name) { $name = $node.Name; break }
            $node = [System.Windows.Media.VisualTreeHelper]::GetParent($node)
        }
        $extra = ''
        if ($el -is [System.Windows.Controls.Button] -and $el.Tag) { $extra = ' [' + $el.Tag.Key + ']' }
        return '{0}{1} in {2}' -f $el.GetType().Name, $extra, $(if ($name) { $name } else { '?' })
    }

    $session = [JfLint.Session]::Open('en')
    $window = [JfLint.Ui.MainWindow]::new($session)
    # The four expensive checks are not what this probe is about - measured, they are
    # 72 % of a sweep's scan time. Their tabs are still built and still empty; a tab
    # that never ran is left out of the history rather than written as a zero.
    $window.SkipSlowScans = $true
    $window.MaySaveState = $false
    $window.WindowStartupLocation = 'Manual'
    $window.Left = 100; $window.Top = 100; $window.Width = 1100; $window.Height = 700
    $window.Topmost = $true
    $window.Show(); $null = $window.Activate()
    $script:done = $false
    $window.add_AllScansFinished({ $script:done = $true })
    $deadline = [datetime]::UtcNow.AddMinutes(5)
    while (-not $script:done -and [datetime]::UtcNow -lt $deadline) { Pump $window 50 }
    for ($try = 0; $try -lt 5 -and -not $window.IsActive; $try++) { $null = $window.Activate(); Pump $window 400 }
    if (-not $window.IsActive) { $window.Close(); throw 'not in front - no keys sent' }

    # IsActive is not enough, and believing it made this probe report results it never measured.
    # keybd_event goes to the FOREGROUND window; IsActive is only WPF's own opinion. Measured
    # 2026-08-24 from an automation session: IsActive True, GetForegroundWindow() 0. Every key
    # went nowhere, and "nothing moved" then read as "back in the search box OK after 1 tabs"
    # and "the arrow does not move" - one of them a false pass, the other a false failure.
    $ours = ([System.Windows.Interop.WindowInteropHelper]::new($window)).Handle
    $fore = [P5.K]::GetForegroundWindow()
    if ($ours -ne $fore)
    {
        $window.Close()
        $msg = 'keys cannot be delivered here: the foreground window is {0}, this window is {1}. Run this probe on an unlocked, interactive desktop - nothing below would be measured.' -f $fore, $ours
        throw $msg
    }

    # A tab with one grid, so the trip is short enough to read.
    $tabs = $window.FindName('Tabs_Main')
    $tabs.SelectedIndex = [array]::IndexOf([JfLint.Ui.MainWindow]::TabKeys, 'NoId')
    $window.UpdateLayout(); Pump $window 300

    $box = $window.FindName('Search_Global')
    $null = $box.Focus()
    Pump $window 200

    $stops = @()
    $backHome = $false
    for ($i = 0; $i -lt 30; $i++)
    {
        Tap $VK_TAB
        Pump $window 120
        $f = [System.Windows.Input.Keyboard]::FocusedElement
        $stops += Describe $f
        if ($f -is [System.Windows.Controls.TextBox] -and $f.Name -eq 'Search_Global') { $backHome = $true; break }
    }

    # And the arrow keys inside the toolbar, which is what Once trades the Tab stops for.
    $left = $window.FindName('Toolbar_Main')
    $first = @($left.Items | Where-Object { $_ -is [System.Windows.Controls.Button] })[0]
    $null = $first.Focus()
    Pump $window 200
    $arrowFrom = Describe ([System.Windows.Input.Keyboard]::FocusedElement)
    Tap $VK_RIGHT
    Pump $window 200
    $arrowTo = Describe ([System.Windows.Input.Keyboard]::FocusedElement)

    $window.Close()
    [pscustomobject]@{ Stops = $stops; BackHome = $backHome; ArrowFrom = $arrowFrom; ArrowTo = $arrowTo }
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

$i = 1
foreach ($s in @($r.Stops)) { '  {0,2}. {1}' -f $i, $s; $i++ }
'  back in the search box : {0}' -f $(if ($r.BackHome) { 'OK after ' + @($r.Stops).Count + ' tab(s)' } else { '!! never' })
'  right arrow in toolbar : {0}  ->  {1}  {2}' -f $r.ArrowFrom, $r.ArrowTo,
    $(if ($r.ArrowFrom -ne $r.ArrowTo) { 'OK' } else { '!! it does not move' })
