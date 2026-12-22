#Requires -Version 7.0
<#
    The restart button's three new pieces, measured rather than looked at:

      1. Ask.YesNo scales with the window's zoom - the whole reason it exists instead of
         MessageBox. Measured on SCREEN pixels via PointToScreen, because ActualWidth is
         the size BEFORE the transform and is the same at every zoom.
      2. Describe puts the progress into a playing line, in hh:mm:ss / hh:mm:ss.
      3. The toolbar button carries the count, and drops it again at zero.

    Nothing here restarts anything: Restart() is never called. The sessions are made up
    locally, so this runs against no server at all.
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
    param($dll, $png)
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

    # Screen size of an element, i.e. AFTER every transform above it.
    function ScreenSize($el)
    {
        $a = $el.PointToScreen([System.Windows.Point]::new(0, 0))
        $b = $el.PointToScreen([System.Windows.Point]::new($el.ActualWidth, $el.ActualHeight))
        [pscustomobject]@{ W = [math]::Round($b.X - $a.X, 1); H = [math]::Round($b.Y - $a.Y, 1) }
    }

    $session = [JfLint.Session]::Open('en')
    $out = [ordered]@{}

    # --- 2. the progress in a line ------------------------------------------------------
    $playing = [JfLint.Ui.ServerControl+SessionInfo]::new(
        'alice', 'Jellyfin Media Player', 'LIVINGROOM', 'SEAL Team S07E08: Mission: Rache',
        'Episode', [datetime]::UtcNow, [timespan]::FromSeconds(1403), [timespan]::FromSeconds(2578), $false)
    $paused = [JfLint.Ui.ServerControl+SessionInfo]::new(
        'gast', 'Web', 'Firefox', 'Dune', 'Movie',
        [datetime]::UtcNow, [timespan]::FromSeconds(90), [timespan]::FromSeconds(9000), $true)
    $idle = [JfLint.Ui.ServerControl+SessionInfo]::new(
        'x', 'Web', 'Chrome', $null, $null, [datetime]::UtcNow.AddHours(-5), $null, $null, $false)

    $sessions = [System.Collections.Generic.List[JfLint.Ui.ServerControl+SessionInfo]]::new()
    $sessions.Add($playing); $sessions.Add($paused); $sessions.Add($idle)

    $lines = @([JfLint.Ui.ServerControl]::Describe($session.Lang, $sessions))
    $out.Lines = $lines
    $out.Progress = $playing.Progress

    # Positive control for the empty case: a session with no times must NOT invent any.
    $out.ProgressWhenUnknown = '[' + $idle.Progress + ']'

    # --- 1. and 3. in the window --------------------------------------------------------
    $window = [JfLint.Ui.MainWindow]::new($session)
    # The four expensive checks are not what this probe is about - measured, they are
    # 72 % of a sweep's scan time. Their tabs are still built and still empty; a tab
    # that never ran is left out of the history rather than written as a zero.
    $window.MaySaveState = $false   # or closing it writes this position over the user's
    $window.SkipSlowScans = $true
    $window.Left = -10000
    $window.Show()
    Pump $window

    $restart = $window.FindName('Toolbar_Main').Items |
        Where-Object { $_ -is [System.Windows.Controls.Button] -and $_.Tag.Key -eq 'Restart' }
    $label = $restart.Content.Children[1]
    $out.LabelPlain = $label.Text

    $window.GetType().GetMethod('ShowPlayingCount', [System.Reflection.BindingFlags]'NonPublic,Instance').
        Invoke($window, @([int]2))
    $out.LabelTwo = $label.Text
    $window.GetType().GetMethod('ShowPlayingCount', [System.Reflection.BindingFlags]'NonPublic,Instance').
        Invoke($window, @([int]0))
    $out.LabelZero = $label.Text

    # The dialog, at two zooms, without ever waiting for a click.
    #
    # It has to be measured from INSIDE it: ShowDialog pushes a dispatcher frame of its own,
    # so nothing after the call runs until it is closed. A timer set up beforehand fires
    # while that frame is pumping, which is the one place both things are true - the dialog
    # is up, and code of ours is running.
    $zoom = $window.FindName('Zoom')
    $sizes = @()
    $script:ringOffsets = @()
    foreach ($factor in 1.0, 1.4)
    {
        $zoom.ScaleX = $factor; $zoom.ScaleY = $factor
        Pump $window

        $script:seen = $null
        $script:tick = 0
        $timer = [System.Windows.Threading.DispatcherTimer]::new()
        $timer.Interval = [timespan]::FromMilliseconds(250)
        $timer.Add_Tick({
            # OwnedWindows, not Application.Current.Windows: there is no Application in a
            # bare runspace, and Current is null.
            $dlg = @($window.OwnedWindows | Where-Object { $_.Title -eq 'probe' })[0]
            if ($dlg)
            {
                $script:tick++
                $dlg.UpdateLayout()
                $script:seen = ScreenSize $dlg.Content

                # The ring, WITHOUT a single Tab having been pressed - which is the whole
                # point: WPF draws a FocusVisualStyle only after real keyboard navigation, so
                # the dialog used to open with the focus somewhere invisible. Drawn by the
                # template it is an ordinary part of the button and can simply be read.
                #
                # Sampled on two SEPARATE ticks, not twice around a Start-Sleep: sleeping
                # blocks the dispatcher, so the animation clock cannot advance either and the
                # first attempt reported a ring standing still that was turning perfectly
                # well. A measurement that stops the thing it measures proves nothing.
                if ($factor -eq 1.0)
                {
                    $btn = [System.Windows.Input.FocusManager]::GetFocusedElement($dlg)
                    $script:ringOn = "$($btn.Content)"
                    $ring = $btn.Template.FindName('Ants', $btn)
                    $script:ringOpacity = $ring.Opacity
                    $script:ringOffsets += $ring.StrokeDashOffset
                    if ($script:tick -lt 2) { return }
                }

                $timer.Stop()

                # And a picture of it, once, so the buttons can be LOOKED at rather than
                # asserted about - a style that resolved to null still measures fine.
                if ($factor -eq 1.0)
                {
                    # DesiredSize, not ActualSize: a window with SizeToContent has not always
                    # finished growing when this fires, and the first picture had the buttons
                    # cut off at the bottom - which looks exactly like a button that is not
                    # there.
                    $el = $dlg.Content
                    $w = [math]::Ceiling([math]::Max($el.ActualWidth, $el.DesiredSize.Width))
                    $h = [math]::Ceiling([math]::Max($el.ActualHeight, $el.DesiredSize.Height))
                    $rtb = [System.Windows.Media.Imaging.RenderTargetBitmap]::new(
                        [int]$w, [int]$h, 96, 96,
                        [System.Windows.Media.PixelFormats]::Pbgra32)
                    $rtb.Render($el)
                    $enc = [System.Windows.Media.Imaging.PngBitmapEncoder]::new()
                    $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($rtb))
                    $fs = [System.IO.File]::Create($png)
                    $enc.Save($fs); $fs.Close()
                }

                $dlg.DialogResult = $false
            }
        })
        $timer.Start()

        $null = [JfLint.Ui.Ask]::YesNo(
            $window, $session.Lang, $zoom, 'probe', 'a question', [string[]]$lines)
        $timer.Stop()
        if (-not $script:seen) { throw 'the dialog was never measured' }
        $sizes += $script:seen
    }

    $out.RingOn = $script:ringOn
    $out.RingOpacity = $script:ringOpacity
    $out.RingOffsets = ($script:ringOffsets | ForEach-Object { [math]::Round($_, 3) }) -join ' -> '
    $out.DialogAt100 = '{0} x {1}' -f $sizes[0].W, $sizes[0].H
    $out.DialogAt140 = '{0} x {1}' -f $sizes[1].W, $sizes[1].H
    $out.ScaleMeasured = [math]::Round($sizes[1].W / $sizes[0].W, 3)

    # The same growth test as the removal dialog's below, from inside ShowDialog again. Forty
    # lines, so the list reaches its cap before the window is made taller; two ticks, because
    # the resize has to be laid out before it can be measured.
    $zoom.ScaleX = 1.0; $zoom.ScaleY = 1.0
    Pump $window
    $script:askGrow = $null
    $script:askPhase = 0
    $timer = [System.Windows.Threading.DispatcherTimer]::new()
    $timer.Interval = [timespan]::FromMilliseconds(250)
    $timer.Add_Tick({
        $dlg = @($window.OwnedWindows | Where-Object { $_.Title -eq 'probe-grow' })[0]
        if (-not $dlg) { return }
        $content = $dlg.Content
        $list = @($content.Children | Where-Object { $_ -is [System.Windows.Controls.ListBox] })[0]
        $bar = @($content.Children | Where-Object {
            $_ -is [System.Windows.Controls.StackPanel] -and $_.Orientation -eq 'Horizontal' })[0]
        if ($script:askPhase -eq 0)
        {
            $script:askBefore = $list.ActualHeight
            $dlg.SizeToContent = [System.Windows.SizeToContent]::Manual
            $dlg.Height = $dlg.ActualHeight + 300
            $script:askPhase = 1
            return
        }

        $timer.Stop()
        $dlg.UpdateLayout()
        $barBottom = $bar.TranslatePoint([System.Windows.Point]::new(0, $bar.ActualHeight), $content).Y
        $script:askGrow = [pscustomobject]@{
            Factor     = 1.0
            ListBefore = [math]::Round($script:askBefore, 1)
            ListAfter  = [math]::Round($list.ActualHeight, 1)
            GapBelow   = [math]::Round($content.ActualHeight - $barBottom, 1)
        }
        $dlg.DialogResult = $false
    })
    $timer.Start()
    $many = [string[]]@(1..40 | ForEach-Object { 'line {0:D2}' -f $_ })
    $null = [JfLint.Ui.Ask]::YesNo($window, $session.Lang, $zoom, 'probe-grow', 'a question', $many)
    $timer.Stop()
    if (-not $script:askGrow) { throw 'the growth test never measured the dialog' }
    $out.AskGrow = $script:askGrow

    # The removal dialog got the transform in the same wrong place, so it is measured here
    # too - it is built without being shown, which is what makes that possible at all.
    $victims = [System.Collections.Generic.List[JfLint.Victim]]::new()
    $victims.Add([JfLint.Victim]::new('id', 'Series', 'a series', '/somewhere', $null))
    $none = [System.Collections.Generic.List[JfLint.Victim]]::new()
    $removalSizes = @()
    $grow = @()
    foreach ($factor in 1.0, 1.4)
    {
        $zoom.ScaleX = $factor; $zoom.ScaleY = $factor
        Pump $window
        $dlg = [JfLint.Ui.Removal]::BuildConfirm($window, $session.Lang, $victims, $none, $zoom)
        $dlg.Left = -10000
        $dlg.Show()
        Pump $window
        $dlg.UpdateLayout()
        $removalSizes += ScreenSize $dlg.Content

        # Does the list take the room when the window is made taller? On 2026-09-26 it did
        # not: 423 entries in a box of fixed height, and the rest of a maximised window empty
        # below the buttons. Resized the way a user resizes it - SizeToContent off, then taller.
        $content = $dlg.Content
        $list = @($content.Children | Where-Object { $_ -is [System.Windows.Controls.ListBox] })[0]
        $bar = @($content.Children | Where-Object {
            $_ -is [System.Windows.Controls.StackPanel] -and $_.Orientation -eq 'Horizontal' })[0]
        $listBefore = $list.ActualHeight
        $dlg.SizeToContent = [System.Windows.SizeToContent]::Manual
        $dlg.Height = $dlg.ActualHeight + 300
        Pump $window
        $dlg.UpdateLayout()
        $barBottom = $bar.TranslatePoint([System.Windows.Point]::new(0, $bar.ActualHeight), $content).Y
        $grow += [pscustomobject]@{
            Factor     = $factor
            ListBefore = [math]::Round($listBefore, 1)
            ListAfter  = [math]::Round($list.ActualHeight, 1)
            GapBelow   = [math]::Round($content.ActualHeight - $barBottom, 1)
        }

        # Who would get the Return. Asked through FocusManager rather than IsKeyboardFocused:
        # an offscreen Show() does not activate the window, so the KEYBOARD focus is nobody's
        # - but the logical focus is set, and that is what decides once it is activated.
        $focused = [System.Windows.Input.FocusManager]::GetFocusedElement($dlg)
        $out.RemovalFocus = if ($focused -is [System.Windows.Controls.Button]) { "$($focused.Content)" }
                            else { $focused.GetType().Name }
        $out.RemovalDefaultIsCancel = $dlg.Content.Children |
            Where-Object { $_ -is [System.Windows.Controls.StackPanel] } |
            ForEach-Object { $_.Children } |
            Where-Object { $_ -is [System.Windows.Controls.Button] -and $_.IsDefault } |
            ForEach-Object { "$($_.Content)" }

        $dlg.Close()
        Pump $window
    }

    $out.RemovalAt100 = '{0} x {1}' -f $removalSizes[0].W, $removalSizes[0].H
    $out.RemovalAt140 = '{0} x {1}' -f $removalSizes[1].W, $removalSizes[1].H
    $out.RemovalScale = [math]::Round($removalSizes[1].W / $removalSizes[0].W, 3)
    $out.RemovalGrow = $grow

    $window.Close()
    [pscustomobject]$out
}

$tmp = Join-Path $root 'tmp'
if (-not (Test-Path $tmp)) { $null = New-Item -ItemType Directory -Path $tmp }
$png = Join-Path $tmp 'ask-dialog.png'

$rs = [runspacefactory]::CreateRunspace()
$rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
$ps = [powershell]::Create(); $ps.Runspace = $rs
$null = $ps.AddScript($sb.ToString()).AddArgument($dll).AddArgument($png)
$r = @($ps.Invoke())[-1]
foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
$ps.Dispose(); $rs.Close()

$r.Lines | ForEach-Object { '  | ' + $_ }
''
'  progress in the row             : {0}' -f $(if ($r.Progress -eq '00:23:23 / 00:42:58') { 'OK  ' + $r.Progress } else { '!! ' + $r.Progress })
'  with no times it stays empty    : {0}' -f $(if ($r.ProgressWhenUnknown -eq '[]') { 'OK' } else { '!! ' + $r.ProgressWhenUnknown })
# The label is COMPOSED from a language key, so the expectation is composed from the same key.
# It was pinned to '*(2)' before, which went red on 2026-09-01 the moment the count was given a
# warning sign - a deliberate change, with its reason written into ShowPlayingCount, and the
# probe stayed red for eleven commits saying nothing anybody acted on. Rewording the button must
# not do that again.
#
# But a check built from the file cannot notice the file losing something, so the two properties
# the key exists FOR are asserted on their own: the count, and the sign that stops it reading as
# a plain number. Delete either from en.json and this goes red while the composed line does not.
$lang = Get-Content (Join-Path $root 'lang\en.json') -Raw | ConvertFrom-Json
$playingLabel = [string]$lang.ToolbarRestartPlaying -f [string]$lang.ToolbarRestart, 2
$warnSign = [char]0x26A0

'  button with nothing playing     : {0}' -f $(if ($r.LabelZero -eq $lang.ToolbarRestart) { 'OK  ' + $r.LabelZero } else { '!! ' + $r.LabelZero + ' - expected ' + $lang.ToolbarRestart })
'  button with two                 : {0}' -f $(if ($r.LabelTwo -eq $playingLabel) { 'OK  ' + $r.LabelTwo } else { '!! ' + $r.LabelTwo + ' - expected ' + $playingLabel })
'  ... and it names the count      : {0}' -f $(if ($r.LabelTwo -match '2') { 'OK' } else { '!! no 2 in ' + $r.LabelTwo })
'  ... and carries the warning     : {0}' -f $(if ($r.LabelTwo.Contains($warnSign)) { 'OK' } else { '!! no U+26A0 in ' + $r.LabelTwo })
$moved = @($r.RingOffsets -split ' -> ')
'  ring is there at once, no Tab   : {0}' -f $(if ($r.RingOpacity -eq 1 -and $r.RingOn -like '*Cancel*') { 'OK  on ' + $r.RingOn } else { '!! opacity ' + $r.RingOpacity + ' on ' + $r.RingOn })
'  ... and it spins                : {0}' -f $(if ($moved.Count -eq 2 -and $moved[0] -ne $moved[1]) { 'OK  ' + $r.RingOffsets } else { '!! standing still: ' + $r.RingOffsets })
'  dialog at 100 %                 : {0}' -f $r.DialogAt100
'  dialog at 140 %                 : {0}' -f $r.DialogAt140
'  it scales with the window       : {0}' -f $(if ([math]::Abs($r.ScaleMeasured - 1.4) -lt 0.05) { 'OK  factor ' + $r.ScaleMeasured } else { '!! factor ' + $r.ScaleMeasured })
$ag = $r.AskGrow
$agOk = ($ag.ListAfter - $ag.ListBefore) -ge 0.9 * 300 -and $ag.GapBelow -le 1
$agDetail = 'list {0} -> {1} (wanted +300), gap below the buttons {2}' -f $ag.ListBefore, $ag.ListAfter, $ag.GapBelow
'  ... list follows the window     : {0}{1}' -f $(if ($agOk) { 'OK  ' } else { '!! ' }), $agDetail
'  removal dialog 100 / 140 %      : {0}  /  {1}' -f $r.RemovalAt100, $r.RemovalAt140
'  ... it scales too               : {0}' -f $(if ([math]::Abs($r.RemovalScale - 1.4) -lt 0.05) { 'OK  factor ' + $r.RemovalScale } else { '!! factor ' + $r.RemovalScale })
'  ... focus sits on               : {0}' -f $(if ($r.RemovalFocus -like '*Cancel*') { 'OK  ' + $r.RemovalFocus } else { '!! ' + $r.RemovalFocus })
'  ... and Enter presses           : {0}' -f $(if ($r.RemovalDefaultIsCancel -like '*Cancel*') { 'OK  ' + $r.RemovalDefaultIsCancel } else { '!! ' + $r.RemovalDefaultIsCancel })
# 300 screen pixels taller is 300 / zoom layout units, since the content carries the zoom. The list
# has to take nearly all of it, and the buttons have to stay at the bottom edge.
foreach ($g in @($r.RemovalGrow))
{
    $want = 300 / $g.Factor
    $ok = ($g.ListAfter - $g.ListBefore) -ge 0.9 * $want -and $g.GapBelow -le 1
    $detail = 'list {0} -> {1} (wanted +{2:N0}), gap below the buttons {3}' -f $g.ListBefore, $g.ListAfter, $want, $g.GapBelow
    $mark = if ($ok) { 'OK  ' } else { '!! ' }
    '  ... list follows the window {0,3} %: {1}{2}' -f ($g.Factor * 100), $mark, $detail
}
'  image                           : {0}' -f $png
