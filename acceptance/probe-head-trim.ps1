#Requires -Version 7.0
<#
    Does a path column drop its START rather than its end, and does it follow the column edge?

    WPF trims at the end only. On these paths that is the wrong end: every row of one library
    begins with the same mount point, share and disk, and what tells the rows apart sits
    behind all of it. FlowDirection=RightToLeft was rendered and rejected - it moves the
    ellipsis but still shows the beginning, and drags the leading slash to the far side.

    The controls carry this probe, not the two obvious cases:

      * a text that FITS must come through untouched. A cell that trims unconditionally
        passes every "is there an ellipsis in front" check there is
      * the fitted text must be a genuine SUFFIX of the full one. Cutting somewhere and
        putting a "…" in front looks right in a screenshot and is not
      * the fitted text must really FIT. It is measured here a second time, independently
      * the same element is then made wider, narrower, and given a new value at an unchanged
        width. That last one is what a recycled row container does, and it is the case a
        one-shot implementation gets wrong
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# The pixel figures below get read and compared against an earlier run, and on this machine
# "{0:F1}" writes 6,0 - where the comma reads as a thousands separator on the way back in.
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture

$root = [System.IO.Path]::GetDirectoryName($PSScriptRoot)
$dll = @(Get-ChildItem -LiteralPath $root -Recurse -Filter 'jf-lint.dll' -File |
    Where-Object { $_.FullName -notmatch '\\obj\\' } |
    Sort-Object LastWriteTime -Descending)

if ($dll.Count -eq 0) { '  FAILED  no jf-lint.dll - build first'; exit 1 }

# Refuse to test a stale build: this loads the assembly directly, so the tool's own
# "a source file is newer than this" warning never runs - that one fires when the EXE
# starts, and this never starts it.
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll[0].FullName

$sb = {
    param($dllPath, $png)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dllPath

    # Placeholders rather than the real names - this repo has to be publishable.
    $long = '/_jellyfin.example/library-mnt/nas-example/Disk 1 - 18 TB/Movies/1080p/3.Engel.fuer.Charlie.2019.German.DTS.DL.1080p.BluRay.x265-HDSource'
    $short = '/Movies/Up.2009'

    $cell = [JfLint.Ui.HeadTrimText]::new()
    $cell.FontSize = 12
    $cell.FullText = $long

    $frame = [System.Windows.Controls.Border]::new()
    $frame.HorizontalAlignment = 'Left'
    $frame.Background = [System.Windows.Media.Brushes]::White
    $frame.BorderBrush = [System.Windows.Media.Brushes]::LightGray
    $frame.BorderThickness = [System.Windows.Thickness]::new(1)
    $frame.Child = $cell

    $stack = [System.Windows.Controls.StackPanel]::new()
    $stack.Background = [System.Windows.Media.Brushes]::White
    $stack.Margin = [System.Windows.Thickness]::new(8)
    $null = $stack.Children.Add($frame)   # returns the index, which would otherwise be printed

    $w = [System.Windows.Window]::new()
    $w.Content = $stack
    $w.Width = 1100
    $w.SizeToContent = 'Height'
    $w.Left = -10000
    $w.Top = -10000
    $w.Show()

    function Layout
    {
        $f = [System.Windows.Threading.DispatcherFrame]::new()
        $null = $w.Dispatcher.BeginInvoke(
            [System.Windows.Threading.DispatcherPriority]::Background, [action] { $f.Continue = $false })
        [System.Windows.Threading.Dispatcher]::PushFrame($f)
        $w.UpdateLayout()
    }

    # An independent measurement: this must NOT reuse the control's own arithmetic, or it
    # would only prove that the control agrees with itself.
    function Width([string]$s)
    {
        $ft = [System.Windows.Media.FormattedText]::new(
            $s, [System.Globalization.CultureInfo]::CurrentUICulture,
            [System.Windows.FlowDirection]::LeftToRight,
            [System.Windows.Media.Typeface]::new(
                $cell.FontFamily, $cell.FontStyle, $cell.FontWeight, $cell.FontStretch),
            $cell.FontSize, [System.Windows.Media.Brushes]::Black,
            [System.Windows.Media.VisualTreeHelper]::GetDpi($cell).PixelsPerDip)
        return $ft.WidthIncludingTrailingWhitespace
    }

    function At([double]$width)
    {
        $frame.Width = $width
        Layout
        return $cell.Text
    }

    # The wide width is MEASURED, not guessed. A fixed number would be a silent dependency
    # on the sample text: make that longer one day and the control trims after all, so
    # "a text that fits is left alone" would run against a text that does not fit.
    $wide = [math]::Ceiling((Width $long) + 20)

    # --- does the END of the path stand still while the edge is dragged? ---
    #
    # Everything above is about WHICH characters survive; this is about where they are put.
    # Fit keeps a whole number of characters, so the visible text is up to one character
    # narrower than the cell, and left-aligned that leftover lands on the right - against the
    # end of the path, which crawls and snaps back as the edge moves. No string test can see
    # that, so it is measured off rendered pixels.
    function RightmostInk($win)
    {
        $rtb = [System.Windows.Media.Imaging.RenderTargetBitmap]::new(
            [int][Math]::Ceiling($win.ActualWidth), [int][Math]::Ceiling($win.ActualHeight),
            96, 96, [System.Windows.Media.PixelFormats]::Pbgra32)
        $rtb.Render($win)
        $stride = $rtb.PixelWidth * 4
        $px = [byte[]]::new($stride * $rtb.PixelHeight)
        $rtb.CopyPixels($px, $stride, 0)
        for ($x = $rtb.PixelWidth - 1; $x -ge 0; $x--)
        {
            for ($y = 0; $y -lt $rtb.PixelHeight; $y++)
            {
                $o = $y * $stride + $x * 4
                # Alpha first. A pixel that was never painted is transparent BLACK and passes
                # any darkness test on its own - an earlier version of this measurement had no
                # such guard, counted the unpainted area as ink, and reported that both
                # alignments reached the right edge. It measured nothing and looked decisive.
                if ($px[$o + 3] -lt 200) { continue }
                if ($px[$o] -lt 200 -and $px[$o + 1] -lt 200 -and $px[$o + 2] -lt 200) { return $x }
            }
        }
        return -1
    }

    # The WINDOW is what gets rendered, not the cell: Render() on a child can carry the child's
    # offset into the bitmap and leave the rest of it transparent.
    function EdgeTravel([string]$alignment)
    {
        $c = [JfLint.Ui.HeadTrimText]::new()
        $c.FontSize = 12
        $c.Foreground = [System.Windows.Media.Brushes]::Black
        if ($alignment -ne '') { $c.TextAlignment = $alignment }
        $c.FullText = $long

        $win = [System.Windows.Window]::new()
        $win.WindowStyle = 'None'
        $win.ResizeMode = 'NoResize'
        $win.Left = -10000
        $win.Top = -10000
        $win.Height = 40
        $win.Background = [System.Windows.Media.Brushes]::White
        $win.Content = $c
        $win.Show()

        $gaps = @()
        for ($b = 380.0; $b -le 420.0; $b += 2.0)
        {
            $win.Width = $b
            $win.UpdateLayout()
            $ink = RightmostInk $win
            if ($ink -lt 0) { $win.Close(); throw "no ink at all at width $b - the sample never rendered" }
            $gaps += ($win.ActualWidth - 1 - $ink)
        }
        $win.Close()
        return ($gaps | Measure-Object -Maximum).Maximum - ($gaps | Measure-Object -Minimum).Minimum
    }

    $result = [ordered]@{}
    $result['long'] = $long
    $result['short'] = $short
    $result['wide'] = $wide
    $result['b400'] = At 400
    $result['b700'] = At 700
    $result['b400b'] = At 400          # back again: the same width must give the same
    $result['bWide'] = At $wide        # wider than the text -> must NOT trim
    $result['w400'] = Width $result['b400']
    $result['w700'] = Width $result['b700']
    $result['travelDefault'] = EdgeTravel ''
    $result['travelLeft'] = EdgeTravel 'Left'

    # A row container gets recycled: new value, unchanged width.
    $null = At 400
    $cell.FullText = $short
    Layout
    $result['recycled'] = $cell.Text

    # The image shows all three widths below one another - a single one would look the same
    # whichever way it trimmed, and the question is precisely whether it follows the column.
    $stack.Children.Clear()
    foreach ($width in 400, 700, $wide)
    {
        $header = [System.Windows.Controls.TextBlock]::new()
        $header.Text = "$width px"
        $header.FontSize = 10
        $header.Foreground = [System.Windows.Media.Brushes]::Gray
        $header.Margin = [System.Windows.Thickness]::new(0, 6, 0, 2)
        $null = $stack.Children.Add($header)

        $z = [JfLint.Ui.HeadTrimText]::new()
        $z.FontSize = 12
        $z.FullText = $long

        $b = [System.Windows.Controls.Border]::new()
        $b.HorizontalAlignment = 'Left'
        $b.Width = $width
        $b.Background = [System.Windows.Media.Brushes]::White
        $b.BorderBrush = [System.Windows.Media.Brushes]::LightGray
        $b.BorderThickness = [System.Windows.Thickness]::new(1)
        $b.Child = $z
        $null = $stack.Children.Add($b)
    }

    Layout

    $scale = 2
    $rtb = [System.Windows.Media.Imaging.RenderTargetBitmap]::new(
        [int](($stack.ActualWidth + 8) * $scale), [int](($stack.ActualHeight + 8) * $scale),
        96 * $scale, 96 * $scale, [System.Windows.Media.PixelFormats]::Pbgra32)
    $rtb.Render($stack)
    $enc = [System.Windows.Media.Imaging.PngBitmapEncoder]::new()
    $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($rtb))
    $fs = [System.IO.File]::Create($png)
    $enc.Save($fs)
    $fs.Close()

    $w.Close()
    return [pscustomobject]$result
}

$tmp = Join-Path $root 'tmp'
if (-not (Test-Path -LiteralPath $tmp)) { $null = New-Item -ItemType Directory -Path $tmp }
$png = Join-Path $tmp 'head-trim.png'

$rs = [runspacefactory]::CreateRunspace()
$rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
$ps = [powershell]::Create(); $ps.Runspace = $rs
$null = $ps.AddScript($sb.ToString()).AddArgument($dll[0].FullName).AddArgument($png)
$out = @($ps.Invoke())
foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
$ps.Dispose(); $rs.Close()

if ($out.Count -ne 1)
{
    '  FAILED  the STA runspace returned {0} object(s): {1}' -f $out.Count, (
        ($out | ForEach-Object { $_.GetType().Name }) -join ', ')
    exit 1
}

$r = $out[0]
$dots = [string][char]0x2026

$fail = 0
function Check([string]$what, [bool]$ok, [string]$saw)
{
    if ($ok) { '  ok      {0}' -f $what }
    else { '  FAILED  {0} - saw: {1}' -f $what, $saw; $script:fail++ }
}

# THE CONTROL FIRST. Without it a cell that always trims would pass as well.
Check 'a text that fits is left alone' ($r.bWide -eq $r.long) $r.bWide
Check 'a short value is left alone'    ($r.recycled -eq $r.short) $r.recycled

Check 'too long: the ellipsis is in FRONT' ($r.b400.StartsWith($dots)) $r.b400
Check 'too long: the END survives' (
    $r.long.EndsWith($r.b400.Substring(1), [StringComparison]::Ordinal)) $r.b400
Check 'and the last folder is readable' ($r.b400.EndsWith('x265-HDSource')) $r.b400

# It has to really fit - measured independently, not taking the cell's own arithmetic on trust.
Check 'the fitted text really fits 400' ($r.w400 -le 400) ('{0:F1} px' -f $r.w400)
Check 'the fitted text really fits 700' ($r.w700 -le 700) ('{0:F1} px' -f $r.w700)

# And it hangs on the width, not on a fixed number of characters.
Check 'wider shows MORE of the front' ($r.b700.Length -gt $r.b400.Length) (
    '{0} vs {1} characters' -f $r.b700.Length, $r.b400.Length)
Check 'wider is still a suffix' (
    $r.long.EndsWith($r.b700.Substring(1), [StringComparison]::Ordinal)) $r.b700
Check 'narrowing back gives the same again' ($r.b400b -eq $r.b400) $r.b400b

# And the sample itself: were the text short enough, everything above would look the same.
Check 'the sample really is too long' ($r.b400.Length -lt $r.long.Length) (
    '{0} of {1} characters' -f $r.b400.Length, $r.long.Length)

# Where the surviving characters are PUT, which no string comparison above can see. The second
# line is the control and it is not optional: the first would pass just as happily against a
# measurement that always returns zero, and then this whole section would be decoration.
Check 'the end of the path stands still while the edge moves' ($r.travelDefault -le 1) (
    '{0:F1} px of travel over 21 widths' -f $r.travelDefault)
Check 'and left-aligned it demonstrably would not' ($r.travelLeft -gt 1) (
    'only {0:F1} px of travel - the measurement cannot tell the two apart' -f $r.travelLeft)

''
'  400 px : {0}' -f $r.b400
'  700 px : {0}' -f $r.b700
'  {0} px : {1}' -f $r.wide, $r.bWide
'  image  : {0}' -f $png
''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
