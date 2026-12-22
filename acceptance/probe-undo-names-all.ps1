#Requires -Version 7.0
<#
    Does "Take back" name EVERY decision it would undo, or only the first twelve?

    The question was capped at twelve lines plus "... 71" since 2026-08-06, when the names were
    still joined into one string for a message box. The dialog has had a scrolling list since
    and grows with its window (3.1.4), so the cap only left the room empty and hid 71 of the 83
    Voyager decisions it was about to throw away. Seen 2026-09-27.

    Against the real window, offscreen, on the "More episodes than the catalogue has" tab:
    every open row of the upper grid is filed first. Then every row of the lower grid is selected
    and Take back is clicked with a Confirm that records the lines it was handed and answers NO.

    The window looks at an INVENTED library since 2026-12-22 (invented-library.ps1): one season
    with fourteen surplus episodes, because the cap only shows above twelve. The real library
    held 83 of them when this was written and 1 in December, so the probe was red over a tidied
    library. And it runs from a folder of its own, so the user's list of filed decisions is not
    backed up and put back any more - it is never opened. The last line proves that.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'
$helper = Join-Path $PSScriptRoot 'invented-library.ps1'
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
. $helper
Assert-FreshBuild $dll

$mine = New-InventedTool $dll 'undo-names-all'
$okFile = Join-Path (Split-Path $mine -Parent) 'Jellyfin-Lint-SurplusEpisodeOk.json'
$users = 'Jellyfin-Lint-SurplusEpisodeOk.json', 'Jellyfin-Lint-WpfState.json' | ForEach-Object { Join-Path $root $_ }
function Stamp { ($users | ForEach-Object { if (Test-Path -LiteralPath $_) { (Get-FileHash -LiteralPath $_).Hash } else { 'none' } }) -join ' ' }
$stampBefore = Stamp

$sb = {
    param($dll, $helper)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    . $helper
    Import-InventedLibrary $dll

    # The catalogue ends at episode 5: four files it knows and one it lists as missing. Fourteen
    # files above it carry no id.
    $episodes = @(
        foreach ($n in 1..19)
        {
            $e = @{ Id = "e$n"; Type = 'Episode'; Name = "Folge $n"; SeriesId = 'reihe'; SeriesName = 'Erfundene Reihe'; ParentIndexNumber = 1; IndexNumber = $n }
            if ($n -le 5) { $e.ProviderIds = @{ Tvdb = "$n" } }
            if ($n -ne 5) { $e.Path = '/m/Erfundene.Reihe.S01.German-GRP/reihe.s01e{0:00}.mkv' -f $n }
            $e
        })
    # What the window itself asks when it opens and while it stands.
    $made = New-InventedSession -Items $episodes -Routes @{
        '/System/Info' = @{ Id = 'invented'; ServerName = 'invented' }
        '/Plugins' = @(); '/Sessions' = @(); '/ScheduledTasks' = @()
    }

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

    $window = [JfLint.Ui.MainWindow]::new($made.Session)
    $window.SkipScans = $true
    $window.Left = -10000
    $window.Top = -10000
    $window.add_AllScansFinished({ $script:done = $true })
    $window.Show()
    Pump $window

    # only the surplus check runs, through the tab's own Refresh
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
    $report.Named = if ($script:asked) { @($script:asked.Lines) -join "`n" } else { '' }
    $report.Unanswered = @($made.Server.Unanswered) -join '; '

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
    $null = $ps.AddScript($sb.ToString()).AddArgument($mine).AddArgument($helper)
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
    '  fourteen were filed and selected   : {0}' -f $(if ($r.UpperOpen -eq 14 -and $r.LowerBefore -eq 14 -and $applies) { 'OK' } else { '!! NO' })
    '  every selected entry is named      : {0}' -f $(if ($applies -and $r.Asked -and $r.Lines -eq $r.Selected -and $r.EllipsisLines -eq 0) { 'OK' } else { '!! NO' })
    $unnamed = @(6..19 | ForEach-Object { 'S01E{0:00}' -f $_ } | Where-Object { $r.Named -notlike "*Erfundene Reihe*$_*" })
    '  ... S01E06 to S01E19, each         : {0}' -f $(if ($unnamed.Count -eq 0) { 'OK' } else { '!! not named: ' + ($unnamed -join ' ') })
    '  saying no changed nothing          : {0}' -f $(if ($r.LowerAfter -eq $r.LowerBefore) { 'OK' } else { '!! NO' })
    $onDisk = @(ConvertFrom-Json ([System.IO.File]::ReadAllText($okFile)))
    '  ... not on the disk either         : {0}' -f $(if ($onDisk.Count -eq 14) { 'OK' } else { '!! {0} decisions in the file' -f $onDisk.Count })
    '  the server had an answer for all   : {0}' -f $(if ($r.Unanswered -eq '') { 'OK' } else { '!! ' + $r.Unanswered })
}
finally
{
    '  the user''s own files untouched     : {0}' -f $(if ((Stamp) -eq $stampBefore) { 'OK' } else { '!! NO' })
}
