#Requires -Version 7.0
<#
    The "Season before year" tab.

    Only the invented half judges: the pattern, the suggested name and the row building run on
    names made up here. The tab exists so that the real folders get renamed, and a check that
    bets on the library still holding one goes red on the day the work is done
    (checks-pinned-to-library-defects). The live library is reported, not judged.

    Read-only.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'

. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

function Invoke-Sta([scriptblock]$Block, [object[]]$Arguments)
{
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $null = $ps.AddScript($Block.ToString())
    foreach ($a in $Arguments) { $null = $ps.AddArgument($a) }
    $out = @($ps.Invoke())
    foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
    $ps.Dispose(); $rs.Close()
    return $out
}

$failed = 0
function Report([string]$Label, [bool]$Ok, [string]$Detail = '')
{
    if (-not $Ok) { $script:failed++ }
    '  {0,-44} {1}' -f $Label, $(if ($Ok) { 'OK' } else { '!! ' + $Detail })
}

'--- the pattern on invented names ---'
$patternProbe = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll
    $bind = [System.Reflection.BindingFlags]'NonPublic,Static'
    $re = [JfLint.Scans.SeasonYearScan].GetField('SeasonThenYear', $bind).GetValue($null)
    $must = @('Lucifer.S01.2016.German.AC3D.DL.1080p.WebHD.x264-TVP', 'Babylon.5.S05.1998.German',
              'Show-S01-2016-GRP', 'Show S03 2020 German', 'Show.s02.1999.x', 'Show.S01E01.2016.x',
              'Show.S1.2016.x', 'Show.S01..2016', 'Show.S01.2016', 'Show_S10_2049')
    $mustNot = @('Lucifer.2016.S01.German.AC3D.DL.1080p.WebHD.x264-TVP', 'Show.S01.German.2016',
                 'Show.S01.1080p', 'Show.S01.20160', 'Show.S01.2016p', 'Show.AS01.2016',
                 'Show.S01.1899', 'Show.S01.2050', 'Show.S001.2016', 'ÄS01.2016')
    foreach ($n in $must) { [pscustomobject]@{ Name = $n; Want = $true; Got = $re.IsMatch($n) } }
    foreach ($n in $mustNot) { [pscustomobject]@{ Name = $n; Want = $false; Got = $re.IsMatch($n) } }
}
$vectors = @(Invoke-Sta $patternProbe @($dll))
$wrong = @($vectors | Where-Object { $_.Want -ne $_.Got })
Report ('{0} names, with and without the form' -f $vectors.Count) ($vectors.Count -eq 20 -and $wrong.Count -eq 0) (
    ($wrong | ForEach-Object { '{0} want {1} got {2}' -f $_.Name, $_.Want, $_.Got }) -join ' | ')

''
'--- the suggested name ---'
$suggestProbe = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll
    $bind = [System.Reflection.BindingFlags]'NonPublic,Static'
    $m = [JfLint.Scans.SeasonYearScan].GetMethod('Suggest', $bind)
    $cases = @(
        , @('Lucifer.S01.2016.German.AC3D.DL.1080p.WebHD.x264-TVP', 'Lucifer.2016.S01.German.AC3D.DL.1080p.WebHD.x264-TVP')
        , @('Show-S01-2016-GRP', 'Show-2016-S01-GRP')          # the name's own separator is kept
        , @('Show S03 2020 German', 'Show 2020 S03 German')
        , @('Show.S01.2016', 'Show.2016.S01')                  # the pair at the very end
        , @('Lucifer.2016.S01.German', $null)                  # already right: nothing to suggest
    )
    if ($cases.Count -ne 5 -or $cases[0].Count -ne 2) { throw "cases unrolled: $($cases.Count) x $($cases[0].Count)" }
    foreach ($c in $cases) { [pscustomobject]@{ Name = $c[0]; Want = $c[1]; Got = $m.Invoke($null, @([string]$c[0])) } }
}
$sug = @(Invoke-Sta $suggestProbe @($dll))
$sugWrong = @($sug | Where-Object { $_.Want -cne $_.Got })
Report ('{0} names repaired' -f $sug.Count) ($sug.Count -eq 5 -and $sugWrong.Count -eq 0) (
    ($sugWrong | ForEach-Object { '{0} want {1} got {2}' -f $_.Name, $_.Want, $_.Got }) -join ' | ')

''
'--- the rows on an invented library ---'
$rowProbe = {
    param($dll, $withBroken)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll
    $scan = [JfLint.Scans.SeasonYearScan]
    $bind = [System.Reflection.BindingFlags]'NonPublic,Static'
    $build = $scan.GetMethod('BuildRows', $bind)
    $entryType = $scan.GetNestedType('Entry', 'NonPublic')
    if (-not $build -or -not $entryType) { throw 'BuildRows/Entry not found' }
    $listOpen = [System.Type]::GetType('System.Collections.Generic.List`1')
    $entries = [Activator]::CreateInstance($listOpen.MakeGenericType($entryType))
    $rows = @(
        , @('a', 'Lucifer S01', '/m/Series/1080p/Lucifer.S01.2016.German-TVP', $false)
        , @('b', 'Babylon 5', '/m/Series/1080p/Babylon.5.S05.1998.German', $true)
        , @('c', 'Clean', '/m/Series/1080p/Clean.2016.S01.German', $true)
        , @('d', '', '/m/Series/1080p/Nameless.S02.2001.x', $false)
    )
    if ($rows.Count -ne 4 -or $rows[0].Count -ne 4) { throw "rows unrolled: $($rows.Count) x $($rows[0].Count)" }
    foreach ($r in $rows)
    {
        if (-not $withBroken -and -not $r[3]) { continue }
        $null = $entries.Add([Activator]::CreateInstance($entryType, [object[]]$r))
    }
    $lang = [JfLint.Session]::Open('en').Lang
    @($build.Invoke($null, @($entries, $lang))) | ForEach-Object {
        [pscustomobject]@{ Rank = $_.Rank; Series = $_.Series; Finding = $_.Finding; Placeholder = $_.IsPlaceholder; Group = $_.Group }
    }
}
$made = @(Invoke-Sta $rowProbe @($dll, $true))
$real = @($made | Where-Object { -not $_.Placeholder })
foreach ($m in $real) { '    rank {0}  {1,-14} {2}' -f $m.Rank, $m.Series, $m.Finding }
function Row($name) { return , @($real | Where-Object { $_.Series -eq $name }) }
$luc = Row 'Lucifer S01'
Report 'unidentified = the upper group' ($luc.Count -eq 1 -and $luc[0].Rank -eq 0) ('{0} row(s)' -f $luc.Count)
Report 'with the repaired name in the finding' (
    $luc.Count -eq 1 -and $luc[0].Finding -ceq 'S01 before 2016 — should be Lucifer.2016.S01.German-TVP') (
    ($luc | ForEach-Object { $_.Finding }) -join ' | ')
$bab = Row 'Babylon 5'
Report 'identified = the lower group' ($bab.Count -eq 1 -and $bab[0].Rank -eq 1) ('{0} row(s)' -f $bab.Count)
Report 'the right order is not listed' ((Row 'Clean').Count -eq 0) 'reported'
Report 'a nameless entry goes by its folder' ((Row 'Nameless.S02.2001.x').Count -eq 1) (($real | ForEach-Object { $_.Series }) -join ', ')
Report 'three rows, no placeholder' ($real.Count -eq 3 -and @($made | Where-Object { $_.Placeholder }).Count -eq 0) (
    '{0} rows, {1} placeholder(s)' -f $real.Count, @($made | Where-Object { $_.Placeholder }).Count)

# The same library without the unidentified entries: the upper group must still show, empty.
$half = @(Invoke-Sta $rowProbe @($dll, $false))
$ph = @($half | Where-Object { $_.Placeholder })
Report 'an empty group keeps its heading' ($ph.Count -eq 1 -and $ph[0].Rank -eq 0 -and $ph[0].Group -eq 'Unidentified because of it (0)') (
    ($ph | ForEach-Object { '{0}: {1}' -f $_.Rank, $_.Group }) -join ' | ')

''
'--- the live library (reported, not judged) ---'
$liveProbe = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll
    $s = [JfLint.Session]::Open('en')
    $st = [JfLint.ScanState]::new()
    $o = [JfLint.ScanOptions]::new()
    $w = [System.Diagnostics.Stopwatch]::StartNew()
    $rows = @($s.Run('seasonyear', $st, $o)) | Where-Object { -not $_.IsPlaceholder }
    $w.Stop()
    [pscustomobject]@{ Seconds = [math]::Round($w.Elapsed.TotalSeconds, 1); Rows = @($rows | ForEach-Object { '{0}|{1}|{2}' -f $_.Rank, $_.Series, $_.Finding }) }
}
$live = @(Invoke-Sta $liveProbe @($dll))[-1]
'  {0} row(s) in {1:N1} s' -f @($live.Rows).Count, $live.Seconds
@($live.Rows) | ForEach-Object { '    ' + $_ }

''
if ($failed -gt 0) { '  FAILED  {0} check(s)' -f $failed; exit 1 }
'  all checks passed'
