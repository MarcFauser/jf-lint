#Requires -Version 7.0
<#
    Does "Take back" name EVERY decision it would undo, or only the first twelve?

    The question was capped at twelve lines plus "... 71" since 2026-08-06, when the names were
    still joined into one string for a message box. The dialog has had a scrolling list since
    and grows with its window (3.1.4), so the cap only left the room empty and hid 71 of the 83
    Voyager decisions it was about to throw away. Seen 2026-09-27.

    Against the real window, offscreen, on the "More episodes than the catalogue has" tab:
    every open row of the upper grid is filed first, so the probe does not depend on what the
    list on disk happens to hold - it held nothing the day this was written, because the 83
    had just been taken back by hand. Then every row of the lower grid is selected and Take
    back is clicked with a Confirm that records the lines it was handed and answers NO.

    Filing rewrites Jellyfin-Lint-SurplusEpisodeOk.json, so the file is backed up first and put
    back byte for byte whatever happens; the last line says whether it came back identical.
    The window state file too, because closing the window saves it.

    Needs more than twelve rows on that tab, filed or open, or the cap cannot show.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net10.0-windows\jf-lint.dll'
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

$okFile = Join-Path $root 'Jellyfin-Lint-SurplusEpisodeOk.json'
$tmp = Join-Path $root 'tmp'
if (-not (Test-Path -LiteralPath $tmp)) { $null = New-Item -ItemType Directory -Path $tmp }
$backup = Join-Path $tmp 'SurplusEpisodeOk.probe-backup.json'
if (-not (Test-Path -LiteralPath $okFile)) { throw 'no surplus list on disk - the probe needs filed decisions' }
Copy-Item -LiteralPath $okFile -Destination $backup -Force

$stateFile = Join-Path $root 'Jellyfin-Lint-WpfState.json'
$stateBackup = Join-Path $tmp 'WpfState.probe-backup.json'
$hadState = Test-Path -LiteralPath $stateFile
if ($hadState) { Copy-Item -LiteralPath $stateFile -Destination $stateBackup -Force }

$sb = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll

    function Pump($window)
    {
        $frame = [System.Windows.Threading.DispatcherFrame]::new()
        $null = $window.Dispatcher.BeginInvoke(
            [System.Windows.Threading.DispatcherPriority]::Background, [action]{ $frame.Continue = $false })
        [System.Windows.Threading.Dispatcher]::PushFrame($frame)
    }

    function Find-Controls($element, $type, $bag)
    {
        if ($type.IsInstanceOfType($element)) { $null = $bag.Add($element) }
        $n = [System.Windows.Media.VisualTreeHelper]::GetChildrenCount($element)
        for ($i = 0; $i -lt $n; $i++)
        {
            Find-Controls ([System.Windows.Media.VisualTreeHelper]::GetChild($element, $i)) $type $bag
        }
    }

    function Wait-Scans($window, [int]$minutes)
    {
        $script:done = $false
        $deadline = [datetime]::UtcNow.AddMinutes($minutes)
        while (-not $script:done -and [datetime]::UtcNow -lt $deadline) { Pump $window; Start-Sleep -Milliseconds 50 }
        if (-not $script:done) { throw "the scans did not finish inside $minutes minutes" }
        Pump $window
        $window.UpdateLayout()
    }

    $session = [JfLint.Session]::Open('en')
    $window = [JfLint.Ui.MainWindow]::new($session)
    $window.SkipSlowScans = $true
    $window.Left = -10000
    $window.Top = -10000
    $window.add_AllScansFinished({ $script:done = $true })
    $window.Show()
    Wait-Scans $window 4

    # the surplus tab is a slow one, so it runs by itself through the tab's own Refresh
    $tabs = $window.FindName('Tabs_Main')
    $tabs.SelectedIndex = [array]::IndexOf([JfLint.Ui.MainWindow]::TabKeys, 'Surplus')
    Pump $window
    $window.UpdateLayout()
    $buttons = [System.Collections.ArrayList]::new()
    Find-Controls $window ([System.Windows.Controls.Button]) $buttons
    $refreshTab = @($buttons | Where-Object { $_.Tag -and $_.Tag.PSObject.Properties['Key'] -and $_.Tag.Key -eq 'RefreshTab' })[0]
    if (-not $refreshTab) { throw 'the Refresh tab button was not found' }
    $refreshTab.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
    Wait-Scans $window 4

    $grids = [System.Collections.ArrayList]::new()
    Find-Controls $tabs ([System.Windows.Controls.DataGrid]) $grids
    $upper = @($grids | Where-Object { $_.Name -eq 'Grid_Surplus' })[0]
    $lower = @($grids | Where-Object { $_.Name -eq 'Grid_Surplus_Ok' })[0]
    if (-not $upper -or -not $lower) { throw 'the surplus tab does not have two grids' }

    $inTab = [System.Collections.ArrayList]::new()
    Find-Controls $tabs ([System.Windows.Controls.Button]) $inTab
    $mark = @($inTab | Where-Object { "$($_.Content)" -eq 'Counted differently on purpose' })[0]
    $undo = @($inTab | Where-Object { "$($_.Content)" -like '*Take back*' })[0]
    if (-not $mark) { throw 'the mark button was not found' }
    if (-not $undo) { throw 'the Take back button was not found' }

    $report = [ordered]@{}

    # file every open row first, so the lower grid holds more than the cap
    $open = @($upper.Items | Where-Object { -not $_.IsPlaceholder })
    $report.UpperOpen = $open.Count
    if ($open.Count -gt 0)
    {
        $upper.SelectedItems.Clear()
        foreach ($row in $open) { $null = $upper.SelectedItems.Add($row) }
        Pump $window
        $mark.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        Pump $window
        $window.UpdateLayout()
    }

    $report.LowerBefore = @($lower.Items).Count
    $lower.SelectAll()
    Pump $window
    $report.Selected = $lower.SelectedItems.Count

    $script:asked = $null
    $window.Confirm = [Func[string, string, System.Collections.Generic.IReadOnlyList[string], bool]]{
        param($t, $q, $l)
        $script:asked = [pscustomobject]@{ Question = $q; Lines = @($l) }
        return $false
    }
    $undo.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
    Pump $window
    $window.UpdateLayout()

    $report.Asked = $null -ne $script:asked
    $report.Question = if ($script:asked) { $script:asked.Question } else { '' }
    $report.Lines = if ($script:asked) { $script:asked.Lines.Count } else { 0 }
    $report.EllipsisLines = if ($script:asked) { @($script:asked.Lines | Where-Object { $_ -like '... *' }).Count } else { 0 }
    $report.FirstLine = if ($script:asked -and $script:asked.Lines.Count -gt 0) { $script:asked.Lines[0] } else { '' }
    $report.LastLine = if ($script:asked -and $script:asked.Lines.Count -gt 0) { $script:asked.Lines[-1] } else { '' }
    $report.LowerAfter = @($lower.Items).Count

    $window.Close()
    [pscustomobject]$report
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
    $r = @($ps.Invoke())[0]
    foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
    $ps.Dispose()
    $rs.Close()
    if (-not $r) { throw 'the probe returned nothing' }

    '  upper grid {0} open row(s) filed first' -f $r.UpperOpen
    '  lower grid {0} row(s), selected {1}' -f $r.LowerBefore, $r.Selected
    '  question   "{0}"' -f $r.Question
    '  lines      {0}, of them "... n": {1}' -f $r.Lines, $r.EllipsisLines
    '  first      {0}' -f $r.FirstLine
    '  last       {0}' -f $r.LastLine
    '  --- what should be true ---'
    $applies = $r.Selected -gt 12
    '  applies (more than 12 selected)    : {0}' -f $(if ($applies) { 'yes' } else { 'NO - twelve or fewer, the cap cannot show' })
    '  every selected entry is named      : {0}' -f $(if ($applies -and $r.Asked -and $r.Lines -eq $r.Selected -and $r.EllipsisLines -eq 0) { 'OK' } else { '!! NO' })
    '  saying no changed nothing          : {0}' -f $(if ($r.LowerAfter -eq $r.LowerBefore) { 'OK' } else { '!! NO' })
}
finally
{
    if ($hadState) { Copy-Item -LiteralPath $stateBackup -Destination $stateFile -Force }
    elseif (Test-Path -LiteralPath $stateFile) { Remove-Item -LiteralPath $stateFile -Force }
    Copy-Item -LiteralPath $backup -Destination $okFile -Force
    $x = [System.IO.File]::ReadAllBytes($backup)
    $y = [System.IO.File]::ReadAllBytes($okFile)
    $same = $x.Length -eq $y.Length
    if ($same) { for ($i = 0; $i -lt $x.Length; $i++) { if ($x[$i] -ne $y[$i]) { $same = $false; break } } }
    '  restored byte-for-byte             : {0}' -f $(if ($same) { 'OK' } else { '!! NO' })
}
