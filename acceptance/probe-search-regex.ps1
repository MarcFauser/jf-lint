#Requires -Version 7.0
<#
    The search box, its regex switch, and the boxes on the two log tabs.

    Four things have to hold, and they fail in different ways:

      1. EVERY box is a search box. The log tabs used to build a plain TextBox, so they had
         no cross, no cue text and no rounded corners - and nothing said so. That is the
         hand-written-list fault in a small place, and this is the check that keeps it fixed.
      2. The switch changes what the text MEANS. Off, "star trek" is two words; on, it is one
         pattern that matches nothing because no cell holds that exact phrase followed by a
         space... which is the point: the counts must differ.
      3. A pattern the engine cannot do must still work. NonBacktracking refuses lookaround
         and backreferences at CONSTRUCTION, so the fallback is what makes them usable.
      4. Half a pattern must LOOK half-typed - red border, rows untouched - because with the
         debounce it would otherwise read (0/9683) a fifth of a second after "(".

    And the mode has to survive a restart, which is measured by closing a window that is
    allowed to save and opening another. The user's own state file is backed up first and put
    back byte for byte afterwards.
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

$stateFile = Join-Path $root 'Jellyfin-Lint-WpfState.json'
$tmp = Join-Path $root 'tmp'
if (-not (Test-Path -LiteralPath $tmp)) { $null = New-Item -ItemType Directory -Path $tmp }
$backup = Join-Path $tmp 'WpfState.regex-backup.json'
$hadState = Test-Path -LiteralPath $stateFile
if ($hadState) { Copy-Item -LiteralPath $stateFile -Destination $backup -Force }

$sb = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll

    function Pump($w, $ms = 0)
    {
        $end = [datetime]::UtcNow.AddMilliseconds($ms)
        do
        {
            $f = [System.Windows.Threading.DispatcherFrame]::new()
            $null = $w.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Background,
                [action]{ $f.Continue = $false })
            [System.Windows.Threading.Dispatcher]::PushFrame($f)
            Start-Sleep -Milliseconds 20
        }
        while ([datetime]::UtcNow -lt $end)
    }

    function Find-All($el, $type, $bag)
    {
        if ($type.IsInstanceOfType($el)) { $null = $bag.Add($el) }
        $n = [System.Windows.Media.VisualTreeHelper]::GetChildrenCount($el)
        for ($i = 0; $i -lt $n; $i++) { Find-All ([System.Windows.Media.VisualTreeHelper]::GetChild($el, $i)) $type $bag }
    }

    function Open-Window($save)
    {
        $session = [JfLint.Session]::Open('en')
        $w = [JfLint.Ui.MainWindow]::new($session)
    # The four expensive checks are not what this probe is about - measured, they are
    # 72 % of a sweep's scan time. Their tabs are still built and still empty; a tab
    # that never ran is left out of the history rather than written as a zero.
    $w.SkipSlowScans = $true
        $w.MaySaveState = $save
        $w.Left = -10000; $w.Top = -10000
        $w.Show()
        $script:done = $false
        $w.add_AllScansFinished({ $script:done = $true })
        $deadline = [datetime]::UtcNow.AddMinutes(5)
        while (-not $script:done -and [datetime]::UtcNow -lt $deadline) { Pump $w 50 }
        if (-not $script:done) { throw 'the scans did not finish' }
        $w.UpdateLayout(); Pump $w 100
        return $w
    }

    function Header($tabs, $key)
    {
        $i = [array]::IndexOf([JfLint.Ui.MainWindow]::TabKeys, $key)
        return [string]$tabs.Items[$i].Header
    }

    function Matches-In($header)
    {
        if ($header -match '\((\d+)/(\d+)\)$') { return [int]$Matches[1] }
        if ($header -match '\((\d+)\)$') { return [int]$Matches[1] }
        return -1
    }

    $out = [ordered]@{}
    $window = Open-Window $false
    $tabs = $window.FindName('Tabs_Main')
    $box = $window.FindName('Search_Global')

    # --- 1. every box is a search box ---------------------------------------------------
    # A TabControl builds only the tab being looked at, so a box on an unvisited tab is not
    # in the visual tree at all. Each log tab is selected once to bring it into being -
    # otherwise this counts two boxes and calls it a pass.
    $style = $window.FindResource('Search_Box')
    $searchBoxes = @()
    foreach ($key in 'AppLog', 'Log')
    {
        $tabs.SelectedIndex = [array]::IndexOf([JfLint.Ui.MainWindow]::TabKeys, $key)
        $window.UpdateLayout(); Pump $window 150
        $found = [System.Collections.ArrayList]::new()
        Find-All $window ([System.Windows.Controls.TextBox]) $found
        # The mismatch tab's "reason" box is a plain one on purpose - it is written in, not
        # searched with. Search boxes are the ones carrying the style.
        foreach ($b in @($found | Where-Object { $_.Style -eq $style }))
        {
            if (-not ($searchBoxes | Where-Object { [object]::ReferenceEquals($_, $b) })) { $searchBoxes += $b }
        }
    }
    if ($searchBoxes.Count -lt 3) { throw ('only {0} styled box(es) - expected the global one and the two log tabs' -f $searchBoxes.Count) }
    $tabs.SelectedIndex = [array]::IndexOf([JfLint.Ui.MainWindow]::TabKeys, 'Missing')
    $window.UpdateLayout(); Pump $window 150

    $missingParts = @()
    foreach ($b in $searchBoxes)
    {
        $b.UpdateLayout()
        $parts = @()
        foreach ($part in 'PART_Clear', 'PART_Regex', 'Cue')
        {
            if (-not $b.Template.FindName($part, $b)) { $parts += $part }
        }
        if ($parts) { $missingParts += ('{0}: {1}' -f $b.Name, ($parts -join '+')) }
    }
    $out.StyledBoxes = $searchBoxes.Count
    $out.MissingParts = if ($missingParts) { $missingParts -join '; ' } else { '(none)' }

    # The cross on a log box has to clear THAT box, not the global one.
    $clear = $box.Template.FindName('PART_Clear', $box)
    $logBox = @($searchBoxes | Where-Object { -not [object]::ReferenceEquals($_, $box) })[0]
    $logBox.Text = 'scan'
    Pump $window 300
    $logClear = $logBox.Template.FindName('PART_Clear', $logBox)
    [System.Windows.Automation.Peers.ButtonAutomationPeer]::new($logClear).
        GetPattern([System.Windows.Automation.Peers.PatternInterface]::Invoke).Invoke()
    Pump $window 300
    $out.LogBoxCross = if ($logBox.Text -eq '') { 'clears its own box' } else { "!! left '$($logBox.Text)'" }

    # --- 2. the switch changes what the text means --------------------------------------
    # "trek star" and not "star trek": the words are found in either order, the pattern only
    # in that one, so the two modes MUST disagree. With "star trek" they agreed - both found
    # the same 2 rows - and a check that passes on a coincidence of the data is not a check.
    # Switched OFF first, deliberately. The mode comes out of the user's state file, so a run
    # that starts with it already on measures the pattern twice and reports "the switch
    # changes nothing" - which is a statement about the starting state, not about the switch.
    $toggle = $box.Template.FindName('PART_Regex', $box)
    $toggle.IsChecked = $false
    Pump $window 300
    $box.Text = 'trek star'
    Pump $window 400
    $out.WordsMode = Header $tabs 'Missing'
    $wordHits = Matches-In $out.WordsMode

    $toggle.IsChecked = $true
    Pump $window 500
    $out.RegexOn = $toggle.IsChecked
    $out.RegexMode = Header $tabs 'Missing'
    $regexHits = Matches-In $out.RegexMode
    $out.MeaningChanged = ($wordHits -gt 0 -and $regexHits -eq 0)

    # A pattern that only regex can express, over the same rows.
    $box.Text = 'Star.*Trek|Trek.*Star'
    Pump $window 500
    $out.PatternMode = Header $tabs 'Missing'

    # --- 3. what NonBacktracking cannot do ----------------------------------------------
    $hard = [ordered]@{}
    foreach ($p in '(?<=Star)\s*Trek', '(\w+)\s+\1', '^S\d+E\d+$')
    {
        $box.Text = $p
        Pump $window 500
        $invalid = [JfLint.Ui.SearchBox]::GetIsInvalid($box)
        $hard[$p] = if ($invalid) { '!! rejected' } else { 'accepted, ' + (Header $tabs 'Missing') }
    }
    $out.HardPatterns = ($hard.GetEnumerator() | ForEach-Object { '{0} -> {1}' -f $_.Key, $_.Value }) -join ' | '

    # --- 4. half a pattern -------------------------------------------------------------
    $box.Text = 'Star'
    Pump $window 500
    $goodHeader = Header $tabs 'Missing'
    $box.Text = '(Star|Trek'
    Pump $window 500
    $out.BadInvalidFlag = [JfLint.Ui.SearchBox]::GetIsInvalid($box)
    $out.BadKeptRows = ((Header $tabs 'Missing') -eq $goodHeader)
    $out.BadStatus = [string]$window.FindName('Status_Text').Text

    # ... and typing the closing bracket has to undo all of it.
    $box.Text = '(Star|Trek)'
    Pump $window 500
    $out.FixedInvalidFlag = [JfLint.Ui.SearchBox]::GetIsInvalid($box)
    $out.FixedHeader = Header $tabs 'Missing'

    # --- 5. nothing moves when the mode changes -----------------------------------------
    # The switch puts Consolas in the box, and Consolas has a shorter line than the system
    # font: measured 29.96 px against 28.05, so the box and everything under it jumped. The
    # template holds the row open with a hidden spacer in the proportional font. And the
    # cross is always shown, or it would appear with the first keystroke and shove the chip
    # sideways while it is being aimed at.
    # The last case is a BROKEN pattern on purpose: the red border must be a colour and
    # nothing else. A 2 px one was the first attempt, and since a border takes part in the
    # layout it moved the text and pulled the chip and the cross left - while a pattern was
    # being typed, which is the worst moment for the target to move.
    $sizes = @()
    $chipX = @()
    $apart = @()
    $cue = $box.Template.FindName('Cue', $box)
    foreach ($case in @(@($false, ''), @($false, 'star'), @($true, ''), @($true, '^S\d+'), @($true, '(Star|Trek')))
    {
        $toggle.IsChecked = $case[0]
        $box.Text = $case[1]
        $window.UpdateLayout(); Pump $window 400
        $sizes += [math]::Round($box.ActualHeight, 2)
        $chipX += [math]::Round($toggle.TranslatePoint([System.Windows.Point]::new(0, 0), $window).X, 1)
        if (-not $clear.IsVisible) { $out.CrossHidden = 'mode={0} text="{1}"' -f $case[0], $case[1] }

        # Where the caret lands against where the cue text starts. They were 6 px apart -
        # the padding was applied twice, once as this template's margin and once by the
        # TextBox itself - so the caret sat behind the cue's first letter.
        $caret = $box.GetRectFromCharacterIndex(0)
        if (-not $caret.IsEmpty)
        {
            $apart += [math]::Round($caret.X - $cue.TranslatePoint([System.Windows.Point]::new(0, 0), $box).X, 2)
        }
    }
    $out.Heights = ($sizes | Sort-Object -Unique) -join ', '
    $out.SameHeight = (@($sizes | Sort-Object -Unique).Count -eq 1)
    $out.ChipStaysPut = (@($chipX | Sort-Object -Unique).Count -eq 1)
    $out.CaretVsCue = ($apart | Sort-Object -Unique) -join ', '
    $out.CaretOnCue = (@($apart | Where-Object { [math]::Abs($_) -gt 0.6 }).Count -eq 0)
    if (-not $out.Contains('CrossHidden')) { $out.CrossHidden = '(always shown)' }

    # --- 6. the mode is remembered ------------------------------------------------------
    $box.Text = ''
    Pump $window 300
    $window.MaySaveState = $true
    $window.Close()
    Pump $window 200

    $second = Open-Window $false
    $box2 = $second.FindName('Search_Global')
    $toggle2 = $box2.Template.FindName('PART_Regex', $box2)
    $out.RememberedOn = ($toggle2.IsChecked -eq $true)
    $out.RememberedFont = [string]$box2.FontFamily

    # ... and switching it back has to be remembered too, or the file only ever grows a true.
    $toggle2.IsChecked = $false
    Pump $window 300
    $second.MaySaveState = $true
    $second.Close()
    Pump $window 200

    $third = Open-Window $false
    $box3 = $third.FindName('Search_Global')
    $out.RememberedOff = ($third.FindName('Search_Global').Template.FindName('PART_Regex', $box3).IsChecked -eq $false)
    $third.Close()

    [pscustomobject]$out
}

try
{
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $null = $ps.AddScript($sb.ToString()).AddArgument($dll)
    $r = @($ps.Invoke())[-1]
    foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
    $ps.Dispose(); $rs.Close()
}
finally
{
    if ($hadState) { Copy-Item -LiteralPath $backup -Destination $stateFile -Force }
}

if (-not $r) { throw 'the probe returned nothing' }
$r | Format-List
