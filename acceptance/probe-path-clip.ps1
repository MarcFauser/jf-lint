#Requires -Version 7.0
<#
    Does a path column keep the END of a path and cut off its START - and does the end stay put
    while the column edge is dragged?

    Every row of one library begins with the same mount point, share and disk; what tells the rows
    apart sits at the end. Since 6.2.2 the path columns show the whole path right-aligned with no
    trimming (styles Text_ClipLeft / Text_Mono_ClipLeft), and the cell cuts off whatever does not
    fit on the left - no ellipsis, no code. Until then a cell of its own computed the cut and put
    a "…" in front; the user asked why the text could not simply stand there and be clipped.

    What this checks, on rendered pixels and on the real grid, with the styles taken from the
    real window:

      * a long path: the ink ends at the right edge, starts at the left edge (it overflows), and
        nothing is drawn outside the box - the start really is cut off, not painted over the
        neighbour
      * the END stands still while the edge moves (21 widths). The control is the ordinary
        end-trimming style, whose ellipsis walks - without it, a measurement that always
        returned the same number would pass as well
      * a short path sits against the right edge and is left whole
      * in the real grid: the path cell's text is laid out wider than its cell, ends at the
        cell's right edge, and carries a layout clip
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# The pixel figures below are formatted and compared; "{0:F1}" writes 6,0 on this machine.
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

$sb = {
    param($dll, $png)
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

    # Placeholders rather than real names - this repo has to be publishable.
    $long = '/_jellyfin.example/library-mnt/nas-example/Disk 1 - 18 TB/Movies/1080p/3.Engel.fuer.Charlie.2019.German.DTS.DL.1080p.BluRay.x265-HDSource'
    $short = '/Movies/Up.2009'

    $session = [JfLint.Session]::Open('en')
    $main = [JfLint.Ui.MainWindow]::new($session)
    $main.SkipScans = $true; $main.MaySaveState = $false
    $clipStyle = $main.FindResource('Text_ClipLeft')
    $monoStyle = $main.FindResource('Text_Mono_ClipLeft')
    $endStyle = $main.FindResource('Text_Ellipsis')

    # A box of a given width at x = 60 in a white window, so ink outside it can be seen.
    function Render([object]$style, [string]$text, [double]$boxWidth)
    {
        $tb = [System.Windows.Controls.TextBlock]::new()
        $tb.Style = $style
        $tb.FontSize = 12
        $tb.Foreground = [System.Windows.Media.Brushes]::Black
        $tb.Text = $text
        $box = [System.Windows.Controls.Border]::new()
        $box.Width = $boxWidth; $box.Height = 24
        $box.HorizontalAlignment = 'Left'
        $box.Margin = [System.Windows.Thickness]::new(60, 8, 0, 8)
        $box.Child = $tb
        $win = [System.Windows.Window]::new()
        $win.WindowStyle = 'None'; $win.ResizeMode = 'NoResize'; $win.ShowActivated = $false
        $win.Left = -10000; $win.Top = -10000
        $win.Width = $boxWidth + 120; $win.Height = 40
        $win.Background = [System.Windows.Media.Brushes]::White
        $win.Content = $box
        $win.Show(); $win.UpdateLayout()
        # Where the text itself was laid out. Ink alone cannot tell WHICH part is showing: a
        # left-aligned text that overflows inks the box from edge to edge as well, only with its
        # end cut off - the first version of this probe passed that break on its pixel checks.
        $tbLeft = $tb.TransformToAncestor($box).Transform([System.Windows.Point]::new(0, 0)).X
        $tbRight = $tbLeft + $tb.ActualWidth
        $rtb = [System.Windows.Media.Imaging.RenderTargetBitmap]::new(
            [int][Math]::Ceiling($win.ActualWidth), [int][Math]::Ceiling($win.ActualHeight), 96, 96, [System.Windows.Media.PixelFormats]::Pbgra32)
        $rtb.Render($win)
        $stride = $rtb.PixelWidth * 4
        $px = [byte[]]::new($stride * $rtb.PixelHeight)
        $rtb.CopyPixels($px, $stride, 0)
        $minX = -1; $maxX = -1
        for ($x = 0; $x -lt $rtb.PixelWidth; $x++)
        {
            for ($y = 0; $y -lt $rtb.PixelHeight; $y++)
            {
                $o = $y * $stride + $x * 4
                # Alpha first: an unpainted pixel is transparent BLACK and would pass as ink.
                if ($px[$o + 3] -lt 200) { continue }
                if ($px[$o] -lt 160 -and $px[$o + 1] -lt 160 -and $px[$o + 2] -lt 160)
                {
                    if ($minX -lt 0) { $minX = $x }
                    $maxX = $x
                    break
                }
            }
        }
        $win.Close()
        # Relative to the box: its left edge is 0 and its right edge is boxWidth.
        return [pscustomobject]@{ First = $minX - 60; Last = $maxX - 60; Box = $boxWidth; TextLeft = $tbLeft; TextRight = $tbRight }
    }

    $out = [ordered]@{}
    $r400 = Render $clipStyle $long 400
    $out.LongFirst = $r400.First; $out.LongLast = $r400.Last
    $out.LongTextLeft = $r400.TextLeft; $out.LongTextRight = $r400.TextRight
    # Geometry over the same 21 widths the travel check uses: the text must end at the box edge.
    $offEdge = 0
    for ($b = 380.0; $b -le 420.0; $b += 2.0) { $g = Render $clipStyle $long $b; if ([math]::Abs($g.TextRight - $b) -gt 0.5 -or $g.TextLeft -ge 0) { $offEdge++ } }
    $out.OffEdge = $offEdge
    $rs = Render $clipStyle $short 400
    $out.ShortFirst = $rs.First; $out.ShortLast = $rs.Last
    $rm = Render $monoStyle $long 400
    $out.MonoFirst = $rm.First; $out.MonoLast = $rm.Last
    $out.MonoTextLeft = $rm.TextLeft; $out.MonoTextRight = $rm.TextRight

    # How far the last ink moves relative to the right edge over 21 widths.
    function Travel([object]$style)
    {
        $gaps = @()
        for ($b = 380.0; $b -le 420.0; $b += 2.0) { $r = Render $style $long $b; $gaps += ($b - 1 - $r.Last) }
        return ($gaps | Measure-Object -Maximum).Maximum - ($gaps | Measure-Object -Minimum).Minimum
    }
    $out.TravelClip = Travel $clipStyle
    $out.TravelEnd = Travel $endStyle

    # The real grid: a findings tab with a path column, synthetic rows carrying its bindings.
    $main.Left = -10000; $main.Top = -10000
    $main.Show(); Pump $main
    $tabs = $main.FindName('Tabs_Main')
    # "Title is the file name": the plain finding columns, the last of them the path.
    $key = 'FileTitle'
    $tabItem = $tabs.Items[[array]::IndexOf([JfLint.Ui.MainWindow]::TabKeys, $key)]
    $main.SelectTab($key); Pump $main
    $grid = @(Descend $tabItem.Content 'DataGrid')[0]
    $pathColumn = @($grid.Columns | Where-Object { $_.ElementStyle -eq $clipStyle })
    $out.GridPathColumns = $pathColumn.Count
    $props = @($grid.Columns | ForEach-Object { if ($_.PSObject.Properties['Binding'] -and $_.Binding) { $_.Binding.Path.Path } })
    $rows = [System.Collections.ObjectModel.ObservableCollection[object]]::new()
    # Row 1 carries a short path that fits: no clip there, and so no fade either (6.3.0).
    1..20 | ForEach-Object {
        $h = [ordered]@{ Group = 'G' }
        foreach ($p in $props) { $h[$p] = if ($p -eq $pathColumn[0].Binding.Path.Path) { if ($_ -eq 1) { $short } else { $long + $_ } } else { "$p $_" } }
        $rows.Add([pscustomobject]$h)
    }
    $grid.ItemsSource = $rows
    # Narrow on purpose: the column comes back at the width saved on this machine, and at 920 px
    # the sample fit whole - the first run saw no overflow at all and could not have seen a clip.
    $pathColumn[0].Width = [System.Windows.Controls.DataGridLength]::new(300)
    Pump $main; $grid.UpdateLayout()
    $cells = @(Descend $grid 'DataGridCell' | Where-Object { $_.Column -eq $pathColumn[0] -and $_.IsVisible })
    $out.GridCells = $cells.Count
    $aligned = 0; $overflowing = 0; $clipped = 0; $maskedCut = 0; $maskedWhole = 0; $fadeCell = $null
    foreach ($c in $cells)
    {
        $tb = @(Descend $c 'TextBlock')[0]
        $left = $tb.TransformToAncestor($c).Transform([System.Windows.Point]::new(0, 0)).X
        $right = $tb.TransformToAncestor($c).Transform([System.Windows.Point]::new($tb.ActualWidth, 0)).X
        $inner = $c.ActualWidth - $c.BorderThickness.Right - $c.Padding.Right
        # The border PathColumn puts around the text is where the fade sits ($host is taken).
        $frame = [System.Windows.Media.VisualTreeHelper]::GetParent($tb)
        $masked = $frame -is [System.Windows.Controls.Border] -and $null -ne $frame.OpacityMask
        if ([math]::Abs($right - $inner) -le 2) { $aligned++ }
        if ($left -lt 0)
        {
            $overflowing++
            if ($masked) { $maskedCut++ }
            if ($null -eq $fadeCell) { $fadeCell = $frame }
        }
        elseif ($masked) { $maskedWhole++ }
        if ($null -ne [System.Windows.Controls.Primitives.LayoutInformation]::GetLayoutClip($tb)) { $clipped++ }
    }
    $out.GridAligned = $aligned; $out.GridOverflowing = $overflowing; $out.GridClipped = $clipped
    $out.GridMaskedCut = $maskedCut; $out.GridMaskedWhole = $maskedWhole
    $out.Tooltip = if ($null -ne $fadeCell) { [string]$fadeCell.Child.ToolTip } else { '' }
    $out.Long = $long

    # The image, for a person: the path column of the real grid.
    $rtb = [System.Windows.Media.Imaging.RenderTargetBitmap]::new(
        [int][Math]::Ceiling($grid.ActualWidth), [int][Math]::Ceiling([Math]::Min($grid.ActualHeight, 300)), 96, 96, [System.Windows.Media.PixelFormats]::Pbgra32)
    $rtb.Render($grid)
    # The fade on rendered pixels: in a cut cell the darkest ink of its first 4 px must be light
    # (30 % black on white is about 178), of the text further in dark. A mask that is set but
    # never drawn would pass the check above and fail this one.
    $out.EdgeDarkest = -1; $out.BodyDarkest = -1; $out.Sampled = 'no cut cell'
    if ($null -ne $fadeCell)
    {
        # Render() carries the grid's own offset in its parent into the bitmap (the blank strip at
        # the top of the image), so bitmap coordinates are grid coordinates plus that offset - the
        # first version sampled 65 px too high, in the header, and found nothing.
        $o0 = $fadeCell.TransformToAncestor($grid).Transform([System.Windows.Point]::new(0, 0)) + [System.Windows.Media.VisualTreeHelper]::GetOffset($grid)
        $x0 = [int][Math]::Ceiling($o0.X); $y0 = [int][Math]::Floor($o0.Y); $y1 = [int][Math]::Min($rtb.PixelHeight - 1, $o0.Y + $fadeCell.ActualHeight)
        $stride = $rtb.PixelWidth * 4
        $px = [byte[]]::new($stride * $rtb.PixelHeight)
        $rtb.CopyPixels($px, $stride, 0)
        # Composited onto white first. The grid has no background, so its text lies on transparent
        # pixels, and a thin anti-aliased stem is only partly covered: the first version skipped
        # every pixel under alpha 200 - as the standalone renders above can, on a white window -
        # and found no ink at all, "255 at the edge, 255 further in". Premultiplied, over white
        # the shown value is colour + (255 - alpha).
        function Darkest([int]$from, [int]$to)
        {
            $d = 255
            for ($x = $from; $x -le $to; $x++)
            {
                for ($y = $y0; $y -le $y1; $y++)
                {
                    $i = $y * $stride + $x * 4
                    $v = [Math]::Min([Math]::Min($px[$i], $px[$i + 1]), $px[$i + 2]) + (255 - $px[$i + 3])
                    if ($v -lt $d) { $d = $v }
                }
            }
            return $d
        }
        $out.EdgeDarkest = Darkest $x0 ($x0 + 3)
        $out.BodyDarkest = Darkest ($x0 + 30) ($x0 + 80)
        $out.Sampled = 'x {0}, y {1}..{2}, bitmap {3}x{4}' -f $x0, $y0, $y1, $rtb.PixelWidth, $rtb.PixelHeight
    }
    $enc = [System.Windows.Media.Imaging.PngBitmapEncoder]::new()
    $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($rtb))
    $fs = [System.IO.File]::Create($png); $enc.Save($fs); $fs.Close()
    $main.Close()
    [pscustomobject]$out
}

$png = Join-Path $root 'tmp\path-clip.png'
$rs = [runspacefactory]::CreateRunspace()
$rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
$ps = [powershell]::Create(); $ps.Runspace = $rs
$null = $ps.AddScript($sb.ToString()).AddArgument($dll).AddArgument($png)
$r = @($ps.Invoke() | Where-Object { $_ -is [pscustomobject] })[-1]
foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
$ps.Dispose(); $rs.Close()
if ($null -eq $r) { '  FAILED  the probe returned nothing'; exit 1 }

$fail = 0
function Check([string]$what, [bool]$ok, [string]$saw)
{
    if ($ok) { '  ok      {0}' -f $what }
    else { '  FAILED  {0} - saw: {1}' -f $what, $saw; $script:fail++ }
}

Check 'a long path is laid out ending at the right edge and overflowing to the left' (
    [math]::Abs($r.LongTextRight - 400) -le 0.5 -and $r.LongTextLeft -lt 0) ('text from {0:F1} to {1:F1} in a 400 px box' -f $r.LongTextLeft, $r.LongTextRight)
Check 'and it stays that way at every one of 21 widths' ($r.OffEdge -eq 0) "$($r.OffEdge) width(s) off the edge"
Check 'its ink ends at the right edge' ($r.LongLast -ge 396 -and $r.LongLast -le 400) "last ink at $($r.LongLast) of 400"
Check 'and is cut off at the left edge, not before it' ($r.LongFirst -ge 0 -and $r.LongFirst -le 3) "first ink at $($r.LongFirst)"
Check 'the same in the fixed-pitch style' ($r.MonoLast -ge 396 -and $r.MonoLast -le 400 -and $r.MonoFirst -ge 0 -and $r.MonoFirst -le 3 -and
    [math]::Abs($r.MonoTextRight - 400) -le 0.5 -and $r.MonoTextLeft -lt 0) ('ink {0}..{1}, text {2:F1}..{3:F1}' -f $r.MonoFirst, $r.MonoLast, $r.MonoTextLeft, $r.MonoTextRight)
Check 'a short path sits against the right edge' ($r.ShortLast -ge 396 -and $r.ShortLast -le 400) "last ink at $($r.ShortLast)"
Check 'and is left whole, well clear of the left edge' ($r.ShortFirst -gt 200) "first ink at $($r.ShortFirst)"
# The control before the claim: the end-trimming style's ellipsis walks as the edge moves.
Check 'control: the end-trimming style walks as the edge moves' ($r.TravelEnd -gt 1) ('{0:F1} px' -f $r.TravelEnd)
Check 'the end of the path stands still while the edge moves' ($r.TravelClip -le 1) ('{0:F1} px over 21 widths' -f $r.TravelClip)
''
Check 'the real grid has a clip-left path column' ($r.GridPathColumns -eq 1) "$($r.GridPathColumns)"
Check 'with rows shown' ($r.GridCells -ge 5) "$($r.GridCells) cells"
Check 'every path cell ends at the cell''s right edge' ($r.GridAligned -eq $r.GridCells) "$($r.GridAligned) of $($r.GridCells)"
Check 'the long ones are laid out wider than the cell, the short one is not' ($r.GridOverflowing -eq $r.GridCells - 1) "$($r.GridOverflowing) of $($r.GridCells)"
Check 'and clipped' ($r.GridClipped -eq $r.GridOverflowing) "$($r.GridClipped) of $($r.GridOverflowing)"
Check 'where a path is cut, its start is faded in' ($r.GridMaskedCut -eq $r.GridOverflowing) "$($r.GridMaskedCut) of $($r.GridOverflowing)"
Check 'where it fits whole, nothing is faded' ($r.GridMaskedWhole -eq 0) "$($r.GridMaskedWhole) faded"
Check 'the fade shows: light at the cut edge, dark further in' ($r.EdgeDarkest -ge 120 -and $r.BodyDarkest -ge 0 -and $r.BodyDarkest -le 90) (
    'darkest {0} at the edge, {1} further in; {2}' -f $r.EdgeDarkest, $r.BodyDarkest, $r.Sampled)
Check 'the tooltip shows the whole path' ($r.Tooltip.StartsWith($r.Long)) $r.Tooltip
''
'  image  : {0}' -f $png
''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
