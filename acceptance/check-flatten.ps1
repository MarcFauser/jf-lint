#Requires -Version 7.0
<#
    The "one folder per episode" tab, and the thing worth checking about a three-stage
    check: that the stages agree.

    The plugin route and the computation here are meant to be two answers to one question -
    that is the entire argument for trusting the fast one. So this runs BOTH and compares
    them, rather than running one and believing it.

    Read-only. Costs about ten seconds, nearly all of it stage 3.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net10.0-windows\jf-lint.dll'

# Refuse to test a stale build - the checks load the dll directly, so the tool's own
# warning about newer sources never reaches them.
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

$sb = {
    param($dll, $stage)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll
    $s = [JfLint.Session]::Open('en')
    $st = [JfLint.ScanState]::new()
    $o = [JfLint.ScanOptions]::new()
    $o.FirstStage = $stage
    $w = [System.Diagnostics.Stopwatch]::StartNew()
    $rows = @($s.Run('flatten', $st, $o)) | Where-Object { -not $_.IsPlaceholder }
    $w.Stop()
    [pscustomobject]@{
        Sekunden = [math]::Round($w.Elapsed.TotalSeconds, 1)
        Zeilen = @($rows | ForEach-Object { '{0}|{1}' -f $_.Series, $_.Finding }) | Sort-Object
        Fallbacks = @($st.Fallbacks).Count
    }
}

function Run($stage) {
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $null = $ps.AddScript($sb.ToString()).AddArgument($dll).AddArgument($stage)
    $out = @($ps.Invoke())
    foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
    $ps.Dispose(); $rs.Close()
    $out[-1]
}

$route = Run 1
$own = Run 3

'  ueber die Plugin-Route : {0,3} Zeilen in {1,5:N1} s   (Rueckfaelle {2})' -f @($route.Zeilen).Count, $route.Sekunden, $route.Fallbacks
'  hier gerechnet         : {0,3} Zeilen in {1,5:N1} s   (Rueckfaelle {2})' -f @($own.Zeilen).Count, $own.Sekunden, $own.Fallbacks
''

$onlyRoute = @(@($route.Zeilen) | Where-Object { $_ -notin @($own.Zeilen) })
$onlyOwn = @(@($own.Zeilen) | Where-Object { $_ -notin @($route.Zeilen) })

'  nur von der Route   : {0}' -f $onlyRoute.Count
'  nur hier gerechnet  : {0}' -f $onlyOwn.Count
@($onlyRoute + $onlyOwn) | Select-Object -First 6 | ForEach-Object { '    ' + $_ }
''
'  beide Wege gleich   : {0}' -f $(if ($onlyRoute.Count -eq 0 -and $onlyOwn.Count -eq 0) { 'OK' } else { '!! sie widersprechen sich' })
'  Route meldet keinen Rueckfall : {0}' -f $(if ($route.Fallbacks -eq 0) { 'OK' } else { '!! das Plugin hat nicht geantwortet' })
'  Stufe 3 meldet einen          : {0}' -f $(if ($own.Fallbacks -gt 0) { 'OK' } else { '!! dann hat die Messung nicht Stufe 3 gemessen' })

# The finding is only worth something if it still finds something. 14 series and 261
# folders were measured when the rule was agreed; a floor rather than the exact number,
# because flattening one of them is supposed to make it drop.
$total = 0
foreach ($z in @($route.Zeilen)) {
    # Only the FINDING half. Matching the whole line took the first number anywhere in it,
    # and "Persona 5 The Animation" contributed a 5 instead of its 26 - the sum came out
    # 235 against 261 and still passed the floor, which is how a wrong number survives.
    $finding = @($z -split '\|')[-1]
    if ($finding -match '(\d+)') { $total += [int]$Matches[1] }
}
'  Serien gefunden               : {0,3}   {1}' -f @($route.Zeilen).Count, $(if (@($route.Zeilen).Count -ge 10) { 'OK' } else { '!! erwartet mindestens 10' })
'  Episodenordner insgesamt      : {0,3}   {1}' -f $total, $(if ($total -ge 200) { 'OK' } else { '!! erwartet mindestens 200' })
