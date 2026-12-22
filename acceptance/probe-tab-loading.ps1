#Requires -Version 7.0
<#
    Does a tab whose scan is still running actually look different?

    Three things have to hold, and only the first is obvious:

      the tag is SET     while the scan runs, the TabItem carries Tag = "loading"
      the tag is CLEARED afterwards - and for every tab of that scan, not only the ones
                         that found something
      the tag PAINTS     the template trigger resolves "loading" to the amber brush. This is
                         the one a typo breaks silently: a misspelt resource key or a trigger
                         on the wrong value changes nothing visible and throws nothing, so a
                         green build and a correct tag would still leave the strip grey.

    The third is checked in BOTH directions and against a third value, because "the
    background changed" is not the claim - the claim is that each tag paints ITS OWN colour.
    A trigger that fires on everything would pass a one-sided check.

    Opens the real window offscreen. Read-only; it runs the fast scans and nothing else.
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
        $f = [System.Windows.Threading.DispatcherFrame]::new()
        $null = $w.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Background, [action]{ $f.Continue = $false })
        [System.Windows.Threading.Dispatcher]::PushFrame($f)
    }

    $session = [JfLint.Session]::Open('en')
    $window = [JfLint.Ui.MainWindow]::new($session)
    $window.SkipSlowScans = $true
    $window.MaySaveState = $false   # or closing it writes this position over the user's
    $window.Left = -10000; $window.Top = -10000
    $window.Show()

    $tabs = $window.FindName('Tabs_Main')
    $ergebnis = @{ GesehenWaehrend = 0; MaxGleichzeitig = 0 }

    $script:done = $false
    $window.add_AllScansFinished({ $script:done = $true })

    # Sampled in the wait loop rather than once: the fast scans finish in well under a
    # second, so a single probe after one pump could easily land after all of them and
    # report a clean zero - which would read as "the tag is never set".
    $deadline = [datetime]::UtcNow.AddMinutes(4)
    while (-not $script:done -and [datetime]::UtcNow -lt $deadline)
    {
        $n = 0
        foreach ($t in $tabs.Items) { if ("$($t.Tag)" -eq 'loading') { $n++ } }
        if ($n -gt 0) { $ergebnis.GesehenWaehrend++ }
        if ($n -gt $ergebnis.MaxGleichzeitig) { $ergebnis.MaxGleichzeitig = $n }
        Pump $window
        Start-Sleep -Milliseconds 30
    }
    if (-not $script:done) { throw 'the scans did not finish' }
    Pump $window

    $ergebnis.NachherLoading = @($tabs.Items | Where-Object { "$($_.Tag)" -eq 'loading' }).Count
    $ergebnis.Tabs = @($tabs.Items).Count

    # --- does the trigger paint? Asked of a real TabItem in the real template. -----------
    $tab = @($tabs.Items)[1]
    $tabs.SelectedIndex = 0
    Pump $window; $window.UpdateLayout()
    $null = $tab.ApplyTemplate()

    function Farbe($tab, $wert, $w)
    {
        $tab.Tag = $wert
        Pump $w; $w.UpdateLayout()
        $shell = $tab.Template.FindName('Shell', $tab)
        if ($null -eq $shell) { return 'KEIN Shell' }
        $b = $shell.Background
        if ($b -is [System.Windows.Media.LinearGradientBrush])
        {
            return ($b.GradientStops | ForEach-Object { $_.Color.ToString() }) -join ','
        }
        return "$b"
    }

    $ergebnis.Idle = Farbe $tab $null $window
    $ergebnis.Hits = Farbe $tab 'hits' $window
    $ergebnis.Loading = Farbe $tab 'loading' $window
    $ergebnis.Unsinn = Farbe $tab 'quatsch' $window
    $tab.Tag = $null

    $window.Close()
    return $ergebnis
}

$rs = [runspacefactory]::CreateRunspace(); $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
$ps = [powershell]::Create(); $ps.Runspace = $rs
$null = $ps.AddScript($sb.ToString()).AddArgument($dll)
$out = @($ps.Invoke())
foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
$ps.Dispose(); $rs.Close()
if ($out.Count -eq 0) { '  FAILED  the probe returned nothing'; exit 1 }
$r = $out[-1]

$fail = 0
function Check([string]$was, [bool]$ok, [string]$gesehen)
{
    if ($ok) { '  ok      {0}' -f $was } else { '  FAILED  {0} - saw: {1}' -f $was, $gesehen; $script:fail++ }
}

'  {0} tabs, loading seen in {1} sample(s), at most {2} at once' -f $r.Tabs, $r.GesehenWaehrend, $r.MaxGleichzeitig
Check 'a running scan tags its tab' ($r.GesehenWaehrend -gt 0) 'never seen'
Check 'nothing is left tagged loading afterwards' ($r.NachherLoading -eq 0) "$($r.NachherLoading) tab(s)"

''
'  idle    {0}' -f $r.Idle
'  hits    {0}' -f $r.Hits
'  loading {0}' -f $r.Loading
'  nonsense{0}' -f $r.Unsinn
Check 'loading paints its own colour' ($r.Loading -ne $r.Idle -and $r.Loading -ne $r.Hits) $r.Loading
Check 'hits still paints its own' ($r.Hits -ne $r.Idle -and $r.Hits -ne $r.Loading) $r.Hits

# The control: a tag nobody styled has to fall back to idle. Without it, a trigger that
# fires on ANY tag would pass both checks above.
Check 'an unstyled tag falls back to idle' ($r.Unsinn -eq $r.Idle) $r.Unsinn
Check 'loading is the amber one' ($r.Loading -like '*FFF7E3A1*') $r.Loading

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
