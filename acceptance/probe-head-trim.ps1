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

$root = [System.IO.Path]::GetDirectoryName($PSScriptRoot)
$dll = @(Get-ChildItem -LiteralPath $root -Recurse -Filter 'jf-lint.dll' -File |
    Where-Object { $_.FullName -notmatch '\\obj\\' } |
    Sort-Object LastWriteTime -Descending)

if ($dll.Count -eq 0) { '  FAILED  no jf-lint.dll - build first'; exit 1 }

$sb = {
    param($dllPath, $png)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dllPath

    # Platzhalter statt echter Namen - dieses Repo soll veroeffentlicht werden koennen.
    $lang = '/_jellyfin.example/library-mnt/nas-example/Disk 1 - 18 TB/Movies/1080p/3.Engel.fuer.Charlie.2019.German.DTS.DL.1080p.BluRay.x265-HDSource'
    $kurz = '/Movies/Up.2009'

    $zelle = [JfLint.Ui.HeadTrimText]::new()
    $zelle.FontSize = 12
    $zelle.FullText = $lang

    $rahmen = [System.Windows.Controls.Border]::new()
    $rahmen.HorizontalAlignment = 'Left'
    $rahmen.Background = [System.Windows.Media.Brushes]::White
    $rahmen.BorderBrush = [System.Windows.Media.Brushes]::LightGray
    $rahmen.BorderThickness = [System.Windows.Thickness]::new(1)
    $rahmen.Child = $zelle

    $stapel = [System.Windows.Controls.StackPanel]::new()
    $stapel.Background = [System.Windows.Media.Brushes]::White
    $stapel.Margin = [System.Windows.Thickness]::new(8)
    $null = $stapel.Children.Add($rahmen)   # gibt den Index zurueck und wuerde sonst mit ausgegeben

    $w = [System.Windows.Window]::new()
    $w.Content = $stapel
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
    function Breite([string]$s)
    {
        $ft = [System.Windows.Media.FormattedText]::new(
            $s, [System.Globalization.CultureInfo]::CurrentUICulture,
            [System.Windows.FlowDirection]::LeftToRight,
            [System.Windows.Media.Typeface]::new(
                $zelle.FontFamily, $zelle.FontStyle, $zelle.FontWeight, $zelle.FontStretch),
            $zelle.FontSize, [System.Windows.Media.Brushes]::Black,
            [System.Windows.Media.VisualTreeHelper]::GetDpi($zelle).PixelsPerDip)
        return $ft.WidthIncludingTrailingWhitespace
    }

    function Bei([double]$breite)
    {
        $rahmen.Width = $breite
        Layout
        return $zelle.Text
    }

    # Die weite Breite wird GEMESSEN, nicht geraten. Eine feste Zahl waere eine stille
    # Abhaengigkeit vom Beispieltext: wird der einmal laenger, kuerzt die Kontrolle doch, und
    # "ein Text der passt bleibt unberuehrt" liefe gegen einen Text, der gar nicht passt.
    $weit = [math]::Ceiling((Breite $lang) + 20)

    $ergebnis = [ordered]@{}
    $ergebnis['lang'] = $lang
    $ergebnis['kurz'] = $kurz
    $ergebnis['weit'] = $weit
    $ergebnis['b400'] = Bei 400
    $ergebnis['b700'] = Bei 700
    $ergebnis['b400b'] = Bei 400          # zurueck: dieselbe Breite muss dasselbe ergeben
    $ergebnis['bWeit'] = Bei $weit        # breiter als der Text -> darf NICHT kuerzen
    $ergebnis['w400'] = Breite $ergebnis['b400']
    $ergebnis['w700'] = Breite $ergebnis['b700']

    # Ein Zeilencontainer wird wiederverwendet: neuer Wert, unveraenderte Breite.
    $null = Bei 400
    $zelle.FullText = $kurz
    Layout
    $ergebnis['recycelt'] = $zelle.Text

    # Das Bild zeigt alle drei Breiten untereinander - eine allein saehe bei jeder
    # Kuerzungsart gleich aus, und die Frage ist ja gerade, ob es der Spalte folgt.
    $stapel.Children.Clear()
    foreach ($breite in 400, 700, $weit)
    {
        $kopf = [System.Windows.Controls.TextBlock]::new()
        $kopf.Text = "$breite px"
        $kopf.FontSize = 10
        $kopf.Foreground = [System.Windows.Media.Brushes]::Gray
        $kopf.Margin = [System.Windows.Thickness]::new(0, 6, 0, 2)
        $null = $stapel.Children.Add($kopf)

        $z = [JfLint.Ui.HeadTrimText]::new()
        $z.FontSize = 12
        $z.FullText = $lang

        $b = [System.Windows.Controls.Border]::new()
        $b.HorizontalAlignment = 'Left'
        $b.Width = $breite
        $b.Background = [System.Windows.Media.Brushes]::White
        $b.BorderBrush = [System.Windows.Media.Brushes]::LightGray
        $b.BorderThickness = [System.Windows.Thickness]::new(1)
        $b.Child = $z
        $null = $stapel.Children.Add($b)
    }

    Layout

    $scale = 2
    $rtb = [System.Windows.Media.Imaging.RenderTargetBitmap]::new(
        [int](($stapel.ActualWidth + 8) * $scale), [int](($stapel.ActualHeight + 8) * $scale),
        96 * $scale, 96 * $scale, [System.Windows.Media.PixelFormats]::Pbgra32)
    $rtb.Render($stapel)
    $enc = [System.Windows.Media.Imaging.PngBitmapEncoder]::new()
    $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($rtb))
    $fs = [System.IO.File]::Create($png)
    $enc.Save($fs)
    $fs.Close()

    $w.Close()
    return [pscustomobject]$ergebnis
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

# DIE KONTROLLE ZUERST. Ohne sie besteht auch eine Zelle, die immer kuerzt.
Check 'a text that fits is left alone' ($r.bWeit -eq $r.lang) $r.bWeit
Check 'a short value is left alone'    ($r.recycelt -eq $r.kurz) $r.recycelt

Check 'too long: the ellipsis is in FRONT' ($r.b400.StartsWith($dots)) $r.b400
Check 'too long: the END survives' (
    $r.lang.EndsWith($r.b400.Substring(1), [StringComparison]::Ordinal)) $r.b400
Check 'and the last folder is readable' ($r.b400.EndsWith('x265-HDSource')) $r.b400

# Es muss wirklich passen - unabhaengig nachgemessen, nicht die Rechnung der Zelle geglaubt.
Check 'the fitted text really fits 400' ($r.w400 -le 400) ('{0:F1} px' -f $r.w400)
Check 'the fitted text really fits 700' ($r.w700 -le 700) ('{0:F1} px' -f $r.w700)

# Und es haengt an der Breite, nicht an einer festen Zahl von Zeichen.
Check 'wider shows MORE of the front' ($r.b700.Length -gt $r.b400.Length) (
    '{0} vs {1} Zeichen' -f $r.b700.Length, $r.b400.Length)
Check 'wider is still a suffix' (
    $r.lang.EndsWith($r.b700.Substring(1), [StringComparison]::Ordinal)) $r.b700
Check 'narrowing back gives the same again' ($r.b400b -eq $r.b400) $r.b400b

# Und die Probe selbst: waere der Text kurz genug, saehe alles oben gleich aus.
Check 'the sample really is too long' ($r.b400.Length -lt $r.lang.Length) (
    '{0} von {1} Zeichen' -f $r.b400.Length, $r.lang.Length)

''
'  400 px : {0}' -f $r.b400
'  700 px : {0}' -f $r.b700
'  {0} px : {1}' -f $r.weit, $r.bWeit
'  Bild   : {0}' -f $png
''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
