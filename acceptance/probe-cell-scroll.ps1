#Requires -Version 7.0
<#
    Does handling RequestBringIntoView on a DataGridCell stop the sideways jump?

    The complaint: scrolled hard left, clicking the wide path column scrolls right. The
    claim: a clicked cell takes keyboard focus, focus raises RequestBringIntoView, and the
    ScrollViewer scrolls until the cell shows whole.

    Two runs, and the FIRST one is the control - without it the second proves nothing,
    because "did not scroll" also describes a table that could not scroll at all:

      without a handler   the offset must MOVE
      with a handler      the offset must STAY

    This is plain WPF, no jf-lint assembly, so it runs even while the acceptance probes
    that open a session are blocked by the Roslyn version clash.

    What it does NOT cover: the tool suppresses only while a mouse button is down, so that
    the keyboard keeps its scrolling. A focus set from code has no button down, so the
    handler here is unconditional. Whether the button state separates click from keypress
    has to be confirmed with an actual click.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$sb = {
    param($suppress)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

    $rows = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    1..40 | ForEach-Object {
        $rows.Add([pscustomobject]@{
            Series = "Series $_"
            Finding = "S01E{0:00} - Fassung 1 von 2" -f $_
            Path = "/a/very/long/path/that/does/not/fit/on/screen/at/all/episode-$_.mkv"
        })
    }

    $grid = [System.Windows.Controls.DataGrid]::new()
    $grid.AutoGenerateColumns = $false
    $grid.ItemsSource = $rows
    foreach ($c in @(@{ H = 'Series'; W = 300 }, @{ H = 'Finding'; W = 330 }, @{ H = 'Path'; W = 500 }))
    {
        $col = [System.Windows.Controls.DataGridTextColumn]::new()
        $col.Header = $c.H
        $col.Width = [System.Windows.Controls.DataGridLength]::new($c.W)
        $col.Binding = [System.Windows.Data.Binding]::new($c.H)
        $grid.Columns.Add($col)
    }

    if ($suppress)
    {
        $style = [System.Windows.Style]::new([System.Windows.Controls.DataGridCell])
        $handler = [System.Windows.RequestBringIntoViewEventHandler]{ param($s, $e) $e.Handled = $true }
        $style.Setters.Add([System.Windows.EventSetter]::new(
            [System.Windows.FrameworkElement]::RequestBringIntoViewEvent, $handler))
        $grid.CellStyle = $style
    }

    $w = [System.Windows.Window]::new()
    $w.Width = 600; $w.Height = 400; $w.Left = -10000; $w.Content = $grid
    $w.Show()

    # Pump the dispatcher so rows and cells are realized - without this there is nothing
    # to focus and nothing to scroll.
    $frame = [System.Windows.Threading.DispatcherFrame]::new()
    $null = [System.Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke(
        [System.Windows.Threading.DispatcherPriority]::Background,
        [action]{ $frame.Continue = $false })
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
    function CellOf($row, $index)
    {
        $p = [System.Windows.Media.VisualTreeHelper]::GetChild($row, 0)
        $q = [System.Collections.Generic.Queue[object]]::new(); $q.Enqueue($p)
        $seen = 0
        while ($q.Count -gt 0)
        {
            $n = $q.Dequeue()
            if ($n -is [System.Windows.Controls.DataGridCell])
            {
                if ($seen -eq $index) { return $n }
                $seen++
                continue
            }
            for ($i = 0; $i -lt [System.Windows.Media.VisualTreeHelper]::GetChildrenCount($n); $i++)
            {
                $q.Enqueue([System.Windows.Media.VisualTreeHelper]::GetChild($n, $i))
            }
        }
        return $null
    }

    $sv = Viewer $grid
    $sv.ScrollToHorizontalOffset(0)
    $grid.UpdateLayout()
    $before = $sv.HorizontalOffset

    $row = $grid.ItemContainerGenerator.ContainerFromIndex(0)
    $cell = CellOf $row 2      # die Path-Spalte
    $null = $cell.Focus()
    $grid.UpdateLayout()

    [pscustomobject]@{
        Suppress = [bool]$suppress
        Before = [math]::Round($before, 1)
        After = [math]::Round($sv.HorizontalOffset, 1)
        Width = [math]::Round($sv.ExtentWidth - $sv.ViewportWidth, 1)
    }
}

function Run($suppress)
{
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $null = $ps.AddScript($sb.ToString()).AddArgument($suppress)
    $out = @($ps.Invoke())
    foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
    $ps.Dispose(); $rs.Close()
    $out[-1]
}

$without = Run $false
$with  = Run $true

'  {0,-22} {1,8} {2,8} {3,10}' -f 'run', 'before', 'after', 'scrollbar'
'  {0,-22} {1,8} {2,8} {3,10}' -f 'without handler', $without.Before, $without.After, $without.Width
'  {0,-22} {1,8} {2,8} {3,10}' -f 'with handler', $with.Before, $with.After, $with.Width
''

$fail = 0
if ($without.Width -gt 1) { '  ok      the table can scroll at all ({0} px)' -f $without.Width }
else { '  FAILED  nothing to scroll - the probe proves nothing'; $fail++ }

if ($without.After -gt $without.Before) { '  ok      without the handler it jumps right ({0} px)' -f ($without.After - $without.Before) }
else { '  FAILED  the complaint did not reproduce'; $fail++ }

if ($with.After -eq $with.Before) { '  ok      with the handler it stays put' }
else { '  FAILED  it still moved by {0} px' -f ($with.After - $with.Before); $fail++ }

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
