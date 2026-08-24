#Requires -Version 7.0
<#
    The "one folder per episode" tab, and the thing worth checking about a three-stage
    check: that the stages agree.

    The plugin route and the computation here are meant to be two answers to one question -
    that is the entire argument for trusting the fast one. So this runs BOTH and compares
    them, rather than running one and believing it.

    The tab reports two kinds since 2026-08-22, and they are checked apart:

      rank 0   Jellyfin turned the per-episode folders into seasons - the loud kind, and the
               only one the check used to find
      rank 1   the same structure, but the file names carry SxxExx so Jellyfin copes - found
               from the episode paths, not from the symptom

    Rank 1 is the half that is easy to break silently: a bug in the de-duplication would put
    the rank 0 series into both groups, and a floor on the total would not notice.

    Read-only. Costs about fifteen seconds, most of it the episode query.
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
        Zeilen = @($rows | ForEach-Object { '{0}|{1}|{2}' -f $_.Rank, $_.Series, $_.Finding }) | Sort-Object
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

# The comparison below is trivially true when both sides are empty, and so is every check
# that follows. A control on the VERDICT proves the judgement works; it says nothing about
# whether data was put in front of it. So the line is checked before anything is judged.
if (@($route.Zeilen).Count -eq 0 -or @($own.Zeilen).Count -eq 0) {
    '  FEHLER  eine der beiden Stufen lieferte gar keine Zeilen ({0} / {1}) -' -f @($route.Zeilen).Count, @($own.Zeilen).Count
    '          der Vergleich waere leer und trotzdem gruen.'
    exit 1
}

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

# The finding is only worth something if it still finds something. Floors rather than exact
# numbers, because flattening one series is supposed to make them drop.
function Summe($zeilen, $rang) {
    $serien = 0
    $ordner = 0
    foreach ($z in @($zeilen)) {
        $teile = @($z -split '\|')
        if ([int]$teile[0] -ne $rang) { continue }
        $serien++

        # Only the FINDING half. Matching the whole line took the first number anywhere in it,
        # and "Persona 5 The Animation" contributed a 5 instead of its 26 - the sum came out
        # 235 against 261 and still passed the floor, which is how a wrong number survives.
        if ($teile[-1] -match '(\d+)') { $ordner += [int]$Matches[1] }
    }
    return [pscustomobject]@{ Serien = $serien; Ordner = $ordner }
}

$laut = Summe $route.Zeilen 0
$leise = Summe $route.Zeilen 1
''
# A floor of 1, not of 10/200 as when this was written. The two groups age in opposite
# directions and only one of them is a promise worth keeping.
#
# Rank 0 is "Jellyfin read the episodes wrong", and that is a METADATA state: it goes away when
# the entries are identified properly, without a single folder moving. Measured 2026-08-23 it
# was 14 series / 261 folders and rank 1 was 90 / 4,002; on 2026-08-24, after the metadata
# sweeps, it is 2 / 45 against 100 / 4,172. Twelve series moved from the first group to the
# second - the library got better, and the old floor would have called that a failure.
#
# Rank 1 is the structure on disk and does not move unless somebody flattens folders, so its
# floor stays where it was and keeps its meaning.
#
# When rank 0 reaches 0 this control has nothing left to prove and should be replaced by a
# made-up case rather than lowered again: a floor of 0 cannot fail.
'  Rang 0, von Jellyfin verhauen : {0,3} Serien, {1,4} Ordner   {2}' -f $laut.Serien, $laut.Ordner,
    $(if ($laut.Serien -ge 1 -and $laut.Ordner -ge 1) { 'OK' } else { '!! erwartet mindestens 1 Serie und 1 Ordner' })
'  Rang 1, nur unaufgeraeumt     : {0,3} Serien, {1,4} Ordner   {2}' -f $leise.Serien, $leise.Ordner,
    $(if ($leise.Serien -ge 50 -and $leise.Ordner -ge 2000) { 'OK' } else { '!! erwartet mindestens 50 Serien und 2000 Ordner' })

# The one that breaks quietly: a series must be in exactly ONE group. The rank 0 releases
# have the structure as well, so they are excluded from rank 1 by hand - and nothing else
# would notice if that stopped working.
$serienJeRang = @{}
foreach ($z in @($route.Zeilen)) {
    $teile = @($z -split '\|')
    $name = $teile[1]
    if (-not $serienJeRang.ContainsKey($name)) { $serienJeRang[$name] = @() }
    $serienJeRang[$name] += [int]$teile[0]
}
$beides = @($serienJeRang.Keys | Where-Object { @($serienJeRang[$_] | Sort-Object -Unique).Count -gt 1 })
'  keine Serie in beiden Gruppen : {0}' -f $(if ($beides.Count -eq 0) { 'OK' } else { '!! ' + ($beides -join ', ') })
