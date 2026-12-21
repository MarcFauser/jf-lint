#Requires -Version 7.0
<#
    Why does scrolling feel like it jumps rather than glides?

    The complaint: scrolling in the tables is not smooth the way Explorer or Firefox are.

    The claim under test: WPF's VirtualizingPanel.ScrollUnit defaults to Item, so the
    ScrollViewer's whole coordinate system is measured in ROWS. One wheel notch then moves a
    whole number of rows and the content lands in row-sized steps - there is no in-between
    position to draw, so nothing can glide. Setting it to Pixel makes the offset a pixel
    offset and the same notch moves a smooth distance.

    Three runs, and the first is the control. Without it "Pixel scrolls further" would also
    describe a table that simply cannot scroll:

      Item (the default)   offset must count ROWS   - small numbers, whole steps
      Pixel                offset must count PIXELS - large numbers, fractional steps
      Pixel + grouping     virtualization must SURVIVE the change

    The third run is the one that matters for the tool rather than for the theory. Grouping
    already costs this window its virtualization once (see MainWindow.xaml), and a scroll
    setting that silently switched it off again would trade a cosmetic jump for a real
    stall - which is the opposite of what was asked for.

    Plain WPF, no jf-lint assembly, so it runs without a server.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$sb = {
    param($unit, $grouped)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

    $rows = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    1..350 | ForEach-Object {
        $rows.Add([pscustomobject]@{
            Group = "Gruppe {0}" -f [math]::Floor($_ / 50)
            Series = "Serie $_"
            Finding = "S01E{0:00} - irgendein Befund mit etwas Text" -f $_
        })
    }

    $view = [System.Windows.Data.CollectionViewSource]::GetDefaultView($rows)
    if ($grouped)
    {
        $view.GroupDescriptions.Add([System.Windows.Data.PropertyGroupDescription]::new('Group'))
    }

    $grid = [System.Windows.Controls.DataGrid]::new()
    $grid.AutoGenerateColumns = $false
    $grid.EnableRowVirtualization = $true
    [System.Windows.Controls.VirtualizingPanel]::SetIsVirtualizingWhenGrouping($grid, $true)
    [System.Windows.Controls.VirtualizingPanel]::SetVirtualizationMode(
        $grid, [System.Windows.Controls.VirtualizationMode]::Standard)
    [System.Windows.Controls.VirtualizingPanel]::SetScrollUnit($grid, $unit)
    $grid.ItemsSource = $view

    foreach ($c in @('Series', 'Finding'))
    {
        $col = [System.Windows.Controls.DataGridTextColumn]::new()
        $col.Header = $c
        $col.Width = [System.Windows.Controls.DataGridLength]::new(300)
        $col.Binding = [System.Windows.Data.Binding]::new($c)
        $grid.Columns.Add($col)
    }

    $w = [System.Windows.Window]::new()
    $w.Width = 700; $w.Height = 500; $w.Left = -10000; $w.Content = $grid
    $w.Show()

    $frame = [System.Windows.Threading.DispatcherFrame]::new()
    $null = [System.Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke(
        [System.Windows.Threading.DispatcherPriority]::Background, [action]{ $frame.Continue = $false })
    [System.Windows.Threading.Dispatcher]::PushFrame($frame)

    function Viewer($d)
    {
        $q = [System.Collections.Generic.Queue[object]]::new(); $q.Enqueue($d)
        while ($q.Count -gt 0)
        {
            $n = $q.Dequeue()
            if ($n -is [System.Windows.Controls.ScrollViewer]) { return $n }
            for ($i = 0; $i -lt [System.Windows.Media.VisualTreeHelper]::GetChildrenCount($n); $i++)
            {
                $q.Enqueue([System.Windows.Media.VisualTreeHelper]::GetChild($n, $i))
            }
        }
        return $null
    }

    $sv = Viewer $grid
    $sv.ScrollToVerticalOffset(0); $grid.UpdateLayout()

    # One line, then a second, so the STEP can be read rather than only the position.
    # LineDown is what a wheel notch is made of - Windows turns one notch into
    # SystemParameters.WheelScrollLines of them, three by default.
    $o0 = $sv.VerticalOffset
    $sv.LineDown(); $grid.UpdateLayout()
    $o1 = $sv.VerticalOffset
    $sv.LineDown(); $grid.UpdateLayout()
    $o2 = $sv.VerticalOffset

    # How long twenty lines take, which is the "sluggish" half of the complaint rather than
    # the "jumpy" half. Measured after the two above, so the first realisation is not
    # counted as scrolling cost.
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    for ($i = 0; $i -lt 20; $i++) { $sv.LineDown(); $grid.UpdateLayout() }
    $sw.Stop()

    # Realized containers: the guard that the setting did not switch virtualization off.
    $realized = 0
    for ($i = 0; $i -lt $grid.Items.Count; $i++)
    {
        if ($null -ne $grid.ItemContainerGenerator.ContainerFromIndex($i)) { $realized++ }
    }

    [pscustomobject]@{
        Unit = [string]$unit
        Grouped = [bool]$grouped
        Extent = [math]::Round($sv.ExtentHeight, 1)
        Viewport = [math]::Round($sv.ViewportHeight, 1)
        Step1 = [math]::Round($o1 - $o0, 2)
        Step2 = [math]::Round($o2 - $o1, 2)
        MsPer20 = [math]::Round($sw.Elapsed.TotalMilliseconds, 1)
        Realized = $realized
        Total = $grid.Items.Count
    }
}

function Run($unit, $grouped)
{
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $null = $ps.AddScript($sb.ToString()).AddArgument($unit).AddArgument($grouped)
    $out = @($ps.Invoke())
    foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
    $ps.Dispose(); $rs.Close()
    $out[-1]
}

$item = Run 'Item' $true
$pixel = Run 'Pixel' $true
$pixelFlat = Run 'Pixel' $false

'  {0,-16} {1,9} {2,9} {3,8} {4,8} {5,9} {6,10}' -f 'run', 'extent', 'viewport', 'step 1', 'step 2', 'ms / 20L', 'realized'
foreach ($r in @($item, $pixel, $pixelFlat))
{
    '  {0,-16} {1,9} {2,9} {3,8} {4,8} {5,9} {6,10}' -f `
        ("$($r.Unit)$(if (-not $r.Grouped) { ', flat' })"), $r.Extent, $r.Viewport, $r.Step1, $r.Step2, $r.MsPer20, "$($r.Realized) / $($r.Total)"
}
''

$fail = 0
function Check([string]$what, [bool]$ok, [string]$saw)
{
    if ($ok) { '  ok      {0}' -f $what }
    else { '  FAILED  {0} - saw: {1}' -f $what, $saw; $script:fail++ }
}

# CONTROL: the table has to be scrollable at all, or every number below is about nothing.
Check 'the table can scroll' ($item.Extent -gt $item.Viewport) `
    ('extent {0} vs viewport {1}' -f $item.Extent, $item.Viewport)

# The claim itself: Item counts rows, Pixel counts pixels. 350 rows against a few
# thousand pixels - the two cannot be confused.
Check 'Item measures in rows (extent is near the row count)' ($item.Extent -le 400) ('{0}' -f $item.Extent)
Check 'Pixel measures in pixels (extent is far larger)' ($pixel.Extent -gt 1000) ('{0}' -f $pixel.Extent)
Check 'a wheel notch moves whole rows under Item' ($item.Step1 -eq [math]::Floor($item.Step1)) ('{0}' -f $item.Step1)
Check 'a wheel notch moves a pixel distance under Pixel' ($pixel.Step1 -gt 10) ('{0}' -f $pixel.Step1)

# The guard that matters for the tool: virtualization must survive.
Check 'Pixel keeps virtualization while grouped' ($pixel.Realized -lt $pixel.Total) `
    ('{0} of {1} realized' -f $pixel.Realized, $pixel.Total)
Check 'Pixel is not slower than Item' ($pixel.MsPer20 -le $item.MsPer20 * 2) `
    ('{0} ms vs {1} ms' -f $pixel.MsPer20, $item.MsPer20)

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }

