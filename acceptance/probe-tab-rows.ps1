#Requires -Version 7.0
<#
    The tab headers stay where they are when a tab is selected (5.1.2 / 2026-09-29).

    WPF's TabPanel moves the row holding the selected tab down to the content, so with the strip
    wrapped into several rows every click reshuffled it. FixedRowTabPanel keeps the rows in table
    order. This selects a tab in the first row, one in the last and one in between, and compares
    the position of every header after each - they must not move by a pixel.

    Three controls, because each check here can pass for the wrong reason:
      - the strip must actually WRAP, or no panel would move anything; the window is narrowed
        until it does;
      - the rows must still be flush on both sides, the one thing TabPanel did that a plain
        WrapPanel would not, so a regression to one shows;
      - the side placement ("Tabs" button) must stay one column in table order.

    Nothing is written: the window may not save its state, and it is closed at the end.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

$sb = {
    param($dll, $shot)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll

    function Pump($w)
    {
        $f = [System.Windows.Threading.DispatcherFrame]::new()
        $null = $w.Dispatcher.BeginInvoke(
            [System.Windows.Threading.DispatcherPriority]::Background, [action]{ $f.Continue = $false })
        [System.Windows.Threading.Dispatcher]::PushFrame($f)
    }

    $session = [JfLint.Session]::Open('en')
    $window = [JfLint.Ui.MainWindow]::new($session)
    $window.SkipSlowScans = $true
    $window.MaySaveState = $false
    $window.Left = -10000; $window.Top = -10000
    $window.Show(); Pump $window

    $tabs = $window.FindName('Tabs_Main')
    $items = @($tabs.Items)

    # Where every header sits, relative to the tab control, rounded to the pixel.
    function Positions()
    {
        Pump $window
        $tabs.UpdateLayout()
        return , @($items | ForEach-Object {
                $p = $_.TranslatePoint([System.Windows.Point]::new(0, 0), $tabs)
                '{0:F0},{1:F0}' -f $p.X, $p.Y
            })
    }
    # Returned with the comma, so read it as (RowTops).Count - an @() around the call wraps the
    # array a second time and counts 1 (powershell-traps, 6); that is how the first run measured one row.
    function RowTops() { return , @($items | ForEach-Object { [math]::Round($_.TranslatePoint([System.Windows.Point]::new(0, 0), $tabs).Y) } | Sort-Object -Unique) }

    $out = [ordered]@{}
    $out.Panel = [System.Windows.Media.VisualTreeHelper]::GetParent($items[0]).GetType().Name

    # Narrow until the strip wraps into at least three rows; a strip in one row proves nothing.
    $width = 1280
    while ((RowTops).Count -lt 3 -and $width -gt 500) { $width -= 100; $window.Width = $width; Pump $window }
    $out.Width = [math]::Round($window.ActualWidth)
    $out.Rows = (RowTops).Count

    $tabs.SelectedIndex = 0
    $first = Positions
    $tabs.SelectedIndex = $items.Count - 1
    $last = Positions
    $tabs.SelectedIndex = [int]($items.Count / 2)
    $middle = Positions
    $out.MovedAfterLast = @(for ($i = 0; $i -lt $items.Count; $i++) { if ($first[$i] -ne $last[$i]) { $i } }).Count
    $out.MovedAfterMiddle = @(for ($i = 0; $i -lt $items.Count; $i++) { if ($first[$i] -ne $middle[$i]) { $i } }).Count

    # Flush: in every row, the rightmost header ends at the panel's right edge - TabPanel stretched all of them once the strip wrapped.
    $panel = [System.Windows.Media.VisualTreeHelper]::GetParent($items[0])
    $panelWidth = $panel.ActualWidth
    $rights = @{}
    foreach ($it in $items)
    {
        $p = $it.TranslatePoint([System.Windows.Point]::new(0, 0), $panel)
        $row = [math]::Round($p.Y)
        $right = $p.X + $it.ActualWidth
        if (-not $rights.ContainsKey($row) -or $rights[$row] -lt $right) { $rights[$row] = $right }
    }
    $out.RowsNotFlush = @($rights.Values | Where-Object { [math]::Abs($_ - $panelWidth) -gt 1.5 }).Count

    # Table order: reading row by row, left to right, gives the tabs in registry order.
    $order = @($items | ForEach-Object { $p = $_.TranslatePoint([System.Windows.Point]::new(0, 0), $tabs); [pscustomobject]@{ Key = $_; Y = [math]::Round($p.Y); X = $p.X } } |
            Sort-Object Y, X | ForEach-Object { [array]::IndexOf($items, $_.Key) })
    $out.InTableOrder = (($order -join ',') -eq ((0..($items.Count - 1)) -join ','))

    if ($shot) { [JfLint.Ui.Screenshot]::Save($window, $shot) }

    # The side placement, through the same method the "Tabs" button calls.
    $set = $window.GetType().GetMethod('SetTabStrip', [System.Reflection.BindingFlags]'NonPublic,Instance')
    $null = $set.Invoke($window, @($true))
    Pump $window; $tabs.UpdateLayout()
    $side = @($items | ForEach-Object { $p = $_.TranslatePoint([System.Windows.Point]::new(0, 0), $tabs); [pscustomobject]@{ X = [math]::Round($p.X); Y = [math]::Round($p.Y) } })
    $out.SideColumns = @($side | ForEach-Object X | Sort-Object -Unique).Count
    $out.SideDescending = @(for ($i = 1; $i -lt $side.Count; $i++) { if ($side[$i].Y -le $side[$i - 1].Y) { $i } }).Count
    $out.SideSameWidth = @($items | ForEach-Object { [math]::Round($_.ActualWidth) } | Sort-Object -Unique).Count
    $null = $set.Invoke($window, @($false))

    $window.Close()
    [pscustomobject]$out
}

$shot = Join-Path $root 'tmp\probe-tab-rows.png'
$rs = [runspacefactory]::CreateRunspace()
$rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
$ps = [powershell]::Create(); $ps.Runspace = $rs
$null = $ps.AddScript($sb.ToString()).AddArgument($dll).AddArgument($shot)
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

'  header panel: {0}, window {1} px wide, {2} rows' -f $r.Panel, $r.Width, $r.Rows
''
Check 'the strip wraps into several rows, or nothing could move' ($r.Rows -ge 3) "$($r.Rows) row(s)"
Check 'no header moves when the last tab is selected' ($r.MovedAfterLast -eq 0) "$($r.MovedAfterLast) moved"
Check 'nor when one in the middle is' ($r.MovedAfterMiddle -eq 0) "$($r.MovedAfterMiddle) moved"
Check 'the rows read in table order' $r.InTableOrder "$($r.InTableOrder)"
Check 'every row is flush with the right edge' ($r.RowsNotFlush -eq 0) "$($r.RowsNotFlush) row(s) short"
''
Check 'at the side: one column' ($r.SideColumns -eq 1) "$($r.SideColumns) column(s)"
Check 'in table order, top to bottom' ($r.SideDescending -eq 0) "$($r.SideDescending) out of order"
Check 'every header as wide as the column' ($r.SideSameWidth -eq 1) "$($r.SideSameWidth) different width(s)"
''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
