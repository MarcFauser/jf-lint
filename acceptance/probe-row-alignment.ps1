#Requires -Version 7.0
<#
    Does every row of a grouped grid start where its neighbours start?

    1.4.3 saw one row drawn indented now and then and moved every grid to
    VirtualizationMode=Standard. On 2026-09-29 it was reproduced offscreen: under Recycling, in
    the two-level "Missing episodes" tab, a row moved into another group sometimes comes back
    with its row header Visible at 6 px - the binding that hides it looks up the DataGrid and
    had not resolved - and the cells sit 6 px to the right. 6.2.0 went back to Recycling, which
    halves the cost of dragging the scrollbar thumb, and pins RowHeaderWidth to 0 so the
    header's visibility no longer matters.

    This runs the real window twice on the real "Missing episodes" tab:

      as shipped    no row may sit elsewhere than the other visible rows at its group depth
      broken        RowHeaderWidth put back to automatic - the check MUST now find such rows,
                    or its zero above says nothing

    Each run shifts the grid sideways, jumps around vertically, turns the wheel, and collapses
    and expands a group, checking after every step. A fixed seed, so a run can be repeated.
    Needs the server: the rows are real, because the fault needs the real two-level grouping.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

$sb = {
    param($dll, $broken)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll

    function Pump($w)
    {
        $f = [System.Windows.Threading.DispatcherFrame]::new()
        $null = $w.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::ContextIdle, [action]{ $f.Continue = $false })
        [System.Windows.Threading.Dispatcher]::PushFrame($f)
    }
    function Descend($node, [string]$type)
    {
        $found = [System.Collections.Generic.List[object]]::new()
        $q = [System.Collections.Generic.Queue[object]]::new(); $q.Enqueue($node)
        while ($q.Count -gt 0)
        {
            $n = $q.Dequeue()
            if ($n.GetType().Name -eq $type) { $found.Add($n) }
            for ($i = 0; $i -lt [System.Windows.Media.VisualTreeHelper]::GetChildrenCount($n); $i++) { $q.Enqueue([System.Windows.Media.VisualTreeHelper]::GetChild($n, $i)) }
        }
        return $found   # no comma: every caller wraps in @() (powershell-traps, 6)
    }
    function Find-Logical($node, [scriptblock]$match)
    {
        if (& $match $node) { return $node }
        foreach ($c in [System.Windows.LogicalTreeHelper]::GetChildren($node)) { if ($c -is [System.Windows.DependencyObject]) { $f = Find-Logical $c $match; if ($f) { return $f } } }
        return $null
    }
    function Depth($node)
    {
        $d = 0; $p = [System.Windows.Media.VisualTreeHelper]::GetParent($node)
        while ($null -ne $p) { if ($p -is [System.Windows.Controls.GroupItem]) { $d++ }; $p = [System.Windows.Media.VisualTreeHelper]::GetParent($p) }
        return $d
    }

    $s = [JfLint.Session]::Open('en')
    $w = [JfLint.Ui.MainWindow]::new($s)
    $w.SkipSlowScans = $true; $w.MaySaveState = $false
    $w.Left = -10000; $w.Top = -10000; $w.Width = 1100; $w.Height = 800
    $w.Show(); Pump $w
    $running = $w.GetType().GetField('_running', [System.Reflection.BindingFlags]'NonPublic,Instance').GetValue($w)

    $tabs = $w.FindName('Tabs_Main')
    $item = $tabs.Items[[array]::IndexOf([JfLint.Ui.MainWindow]::TabKeys, 'Missing')]
    $grid = Find-Logical $item.Content { param($n) $n -is [System.Windows.Controls.DataGrid] -and $n.Name -eq 'Grid_Missing' }
    $result = [ordered]@{
        Mode = [string][System.Windows.Controls.VirtualizingPanel]::GetVirtualizationMode($grid)
        RowHeaderWidth = $grid.RowHeaderWidth
    }
    if ($broken) { $grid.RowHeaderWidth = [double]::NaN }

    $w.SelectTab('Missing'); Pump $w
    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    Start-Sleep -Milliseconds 300
    while (($running.ContainsKey('missing') -or @($grid.ItemsSource).Count -eq 0) -and $watch.Elapsed.TotalSeconds -lt 180) { Pump $w; Start-Sleep -Milliseconds 50 }
    Pump $w
    $sv = @(Descend $grid 'ScrollViewer')[0]
    $result.Rows = @($grid.ItemsSource | ForEach-Object { $_ }).Count
    $result.Levels = $grid.GroupStyle.Count

    $odd = [System.Collections.Generic.List[string]]::new()
    $placements = 0
    function Check([string]$step)
    {
        $grid.UpdateLayout()
        $byDepth = @{}
        foreach ($r in @(Descend $grid 'DataGridRow'))
        {
            if (-not $r.IsVisible -or $null -eq $r.Item) { continue }
            $top = $r.TransformToAncestor($grid).Transform([System.Windows.Point]::new(0, 0))
            if ($top.Y -lt 0 -or $top.Y -gt $grid.ActualHeight) { continue }
            $cells = @(Descend $r 'DataGridCellsPresenter')
            if ($cells.Count -eq 0) { continue }
            $x = [math]::Round($cells[0].TransformToAncestor($grid).Transform([System.Windows.Point]::new(0, 0)).X, 1)
            $d = Depth $r
            if (-not $byDepth.ContainsKey($d)) { $byDepth[$d] = [System.Collections.Generic.List[double]]::new() }
            $byDepth[$d].Add($x)
            $script:placements++
        }
        foreach ($d in $byDepth.Keys)
        {
            $xs = @($byDepth[$d] | Group-Object | Sort-Object Count -Descending)
            if ($xs.Count -gt 1)
            {
                $odd.Add(('{0}: depth {1}, most rows at x={2}, {3} elsewhere ({4})' -f $step, $d, $xs[0].Name,
                    (@($xs | Select-Object -Skip 1 | ForEach-Object { $_.Count }) | Measure-Object -Sum).Sum,
                    ((@($xs | Select-Object -Skip 1 | ForEach-Object { 'x=' + $_.Name })) -join ', ')))
            }
        }
    }

    $rand = [System.Random]::new(42)
    $sideways = @(0, 60, 180, 0, 300)
    Check 'start'
    for ($i = 0; $i -lt 80; $i++)
    {
        if ($i % 8 -eq 0) { $sv.ScrollToHorizontalOffset($sideways[($i / 8) % $sideways.Count]); Pump $w; Check ('sideways to {0:F0}' -f $sv.HorizontalOffset) }
        $sv.ScrollToVerticalOffset($rand.NextDouble() * $sv.ScrollableHeight); Pump $w
        Check ('jump {0}' -f $i)
        if ($i % 10 -eq 5)
        {
            $expanders = @(Descend $grid 'Expander' | Where-Object { $_.IsVisible })
            if ($expanders.Count -gt 1)
            {
                $expanders[1].IsExpanded = $false; Pump $w; Check ('collapse after jump {0}' -f $i)
                $expanders[1].IsExpanded = $true; Pump $w; Check ('expand after jump {0}' -f $i)
            }
        }
        # The wheel as well: recycled rows move one or two at a time there.
        for ($k = 0; $k -lt 5; $k++) { $sv.ScrollToVerticalOffset($sv.VerticalOffset + 48); Pump $w }
        Check ('wheel after jump {0}' -f $i)
    }
    $result.Placements = $placements
    $result.OddSteps = $odd.Count
    $result.Examples = @($odd | Select-Object -First 3)
    $w.Close()
    [pscustomobject]$result
}

function Invoke-Run([bool]$broken)
{
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $null = $ps.AddScript($sb.ToString()).AddArgument($dll).AddArgument($broken)
    $out = @($ps.Invoke() | Where-Object { $_ -is [pscustomobject] })
    foreach ($e in $ps.Streams.Error) { "  ERROR: $e" | Write-Host }
    $ps.Dispose(); $rs.Close()
    if ($out.Count -eq 0) { throw 'the run returned nothing' }
    return $out[-1]
}

$shipped = Invoke-Run $false
$broken = Invoke-Run $true

''
'  shipped : mode {0}, RowHeaderWidth {1}, {2} rows in {3} group level(s)' -f $shipped.Mode, $shipped.RowHeaderWidth, $shipped.Rows, $shipped.Levels
'            {0} row placements checked, {1} step(s) with a row out of line' -f $shipped.Placements, $shipped.OddSteps
foreach ($x in $shipped.Examples) { '              ' + $x }
'  broken  : RowHeaderWidth automatic'
'            {0} row placements checked, {1} step(s) with a row out of line' -f $broken.Placements, $broken.OddSteps
foreach ($x in $broken.Examples) { '              ' + $x }
''

$fail = 0
function Check([string]$what, [bool]$ok, [string]$saw)
{
    if ($ok) { '  ok      {0}' -f $what }
    else { '  FAILED  {0} - saw: {1}' -f $what, $saw; $script:fail++ }
}

Check 'the tab has two group levels, which the fault needs' ($shipped.Levels -eq 2) ('{0} level(s)' -f $shipped.Levels)
Check 'enough rows were looked at' ($shipped.Placements -ge 500) ('{0} placements' -f $shipped.Placements)
# The control first: without it the zero below could come from a check that sees nothing.
Check 'broken on purpose, the check finds rows out of line' ($broken.OddSteps -gt 0) ('{0} steps' -f $broken.OddSteps)
Check 'as shipped, every row starts where its neighbours start' ($shipped.OddSteps -eq 0) ('{0} steps' -f $shipped.OddSteps)

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
