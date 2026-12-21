#Requires -Version 7.0
<#
    The "folded onto another episode" tab, and the one thing that decides whether it is right:
    which files it calls foreign and which it leaves alone.

    ASSERTED SYNTHETICALLY, REPORTED LIVE - on purpose, and the project has paid for that
    lesson three times. This tab is meant to empty: its only case today is 9-1-1, and the fix
    is a rename. A floor on the live count would go red for the one reason a check must never
    go red, so the live number is printed and judged nowhere.

    StackedSources.Stack is a public record with two pure properties, so the split can be
    exercised without a server - which is also the only way to test the cases this library
    does not happen to hold.

    Read-only. Costs about thirty seconds, almost all of it the episode query.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

$fehler = 0
function Pruefe([string]$was, [bool]$ok, [string]$gesehen = '')
{
    if ($ok) { '  {0,-62} OK' -f $was }
    else { '  {0,-62} !! {1}' -f $was, $gesehen; $script:fehler++ }
}

# --- 1. Die Aufteilung, an erfundenen Faellen ---------------------------------------------
$sb = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll

    $fileType = [JfLint.Scans.StackedSources+StackedFile]
    $listOpen = [System.Type]::GetType('System.Collections.Generic.List`1')
    function Datei($p, $bestaetigt) { [Activator]::CreateInstance($fileType, @($p, $null, $null, $null, [bool]$bestaetigt)) }

    function Stapel($eigen, $dateien)
    {
        $list = [Activator]::CreateInstance($listOpen.MakeGenericType($fileType))
        foreach ($d in $dateien) { $null = $list.Add($d) }
        return [Activator]::CreateInstance(
            [JfLint.Scans.StackedSources+Stack], @('id-1', 'Erfundene Serie', [int]1, [int]1, $eigen, $list))
    }

    $ergebnis = @{}

    # a) zwei Fassungen EINER Folge: beide gehoeren dazu, keine ist fremd
    $a = Stapel '/m/show.s01e01.mkv' @((Datei '/m/show.s01e01.mkv' $true), (Datei '/m/show.s01e01.repack.mkv' $true))
    $ergebnis['a_belonging'] = @($a.Belonging).Count
    $ergebnis['a_foreign'] = @($a.Foreign).Count

    # b) eine ANDERE Folge dazugestapelt: genau die ist fremd
    $b = Stapel '/m/show.s01e01.mkv' @((Datei '/m/show.s01e01.mkv' $true), (Datei '/m/show.s01e02.mkv' $false))
    $ergebnis['b_belonging'] = @($b.Belonging).Count
    $ergebnis['b_foreign'] = @($b.Foreign).Count
    $ergebnis['b_foreign_pfad'] = @($b.Foreign)[0].Path

    # c) der 9-1-1-Fall: die EIGENE Datei nennt selbst keine Nummer und muss trotzdem bleiben
    $c = Stapel '/m/tvs-911-201.mkv' @(
        (Datei '/m/tvs-911-201.mkv' $false), (Datei '/m/tvs-911-202.mkv' $false), (Datei '/m/tvs-911-203.mkv' $false))
    $ergebnis['c_belonging'] = @($c.Belonging).Count
    $ergebnis['c_foreign'] = @($c.Foreign).Count
    $ergebnis['c_belonging_pfad'] = @($c.Belonging)[0].Path

    # d) das Muster selbst, in beide Richtungen
    $ergebnis['d_trifft'] = [JfLint.Scans.StackedSources]::NumberInName('/m/tvs-show-avc-s04e01.Titel.mkv').ToString()
    $ergebnis['d_trifft_nicht'] = $null -eq [JfLint.Scans.StackedSources]::NumberInName('/m/tvs-show-avc-401.Titel.mkv')
    return $ergebnis
}

$rs = [runspacefactory]::CreateRunspace(); $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
$ps = [powershell]::Create(); $ps.Runspace = $rs
$null = $ps.AddScript($sb.ToString()).AddArgument($dll)
$out = @($ps.Invoke())
foreach ($e in $ps.Streams.Error) { "  ERROR: $e"; $fehler++ }
$ps.Dispose(); $rs.Close()
if ($out.Count -eq 0) { '  FAILED  the synthetic run returned nothing'; exit 1 }
$r = $out[-1]

'--- the split, on invented stacks ---'
Pruefe 'two versions of one episode: both belong, none foreign' (($r['a_belonging'] -eq 2) -and ($r['a_foreign'] -eq 0)) "$($r['a_belonging'])/$($r['a_foreign'])"
Pruefe 'a different episode stacked on: exactly that one is foreign' (($r['b_belonging'] -eq 1) -and ($r['b_foreign'] -eq 1)) "$($r['b_belonging'])/$($r['b_foreign'])"
Pruefe 'and it is the right file' ($r['b_foreign_pfad'] -eq '/m/show.s01e02.mkv') $r['b_foreign_pfad']

# The case the rule exists for, and the one that would be easiest to get wrong: NO file names
# a number, the item's own included. Its own must survive anyway - dropping it because the
# release group writes -201 would lose a real episode.
Pruefe 'no name carries a number: the own file still belongs' (($r['c_belonging'] -eq 1) -and ($r['c_foreign'] -eq 2)) "$($r['c_belonging'])/$($r['c_foreign'])"
Pruefe 'and the one that belongs is the item own file' ($r['c_belonging_pfad'] -eq '/m/tvs-911-201.mkv') $r['c_belonging_pfad']

'--- the pattern, both directions ---'
Pruefe 'sXXeYY in a name is read' ($r['d_trifft'] -eq '(4, 1)') $r['d_trifft']
Pruefe 'a bare three-digit number is NOT read as one' ([bool]$r['d_trifft_nicht']) 'it matched'

# --- 2. What the library holds right now - reported, judged nowhere ----------------------
''
'--- the live library, for information ---'
$sb2 = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll
    $s = [JfLint.Session]::Open('en')
    $st = [JfLint.ScanState]::new()
    $rows = @($s.Run('folded', $st, [JfLint.ScanOptions]::new()))
    $echt = @($rows | Where-Object { -not $_.IsPlaceholder })
    [pscustomobject]@{
        Zeilen = $echt.Count
        Serien = @($echt | ForEach-Object { $_.Series } | Sort-Object -Unique)
        Platzhalter = @($rows | Where-Object { $_.IsPlaceholder }).Count
    }
}
$rs2 = [runspacefactory]::CreateRunspace(); $rs2.ApartmentState = 'STA'; $rs2.ThreadOptions = 'ReuseThread'; $rs2.Open()
$ps2 = [powershell]::Create(); $ps2.Runspace = $rs2
$null = $ps2.AddScript($sb2.ToString()).AddArgument($dll)
$out2 = @($ps2.Invoke())
foreach ($e in $ps2.Streams.Error) { "  ERROR: $e"; $fehler++ }
$ps2.Dispose(); $rs2.Close()
if ($out2.Count -gt 0)
{
    $l = $out2[-1]
    '  {0} file(s) with no entry of their own, across {1} series (no floor - this tab is meant to empty)' -f $l.Zeilen, @($l.Serien).Count
    foreach ($s in $l.Serien) { '     {0}' -f $s }
    # The one thing the live half DOES assert: an empty tab still has to show its heading,
    # because a missing header reads exactly like a check that was never made.
    Pruefe 'an empty result still holds its group open' ($l.Zeilen -gt 0 -or $l.Platzhalter -eq 1) "rows $($l.Zeilen), placeholders $($l.Platzhalter)"
}

''
if ($fehler -gt 0) { '{0} CHECK(S) FAILED' -f $fehler; exit 1 }
'all checks passed'
