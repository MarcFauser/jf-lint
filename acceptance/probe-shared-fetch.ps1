#Requires -Version 7.0
<#
    The shared library fetch: does it hand out the SAME rows, and does it fetch only once?

    Three things, and the middle one is the whole point:

      same answer    a scan reading the snapshot must produce exactly the rows it produced
                     from its own query. Compared as a SET, not as a count - two numbers
                     agreeing is the weaker claim, and this is a change to where data comes
                     from, which is precisely where a set can shift without a count moving.
      fetched ONCE   the second consumer must not pay again. Measured on the clock, because
                     "it returned the same list" would also be true of a second fetch.
      lazy           a snapshot nobody reads must never touch the server. A sweep that skips
                     the slow scans would otherwise pay 56 s for nothing.

    Read-only. Costs about a minute and a half, most of it the one shared query.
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

    $s = [JfLint.Session]::Open('en')
    $o = [JfLint.ScanOptions]::new()

    function Schluessel($rows)
    {
        return @($rows | Where-Object { -not $_.IsPlaceholder } |
            ForEach-Object { '{0}|{1}|{2}' -f $_.Series, $_.Finding, $_.JellyfinFolder }) | Sort-Object
    }

    # --- ohne Abruf, wie bisher ------------------------------------------------------------
    $w = [System.Diagnostics.Stopwatch]::StartNew()
    $ohne = @($s.Run('titleshift', [JfLint.ScanState]::new(), $o, $null))
    $w.Stop()
    $ohneS = $w.Elapsed.TotalSeconds

    # --- mit Abruf ---------------------------------------------------------------------------
    $snap = [JfLint.Scans.LibrarySnapshot]::new($s.Client)
    $vorher = $snap.Fetched

    $w = [System.Diagnostics.Stopwatch]::StartNew()
    $mit1 = @($s.Run('titleshift', [JfLint.ScanState]::new(), $o, $snap))
    $w.Stop()
    $mit1S = $w.Elapsed.TotalSeconds
    $nachher = $snap.Fetched

    # Derselbe Abruf ein zweites Mal - das ist der zweite Verbraucher.
    $w = [System.Diagnostics.Stopwatch]::StartNew()
    $mit2 = @($s.Run('titleshift', [JfLint.ScanState]::new(), $o, $snap))
    $w.Stop()
    $mit2S = $w.Elapsed.TotalSeconds

    # --- und einer, den niemand liest --------------------------------------------------------
    $faul = [JfLint.Scans.LibrarySnapshot]::new($s.Client)
    Start-Sleep -Milliseconds 200
    $faulGeholt = $faul.Fetched

    return [pscustomobject]@{
        OhneS = $ohneS; Mit1S = $mit1S; Mit2S = $mit2S
        VorherGeholt = $vorher; NachherGeholt = $nachher; FaulGeholt = $faulGeholt
        Ohne = Schluessel $ohne
        Mit1 = Schluessel $mit1
        Mit2 = Schluessel $mit2
        Zeilen = @(Schluessel $ohne).Count
    }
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

'  own query   {0,6:N1} s' -f $r.OhneS
'  shared, 1st {0,6:N1} s   (includes the one fetch)' -f $r.Mit1S
'  shared, 2nd {0,6:N1} s   (must not fetch again)' -f $r.Mit2S
''

# Ohne Zeilen ist jeder Mengenvergleich darunter leer und gruen.
Check 'the scan returned something at all' ($r.Zeilen -gt 0) "$($r.Zeilen) rows"

$nurOhne = @(@($r.Ohne) | Where-Object { $_ -notin @($r.Mit1) })
$nurMit = @(@($r.Mit1) | Where-Object { $_ -notin @($r.Ohne) })
Check 'shared and own query give the SAME rows' (($nurOhne.Count -eq 0) -and ($nurMit.Count -eq 0)) "only-own $($nurOhne.Count), only-shared $($nurMit.Count)"
foreach ($x in @(($nurOhne + $nurMit) | Select-Object -First 4)) { '            {0}' -f $x }

$zweiUnterschied = @(@($r.Mit1) | Where-Object { $_ -notin @($r.Mit2) }).Count
Check 'and the second read gives them again' ($zweiUnterschied -eq 0) "$zweiUnterschied differ"

Check 'nothing was fetched before the first read' (-not $r.VorherGeholt) 'already fetched'
Check 'something was after it' ([bool]$r.NachherGeholt) 'still not fetched'
Check 'a snapshot nobody reads never asks the server' (-not $r.FaulGeholt) 'it fetched anyway'

# Die Zeit ist hier das Messgeraet, nicht die Zierde: "es kam dieselbe Liste zurueck" waere
# auch bei einem zweiten Abruf wahr. Nur die Dauer trennt geteilt von neu geholt.
Check 'the second consumer pays nothing (< 1/5 of the first)' ($r.Mit2S -lt $r.Mit1S / 5) ('{0:N1} s vs {1:N1} s' -f $r.Mit2S, $r.Mit1S)

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
