#Requires -Version 7.0
<#
    The "Audio language" tab in the window (5.0.0 / 2026-09-28): its picker, its two ways of
    measuring nothing, the regroup from the last fetch, and a pick made while the check runs.

    What could go wrong, and look fine from the outside:

      a ZERO for "not asked"    no language picked, or no plugin route and no button pressed,
                                must leave the tab UNRUN with the reason shown - an empty grid
                                with "(0)" in the header reads as "nothing found" and ends up in
                                the history as a measurement.
      a regroup that ASKS       a new language must regroup the last fetch. Over HTTP that fetch
                                was two minutes; asking again on every pick would be the cost the
                                cache exists to avoid. The probe plants a made-up fetch the server
                                cannot have produced, so rows from it prove the cache was read.
      a LOST pick               a language picked while the check runs is refused by StartScan
                                ("already on its way") and has to be carried over to its end.

    The window state is not written: MaySaveState is off, so the pick never reaches the file.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

$sb = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll
    $asm = [JfLint.Session].Assembly

    function Pump($w)
    {
        $f = [System.Windows.Threading.DispatcherFrame]::new()
        $null = $w.Dispatcher.BeginInvoke(
            [System.Windows.Threading.DispatcherPriority]::Background, [action]{ $f.Continue = $false })
        [System.Windows.Threading.Dispatcher]::PushFrame($f)
    }
    function Field($o, $name)
    {
        $f = $o.GetType().GetField($name, [System.Reflection.BindingFlags]'Public,NonPublic,Instance')
        if (-not $f) { throw ("no field '" + $name + "' on " + $o.GetType().FullName) }
        # The comma, or a HashSet leaves the function as its elements (powershell-traps, 6):
        # _regroupAfter holding 'audiolang' came back as that string, and .Contains() on a string
        # answered True before and after - a check that could not fail.
        , $f.GetValue($o)
    }
    function Prop($o, $name)
    {
        $p = $o.GetType().GetProperty($name, [System.Reflection.BindingFlags]'Public,NonPublic,Instance')
        if (-not $p) { throw ("no property '" + $name + "' on " + $o.GetType().FullName) }
        $p.GetValue($o)
    }
    # Every visible TextBlock the page holds, as a list: the message is one of them, and a header
    # TextBlock the tab has since replaced with a plain string may still be another.
    function MessageShown($page)
    {
        $hit = $page.GetType().GetFields([System.Reflection.BindingFlags]'NonPublic,Instance') |
            Where-Object { $_.FieldType -eq [System.Windows.Controls.TextBlock] } |
            ForEach-Object { $_.GetValue($page) } |
            Where-Object { $_ -and $_.Visibility -eq 'Visible' -and $_.Text } |
            ForEach-Object { $_.Text }
        return @($hit)
    }
    function Find-Picker($node)
    {
        if ($node -is [System.Windows.Controls.ComboBox]) { return $node }
        foreach ($child in [System.Windows.LogicalTreeHelper]::GetChildren($node))
        {
            if ($child -is [System.Windows.DependencyObject])
            {
                $found = Find-Picker $child
                if ($found) { return $found }
            }
        }
        return $null
    }

    $session = [JfLint.Session]::Open('en')
    $lang = $session.Lang
    $key = 'audiolang'

    $window = [JfLint.Ui.MainWindow]::new($session)
    $window.SkipSlowScans = $true
    $window.MaySaveState = $false
    $window.Left = -10000; $window.Top = -10000
    $window.Show(); Pump $window

    $pages = Field $window '_pages'
    $running = Field $window '_running'
    $page = $pages['AudioLang']
    $all = @([JfLint.Ui.TabRegistry]::All)
    $tabItem = $window.FindName('Tabs_Main').Items[[array]::IndexOf($all, ($all | Where-Object Key -eq 'AudioLang'))]
    # A split header is a TextBlock of Runs, one colour per group - its Text property is empty.
    function Header()
    {
        $hd = $tabItem.Header
        if ($hd -isnot [System.Windows.Controls.TextBlock]) { return "$hd" }
        return (@($hd.Inlines | ForEach-Object { if ($_ -is [System.Windows.Documents.Run]) { $_.Text } }) -join '')
    }
    function WaitIdle([int]$seconds)
    {
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        while ($running.ContainsKey($key) -and $watch.Elapsed.TotalSeconds -lt $seconds) { Pump $window; Start-Sleep -Milliseconds 50 }
        Pump $window
        return $watch.Elapsed.TotalSeconds
    }

    $out = [ordered]@{}
    $def = $page.Definition
    $out.RunsOnRefresh = $def.RunsOnRefresh
    $out.OnDemand = $def.OnDemand

    # --- 1. the start: RefreshAll started it with the others -----------------------------
    $out.StartedByRefresh = $running.ContainsKey($key) -or [bool](Prop $page 'HasRun') -or @(MessageShown $page).Count -gt 0
    $null = WaitIdle 60
    $picker = Find-Picker $tabItem.Content
    $out.PickerFound = [bool]$picker
    $out.PickerItems = if ($picker) { @($picker.ItemsSource).Count } else { 0 }
    # The layout since 6.1.0: "none", the Windows languages, a line, then all 251. So the list
    # holds every code once in its alphabetical part, the top ones a second time above the line.
    $choices = @($picker.ItemsSource)
    $sep = @(for ($i = 0; $i -lt $choices.Count; $i++) { if ($choices[$i].IsSeparator) { $i } })
    $out.PickerFirst = if ($choices.Count) { $choices[0].Code } else { '<none>' }
    $out.PickerSeparators = $sep.Count
    $out.PickerTop = if ($sep.Count -eq 1) { (@($choices[1..($sep[0] - 1)] | ForEach-Object Code) -join ',') } else { '' }
    $out.PickerBelow = if ($sep.Count -eq 1) { @($choices[($sep[0] + 1)..($choices.Count - 1)] | ForEach-Object Code | Sort-Object -Unique).Count } else { 0 }
    # Opened for a moment: the list's entries only exist as controls once it has been shown -
    # and it can only be shown while its tab is the selected one, because a TabControl hosts
    # only the selected tab's content. The first version skipped that, read a container that
    # was never made, and [bool]$null passed as "cannot be picked" even with the line enabled.
    $window.SelectTab('AudioLang'); Pump $window
    $picker.IsDropDownOpen = $true; Pump $window; Pump $window
    $container = if ($sep.Count -eq 1) { $picker.ItemContainerGenerator.ContainerFromIndex($sep[0]) } else { $null }
    $out.PickerSeparatorEnabled = if ($null -ne $container) { $container.IsEnabled } else { 'no container' }
    $picker.IsDropDownOpen = $false; Pump $window
    $out.WindowsLanguages = (@([JfLint.Scans.AudioLanguages]::Windows()) | Sort-Object) -join ','
    $out.PickedAtStart = if ($picker -and $picker.SelectedItem) { $picker.SelectedItem.Code } else { '<nothing>' }
    $out.ConfigLanguage = [string]$session.Config.AudioLanguage
    # The user's own pick, from the real state file - read, never written (MaySaveState is off).
    # Once somebody has picked a language in the tab, the start is not the no-language case any
    # more; 2026-09-29 it said "de" and five checks below went red on the user's choice.
    $out.StateLanguage = [string]((Field $window '_state').Text('AudioLanguage'))
    $out.StartHasRun = [bool](Prop $page 'HasRun')
    $out.StartMessage = (MessageShown $page) -join ' | '
    $out.StartHeader = Header

    # --- 2. pick German: no cache yet, so the plugin is asked, and only the plugin ----------
    # Made a real change first when German is already the pick, or setting it would change
    # nothing and start nothing; and the cache emptied, or the startup run's fetch would answer.
    if ($picker.SelectedItem -and $picker.SelectedItem.Code -eq 'de')
    {
        $picker.SelectedItem = @($picker.ItemsSource | Where-Object Code -eq '')[0]
        $null = WaitIdle 30
    }
    $cacheField = Field $window '_audioCache'
    $cacheField.GetType().GetProperty('Last', [System.Reflection.BindingFlags]'NonPublic,Instance').SetValue($cacheField, $null)
    $de = @($picker.ItemsSource | Where-Object Code -eq 'de')[0]
    $picker.SelectedItem = $de
    $out.DeStarted = $running.ContainsKey($key)
    $out.DeSeconds = WaitIdle 60
    $out.DeHasRun = [bool](Prop $page 'HasRun')
    $out.DeMessage = (MessageShown $page) -join ' | '
    $out.DeRows = @(Prop $page 'Rows' | Where-Object { -not $_.IsPlaceholder }).Count
    $out.StateAfterDe = (Field $window '_state').Text('AudioLanguage')

    # --- 3. a made-up fetch, then English: the rows can only have come from the cache ------
    $tTrack = $asm.GetType('JfLint.Scans.AudioTrack', $true)
    $tItem = $asm.GetType('JfLint.Scans.AudioItem', $true)
    $tFetch = $asm.GetType('JfLint.Scans.AudioFetch', $true)
    # $filteredFor: the language the made-up fetch claims the server already filtered for, or $null
    # for one that holds every file.
    function New-PlantedFetch($filteredFor)
    {
        $items = [Activator]::CreateInstance([System.Collections.Generic.List`1].MakeGenericType($tItem))
        foreach ($spec in @(@('probe-a', @('deu')), @('probe-b', @('eng')), @('probe-e', @())))
        {
            $tracks = [Activator]::CreateInstance([System.Collections.Generic.List`1].MakeGenericType($tTrack))
            $langs = [object[]]$spec[1]
            for ($i = 0; $i -lt $langs.Count; $i++) { $tracks.Add([Activator]::CreateInstance($tTrack, [object[]]@($i, $langs[$i], 'ac3', $null, '5.1', 6))) }
            # Every concatenation in brackets: the comma binds tighter than "+" (powershell-traps, 15).
            $items.Add([Activator]::CreateInstance($tItem, [object[]]@($spec[0], ('Probe ' + $spec[0]), ('/probe/' + $spec[0] + '.mkv'), 1, $tracks)))
        }
        [Activator]::CreateInstance($tFetch, [object[]]@($items, [System.Collections.Generic.List[JfLint.ScanFallback]]::new(), $filteredFor))
    }
    $cache = Field $window '_audioCache'
    $lastProperty = $cache.GetType().GetProperty('Last', [System.Reflection.BindingFlags]'NonPublic,Instance')
    $lastProperty.SetValue($cache, (New-PlantedFetch $null))

    $picker.SelectedItem = @($picker.ItemsSource | Where-Object Code -eq 'en')[0]
    $out.EnSeconds = WaitIdle 30
    $out.EnHasRun = [bool](Prop $page 'HasRun')
    $out.EnRows = (@(Prop $page 'Rows' | Where-Object { -not $_.IsPlaceholder } | ForEach-Object { '{0}:{1}' -f $_.ItemId, $_.Rank }) | Sort-Object) -join ' '
    $out.EnPlaceholders = @(Prop $page 'Rows' | Where-Object { $_.IsPlaceholder }).Count
    $out.EnHeader = Header

    # --- 4. back to none: unrun again, rows gone, no count ---------------------------------
    $picker.SelectedItem = @($picker.ItemsSource | Where-Object Code -eq '')[0]
    $null = WaitIdle 30
    $out.NoneHasRun = [bool](Prop $page 'HasRun')
    $out.NoneRows = @(Prop $page 'Rows').Count
    $out.NoneMessage = (MessageShown $page) -join ' | '
    $out.NoneHeader = Header
    $out.StateAfterNone = (Field $window '_state').Text('AudioLanguage')

    # --- 5. a pick while the check runs is carried to its end ------------------------------
    $running[$key] = [JfLint.ScanState]::new()
    $picker.SelectedItem = @($picker.ItemsSource | Where-Object Code -eq 'en')[0]
    $regroup = Field $window '_regroupAfter'
    $out.PendingWhileRunning = $regroup.Contains($key)
    $finish = $window.GetType().GetMethod('FinishScan', [System.Reflection.BindingFlags]'NonPublic,Instance')
    $empty = [System.Collections.Generic.List[JfLint.IScanRow]]::new()
    # FromResult spelled out: inferred from the argument it would be Task<List<…>>, which
    # FinishScan's Task<IReadOnlyList<…>> parameter does not accept.
    $done = [System.Threading.Tasks.Task].GetMethod('FromResult').MakeGenericMethod(
        [System.Collections.Generic.IReadOnlyList[JfLint.IScanRow]]).Invoke($null, @(, $empty))
    $null = $finish.Invoke($window, @($key, $done))
    $out.RegroupStartedAtEnd = $running.ContainsKey($key)
    $out.PendingAfterEnd = $regroup.Contains($key)
    $null = WaitIdle 30
    $out.CarriedRows = (@(Prop $page 'Rows' | Where-Object { -not $_.IsPlaceholder } | ForEach-Object { '{0}:{1}' -f $_.ItemId, $_.Rank }) | Sort-Object) -join ' '

    # --- 6. a fetch the server filtered for German must not be regrouped under French ---------
    # It lacks every file with a German track, so French has to be asked for afresh: the probe
    # rows must be gone, whatever the plugin or the "not measured" line says instead.
    $lastProperty.SetValue($cache, (New-PlantedFetch 'de'))
    $picker.SelectedItem = @($picker.ItemsSource | Where-Object Code -eq 'fr')[0]
    $out.FrSeconds = WaitIdle 60
    $out.FrProbeRows = @(Prop $page 'Rows' | Where-Object { "$($_.ItemId)".StartsWith('probe-') }).Count
    $out.FrHasRun = [bool](Prop $page 'HasRun')
    $out.FrRows = @(Prop $page 'Rows' | Where-Object { -not $_.IsPlaceholder }).Count

    $out.NoLanguageText = $lang.T('TabAudioLangNoLanguage')
    $out.NeedsButtonHead = ($lang.T('TabAudioLangNeedsButton', '\u0001') -split [regex]::Escape('\u0001'))[0]
    $window.Close()
    [pscustomobject]$out
}

$rs = [runspacefactory]::CreateRunspace()
$rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
$ps = [powershell]::Create(); $ps.Runspace = $rs
$null = $ps.AddScript($sb.ToString()).AddArgument($dll)
$r = @($ps.Invoke())[-1]
foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
$ps.Dispose(); $rs.Close()

if ($null -eq $r) { '  FAILED  the probe returned nothing'; exit 1 }

$fail = 0
function Check([string]$what, [bool]$ok, [string]$saw)
{
    if ($ok) { '  ok      {0}' -f $what }
    else { '  FAILED  {0} - saw: {1}' -f $what, $saw; $script:fail++ }
}

Check 'the tab runs on refresh and is not on-demand' ($r.RunsOnRefresh -and -not $r.OnDemand) "RunsOnRefresh=$($r.RunsOnRefresh) OnDemand=$($r.OnDemand)"
Check 'the refresh started it' $r.StartedByRefresh "$($r.StartedByRefresh)"
Check 'the picker is there, "none" first' ($r.PickerFound -and $r.PickerFirst -eq '') "found=$($r.PickerFound) first='$($r.PickerFirst)'"
Check 'the Windows languages on top, then one line' ($r.PickerSeparators -eq 1 -and $r.PickerTop -and
    ((@($r.PickerTop -split ',') | Sort-Object) -join ',') -eq $r.WindowsLanguages) "separators=$($r.PickerSeparators) top='$($r.PickerTop)' windows='$($r.WindowsLanguages)'"
Check 'below the line all 251 languages, the top ones included' ($r.PickerBelow -eq 251) "$($r.PickerBelow)"
Check 'the line cannot be picked' ($r.PickerSeparatorEnabled -is [bool] -and -not $r.PickerSeparatorEnabled) "IsEnabled=$($r.PickerSeparatorEnabled)"
''
if ($r.StateLanguage)
{
    # The tab's pick beats the config, so it is the one the start must show.
    '  the window state names "{0}" (the user''s pick), so the start is not the no-language case' -f $r.StateLanguage
    Check 'the stored pick is the one picked at the start' ($r.PickedAtStart -eq $r.StateLanguage) $r.PickedAtStart
}
elseif ($r.ConfigLanguage)
{
    '  the config names "{0}", so the start is not the no-language case - section skipped' -f $r.ConfigLanguage
}
else
{
    Check 'no language in config or state: "none" is picked' ($r.PickedAtStart -eq '') $r.PickedAtStart
    Check 'and the tab is unrun' (-not $r.StartHasRun) "$($r.StartHasRun)"
    Check 'saying why' (@($r.StartMessage -split ' \| ') -contains $r.NoLanguageText) $r.StartMessage
    Check 'without a count in the header' ($r.StartHeader -notmatch '\(') $r.StartHeader
}
''
Check 'picking German starts the check' $r.DeStarted "$($r.DeStarted)"
Check 'and the pick is remembered in the state' ($r.StateAfterDe -eq 'de') "$($r.StateAfterDe)"
if ($r.DeHasRun)
{
    '  the plugin sends audio tracks: {0} rows in {1:N1} s' -f $r.DeRows, $r.DeSeconds
    Check 'answered from the plugin, not over HTTP' ($r.DeRows -gt 0 -and $r.DeSeconds -lt 30) "rows=$($r.DeRows) seconds=$($r.DeSeconds)"
}
else
{
    Check 'without the plugin field it stays unrun and says why' (@($r.DeMessage -split ' \| ' | Where-Object { $_.StartsWith($r.NeedsButtonHead) }).Count -eq 1) $r.DeMessage
    Check 'and does not fall back to HTTP by itself' ($r.DeSeconds -lt 30) "$($r.DeSeconds) s"
}
''
# Ranks since 6.2.1: 0 no audio track, 1 other languages only, 2 a track that names none.
Check 'English regroups the planted fetch: probe-a has no English track, probe-e none at all' `
    ($r.EnHasRun -and $r.EnRows -eq 'probe-a:1 probe-e:0') "HasRun=$($r.EnHasRun) rows='$($r.EnRows)'"
Check 'the empty "language not stated" group keeps its heading' ($r.EnPlaceholders -eq 1) "$($r.EnPlaceholders)"
Check 'without asking the server' ($r.EnSeconds -lt 10) "$($r.EnSeconds) s"
Check 'and the header now counts' ($r.EnHeader -match '\(') $r.EnHeader
''
Check '"none" puts it back to unrun' (-not $r.NoneHasRun -and $r.NoneRows -eq 0) "HasRun=$($r.NoneHasRun) rows=$($r.NoneRows)"
Check 'saying why' (@($r.NoneMessage -split ' \| ') -contains $r.NoLanguageText) $r.NoneMessage
Check 'and the count leaves the header' ($r.NoneHeader -notmatch '\(') $r.NoneHeader
Check 'an explicit none is stored as empty, so it beats the config' ($r.StateAfterNone -eq '') "'$($r.StateAfterNone)'"
''
Check 'a pick while the check runs is held back' $r.PendingWhileRunning "$($r.PendingWhileRunning)"
Check 'and started when the run ends' ($r.RegroupStartedAtEnd -and -not $r.PendingAfterEnd) "started=$($r.RegroupStartedAtEnd) pending=$($r.PendingAfterEnd)"
Check 'grouping by the language picked during the run' ($r.CarriedRows -eq 'probe-a:1 probe-e:0') "'$($r.CarriedRows)'"
''
Check 'a fetch filtered for German is not regrouped under French' ($r.FrProbeRows -eq 0) "$($r.FrProbeRows) probe row(s)"
'  French instead: {0}' -f $(if ($r.FrHasRun) { '{0} rows in {1:N1} s' -f $r.FrRows, $r.FrSeconds } else { 'not measured' })

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
