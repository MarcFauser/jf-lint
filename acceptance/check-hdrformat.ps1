#Requires -Version 7.0
<#
    The "Name promises Dolby Vision or HDR10+" group of "Name disagrees with the file", and
    that the groups around it still land where they did.

    Only invented entries: the library held 2 real cases on 2026-09-23 (The Man in the High
    Castle S01, DV in the folder over two HDR10 episodes), and a check that bets on them goes
    red the day the folder is renamed (checks-pinned-to-library-defects).

    Read-only.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net10.0-windows\jf-lint.dll'

. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

function Invoke-Sta([scriptblock]$Block, [object[]]$Arguments) {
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
function Report([string]$Label, [bool]$Ok, [string]$Detail = '') {
    if (-not $Ok) { $script:failed++ }
    '  {0,-56} {1}' -f $Label, $(if ($Ok) { 'OK' } else { '!! ' + $Detail })
}

$probe = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll
    $scan = [JfLint.Scans.MediaTagScan]
    $bind = [System.Reflection.BindingFlags]'NonPublic,Static'
    $add = $scan.GetMethod('AddNameRow', $bind)
    $itemT = $scan.GetNestedType('Item', 'NonPublic')
    $streamT = $scan.GetNestedType('Stream', 'NonPublic')
    if (-not $add -or -not $itemT -or -not $streamT) { throw 'AddNameRow/Item/Stream not found' }
    $lang = [JfLint.Session]::Open('en').Lang
    $m = '/m/Movies/2160p'
    # id, folder/file, VideoRange, VideoRangeType (no size, so the resolution test stays out)
    $cases = @(
        , @('a', "$m/A.2020.2160p.DV.HDR.x265-G/a.mkv", 'HDR', 'HDR10')
        , @('b', "$m/B.2020.HDR10+.x265-G/b.mkv", 'HDR', 'HDR10')
        , @('c', "$m/C.2020.DV.HDR10Plus-G/c.mkv", 'HDR', 'HDR10')
        , @('d', "$m/D.2020.DV.HDR-G/d.mkv", 'HDR', 'DOVIWithHDR10')
        , @('e', "$m/E.2020.HDR-G/e.mkv", 'HDR', 'HDR10Plus')
        , @('f', "$m/F.2020.DV.HDR10+-G/f.mkv", 'HDR', 'DOVIWithHDR10Plus')
        , @('g', "$m/G.2020.DV-G/g.mkv", 'SDR', 'SDR')
        , @('h', "$m/H.2020.DVDRip-G/h.mkv", 'HDR', 'HDR10')
        , @('i', "$m/I.2020.Dolby.Vision.HDR-G/i.mkv", 'HDR', 'HDR10')
        , @('j', "$m/J.2020.HDR-G/j.mkv", 'HDR', 'HDR10')
        , @('k', "$m/K.2020.HDRip-G/k.mkv", 'HDR', 'HDR10')
        , @('l', "$m/L.2020.DV.HDR-G/l.mkv", 'HDR', $null)
        , @('n', "$m/N.2020.HDR-G/n.hdr10plus.mkv", 'HDR', 'HDR10')
        , @('o', "$m/O.2020.DV.HDR-G/o.mkv", 'HDR', 'DOVIWithEL')
    )
    if ($cases.Count -ne 14 -or $cases[0].Count -ne 4) { throw "cases unrolled: $($cases.Count) x $($cases[0].Count)" }
    foreach ($c in $cases) {
        $it = [Activator]::CreateInstance($itemT)
        $itemT.GetProperty('Id').SetValue($it, [string]$c[0])
        $itemT.GetProperty('Name').SetValue($it, [string]$c[0])
        $itemT.GetProperty('Path').SetValue($it, [string]$c[1])
        $st = [Activator]::CreateInstance($streamT)
        $streamT.GetProperty('Type').SetValue($st, 'Video')
        $streamT.GetProperty('VideoRange').SetValue($st, [string]$c[2])
        if ($null -ne $c[3]) { $streamT.GetProperty('VideoRangeType').SetValue($st, [string]$c[3]) }
        $rows = [System.Collections.Generic.List[JfLint.Row]]::new()
        $null = $add.Invoke($null, @($rows, $it, $st, $lang))
        if ($rows.Count -eq 0) { [pscustomobject]@{ Id = $c[0]; Rank = -1; Finding = '' } }
        foreach ($r in $rows) { [pscustomobject]@{ Id = $c[0]; Rank = $r.Rank; Finding = $r.Finding } }
    }
}
$got = @(Invoke-Sta $probe @($dll))
foreach ($g in $got) { '    {0}  rank {1,2}  {2}' -f $g.Id, $g.Rank, $g.Finding }
''
function One($id) { return , @($got | Where-Object { $_.Id -eq $id }) }
function Want([string]$label, [string]$id, [int]$rank, [string]$finding) {
    $r = One $id
    Report $label ($r.Count -eq 1 -and $r[0].Rank -eq $rank -and $r[0].Finding -ceq $finding) (
        ($r | ForEach-Object { '{0}: {1}' -f $_.Rank, $_.Finding }) -join ' | ')
}
Want 'DV over plain HDR10' 'a' 1 'the name carries DV, but the stream is HDR10'
Want 'HDR10+ over plain HDR10' 'b' 1 'the name carries HDR10+, but the stream is HDR10'
Want 'both at once, one row naming both' 'c' 1 'the name carries DV, HDR10Plus, but the stream is HDR10'
Want 'Dolby.Vision written out' 'i' 1 'the name carries Dolby.Vision, but the stream is HDR10'
Want 'the claim in the file name counts too' 'n' 1 'the name carries hdr10plus, but the stream is HDR10'
Want 'DV.HDR over DV + HDR10 is right' 'd' -1 ''
Want 'HDR over HDR10+ is right (house style)' 'e' -1 ''
Want 'DV.HDR10+ over DV + HDR10+ is right' 'f' -1 ''
Want 'DV.HDR over DV with enhancement layer is right' 'o' -1 ''
Want 'plain HDR over HDR10 is right' 'j' -1 ''
Want 'no range type: not judged' 'l' -1 ''
Want 'DV over SDR stays in the SDR group' 'g' 0 'the name carries DV, but the stream is SDR'
Want 'DVDRip is not DV: the name is silent' 'h' 4 ('the stream is HDR10 — add ' + [char]0x201C + 'HDR' + [char]0x201D + ' to the folder name')
Want 'HDRip is not HDR: the name is silent' 'k' 4 ('the stream is HDR10 — add ' + [char]0x201C + 'HDR' + [char]0x201D + ' to the folder name')

''
if ($failed -gt 0) { '  FAILED  {0} check(s)' -f $failed; exit 1 }
'  all checks passed'
