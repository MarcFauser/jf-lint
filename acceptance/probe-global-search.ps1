#Requires -Version 7.0
<#
    The global search: is it fast enough to type into, and does it say the truth?

    Speed is the whole reason it is built the way it is. Filtering every tab eagerly - the
    predicate plus Refresh() plus the regrouping and relayout that follow - measured 677 ms
    across the thirteen findings tabs, which is three seconds for a five-letter word. So the
    counting and the rebuilding were separated: every tab is counted, only the visible one is
    rebuilt, the rest catch up when selected.

    That split is only worth anything if the counting really is cheap AND the counts are
    right, so this measures both. A fast search that reports the wrong number would be worse
    than the slow one it replaced.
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
$backup = Join-Path $tmp 'WpfState.search-backup.json'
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
    $window.MaySaveState = $false
    $window.Left = -10000; $window.Top = -10000
    $window.Show()

    $script:done = $false
    $window.add_AllScansFinished({ $script:done = $true })
    $deadline = [datetime]::UtcNow.AddMinutes(5)
    while (-not $script:done -and [datetime]::UtcNow -lt $deadline) { Pump $window; Start-Sleep -Milliseconds 50 }
    if (-not $script:done) { throw 'the scans did not finish' }

    $tabs = $window.FindName('Tabs_Main')
    $box = $window.FindName('Search_Global')
    if (-not $box) { throw 'there is no global search box' }

    # The two log tabs must be left alone by it.
    $tabs.SelectedIndex = [array]::IndexOf([JfLint.Ui.MainWindow]::TabKeys, 'Log')
    $window.UpdateLayout(); Pump $window
    $logHeaderBefore = [string]$tabs.Items[$tabs.SelectedIndex].Header

    $tabs.SelectedIndex = [array]::IndexOf([JfLint.Ui.MainWindow]::TabKeys, 'Missing')
    $window.UpdateLayout(); Pump $window

    $out = [System.Collections.Generic.List[object]]::new()
    # Plain words, two words at once, wildcards, and the two extremes - a pattern that
    # matches everything and one that matches nothing. The point of the list is that the
    # COST of each is visible beside the others: a wildcard costs a regex per value, two
    # words cost two passes, and if either is dear it shows here rather than under a finger.
    #
    # Each needle TWICE, and the better of the two times is kept below. A single sample of a
    # UI latency is not a measurement: measured 2026-08-24 during a full sweep, '*' came out
    # at 1020 ms and the empty needle at 868, both over budget, while the same probe run on
    # its own was inside it. That measured the machine, not the search.
    foreach ($needle in 'Star', 'star trek', 'ger*an', 'S0?E01', '*', 'zzzznope', '',
                        'Star', 'star trek', 'ger*an', 'S0?E01', '*', 'zzzznope', '')
    {
        # Wait for the HEADER to change, not for the status line. The status says "ready" from
        # startup, so waiting for that matched immediately, the debounce timer never got to
        # fire and every needle measured 30 ms of nothing happening. A probe that stops before
        # the work starts reports the work as free.
        $missingTab = $tabs.Items[[array]::IndexOf([JfLint.Ui.MainWindow]::TabKeys, 'Missing')]
        $headerBefore = [string]$missingTab.Header

        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $box.Text = $needle
        $spin = [datetime]::UtcNow.AddSeconds(10)
        while ([datetime]::UtcNow -lt $spin)
        {
            Pump $window
            Start-Sleep -Milliseconds 10
            if ([string]$missingTab.Header -ne $headerBefore) { break }
        }
        $sw.Stop()
        if ([string]$missingTab.Header -eq $headerBefore) { throw "nothing happened for needle '$needle'" }
        $window.UpdateLayout(); Pump $window

        # What the headers claim, added up, against what the visible grid really shows.
        $headers = @()
        $sum = 0
        for ($i = 0; $i -lt $tabs.Items.Count; $i++)
        {
            $h = [string]$tabs.Items[$i].Header
            $key = [JfLint.Ui.MainWindow]::TabKeys[$i]
            if ($key -in 'AppLog', 'Log') { continue }
            if ($h -match '\((\d+)/(\d+)\)$') { $sum += [int]$Matches[1]; $headers += $h }
            elseif ($h -match '\((\d+)\)$') { $headers += $h }
        }

        $grids = [System.Collections.ArrayList]::new()
        Find-All $tabs ([System.Windows.Controls.DataGrid]) $grids
        $visible = @($grids | Where-Object { $_.Name -eq 'Grid_Missing' })[0]
        $shown = if ($visible) { @($visible.Items | Where-Object { -not $_.IsPlaceholder }).Count } else { -1 }

        # The one that decides whether the number means anything: what the Missing header
        # CLAIMS against what its grid actually shows.
        $claimed = -1
        if ([string]$missingTab.Header -match '\((\d+)/(\d+)\)$') { $claimed = [int]$Matches[1] }
        elseif ([string]$missingTab.Header -match '\((\d+)\)$') { $claimed = [int]$Matches[1] }

        # The cross is always there and the cue text only while the box is empty. It used to
        # be the other way round for the cross too - it appeared with the first keystroke -
        # and that made the regex chip beside it slide sideways twice per search.
        $clear = $box.Template.FindName('PART_Clear', $box)
        $cue = $box.Template.FindName('Cue', $box)

        $out.Add([pscustomobject]@{
            Needle     = if ($needle) { $needle } else { '(empty)' }
            Ms         = [math]::Round($sw.Elapsed.TotalMilliseconds)
            HeaderSum  = $sum
            MissClaims = $claimed
            MissShows  = $shown
            Agrees     = ($claimed -eq $shown)
            ClearShown = if ($clear) { $clear.Visibility -eq 'Visible' } else { 'no button' }
            CueShown   = if ($cue) { $cue.Visibility -eq 'Visible' } else { 'no cue' }
        })
    }

    $logHeaderAfter = [string]$tabs.Items[[array]::IndexOf([JfLint.Ui.MainWindow]::TabKeys, 'Log')].Header
    $window.Close()

    # One row per needle, carrying the BEST of its two passes. The other fields are the same
    # either way - they are a function of the needle - so the later pass supplies them.
    $best = foreach ($g in ($out | Group-Object Needle))
    {
        $row = @($g.Group)[-1].PSObject.Copy()
        $row.Ms = (@($g.Group | ForEach-Object { $_.Ms }) | Measure-Object -Minimum).Minimum
        $row
    }

    [pscustomobject]@{ Runs = @($best); LogBefore = $logHeaderBefore; LogAfter = $logHeaderAfter }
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
@($r.Runs) | Format-Table -AutoSize

'  the server-log tab is left alone : {0}  ({1} -> {2})' -f `
    $(if ($r.LogBefore -eq $r.LogAfter) { 'OK' } else { '!! CHANGED' }), $r.LogBefore, $r.LogAfter

# The count in the header must be the count in the grid, or the number is decoration.
$wrong = @($r.Runs | Where-Object { -not $_.Agrees })
'  header count matches the grid    : {0}{1}' -f `
    $(if ($wrong.Count -eq 0) { 'OK' } else { '!! ' + (($wrong | ForEach-Object { '{0}: says {1}, shows {2}' -f $_.Needle, $_.MissClaims, $_.MissShows }) -join '; ') }),
    ''
$slow = @($r.Runs | Where-Object { $_.Ms -gt 700 })
'  every pass under 700 ms          : {0}{1}' -f `
    $(if ($slow.Count -eq 0) { 'OK' } else { '!! ' + ($slow.Needle -join ', ') }),
    $(if ($slow.Count -eq 0) { '' } else { ' - the old eager way cost 677' })

# The cross stays put, the cue text comes and goes with the contents.
$badBox = @($r.Runs | Where-Object {
    $_.ClearShown -ne $true -or $_.CueShown -ne ($_.Needle -eq '(empty)') })
'  cross stays, cue text comes/goes : {0}{1}' -f `
    $(if ($badBox.Count -eq 0) { 'OK' } else { '!! ' + ($badBox.Needle -join ', ') }), ''
