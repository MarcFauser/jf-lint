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
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'

# Refuse to test a stale build, and - the one that bites here - a config cache older than it.
# Session.Open would then compile the .csx with Roslyn inside a PowerShell that already holds a
# different Microsoft.CodeAnalysis, and die with a version message that names neither.
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll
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
    # Childless as well as Stale for the "enabled" side. Stale was the only one, and once its
    # two findings were fixed the tab held nothing but placeholders - the case then picked no
    # row, tested nothing, and still printed a line that read like a result. A second tab of
    # the same kind keeps the coverage when one of them is clean, which is the normal state
    # to be working towards.
    foreach ($case in @(@{ Tab = 'Stale'; Expect = 'enabled' },
                        @{ Tab = 'Childless'; Expect = 'enabled' },
                        @{ Tab = 'Missing'; Expect = 'disabled' }))
    {
        $t = [array]::IndexOf([JfLint.Ui.MainWindow]::TabKeys, $case.Tab)
        $tabs.SelectedIndex = $t
        $window.UpdateLayout()
        $grid = Find-Grid $tabs
        # Select-Object -First 1, not [0]: the guard counts ALL items and the index is taken
        # from the FILTERED ones, so a tab holding nothing but placeholders passes the guard
        # and then indexes an empty array - which under StrictMode is an error, not $null.
        # The stale tab reached that state once its two findings were fixed.
        $row = $grid.Items | Where-Object { -not $_.IsPlaceholder } | Select-Object -First 1
        if ($row) { $grid.SelectedItem = $row }
        $window.UpdateLayout()

        $grid.ContextMenu.IsOpen = $true
        $window.UpdateLayout()
        # By key, not by position: "Copy rows" became the first entry on 2026-09-18, and from
        # then on [1] was "Copy diagnosis" - rightly enabled on a missing episode, so it read
        # as a removal that is enabled where it must not be.
        $entry = @{}
        foreach ($item in $grid.ContextMenu.Items)
        {
            if ($item -is [System.Windows.Controls.MenuItem]) { $entry[$item.Tag.Key] = $item }
        }
        $enabled.Add([pscustomobject]@{
            Tab      = $case.Tab
            Rows     = $grid.Items.Count
            Picked   = [bool]$row
            CopyDiag = $entry['CopyDiag'].IsEnabled
            Remove   = $entry['Remove'].IsEnabled
            Expect   = $case.Expect
        })
        $grid.ContextMenu.IsOpen = $false
    }

    # Tab must leave the grid. A DataGrid claims the key for cell navigation, so without a
    # handler it walks down the rows and the keyboard never reaches the next control. Raised
    # rather than typed: an offscreen window takes no keyboard focus, so a real key press
    # would prove nothing here. What can be measured is that the handler runs and claims it.
    $tabs.SelectedIndex = [array]::IndexOf([JfLint.Ui.MainWindow]::TabKeys, 'Missing')
    $window.UpdateLayout()
    $grid = Find-Grid $tabs
    $keyboard = [System.Windows.Input.Keyboard]::PrimaryDevice
    $source = [System.Windows.PresentationSource]::FromVisual($window)
    $args_ = [System.Windows.Input.KeyEventArgs]::new($keyboard, $source, 0, [System.Windows.Input.Key]::Tab)
    $args_.RoutedEvent = [System.Windows.Input.Keyboard]::PreviewKeyDownEvent
    $grid.RaiseEvent($args_)
    $tabLeaves = $args_.Handled

    # Everything: season on a MISSING episode. There is no folder on such a row - the file is
    # what is absent - and the button was disabled because of it, on the one tab where
    # searching the disk matters most: the episode may be there and simply not in the library.
    $row = @($grid.Items | Where-Object { -not $_.IsPlaceholder })[0]
    $grid.SelectedItem = $row
    $window.UpdateLayout()
    $seasonTerm = [JfLint.Ui.RowFacts]::SeasonName($row)

    # The app log: its header is written in three parts and its own filter has to work. Both
    # were broken by the same root - the tab was built by a path of its own instead of the
    # common one.
    $tabs.SelectedIndex = [array]::IndexOf([JfLint.Ui.MainWindow]::TabKeys, 'AppLog')
    $window.UpdateLayout()
    $logGrid = Find-Grid $tabs
    $logRowsBefore = $logGrid.Items.Count
    $logHeader = $tabs.Items[$tabs.SelectedIndex].Header
    $logHeaderText = if ($logHeader -is [System.Windows.Controls.TextBlock])
    {
        ($logHeader.Inlines | ForEach-Object { $_.Text }) -join ''
    }
    else { [string]$logHeader }

    $logBox = $null
    $stack = [System.Collections.Stack]::new(); $stack.Push($window)
    while ($stack.Count -gt 0 -and -not $logBox)
    {
        $node = $stack.Pop()
        if ($node -is [System.Windows.Controls.TextBox] -and $node.Name -ne 'Search_Global') { $logBox = $node; break }
        for ($i = 0; $i -lt [System.Windows.Media.VisualTreeHelper]::GetChildrenCount($node); $i++)
        {
            $stack.Push([System.Windows.Media.VisualTreeHelper]::GetChild($node, $i))
        }
    }
    $logBox.Text = 'scan'
    $window.UpdateLayout()
    for ($i = 0; $i -lt 6; $i++)
    {
        $f = [System.Windows.Threading.DispatcherFrame]::new()
        $null = $window.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Background,
            [action]{ $f.Continue = $false })
        [System.Windows.Threading.Dispatcher]::PushFrame($f)
        Start-Sleep -Milliseconds 40
    }
    $logRowsAfter = $logGrid.Items.Count
    $logHeaderAfter = $tabs.Items[$tabs.SelectedIndex].Header
    $logHeaderAfterText = if ($logHeaderAfter -is [System.Windows.Controls.TextBlock])
    {
        ($logHeaderAfter.Inlines | ForEach-Object { $_.Text }) -join ''
    }
    else { [string]$logHeaderAfter }
    $logBox.Text = ''

    $window.Close()
    [pscustomobject]@{
        Menus      = $out.ToArray()
        Enabled    = $enabled.ToArray()
        TabLeaves  = $tabLeaves
        SeasonTerm = $seasonTerm
        LogHeader  = $logHeaderText
        LogHeader2 = $logHeaderAfterText
        LogBefore  = $logRowsBefore
        LogAfter   = $logRowsAfter
    }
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
    # Index AFTER the error stream is printed, not before. "@(...)[0]" on an empty result
    # throws "Index was outside the bounds of the array" and takes the next line with it -
    # so the one thing that says WHY the runspace produced nothing never got printed, and
    # the probe reported an index error for a session that had failed to open.
    $out = @($ps.Invoke())
    foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
    $result = if ($out.Count -gt 0) { $out[0] } else { $null }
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

# The table above was printed and never judged, so "Expect enabled" could sit next to a False
# and the probe still exited 0. Judged now, and a case that picked no row is called out rather
# than counted as a pass - it tested nothing.
$tested = 0
foreach ($case in @($result.Enabled))
{
    if (-not $case.Picked)
    {
        '  {0,-10} no real row - this case tested nothing' -f $case.Tab
        continue
    }

    $tested++
    $want = $case.Expect -eq 'enabled'
    '  {0,-10} Remove is {1,-8} expected {2,-8} {3}' -f $case.Tab, $case.Remove, $want,
        $(if ([bool]$case.Remove -eq $want) { 'OK' } else { '!! the entry does not follow the tab' })
}

# At least one of each side has to have been testable, or the comparison proves nothing.
$enabledTested = @($result.Enabled | Where-Object { $_.Picked -and $_.Expect -eq 'enabled' }).Count
$disabledTested = @($result.Enabled | Where-Object { $_.Picked -and $_.Expect -eq 'disabled' }).Count
'  both sides tested  : {0}' -f $(
    if ($enabledTested -gt 0 -and $disabledTested -gt 0) { 'OK' }
    else { '!! enabled {0}, disabled {1} - one side had no row to try' -f $enabledTested, $disabledTested })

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

''
'  --- the keyboard, the season search and the app log ---'
'  Tab is claimed by the grid handler : {0}' -f $(if ($result.TabLeaves) { 'OK' } else { '!! the grid keeps it' })
'  Everything term for a missing row  : {0}' -f $(if ($result.SeasonTerm) { '"' + $result.SeasonTerm + '"' } else { '!! none - the button stays dead' })
'  app log header                     : "{0}" -> "{1}"  {2}' -f $result.LogHeader, $result.LogHeader2,
    $(if ($result.LogHeader -match '\(\d+/\d+/\d+\)' -and $result.LogHeader2 -eq $result.LogHeader) { 'OK' } else { '!! not three counts, or overwritten' })
'  app log filter                     : {0} -> {1} row(s)  {2}' -f $result.LogBefore, $result.LogAfter,
    $(if ($result.LogBefore -gt 0 -and $result.LogAfter -gt 0 -and $result.LogAfter -lt $result.LogBefore) { 'OK' } else { '!! nothing filtered, or everything' })
