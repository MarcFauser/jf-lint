#Requires -Version 7.0
<#
    Mark a row as OK, take it back, and check both the window and the FILE after each step.

    The file is the point. A list that looks right on screen and writes something the other
    tool cannot read is worse than one that does not work at all, because it is only found
    weeks later - and this file is hand-curated, so it cannot be regenerated.

    It writes the real Jellyfin-Lint-MismatchOk.json, because pointing the tool at a copy
    would mean testing a path that does not exist. A byte-for-byte backup is taken first and
    restored at the end whatever happens, and the last line says whether the file came back
    identical.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net10.0-windows\jf-lint.dll'

# Refuse to test a stale build, and - the one that bites here - a config cache older than it.
# Session.Open would then compile the .csx with Roslyn inside a PowerShell that already holds a
# different Microsoft.CodeAnalysis, and die with a version message that names neither.
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll
if (-not (Test-Path -LiteralPath $dll)) { throw "not built: $dll" }

$okFile = Join-Path $root 'Jellyfin-Lint-MismatchOk.json'
$tmp = Join-Path $root 'tmp'
if (-not (Test-Path -LiteralPath $tmp)) { $null = New-Item -ItemType Directory -Path $tmp }
$backup = Join-Path $tmp 'MismatchOk.probe-backup.json'

$hadFile = Test-Path -LiteralPath $okFile
if ($hadFile) { Copy-Item -LiteralPath $okFile -Destination $backup -Force }
'  backup: {0}' -f $(if ($hadFile) { '{0} bytes' -f (Get-Item $backup).Length } else { 'no file yet' })

# The window state too. Closing the window SAVES it - zoom, column widths, splitter ratio -
# and this is an offscreen window at the default size that nobody arranged.
$stateFile = Join-Path $root 'Jellyfin-Lint-WpfState.json'
$stateBackup = Join-Path $tmp 'WpfState.probe-backup.json'
$hadState = Test-Path -LiteralPath $stateFile
if ($hadState) { Copy-Item -LiteralPath $stateFile -Destination $stateBackup -Force }

$sb = {
    param($dll, $okFile)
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

    $session = [JfLint.Session]::Open('en')
    $window = [JfLint.Ui.MainWindow]::new($session)
    # The four expensive checks are not what this probe is about - measured, they are
    # 72 % of a sweep's scan time. Their tabs are still built and still empty; a tab
    # that never ran is left out of the history rather than written as a zero.
    $window.SkipSlowScans = $true
    $window.Left = -10000
    $window.Top = -10000
    $window.Show()

    $script:done = $false
    $window.add_AllScansFinished({ $script:done = $true })
    $deadline = [datetime]::UtcNow.AddMinutes(4)
    while (-not $script:done -and [datetime]::UtcNow -lt $deadline) { Pump $window; Start-Sleep -Milliseconds 50 }
    if (-not $script:done) { throw 'the scans did not finish inside four minutes' }

    $tabs = $window.FindName('Tabs_Main')
    $tabs.SelectedIndex = [array]::IndexOf([JfLint.Ui.MainWindow]::TabKeys, 'Mismatch')
    Pump $window
    $window.UpdateLayout()

    $grids = [System.Collections.ArrayList]::new()
    Find-Controls $tabs ([System.Windows.Controls.DataGrid]) $grids
    $upper = @($grids | Where-Object { $_.Name -eq 'Grid_Mismatch' })[0]
    $lower = @($grids | Where-Object { $_.Name -eq 'Grid_Mismatch_Ok' })[0]
    if (-not $upper -or -not $lower) { throw 'the mismatch tab does not have two grids' }

    # By CONTENT, not by position. The first version indexed [0] and [1] into whatever the
    # visual tree happened to yield and died with "index outside the bounds of the array" -
    # and an index that happens to be in range is worse, because it clicks the wrong control
    # and the run looks like a real result.
    $buttons = [System.Collections.ArrayList]::new()
    Find-Controls $tabs ([System.Windows.Controls.Button]) $buttons
    $mark = @($buttons | Where-Object { "$($_.Content)" -like '*Mark as OK*' })[0]
    $undo = @($buttons | Where-Object { "$($_.Content)" -like '*Back to the top*' })[0]
    if (-not $mark -or -not $undo)
    {
        throw ('the two buttons were not found - {0} button(s): {1}' -f
               $buttons.Count, (@($buttons | ForEach-Object { "$($_.Content)" }) -join ' / '))
    }

    $boxes = [System.Collections.ArrayList]::new()
    Find-Controls $tabs ([System.Windows.Controls.TextBox]) $boxes
    # The reason box is the one carrying that tooltip; the other is the tab's search box.
    $reason = @($boxes | Where-Object { "$($_.ToolTip)" -like 'Why is this hit fine*' })[0]
    if (-not $reason)
    {
        throw ('the reason box was not found - {0} text box(es)' -f $boxes.Count)
    }

    $report = [ordered]@{}
    $report.StartPending = $upper.Items.Count
    $report.StartOk = $lower.Items.Count
    $report.FileAtStart = if (Test-Path -LiteralPath $okFile) { (Get-Item $okFile).Length } else { 0 }

    # ---- mark one row ----
    $victim = $upper.Items[0]
    $report.Marked = '{0} | {1}' -f $victim.JellyfinName, $victim.Folder
    $upper.SelectedItem = $victim
    $reason.Text = 'probe - written by acceptance\probe-mismatch-ok.ps1'
    $mark.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
    Pump $window
    $window.UpdateLayout()

    $report.AfterMarkPending = $upper.Items.Count
    $report.AfterMarkOk = $lower.Items.Count
    $report.ReasonCleared = [string]::IsNullOrEmpty($reason.Text)
    $onDisk = @(Get-Content -LiteralPath $okFile -Raw | ConvertFrom-Json)
    $report.FileHasProbe = @($onDisk | Where-Object { $_.Reason -like 'probe -*' }).Count
    $report.FileEntries = $onDisk.Count

    # ---- and take it back ----
    # Taking a decision back asks first, and a modal box would stop the dispatcher this probe
    # runs on - so the question is a delegate and it is answered here. BOTH answers, because
    # a guard that cannot say no is not a guard.
    $back = @($lower.Items | Where-Object { $_.Reason -like 'probe -*' })[0]
    if (-not $back) { throw 'the marked row is not in the lower list' }
    $lower.SelectedItem = $back

    # The question is the sentence; WHAT it would affect is the list under it, which is
    # where the names live now.
    $script:asked = ''
    $window.Confirm = [Func[string, string, System.Collections.Generic.IReadOnlyList[string], bool]]{
        param($title, $question, $lines) $script:asked = $question + ' || ' + ($lines -join ' | '); return $false }
    $undo.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
    Pump $window
    $window.UpdateLayout()
    $report.AskedText = $script:asked
    $report.SaidNoStillOk = $lower.Items.Count
    $report.SaidNoFile = @(Get-Content -LiteralPath $okFile -Raw | ConvertFrom-Json).Count

    $window.Confirm = [Func[string, string, System.Collections.Generic.IReadOnlyList[string], bool]]{
        param($title, $question, $lines) return $true }
    $undo.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
    Pump $window
    $window.UpdateLayout()

    $report.AfterUndoPending = $upper.Items.Count
    $report.AfterUndoOk = $lower.Items.Count
    $onDisk2 = @(Get-Content -LiteralPath $okFile -Raw | ConvertFrom-Json)
    $report.FileHasProbeAfter = @($onDisk2 | Where-Object { $_.Reason -like 'probe -*' }).Count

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
    $null = $ps.AddScript($sb.ToString()).AddArgument($dll).AddArgument($okFile)
    $r = @($ps.Invoke())[0]
    foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
    $ps.Dispose()
    $rs.Close()

    if (-not $r) { throw 'the probe returned nothing' }
    $r | Format-List

    '  --- what should be true ---'
    '  one row moved down     : {0}' -f $(if ($r.AfterMarkPending -eq $r.StartPending - 1 -and $r.AfterMarkOk -eq $r.StartOk + 1) { 'OK' } else { '!! NO' })
    '  written to the file    : {0}' -f $(if ($r.FileHasProbe -eq 1) { 'OK' } else { '!! NO' })
    '  reason box cleared     : {0}' -f $(if ($r.ReasonCleared) { 'OK' } else { '!! NO' })
    '  saying no changes nothing : {0}' -f $(if ($r.SaidNoStillOk -eq $r.AfterMarkOk -and $r.SaidNoFile -eq $r.FileEntries) { 'OK' } else { '!! it went ahead anyway' })
    '  and the question names it : {0}' -f $(if ($r.AskedText -like "*$($r.Marked.Split('|')[0].Trim())*") { 'OK' } else { '!! "' + $r.AskedText + '"' })
    '  and moved back up      : {0}' -f $(if ($r.AfterUndoPending -eq $r.StartPending -and $r.AfterUndoOk -eq $r.StartOk) { 'OK' } else { '!! NO' })
    '  removed from the file  : {0}' -f $(if ($r.FileHasProbeAfter -eq 0) { 'OK' } else { '!! NO' })
}
finally
{
    if ($hadState) { Copy-Item -LiteralPath $stateBackup -Destination $stateFile -Force }
    elseif (Test-Path -LiteralPath $stateFile) { Remove-Item -LiteralPath $stateFile -Force }

    # Whatever happened above, the user's list goes back exactly as it was.
    if ($hadFile)
    {
        Copy-Item -LiteralPath $backup -Destination $okFile -Force
        $a = [System.IO.File]::ReadAllBytes($backup)
        $b = [System.IO.File]::ReadAllBytes($okFile)
        $same = $a.Length -eq $b.Length
        if ($same) { for ($i = 0; $i -lt $a.Length; $i++) { if ($a[$i] -ne $b[$i]) { $same = $false; break } } }
        '  restored byte-for-byte : {0}' -f $(if ($same) { 'OK' } else { '!! NO' })
    }
    elseif (Test-Path -LiteralPath $okFile)
    {
        Remove-Item -LiteralPath $okFile -Force
        '  removed the file the probe created  OK'
    }
}
