#Requires -Version 7.0
<#
    The zoom transform must stay WRITABLE after tooltips have been shown, and tooltips must
    still scale with it.

    Both halves matter and they pull against each other. A tooltip lives in its own popup
    window, so it is not a visual child of the zoomed content and stays at 100 % unless it is
    given the window's transform. Handing that transform to an implicit Style did scale them -
    and froze it: a Style seals on first use and seals FREEZES its setter values, so the first
    tooltip turned the shared ScaleTransform read-only and the next Ctrl+MouseWheel died with
    "Cannot set a property ... because it is in a read-only state". It took three zooms and a
    crash report to find, because until a tooltip is shown nothing is sealed.

    So this checks the trap, not just the feature: frozen or not, and the size on screen.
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
if (-not (Test-Path -LiteralPath $dll)) { throw "not built: $dll" }

$stateFile = Join-Path $root 'Jellyfin-Lint-WpfState.json'
$tmp = Join-Path $root 'tmp'
if (-not (Test-Path -LiteralPath $tmp)) { $null = New-Item -ItemType Directory -Path $tmp }
$backup = Join-Path $tmp 'WpfState.freeze-backup.json'
$hadState = Test-Path -LiteralPath $stateFile
if ($hadState) { Copy-Item -LiteralPath $stateFile -Destination $backup -Force }

$sb = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll

    function Pump($w)
    {
        $f = [System.Windows.Threading.DispatcherFrame]::new()
        $null = $w.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Background,
            [action]{ $f.Continue = $false })
        [System.Windows.Threading.Dispatcher]::PushFrame($f)
    }

    $session = [JfLint.Session]::Open('en')
    $window = [JfLint.Ui.MainWindow]::new($session)
    # The four expensive checks are not what this probe is about - measured, they are
    # 72 % of a sweep's scan time. Their tabs are still built and still empty; a tab
    # that never ran is left out of the history rather than written as a zero.
    $window.SkipSlowScans = $true
    $window.MaySaveState = $false
    $window.Left = -10000; $window.Top = -10000
    $window.Show()
    Pump $window; $window.UpdateLayout()

    $zoom = $window.FindName('Zoom')
    $out = [System.Collections.Generic.List[object]]::new()

    function Show-Tip($window, $scale, $zoom)
    {
        $zoom.ScaleX = $scale; $zoom.ScaleY = $scale
        $window.UpdateLayout(); Pump $window

        $tip = [System.Windows.Controls.ToolTip]::new()
        $tip.Content = 'a tooltip wide enough to measure'
        $tip.PlacementTarget = $window
        $tip.IsOpen = $true
        Pump $window

        # On SCREEN, after the transform. ActualWidth is the size BEFORE it and reports the
        # same number at every zoom - which is how this was once declared broken when it was
        # working.
        $a = $tip.PointToScreen([System.Windows.Point]::new(0, 0))
        $b = $tip.PointToScreen([System.Windows.Point]::new($tip.ActualWidth, $tip.ActualHeight))
        $tip.IsOpen = $false
        Pump $window
        [pscustomobject]@{
            Zoom     = $scale
            TipPx    = '{0} x {1}' -f [math]::Round($b.X - $a.X), [math]::Round($b.Y - $a.Y)
            HasZoom  = [object]::ReferenceEquals($tip.LayoutTransform, $zoom)
            IsFrozen = $zoom.IsFrozen
        }
    }

    $out.Add((Show-Tip $window 1.0 $zoom))
    $out.Add((Show-Tip $window 1.4 $zoom))

    # And the thing the user actually did: write to it after a tooltip has been shown.
    $wrote = $false
    $why = ''
    try { $zoom.ScaleX = 1.2; $zoom.ScaleY = 1.2; $wrote = $true }
    catch { $why = ($_.Exception.Message -split "`r?`n")[0] }

    $window.Close()
    [pscustomobject]@{ Tips = $out.ToArray(); CouldWrite = $wrote; Why = $why }
}

try
{
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $null = $ps.AddScript($sb.ToString()).AddArgument($dll)
    $r = @($ps.Invoke())[0]
    foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
    $ps.Dispose(); $rs.Close()
}
finally
{
    if ($hadState) { Copy-Item -LiteralPath $backup -Destination $stateFile -Force }
}

if (-not $r) { throw 'the probe returned nothing' }
@($r.Tips) | Format-Table -AutoSize

$one = @($r.Tips)[0]
$two = @($r.Tips)[1]
'  tooltip carries the window transform : {0}' -f $(if ($one.HasZoom -and $two.HasZoom) { 'OK' } else { '!! NO' })
'  and it grows with the zoom           : {0}  ({1} -> {2})' -f `
    $(if ($one.TipPx -ne $two.TipPx) { 'OK' } else { '!! SAME SIZE' }), $one.TipPx, $two.TipPx
'  transform still writable afterwards  : {0}{1}' -f `
    $(if ($r.CouldWrite) { 'OK' } else { '!! FROZEN' }), $(if ($r.Why) { '  - ' + $r.Why } else { '' })
