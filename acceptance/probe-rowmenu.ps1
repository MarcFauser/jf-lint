#Requires -Version 7.0
<#
    Does every findings grid have the row menu, and does each menu carry the window's OWN
    zoom transform?

    Both are the failure modes this feature actually has. A grid without a menu is silent -
    the tab just has no right-click - and a menu with its own transform stays at 100 % beside
    content scaled to 140 %, which is how the PowerShell version's menus started out. Neither
    shows up in a build and neither shows up in a screenshot.

    Structural, on purpose: it asks whether the object graph is right, which is what breaks.
    Whether the menu LOOKS right is a different question and a screenshot answers it.

    NOTE it backs up Jellyfin-Lint-WpfState.json and puts it back. Closing the window SAVES
    that file - zoom, column widths, splitter ratio - and this window is an offscreen one at
    the default size that nobody arranged. Measured the hard way: a probe that set the zoom
    to measure something left the user's window at 250 % afterwards.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'csharp\JfLint\bin\Debug\net10.0-windows\jf-lint.dll'
if (-not (Test-Path -LiteralPath $dll)) { throw "not built: $dll" }

$stateFile = Join-Path $root 'Jellyfin-Lint-WpfState.json'
$tmpDir = Join-Path $root 'tmp'
if (-not (Test-Path -LiteralPath $tmpDir)) { $null = New-Item -ItemType Directory -Path $tmpDir }
$stateBackup = Join-Path $tmpDir 'WpfState.probe-backup.json'
$hadState = Test-Path -LiteralPath $stateFile
if ($hadState) { Copy-Item -LiteralPath $stateFile -Destination $stateBackup -Force }

# WPF needs STA, and pwsh's own apartment is not reliably that.
$sb = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

    Add-Type -Path $dll
    $session = [JfLint.Session]::Open('en')
    $window = [JfLint.Ui.MainWindow]::new($session)

    # Far off the desktop: a window that was never shown has no visual tree, and FindName on
    # a grid that does not exist yet answers null for the wrong reason.
    $window.Left = -10000
    $window.Top = -10000
    $window.Show()

    # Wait for the scans. Without this the grids are empty, nothing can be selected, and the
    # enable check below comes out "both disabled" on every tab - which looks like agreement
    # and measures nothing.
    $script:done = $false
    $window.add_AllScansFinished({ $script:done = $true })
    $deadline = [datetime]::UtcNow.AddMinutes(4)
    while (-not $script:done -and [datetime]::UtcNow -lt $deadline)
    {
        $frame = [System.Windows.Threading.DispatcherFrame]::new()
        $null = $window.Dispatcher.BeginInvoke(
            [System.Windows.Threading.DispatcherPriority]::Background,
            [action]{ $frame.Continue = $false })
        [System.Windows.Threading.Dispatcher]::PushFrame($frame)
        Start-Sleep -Milliseconds 50
    }
    if (-not $script:done) { throw 'the scans did not finish inside four minutes' }

    $zoom = $window.FindName('Zoom')

    # NOT FindName: that only resolves names registered by the XAML parser, and these grids
    # are built in code. It answered null for every tab and the run reported "0 without a
    # menu" - a measurement that cannot find anything reporting success.
    function Find-Grid($element)
    {
        if ($element -is [System.Windows.Controls.DataGrid]) { return $element }
        $n = [System.Windows.Media.VisualTreeHelper]::GetChildrenCount($element)
        for ($i = 0; $i -lt $n; $i++)
        {
            $hit = Find-Grid ([System.Windows.Media.VisualTreeHelper]::GetChild($element, $i))
            if ($hit) { return $hit }
        }
        return $null
    }

    $tabs = $window.FindName('Tabs_Main')
    $out = [System.Collections.Generic.List[object]]::new()
    for ($t = 0; $t -lt $tabs.Items.Count; $t++)
    {
        $key = [JfLint.Ui.MainWindow]::TabKeys[$t]

        # A TabControl realizes only the SELECTED tab's content, and it hosts it in its own
        # content presenter rather than under the TabItem - searching the TabItem finds
        # nothing at all, which is what the first version of this did.
        $tabs.SelectedIndex = $t
        $window.UpdateLayout()
        $grid = Find-Grid $tabs
        # ...and prove it is the right one. The grids are named in code, so a stale grid from
        # the previous tab would otherwise be counted as this tab's.
        if ($grid -and $grid.Name -ne ('Grid_' + $key)) { $grid = $null }
        $menu = if ($grid) { $grid.ContextMenu } else { $null }
        $out.Add([pscustomobject]@{
            Tab       = $key
            HasGrid   = [bool]$grid
            HasMenu   = [bool]$menu
            Items     = if ($menu) { @($menu.Items | Where-Object { $_ -is [System.Windows.Controls.MenuItem] }).Count } else { 0 }
            Labels    = if ($menu) { (@($menu.Items | Where-Object { $_ -is [System.Windows.Controls.MenuItem] } | ForEach-Object { $_.Header }) -join ' / ') } else { '' }
            # Reference equality, not "has a transform": a COPY would scale correctly today
            # and stop following the moment the zoom changes.
            SameZoom  = if ($menu) { [object]::ReferenceEquals($menu.LayoutTransform, $zoom) } else { $false }
        })
    }

    # And whether the entries grey out where they can do nothing. Opening the menu is what
    # runs that logic, so the menu is actually opened - on a tab whose rows CAN be removed and
    # on one whose rows cannot, because "always enabled" and "correct" look the same on one
    # sample.
    $enabled = [System.Collections.Generic.List[object]]::new()
    foreach ($case in @(@{ Tab = 'Stale'; Expect = 'enabled' }, @{ Tab = 'Missing'; Expect = 'disabled' }))
    {
        $t = [array]::IndexOf([JfLint.Ui.MainWindow]::TabKeys, $case.Tab)
        $tabs.SelectedIndex = $t
        $window.UpdateLayout()
        $grid = Find-Grid $tabs
        $row = if ($grid.Items.Count -gt 0) { @($grid.Items | Where-Object { -not $_.IsPlaceholder })[0] } else { $null }
        if ($row) { $grid.SelectedItem = $row }
        $window.UpdateLayout()

        $grid.ContextMenu.IsOpen = $true
        $window.UpdateLayout()
        $items = @($grid.ContextMenu.Items | Where-Object { $_ -is [System.Windows.Controls.MenuItem] })
        $enabled.Add([pscustomobject]@{
            Tab      = $case.Tab
            Rows     = $grid.Items.Count
            Picked   = [bool]$row
            CopyDiag = $items[0].IsEnabled
            Remove   = $items[1].IsEnabled
            Expect   = $case.Expect
        })
        $grid.ContextMenu.IsOpen = $false
    }

    $window.Close()
    [pscustomobject]@{ Menus = $out.ToArray(); Enabled = $enabled.ToArray() }
}

try
{
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'
    $rs.ThreadOptions = 'ReuseThread'
    $rs.Open()
    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    $null = $ps.AddScript($sb.ToString()).AddArgument($dll)
    $result = @($ps.Invoke())[0]
    foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
    $ps.Dispose()
    $rs.Close()
}
finally
{
    # The window saved its own state on close, over the user's. Put it back whatever happened.
    if ($hadState) { Copy-Item -LiteralPath $stateBackup -Destination $stateFile -Force }
    elseif (Test-Path -LiteralPath $stateFile) { Remove-Item -LiteralPath $stateFile -Force }
}

if (-not $result) { throw 'the probe returned nothing' }
$rows = @($result.Menus)
$rows | Format-Table Tab, HasGrid, HasMenu, Items, SameZoom, Labels -AutoSize
'  --- do the entries grey out? ---'
@($result.Enabled) | Format-Table Tab, Rows, Picked, CopyDiag, Remove, Expect -AutoSize

# The positive control: if no grid was found at all, nothing below means anything. The first
# version of this script reported "0 tabs without a menu" while finding zero grids.
$found = @($rows | Where-Object { $_.HasGrid })
if ($found.Count -eq 0) { throw 'no grid found on any tab - the probe is broken, not the window' }

$findings = @($rows | Where-Object { $_.Tab -ne 'AppLog' })
$noMenu = @($findings | Where-Object { -not $_.HasMenu })
$noZoom = @($findings | Where-Object { $_.HasMenu -and -not $_.SameZoom })
'  findings tabs      : {0}' -f $findings.Count
'  without a menu     : {0}{1}' -f $noMenu.Count, $(if ($noMenu.Count) { '  !! ' + ($noMenu.Tab -join ', ') } else { '  OK' })
'  not the same zoom  : {0}{1}' -f $noZoom.Count, $(if ($noZoom.Count) { '  !! ' + ($noZoom.Tab -join ', ') } else { '  OK' })
