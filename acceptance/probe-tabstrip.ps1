#Requires -Version 7.0
<#
    The tab-strip toggle: does clicking it move the strip, does the choice reach the state
    file, and is it still there after a restart?

    The restart is the half that breaks quietly. A toggle that works and does not persist
    looks fine in every session and resets every morning, and nothing reports it.

    It also checks that flipping does not cost anything: the rows are bound, the columns
    carry restored widths and one tab has a second grid under a splitter, so a template
    rebuild that dropped any of those would be a real regression.

    NOTE it backs up Jellyfin-Lint-WpfState.json and restores it - the whole point is that
    this feature WRITES that file.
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
$backup = Join-Path $tmp 'WpfState.tabstrip-backup.json'
$hadState = Test-Path -LiteralPath $stateFile
if ($hadState) { Copy-Item -LiteralPath $stateFile -Destination $backup -Force }

# One window per pass, opened and closed, because a restart is exactly what is being tested.
$sb = {
    param($dll, $click)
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

    function Find-All($el, $type, $bag)
    {
        if ($type.IsInstanceOfType($el)) { $null = $bag.Add($el) }
        $n = [System.Windows.Media.VisualTreeHelper]::GetChildrenCount($el)
        for ($i = 0; $i -lt $n; $i++) { Find-All ([System.Windows.Media.VisualTreeHelper]::GetChild($el, $i)) $type $bag }
    }

    $session = [JfLint.Session]::Open('en')
    $window = [JfLint.Ui.MainWindow]::new($session)
    # The four expensive checks are not what this probe is about - measured, they are
    # 72 % of a sweep's scan time. Their tabs are still built and still empty; a tab
    # that never ran is left out of the history rather than written as a zero.
    $window.SkipSlowScans = $true
    $window.Left = -10000; $window.Top = -10000
    $window.Show()

    $script:done = $false
    $window.add_AllScansFinished({ $script:done = $true })
    $deadline = [datetime]::UtcNow.AddMinutes(4)
    while (-not $script:done -and [datetime]::UtcNow -lt $deadline) { Pump $window; Start-Sleep -Milliseconds 50 }
    if (-not $script:done) { throw 'the scans did not finish' }

    $tabs = $window.FindName('Tabs_Main')
    $zoom = $window.FindName('Zoom')
    $tabs.SelectedIndex = [array]::IndexOf([JfLint.Ui.MainWindow]::TabKeys, 'Mismatch')
    Pump $window; $window.UpdateLayout()

    function Snapshot($tabs, $zoom)
    {
        $grids = [System.Collections.ArrayList]::new()
        Find-All $tabs ([System.Windows.Controls.DataGrid]) $grids
        $upper = @($grids | Where-Object { $_.Name -eq 'Grid_Mismatch' })[0]
        $lower = @($grids | Where-Object { $_.Name -eq 'Grid_Mismatch_Ok' })[0]
        [pscustomobject]@{
            Placement  = [string]$tabs.TabStripPlacement
            UpperRows  = if ($upper) { $upper.Items.Count } else { -1 }
            LowerRows  = if ($lower) { $lower.Items.Count } else { -1 }
            FirstColPx = if ($upper) { [math]::Round($upper.Columns[0].ActualWidth) } else { -1 }
            MenuOk     = if ($upper -and $upper.ContextMenu)
            {
                             [object]::ReferenceEquals($upper.ContextMenu.LayoutTransform, $zoom)
            }
            else { $false }
        }
    }

    $before = Snapshot $tabs $zoom
    if ($click)
    {
        # Through the real button, not by setting the property: the point is the wiring.
        $buttons = [System.Collections.ArrayList]::new()
        Find-All $window ([System.Windows.Controls.Button]) $buttons
        $btn = @($buttons | Where-Object { $_.Tag -and $_.Tag.Key -eq 'TabStrip' })[0]
        if (-not $btn) { throw 'the tab-strip button is not in the toolbar' }
        $btn.RaiseEvent([System.Windows.RoutedEventArgs]::new(
            [System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        Pump $window; $window.UpdateLayout()
    }

    $after = Snapshot $tabs $zoom
    $window.Close()          # this is what writes the state file
    [pscustomobject]@{ Before = $before; After = $after }
}

function Invoke-Pass([bool]$click)
{
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $null = $ps.AddScript($sb.ToString()).AddArgument($dll).AddArgument($click)
    $r = @($ps.Invoke())[0]
    foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
    $ps.Dispose(); $rs.Close()
    if (-not $r) { throw 'the pass returned nothing' }
    return $r
}

function Get-Flag
{
    if (-not (Test-Path -LiteralPath $stateFile)) { return '(no file)' }
    $j = Get-Content -LiteralPath $stateFile -Raw | ConvertFrom-Json
    $p = $j.PSObject.Properties['TabsOnTheSide']
    if ($p) { return [string]$p.Value }
    return '(absent)'
}

try
{
    '  --- pass 1: click the button ---'
    $one = Invoke-Pass $true
    '  placement {0} -> {1}' -f $one.Before.Placement, $one.After.Placement
    '  rows      {0}/{1} -> {2}/{3}' -f $one.Before.UpperRows, $one.Before.LowerRows, $one.After.UpperRows, $one.After.LowerRows
    '  first col {0} px -> {1} px' -f $one.Before.FirstColPx, $one.After.FirstColPx
    '  state file now says TabsOnTheSide = {0}' -f (Get-Flag)

    '  --- pass 2: start again, change nothing ---'
    $two = Invoke-Pass $false
    '  placement on open: {0}' -f $two.Before.Placement

    '  --- pass 3: click it back ---'
    $three = Invoke-Pass $true
    '  placement {0} -> {1}' -f $three.Before.Placement, $three.After.Placement
    '  state file now says TabsOnTheSide = {0}' -f (Get-Flag)

    '  --- what should be true ---'
    '  the click moves the strip   : {0}' -f $(if ($one.Before.Placement -eq 'Top' -and $one.After.Placement -eq 'Left') { 'OK' } else { '!! NO' })
    '  nothing is lost by moving   : {0}' -f $(if ($one.After.UpperRows -eq $one.Before.UpperRows -and
                                                    $one.After.LowerRows -eq $one.Before.LowerRows -and
                                                    $one.After.FirstColPx -eq $one.Before.FirstColPx -and
                                                    $one.After.MenuOk) { 'OK' } else { '!! LOST SOMETHING' })
    '  it survives a restart       : {0}' -f $(if ($two.Before.Placement -eq 'Left') { 'OK' } else { '!! NO' })
    '  and it can be turned off    : {0}' -f $(if ($three.After.Placement -eq 'Top') { 'OK' } else { '!! NO' })
}
finally
{
    if ($hadState)
    {
        Copy-Item -LiteralPath $backup -Destination $stateFile -Force
        '  state restored, TabsOnTheSide = {0}' -f (Get-Flag)
    }
    elseif (Test-Path -LiteralPath $stateFile) { Remove-Item -LiteralPath $stateFile -Force }
}
