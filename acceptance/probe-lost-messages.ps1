#Requires -Version 7.0
<#
    The three messages the port had promised in lang\*.json and never sent.

      1. a check that had to take a slower route says so IN THE TAB, not only in the log
      2. a folder that is gone leads to a message instead of Explorer opening Documents
      3. a program that cannot be started leaves a message instead of killing the window

    Nothing here starts Explorer: the case that is exercised is the one where no ancestor
    exists either, which returns before anything is launched. The "opened the parent
    instead" branch would open a window on the user's desktop and is left to a real click.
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

$sb = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll

    function Pump($w)
    {
        $f = [System.Windows.Threading.DispatcherFrame]::new()
        $null = $w.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Background, [action]{ $f.Continue = $false })
        [System.Windows.Threading.Dispatcher]::PushFrame($f)
    }
    function Field($o, $name)
    {
        # A primary-constructor parameter that gets captured lands in a compiler-named
        # field ("<warning>P"), so the plain name is not always there. Null rather than a
        # crash, and the caller looks again by type.
        $f = $o.GetType().GetField($name, [System.Reflection.BindingFlags]'Public,NonPublic,Instance')
        if ($f) { $f.GetValue($o) } else { $null }
    }
    function Call($o, $name, $argList)
    {
        $m = $o.GetType().GetMethod($name, [System.Reflection.BindingFlags]'Public,NonPublic,Instance')
        if (-not $m) { throw ("no method '" + $name + "' on " + $o.GetType().FullName) }
        $m.Invoke($o, $argList)
    }

    $session = [JfLint.Session]::Open('en')
    $out = [ordered]@{}

    # --- 1. the fallback warning, forced by asking for stage 3 ---
    $state = [JfLint.ScanState]::new()
    $options = [JfLint.ScanOptions]::new()
    $options.FirstStage = 3
    $null = $session.Run('duplicates', $state, $options)
    $out.Fallbacks = $state.Fallbacks.Count
    $out.FallbackKinds = (@($state.Fallbacks | ForEach-Object { $_.Kind + '/' + $_.Stage }) -join ', ')

    # what the console got, in English through the language file
    $f = @($state.Fallbacks)[0]
    $out.ConsoleLine = $session.Lang.InEnglish.T(
        $(if ($f.Stage -eq 2) { 'WarnRouteLib' } else { 'WarnRouteSlow' }), $f.Kind, $f.Reason)

    # --- the window: does the tab show it? ---
    $window = [JfLint.Ui.MainWindow]::new($session)
    # The four expensive checks are not what this probe is about - measured, they are
    # 72 % of a sweep's scan time. Their tabs are still built and still empty; a tab
    # that never ran is left out of the history rather than written as a zero.
    $window.SkipSlowScans = $true
    $window.MaySaveState = $false   # or closing it writes this position over the user's
    $window.Left = -10000; $window.Top = -10000
    $window.Show(); Pump $window

    $pages = Field $window '_pages'
    $page = $pages['DupEpisode']
    $out.WarningText = Call $window 'FallbackWarning' @($state)
    Call $page 'ShowWarning' @($out.WarningText)
    Pump $window
    $warn = Field $page 'warning'
    if (-not $warn)
    {
        # A primary-constructor parameter that is captured lands in a compiler-named field,
        # so it has to be found by type instead.
        #
        # "$_ -and" before the property, and Select-Object instead of [0]. This walks EVERY
        # non-public TextBlock field and reads .Text off whatever comes back - a field that
        # has not been assigned yet hands back $null, and under StrictMode that is an error
        # rather than a miss, so one unset field killed the whole probe. The index had the
        # same shape: nothing matching is a legitimate answer here, line 78 already says so.
        $warn = $page.GetType().GetFields([System.Reflection.BindingFlags]'NonPublic,Instance') |
            Where-Object { $_.FieldType -eq [System.Windows.Controls.TextBlock] } |
            ForEach-Object { $_.GetValue($page) } |
            Where-Object { $_ -and $_.Text -like '*plugin*' } |
            Select-Object -First 1
    }
    $out.TabWarningVisible = if ($warn) { "$($warn.Visibility)" } else { 'not found' }
    $out.TabWarningText = if ($warn) { $warn.Text } else { '' }

    # control: no fallbacks -> no warning
    $out.WarningWhenFine = Call $window 'FallbackWarning' @([JfLint.ScanState]::new())

    # --- 2. a path whose ancestors do not exist either ---
    $mappings = [System.Collections.Generic.List[JfLint.PathMapping]]::new()
    $m = [JfLint.PathMapping]::new()
    $m.JellyfinPath = '/probe'
    $m.LocalPath = 'Z:\nowhere'
    $mappings.Add($m)
    $window.GetType().GetField('_paths', [System.Reflection.BindingFlags]'NonPublic,Instance').
        SetValue($window, [JfLint.PathMap]::new($mappings))
    Call $window 'OpenFolder' @([string]'/probe/gone/for/good')
    $out.GoneMessage = $window.FindName('Status_Text').Text

    # --- 3. a program that cannot be started ---
    Call $window 'StartDetached' @([string]'Z:\nowhere\does-not-exist.exe', $null)
    $out.StartFailedMessage = $window.FindName('Status_Text').Text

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

'  fallbacks forced            : {0}  ({1})' -f $r.Fallbacks, $r.FallbackKinds
'  console line (English)      : {0}' -f $r.ConsoleLine
'  banner in the tab           : {0}' -f $(if ($r.TabWarningVisible -eq 'Visible') { 'OK  ' + $r.TabWarningText } else { '!! ' + $r.TabWarningVisible })
'  no fallback, no banner      : {0}' -f $(if ($null -eq $r.WarningWhenFine) { 'OK' } else { '!! ' + $r.WarningWhenFine })
'  folder gone, no ancestor    : {0}' -f $(if ($r.GoneMessage) { 'OK  ' + $r.GoneMessage } else { '!! no message' })
'  start failed                : {0}' -f $(if ($r.StartFailedMessage -and $r.StartFailedMessage -ne $r.GoneMessage) { 'OK  ' + $r.StartFailedMessage } else { '!! no message of its own' })
