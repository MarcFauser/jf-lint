#Requires -Version 7.0
<#
    The same scroll question, but on the REAL window instead of a hand-built DataGrid.

    probe-scroll-unit.ps1 shows what ScrollUnit does to a plain grid. That is not enough to
    change this tool: a code-built DataGrid once failed to reproduce a layout problem that the
    real XAML had, because without the GroupStyle from the XAML WPF virtualizes anyway. The
    rule that came out of it - a layout measurement without the real XAML is not a measurement -
    applies here too, so this probe opens MainWindow and measures the grid the user scrolls.

    It reads the setting rather than assuming it, then puts 350 synthetic rows into a real grid
    and scrolls it. Synthetic rows because the real ones come from a scan against the server:
    the rows are not the subject, the grid's style and template are.

    Reports rather than judges. Run it before and after changing the XAML and compare - the
    numbers to watch are the offset unit (rows or pixels) and the time per line.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'

. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

$sb = {
    param($dll)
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
    function Descend($node, $type)
    {
        $found = @()
        $q = [System.Collections.Generic.Queue[object]]::new(); $q.Enqueue($node)
        while ($q.Count -gt 0)
        {
            $n = $q.Dequeue()
            if ($n.GetType().Name -eq $type) { $found += $n }
            for ($i = 0; $i -lt [System.Windows.Media.VisualTreeHelper]::GetChildrenCount($n); $i++)
            {
                $q.Enqueue([System.Windows.Media.VisualTreeHelper]::GetChild($n, $i))
            }
        }
        # No leading comma: every call site wraps in @() already, and the two together
        # would nest the array inside another one - PowerShell trap 6, and it shows up as
        # "cannot convert System.Object[] to DependencyObject" three lines later.
        return $found
    }

    $session = [JfLint.Session]::Open('en')
    $window = [JfLint.Ui.MainWindow]::new($session)
    $window.SkipSlowScans = $true
    $window.MaySaveState = $false
    $window.Left = -10000; $window.Top = -10000
    $window.Show(); Pump $window

    $grids = @(Descend $window 'DataGrid')
    if ($grids.Count -eq 0) { throw 'no DataGrid in the real window' }
    $grid = $grids[0]

    # What the shipped XAML actually yields - read, not assumed.
    $unit = [System.Windows.Controls.VirtualizingPanel]::GetScrollUnit($grid)
    $virtGrouped = [System.Windows.Controls.VirtualizingPanel]::GetIsVirtualizingWhenGrouping($grid)
    $mode = [System.Windows.Controls.VirtualizingPanel]::GetVirtualizationMode($grid)

    # Column bindings, so the synthetic rows carry the property names this grid really binds.
    $props = @()
    foreach ($c in $grid.Columns)
    {
        if ($c.PSObject.Properties['Binding'] -and $c.Binding -and $c.Binding.Path)
        {
            $p = $c.Binding.Path.Path
            if ($p -and $props -notcontains $p) { $props += $p }
        }
    }

    $rows = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    1..350 | ForEach-Object {
        $h = [ordered]@{ Group = ('Gruppe {0}' -f [math]::Floor($_ / 50)) }
        foreach ($p in $props) { $h[$p] = ('{0} {1} - etwas laengerer Text zum Umbrechen' -f $p, $_) }
        $rows.Add([pscustomobject]$h)
    }

    $view = [System.Windows.Data.CollectionViewSource]::GetDefaultView($rows)
    $view.GroupDescriptions.Add([System.Windows.Data.PropertyGroupDescription]::new('Group'))
    $grid.ItemsSource = $view
    Pump $window
    $grid.UpdateLayout()

    $sv = @(Descend $grid 'ScrollViewer')[0]
    $sv.ScrollToVerticalOffset(0); $grid.UpdateLayout()

    $o0 = $sv.VerticalOffset
    $sv.LineDown(); $grid.UpdateLayout()
    $o1 = $sv.VerticalOffset

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    for ($i = 0; $i -lt 30; $i++) { $sv.LineDown(); $grid.UpdateLayout() }
    $sw.Stop()

    $realized = 0
    for ($i = 0; $i -lt $grid.Items.Count; $i++)
    {
        if ($null -ne $grid.ItemContainerGenerator.ContainerFromIndex($i)) { $realized++ }
    }

    [pscustomobject]@{
        Grids = $grids.Count
        Columns = ($props -join ', ')
        ScrollUnit = [string]$unit
        VirtWhenGrouping = [bool]$virtGrouped
        Mode = [string]$mode
        Extent = [math]::Round($sv.ExtentHeight, 1)
        Viewport = [math]::Round($sv.ViewportHeight, 1)
        Step = [math]::Round($o1 - $o0, 2)
        MsPerLine = [math]::Round($sw.Elapsed.TotalMilliseconds / 30, 2)
        Realized = $realized
        Total = $grid.Items.Count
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
'  DataGrids im Fenster    : {0}' -f $r.Grids
'  Spaltenbindungen        : {0}' -f $r.Columns
'  ScrollUnit (aus XAML)   : {0}' -f $r.ScrollUnit
'  VirtWhenGrouping / Mode : {0} / {1}' -f $r.VirtWhenGrouping, $r.Mode
'  Extent / Viewport       : {0} / {1}' -f $r.Extent, $r.Viewport
'  eine Zeile bewegt um    : {0}' -f $r.Step
'  ms je Zeile             : {0}' -f $r.MsPerLine
'  realisiert              : {0} von {1}' -f $r.Realized, $r.Total
