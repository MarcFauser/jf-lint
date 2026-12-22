#Requires -Version 7.0
<#
    Does the upper grid of "More episodes than the catalogue has" say "nothing found" when every
    finding has been filed as counted differently on purpose - and ONLY then?

    The tab's scan emits its placeholder when it finds nothing. With a lower list the scan does
    find rows, the list moves all of them down, and the upper grid was left bare - no heading,
    no line - unlike every other tab. Seen 2026-09-27 with the 83 Voyager specials all filed.

    Two cases against the real window, offscreen:
      1. every surplus episode is filed in the list on disk: the upper grid holds exactly one row,
         a placeholder saying "— nothing found —"
      2. one decision taken back: the upper grid holds that real row and NO placeholder - the
         case that proves the placeholder is not simply always there

    The window looks at an INVENTED library since 2026-12-22 (invented-library.ps1): one season with
    three surplus episodes, all three filed before it opens. Until then both cases leaned on the
    user's own library and list, and the probe was red once he had taken his decisions back. It
    runs from a folder of its own, so that list is not backed up and put back any more - it is
    never opened. The last line proves that.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'
$helper = Join-Path $PSScriptRoot 'invented-library.ps1'
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
. $helper
Assert-FreshBuild $dll

$mine = New-InventedTool $dll 'surplus-empty'
$users = 'Jellyfin-Lint-SurplusEpisodeOk.json', 'Jellyfin-Lint-WpfState.json' | ForEach-Object { Join-Path $root $_ }
function Stamp { ($users | ForEach-Object { if (Test-Path -LiteralPath $_) { (Get-FileHash -LiteralPath $_).Hash } else { 'none' } }) -join ' ' }
$stampBefore = Stamp

# The three decisions, as the tool writes them.
$okFile = Join-Path (Split-Path $mine -Parent) 'Jellyfin-Lint-SurplusEpisodeOk.json'
$filed = @(foreach ($n in 6..8)
{
    @{ Key = "reihe|S01E0$n"; Name = 'Erfundene Reihe'; Code = "S01E0$n"; Finding = 'filed earlier'; Reason = 'bonus material'; Added = '2026-09-27' }
})
[System.IO.File]::WriteAllText($okFile, (ConvertTo-Json -InputObject $filed), [System.Text.UTF8Encoding]::new($false))

$sb = {
    param($dll, $helper)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    . $helper
    Import-InventedLibrary $dll

    # The catalogue ends at episode 5: four files it knows and one it lists as missing. Three files
    # above it carry no id.
    $episodes = @(
        foreach ($n in 1..8)
        {
            $e = @{ Id = "e$n"; Type = 'Episode'; Name = "Folge $n"; SeriesId = 'reihe'; SeriesName = 'Erfundene Reihe'; ParentIndexNumber = 1; IndexNumber = $n }
            if ($n -le 5) { $e.ProviderIds = @{ Tvdb = "$n" } }
            if ($n -ne 5) { $e.Path = "/m/Erfundene.Reihe.S01.German-GRP/reihe.s01e0$n.mkv" }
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

    function Describe($grid)
    {
        $items = @($grid.Items)
        $ph = @($items | Where-Object { $_.IsPlaceholder })
        [pscustomobject]@{
            Count        = $items.Count
            Placeholders = $ph.Count
            Real         = $items.Count - $ph.Count
            PlaceText    = (@($ph | ForEach-Object { $_.Finding }) -join ' | ')
        }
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

    $report = [ordered]@{}
    $a = Describe $upper
    $report.Case1Upper = $a
    $report.Case1Lower = @($lower.Items).Count
    $report.Case1OpenReal = @($lower.Items | Where-Object { -not $_.IsMissing }).Count

    # ---- case 2: take one decision back ----
    $undo = @($buttons | Where-Object { $_.Tag -eq $null -and "$($_.Content)" -like '*Take back*' })[0]
    if (-not $undo)
    {
        $inTab = [System.Collections.ArrayList]::new()
        Find-Controls $tabs ([System.Windows.Controls.Button]) $inTab
        $undo = @($inTab | Where-Object { "$($_.Content)" -like '*Take back*' })[0]
    }
    if (-not $undo) { throw 'the Take back button was not found' }
    $victim = @($lower.Items | Where-Object { -not $_.IsMissing })[0]
    if (-not $victim) { throw 'no filed row that the scan still returns - case 2 cannot be built' }
    $report.TakenBack = '{0} {1}' -f $victim.Series, $victim.SortKey
    $lower.SelectedItem = $victim
    $window.Confirm = [Func[string, string, System.Collections.Generic.IReadOnlyList[string], bool]]{ param($t, $q, $l) return $true }
    $undo.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
    Pump $window
    $window.UpdateLayout()
    $report.Case2Upper = Describe $upper
    $report.Case2Lower = @($lower.Items).Count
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

    '  case 1, every decision filed : upper {0} row(s) ({1} placeholder, {2} real) "{3}", lower {4}' -f $r.Case1Upper.Count, $r.Case1Upper.Placeholders, $r.Case1Upper.Real, $r.Case1Upper.PlaceText, $r.Case1Lower
    '  case 2, took back {0} : upper {1} row(s) ({2} placeholder, {3} real), lower {4}' -f $r.TakenBack, $r.Case2Upper.Count, $r.Case2Upper.Placeholders, $r.Case2Upper.Real, $r.Case2Lower
    '  --- what should be true ---'
    $allFiled = $r.Case1Upper.Real -eq 0
    '  all three filed, none greyed out   : {0}' -f $(if ($allFiled -and $r.Case1Lower -eq 3 -and $r.Case1OpenReal -eq 3) { 'OK' } else { '!! NO' })
    '  case 1 says nothing found          : {0}' -f $(if ($allFiled -and $r.Case1Upper.Count -eq 1 -and $r.Case1Upper.Placeholders -eq 1 -and $r.Case1Upper.PlaceText -like '*nothing found*') { 'OK' } else { '!! NO' })
    '  case 2 shows the row, no placeholder: {0}' -f $(if ($r.Case2Upper.Real -eq 1 -and $r.Case2Upper.Placeholders -eq 0 -and $r.Case2Lower -eq $r.Case1Lower - 1) { 'OK' } else { '!! NO' })
    '  the server had an answer for all   : {0}' -f $(if ($r.Unanswered -eq '') { 'OK' } else { '!! ' + $r.Unanswered })
}
finally
{
    '  the user''s own files untouched     : {0}' -f $(if ((Stamp) -eq $stampBefore) { 'OK' } else { '!! NO' })
}
