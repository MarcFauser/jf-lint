#Requires -Version 7.0
<#
    The "Copy rows" entry, measured rather than looked at.

    The claim under test is narrow: Ctrl+C ALREADY worked in every grid, the app log
    included, and what was added is a way to reach it. So the probe does not check that a
    menu entry exists - it checks that the entry is wired to the same command the key runs,
    that it points at its OWN grid, and that the command actually produces the text of a
    log row.

      1. Both log tabs carry the menu, with exactly one entry and no stray separator.
      2. A findings tab still carries all three, separated, with none at either end.
      3. Every entry's CommandTarget is the grid it was built for - a shared target would
         copy from whichever grid happened to be first.
      4. CanExecute answers FALSE with nothing selected and TRUE with a row selected. Both
         directions, because an entry that is always live and one that is always dead look
         the same from a single measurement.
      5. The command run on a log row yields that row's text.

    NOTE ON THE CLIPBOARD: step 5 has to run the real command, which writes to the
    clipboard - a shared, single-owner resource that belongs to the user. The previous
    contents are saved first and restored in a finally, so an exception between the two
    cannot leave them gone. If they cannot be saved - another program holds the clipboard, or
    nothing in it can be read - step 5 does not run and the probe says so. Until 2026-12-22 it
    ran anyway, cleared the clipboard at the end and called that intact.

    Nothing here talks to the server: the log rows are written locally with Log.Info.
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

    function Pump($w)
    {
        $frame = [System.Windows.Threading.DispatcherFrame]::new()
        $null = $w.Dispatcher.BeginInvoke(
            [System.Windows.Threading.DispatcherPriority]::Background,
            [action] { $frame.Continue = $false })
        [System.Windows.Threading.Dispatcher]::PushFrame($frame)
    }

    # Every DataGrid the window built, by the name BuildTab gives it ("Grid_" + tab key).
    # Walked over the LOGICAL tree: a tab that has never been shown has no visual tree yet,
    # and its grid is exactly the one this probe is about.
    function AllGrids($node, $bag)
    {
        foreach ($child in [System.Windows.LogicalTreeHelper]::GetChildren($node))
        {
            if ($child -is [System.Windows.DependencyObject])
            {
                if ($child -is [System.Windows.Controls.DataGrid]) { $bag[$child.Name] = $child }
                AllGrids $child $bag
            }
        }
    }

    # What a menu looks like, as a string that survives the runspace boundary.
    function Shape($menu)
    {
        if ($null -eq $menu) { return '<no menu>' }
        $parts = foreach ($i in $menu.Items)
        {
            if ($i -is [System.Windows.Controls.Separator]) { '---' }
            elseif ($i -is [System.Windows.Controls.MenuItem]) { [string]$i.Header }
            else { '?' }
        }
        return ($parts -join ' | ')
    }

    $session = [JfLint.Session]::Open('en')

    # Two rows in the app log before the window opens, so its grid has something to copy.
    [JfLint.Log]::Info('probe row one')
    [JfLint.Log]::Info('probe row two')

    $window = [JfLint.Ui.MainWindow]::new($session)
    $window.MaySaveState = $false   # or closing it writes this position over the user's
    $window.SkipSlowScans = $true
    $window.Left = -10000
    $window.Show()
    Pump $window

    $grids = @{}
    AllGrids $window $grids

    $out = [ordered]@{}
    $out.GridNames = ($grids.Keys | Sort-Object) -join ', '

    foreach ($needed in 'Grid_AppLog', 'Grid_Log')
    {
        if (-not $grids.ContainsKey($needed)) { throw "no $needed among: $($out.GridNames)" }
    }

    $appLog = $grids['Grid_AppLog']
    $srvLog = $grids['Grid_Log']

    # Any findings grid, picked rather than named: the tab keys are free to change, and a
    # probe pinned to one of them goes red for a rename instead of for a defect. The "_Ok"
    # panes are excluded because they are a second grid on a tab, not a tab of their own.
    $findingName = @($grids.Keys |
        Where-Object { $_ -notin 'Grid_AppLog', 'Grid_Log' -and $_ -notlike '*_Ok' } |
        Sort-Object)[0]
    if ($null -eq $findingName) { throw "no findings grid among: $($out.GridNames)" }
    $out.FindingGrid = $findingName
    $finding = $grids[$findingName]

    $out.AppLogShape = Shape $appLog.ContextMenu
    $out.SrvLogShape = Shape $srvLog.ContextMenu
    $out.FindingShape = Shape $finding.ContextMenu

    # 3. Each copy entry must target its own grid, not a shared one.
    function CopyItem($grid)
    {
        if ($null -eq $grid.ContextMenu) { return $null }
        foreach ($i in $grid.ContextMenu.Items)
        {
            if ($i -is [System.Windows.Controls.MenuItem] -and
                $i.Command -eq [System.Windows.Input.ApplicationCommands]::Copy) { return $i }
        }
        return $null
    }

    $appItem = CopyItem $appLog
    $out.AppLogHasCopyCommand = $null -ne $appItem
    $out.AppLogTargetsOwnGrid = $null -ne $appItem -and [object]::ReferenceEquals($appItem.CommandTarget, $appLog)
    $srvItem = CopyItem $srvLog
    $out.SrvLogTargetsOwnGrid = $null -ne $srvItem -and [object]::ReferenceEquals($srvItem.CommandTarget, $srvLog)
    $findItem = CopyItem $finding
    $out.FindingTargetsOwnGrid = $null -ne $findItem -and [object]::ReferenceEquals($findItem.CommandTarget, $finding)

    # 4. Both directions on the same grid.
    $appLog.UnselectAll()
    Pump $window
    $out.CanExecuteWithNothing = [System.Windows.Input.ApplicationCommands]::Copy.CanExecute($null, $appLog)

    $out.AppLogRowCount = $appLog.Items.Count
    if ($appLog.Items.Count -gt 0)
    {
        $appLog.SelectedItem = $appLog.Items[0]
        Pump $window
    }

    $out.CanExecuteWithRow = [System.Windows.Input.ApplicationCommands]::Copy.CanExecute($null, $appLog)

    # 5. Run it for real, with the user's clipboard put back afterwards no matter what.
    #
    # The obvious version of this LOSES the clipboard, measured on the first run: the object
    # from GetDataObject() is a wrapper around the owning process's data and is dead the
    # moment Clear() runs, so handing it back fails with CLIPBRD_E_CANT_OPEN. Both halves
    # below are that failure's fix - materialise every format first, and retry the write,
    # because the clipboard has one owner at a time and WPF may still be holding it.
    #
    # An empty text is an answer (nothing there, or no text in it), $null is none: the
    # clipboard could not be opened. The two must not meet, or "could not read it" ends as
    # "it was empty" and the restore clears what the user had.
    function ReadText
    {
        for ($try = 1; $try -le 20; $try++)
        {
            try { return [string][System.Windows.Clipboard]::GetText() }
            catch { Start-Sleep -Milliseconds 100 }
        }

        return $null
    }

    $savedText = ReadText
    $saved = $null
    $offered = 0
    try
    {
        $live = [System.Windows.Clipboard]::GetDataObject()
        if ($null -ne $live)
        {
            $copy = [System.Windows.DataObject]::new()
            foreach ($fmt in $live.GetFormats())
            {
                # Per format, because a single unreadable one must not cost the others. Some
                # formats throw on GetData by design (they are not serializable out of the
                # owning process), and there is nothing to do about those but skip them.
                $offered++
                try
                {
                    $value = $live.GetData($fmt)
                    if ($null -ne $value) { $copy.SetData($fmt, $value); $saved = $copy }
                }
                catch { }
            }
        }
    }
    catch { $savedText = $null }

    $out.ClipboardSaved = $null -ne $savedText -and ($null -ne $saved -or $offered -eq 0)
    if (-not $out.ClipboardSaved)
    {
        $window.Close()
        return [pscustomobject]$out
    }

    function Restore($obj)
    {
        for ($try = 1; $try -le 10; $try++)
        {
            try
            {
                if ($null -eq $obj) { [System.Windows.Clipboard]::Clear() }
                else { [System.Windows.Clipboard]::SetDataObject($obj, $true) }
                return $true
            }
            catch { Start-Sleep -Milliseconds 120 }
        }

        return $false
    }

    try
    {
        # A sentinel rather than Clear(), and a wait rather than a single read. Measured:
        # Clear() immediately before the copy makes the run FLICKER - one run in three came
        # back with an empty clipboard and a green build, because the clipboard has one
        # owner at a time and WPF's copy swallows the failure to take it. The sentinel is
        # the same control without the contention: if it is still there afterwards, the
        # copy did nothing.
        $sentinel = 'PROBE-SENTINEL-' + [guid]::NewGuid().ToString('N')
        $null = Restore ([System.Windows.DataObject]::new([System.Windows.DataFormats]::Text, $sentinel))

        [System.Windows.Input.ApplicationCommands]::Copy.Execute($null, $appLog)
        Pump $window

        $got = $sentinel
        for ($wait = 1; $wait -le 20 -and $got -eq $sentinel; $wait++)
        {
            Start-Sleep -Milliseconds 50
            try { $got = [System.Windows.Clipboard]::GetText() } catch { }
            Pump $window
        }

        $out.Copied = if ($got -eq $sentinel) { '' } else { $got }
        $out.SentinelSurvived = ($got -eq $sentinel)
    }
    finally
    {
        $out.Restored = Restore $saved

        # The restore is itself asserted, not assumed: it failed on the first run and said
        # so only because the exception happened to surface. "Put it back" and "it is back"
        # are two statements, and only the second is worth anything to the user.
        #
        # Asked until it is back, for three seconds at most. A single read straight after the
        # write fails while another program looks at what was just written (a clipboard history
        # does), and that read "<empty>" on 2026-12-21 over a clipboard that was intact.
        $after = $null
        for ($wait = 1; $wait -le 30; $wait++)
        {
            try { $after = [System.Windows.Clipboard]::GetText() } catch { $after = $null }
            if ($savedText -ceq $after) { break }
            Start-Sleep -Milliseconds 100
        }

        # Something without text in it - a picture, files - has to be there again too.
        $there = 0
        try { $there = @([System.Windows.Clipboard]::GetDataObject().GetFormats()).Count } catch { $there = 0 }
        $out.ClipboardIntact = ($savedText -ceq $after) -and ($null -eq $saved -or $there -gt 0)

        # What it held is the user's business and not for a log: only how much it was.
        $out.ClipboardWas = '{0} character(s), {1} format(s)' -f $savedText.Length, $offered
        $out.ClipboardNow = if ($null -eq $after) { 'not readable' } else { '{0} character(s), {1} format(s), after {2} read(s)' -f $after.Length, $there, [Math]::Min($wait, 30) }
    }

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

# The labels come from the language file rather than being pinned here: rewording the entry
# is allowed, losing it is not.
$lang = Get-Content (Join-Path $root 'lang\en.json') -Raw | ConvertFrom-Json
$copy = [string]$lang.CtxCopyRows
$diag = [string]$lang.CtxCopyDiag
$remove = [string]$lang.ToolbarRemove

$wantLog = $copy
$wantFinding = '{0} | --- | {1} | --- | {2}' -f $copy, $diag, $remove

function Say($label, $ok, $detail) { '  {0,-34}: {1}' -f $label, $(if ($ok) { 'OK  ' + $detail } else { '!! ' + $detail }) }

Say 'app log menu'        ($r.AppLogShape -eq $wantLog)   $r.AppLogShape
Say 'server log menu'     ($r.SrvLogShape -eq $wantLog)   $r.SrvLogShape
Say 'findings menu'       ($r.FindingShape -eq $wantFinding) $r.FindingShape
Say 'entry runs Copy'     $r.AppLogHasCopyCommand         ([string]$r.AppLogHasCopyCommand)
Say 'app log targets own' $r.AppLogTargetsOwnGrid         ([string]$r.AppLogTargetsOwnGrid)
Say 'server log targets own' $r.SrvLogTargetsOwnGrid      ([string]$r.SrvLogTargetsOwnGrid)
Say 'findings targets own' $r.FindingTargetsOwnGrid       ([string]$r.FindingTargetsOwnGrid)
Say 'dead with no selection' (-not $r.CanExecuteWithNothing) ('CanExecute=' + $r.CanExecuteWithNothing)
Say 'live with a row'     $r.CanExecuteWithRow            ('CanExecute=' + $r.CanExecuteWithRow + ', ' + $r.AppLogRowCount + ' row(s)')
if (-not $r.ClipboardSaved)
{
    Say 'clipboard has the row' $false 'not measured: the clipboard could not be saved first, so it was left alone'
    return
}
Say 'clipboard has the row' ($r.Copied -like '*probe row*') (($r.Copied -replace "`r`n", ' / ').Trim())
Say 'user clipboard put back' ($r.Restored -and $r.ClipboardIntact) ('was [{0}] now [{1}]' -f $r.ClipboardWas, $r.ClipboardNow)
