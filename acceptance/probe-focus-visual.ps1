#Requires -Version 7.0
<#
    Does the white marching-ants ring appear on a focused action button, and does it march?

    No foreground fight: the focus is set directly. Whether IsKeyboardFocused turns true that
    way is the first thing measured - if it does not, everything after it says nothing, and
    the probe says so instead of showing a ringless button and calling it a failure.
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
$backup = Join-Path $tmp 'WpfState.focus-backup.json'
$hadState = Test-Path -LiteralPath $stateFile
if ($hadState) { Copy-Item -LiteralPath $stateFile -Destination $backup -Force }

$sb = {
    param($dll, $tmp)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll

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

    function Find-Button($el, $needle)
    {
        if ($el -is [System.Windows.Controls.Button] -and "$($el.Content)" -like $needle) { return $el }
        for ($i = 0; $i -lt [System.Windows.Media.VisualTreeHelper]::GetChildrenCount($el); $i++)
        {
            $hit = Find-Button ([System.Windows.Media.VisualTreeHelper]::GetChild($el, $i)) $needle
            if ($hit) { return $hit }
        }
        return $null
    }

    $session = [JfLint.Session]::Open('en')
    $window = [JfLint.Ui.MainWindow]::new($session)
    # The four expensive checks are not what this probe is about - measured, they are
    # 72 % of a sweep's scan time. Their tabs are still built and still empty; a tab
    # that never ran is left out of the history rather than written as a zero.
    $window.SkipSlowScans = $true
    $window.MaySaveState = $false
    $window.Left = -10000; $window.Top = -10000
    $window.Width = 1100; $window.Height = 750
    $window.Show()
    $script:done = $false
    $window.add_AllScansFinished({ $script:done = $true })
    $deadline = [datetime]::UtcNow.AddMinutes(5)
    while (-not $script:done -and [datetime]::UtcNow -lt $deadline) { Pump $window 50 }

    # Zoom back to 1: at 1.4 the lower pane can sit outside the window, and a crop for an
    # element that is not on screen is what threw here the first time.
    $window.FindName('Zoom').ScaleX = 1
    $window.FindName('Zoom').ScaleY = 1
    $tabs = $window.FindName('Tabs_Main')
    $tabs.SelectedIndex = [array]::IndexOf([JfLint.Ui.MainWindow]::TabKeys, 'Mismatch')
    $window.UpdateLayout(); Pump $window 400

    # WPF draws a focus visual only once the user has navigated BY KEYBOARD - a programmatic
    # Focus() leaves that flag off, so the adorner is simply not there to render. The flag is
    # internal; the probe sets it, which is the only way to photograph the thing without
    # winning a fight with the foreground window.
    $flag = [System.Windows.Input.KeyboardNavigation].GetProperty('AlwaysShowFocusVisual',
        [System.Reflection.BindingFlags]::Static -bor [System.Reflection.BindingFlags]::NonPublic)
    if (-not $flag) { $window.Close(); throw 'no AlwaysShowFocusVisual - cannot make focus visuals appear' }
    $flag.SetValue($null, $true)

    $button = Find-Button $tabs '*Mark as OK*'
    if (-not $button) { $window.Close(); throw 'no mark button - the probe is broken' }

    # The WHOLE window, not the button: a focus visual lives in the adorner layer, and
    # rendering the button alone leaves adorners out - the first attempt measured zero white
    # pixels and would have reported a missing ring that was there all along.
    function Shot($el, $name)
    {
        $tl = $el.TranslatePoint([System.Windows.Point]::new(-3, -3), $window)
        $w = [int](($el.ActualWidth + 6) * 3); $h = [int](($el.ActualHeight + 6) * 3)
        $rtb = [System.Windows.Media.Imaging.RenderTargetBitmap]::new(
            [int]($window.ActualWidth * 3), [int]($window.ActualHeight * 3), 288, 288,
            [System.Windows.Media.PixelFormats]::Pbgra32)
        $rtb.Render($window)
        $x = [math]::Max(0, [int]($tl.X * 3)); $y = [math]::Max(0, [int]($tl.Y * 3))
        $w = [math]::Min($w, $rtb.PixelWidth - $x); $h = [math]::Min($h, $rtb.PixelHeight - $y)
        if ($w -le 0 -or $h -le 0) { throw ('the element is not on screen: {0},{1}' -f $tl.X, $tl.Y) }
        $crop = [System.Windows.Media.Imaging.CroppedBitmap]::new($rtb,
            [System.Windows.Int32Rect]::new($x, $y, $w, $h))
        $enc = [System.Windows.Media.Imaging.PngBitmapEncoder]::new()
        $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($crop))
        $fs = [System.IO.File]::Create((Join-Path $tmp $name)); $enc.Save($fs); $fs.Dispose()
    }

    $out = [ordered]@{}
    $out.BeforeFocus = $button.IsKeyboardFocused
    Shot $button 'ring-off.png'

    $null = $button.Focus()
    Pump $window 300
    $out.AfterFocus = $button.IsKeyboardFocused
    Shot $button 'ring-on-1.png'
    Pump $window 250
    Shot $button 'ring-on-2.png'

    # And the toolbar, which is where the focus goes after the lower list: is anything to be
    # seen there at all? It keeps the system focus visual, so this asks whether that shows.
    $tb = $window.FindName('Toolbar_Main')
    $first = @($tb.Items | Where-Object { $_ -is [System.Windows.Controls.Button] })[0]
    Shot $first 'tool-off.png'
    $null = $first.Focus()
    Pump $window 300
    $out.ToolbarFocused = $first.IsKeyboardFocused
    Shot $first 'tool-on.png'

    $window.Close()
    [pscustomobject]$out
}

try
{
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $null = $ps.AddScript($sb.ToString()).AddArgument($dll).AddArgument($tmp)
    $r = @($ps.Invoke())[-1]
    foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
    $ps.Dispose(); $rs.Close()
}
finally
{
    if ($hadState) { Copy-Item -LiteralPath $backup -Destination $stateFile -Force }
}

$r | Format-List
if (-not $r.AfterFocus)
{
    '  !! IsKeyboardFocused stayed false - the pictures below say nothing about the ring'
}

Add-Type -AssemblyName PresentationCore, WindowsBase
function Pixels($name)
{
    $b = [System.Windows.Media.Imaging.BitmapImage]::new([uri](Join-Path $tmp $name))
    $c = [System.Windows.Media.Imaging.FormatConvertedBitmap]::new($b, [System.Windows.Media.PixelFormats]::Bgra32, $null, 0)
    $stride = $c.PixelWidth * 4
    $buf = [byte[]]::new($stride * $c.PixelHeight)
    $c.CopyPixels($buf, $stride, 0)
    return $buf
}
function Differs($a, $b)
{
    if ($a.Length -ne $b.Length) { return -1 }
    $n = 0
    for ($i = 0; $i -lt $a.Length; $i += 4) { if ($a[$i] -ne $b[$i] -or $a[$i+1] -ne $b[$i+1] -or $a[$i+2] -ne $b[$i+2]) { $n++ } }
    return $n
}

# Counting one colour was the wrong measure - the crop includes the page behind the button,
# which is white, so "white pixels" counted the background. Comparing the PICTURES says what
# was asked: does focus change anything, and does it keep changing.
foreach ($pair in @(@('ring-off','ring-on-1','action button: focus draws something'),
                    @('ring-on-1','ring-on-2','action button: and it moves'),
                    @('tool-off','tool-on','toolbar: focus draws something')))
{
    $d = Differs (Pixels ($pair[0] + '.png')) (Pixels ($pair[1] + '.png'))
    '  {0,-38}: {1} Pixel anders  {2}' -f $pair[2], $d, $(if ($d -gt 50) { 'OK' } else { '!! zu wenig' })
}