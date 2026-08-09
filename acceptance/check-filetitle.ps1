#Requires -Version 7.0
<#
    The "title is the file name" rule, against the families that decide it.

    Two of them must be ABSENT and four must be PRESENT, and both directions matter equally:
    a rule that reports everything and a rule that reports nothing both look like a pass if
    only one direction is checked.

    The two false-positive families were found by the plugin side reviewing the spec, not by
    this library complaining - which is why they are written down here rather than trusted to
    stay fixed.

    Read-only: one query, no writes.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net10.0-windows\jf-lint.dll'

$sb = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll
    $s = [JfLint.Session]::Open('en')
    $st = [JfLint.ScanState]::new()
    @($s.Run('filetitle', $st)) | Where-Object { -not $_.IsPlaceholder } |
        ForEach-Object { [pscustomobject]@{ Name = $_.Series; Finding = $_.Finding; Path = $_.JellyfinFolder } }
}

$rs = [runspacefactory]::CreateRunspace()
$rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
$ps = [powershell]::Create(); $ps.Runspace = $rs
$null = $ps.AddScript($sb.ToString()).AddArgument($dll)
$rows = @($ps.Invoke())
foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
$ps.Dispose(); $rs.Close()

'  Funde insgesamt : {0}' -f $rows.Count
''

function Count($pattern) { @($rows | Where-Object { $_.Name -like $pattern }).Count }

'--- muessen FEHLEN (Fehlalarm-Familien) ---'
$checks = @(
    @{ t = 'Mr. Robots echte Titel (eps*)      '; n = (Count 'eps*'); want = 0 },
    @{ t = 'Serie im gleichnamigen Ordner      '; n = @($rows | Where-Object { $_.Name -in 'The Sarah Jane Adventures', 'KontaktLos' }).Count; want = 0 },
    @{ t = 'Akronym-Titel ohne Release-Woerter '; n = @($rows | Where-Object {
            $_.Name -match '^([A-Za-z]\.){2,}' -and
            $_.Name -notmatch '\d{3,4}p|BluRay|WEB|German|x26[45]|HDTV' }).Count; want = 0 })
foreach ($c in $checks) {
    '  {0} {1,4}   {2}' -f $c.t, $c.n, $(if ($c.n -eq $c.want) { 'OK' } else { '!! erwartet ' + $c.want })
}

''
'--- muessen DA sein (sonst prueft die Regel nichts) ---'
$must = @(
    @{ t = 'Staffeln mit Release-Namen         '; n = @($rows | Where-Object { $_.Finding -like '*Staffel*' -or $_.Finding -like '*Season*' }).Count; min = 200 },
    @{ t = 'Trio mit vier Faeusten             '; n = (Count 'Trio.mit.vier*'); min = 50 },
    @{ t = 'DuckTales / He-Man (ohne Release)  '; n = ((Count 'DuckTales*') + (Count 'He-Man*')); min = 10 },
    @{ t = 'Filme, deren ORDNER das Release ist'; n = ((Count 'Tenjo.Tenge*') + (Count 'Starfire*')); min = 3 },
    @{ t = 'Titel = Dateiname (Steele-Familie) '; n = (Count 'S0*E00*'); min = 10 },
    @{ t = 'erkannt und trotzdem haesslich     '; n = ((Count 'Lost.S*') + (Count 'die.planeten*')); min = 5 })
foreach ($c in $must) {
    '  {0} {1,4}   {2}' -f $c.t, $c.n, $(if ($c.n -ge $c.min) { 'OK' } else { '!! erwartet mindestens ' + $c.min })
}
