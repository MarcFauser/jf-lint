#Requires -Version 7.0
<#
    Does the upper grid of "More episodes than the catalogue has" say "nothing found" when every
    finding has been filed as counted differently on purpose - and ONLY then?

    The tab's scan emits its placeholder when it finds nothing. With a lower list the scan does
    find rows, the list moves all of them down, and the upper grid was left bare - no heading,
    no line - unlike every other tab. Seen 2026-09-27 with the 83 Voyager specials all filed.

    Two cases against the real window, offscreen:
      1. the list as it is on disk: if every row is filed, the upper grid holds exactly one row,
         a placeholder saying "— nothing found —"
      2. one decision taken back: the upper grid holds that real row and NO placeholder - the
         case that proves the placeholder is not simply always there
    Case 2 rewrites Jellyfin-Lint-SurplusEpisodeOk.json, so the file is backed up first and put
    back byte for byte whatever happens; the last line says whether it came back identical.
    The window state file too, because closing the window saves it.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

$okFile = Join-Path $root 'Jellyfin-Lint-SurplusEpisodeOk.json'
$tmp = Join-Path $root 'tmp'
if (-not (Test-Path -LiteralPath $tmp)) { $null = New-Item -ItemType Directory -Path $tmp }
$backup = Join-Path $tmp 'SurplusEpisodeOk.probe-backup.json'
$hadFile = Test-Path -LiteralPath $okFile
if (-not $hadFile) { throw 'no surplus list on disk - case 1 needs the filed decisions' }
Copy-Item -LiteralPath $okFile -Destination $backup -Force
'  backup: {0} bytes' -f (Get-Item $backup).Length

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

    '  case 1, every decision filed : upper {0} row(s) ({1} placeholder, {2} real) "{3}", lower {4}' -f $r.Case1Upper.Count, $r.Case1Upper.Placeholders, $r.Case1Upper.Real, $r.Case1Upper.PlaceText, $r.Case1Lower
    '  case 2, took back {0} : upper {1} row(s) ({2} placeholder, {3} real), lower {4}' -f $r.TakenBack, $r.Case2Upper.Count, $r.Case2Upper.Placeholders, $r.Case2Upper.Real, $r.Case2Lower
    '  --- what should be true ---'
    $allFiled = $r.Case1Upper.Real -eq 0
    '  case 1 applies (nothing open)      : {0}' -f $(if ($allFiled) { 'yes' } else { 'NO - the list has open rows, case 1 says nothing' })
    '  case 1 says nothing found          : {0}' -f $(if ($allFiled -and $r.Case1Upper.Count -eq 1 -and $r.Case1Upper.Placeholders -eq 1 -and $r.Case1Upper.PlaceText -like '*nothing found*') { 'OK' } else { '!! NO' })
    '  case 2 shows the row, no placeholder: {0}' -f $(if ($r.Case2Upper.Real -eq 1 -and $r.Case2Upper.Placeholders -eq 0 -and $r.Case2Lower -eq $r.Case1Lower - 1) { 'OK' } else { '!! NO' })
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
