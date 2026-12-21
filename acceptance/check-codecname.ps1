#Requires -Version 7.0
<#
    The codec group of the "Name disagrees with the file" tab.

    Only the invented half judges: the claim patterns and the row rules run on names made up
    here. The tab exists so that the real names get fixed, and a check that bets on the library
    still holding one goes red on the day the work is done (checks-pinned-to-library-defects).

    With -Live the group also runs against the server over plain HTTP (stage 3), which is the
    only source that carries the codec until the JFLint plugin reports it - about three minutes.
    Those rows are reported, not judged.

    Read-only.
#>
param([switch]$Live)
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
    '  {0,-52} {1}' -f $Label, $(if ($Ok) { 'OK' } else { '!! ' + $Detail })
}

'--- the claim patterns on invented names ---'
$claimProbe = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll
    $bind = [System.Reflection.BindingFlags]'NonPublic,Static'
    $m = [JfLint.Scans.MediaTagScan].GetMethod('CodecClaimsOf', $bind)
    if (-not $m) { throw 'CodecClaimsOf not found' }
    # name -> the families it must claim, joined with '+'; '' for none
    $cases = @(
        , @('Film.2022.1080p.WEB.H265-WAYNE', 'hevc')
        , @('film.2022.1080p.web.h265-wayne', 'hevc')
        , @('Film.2022.x265-GRP', 'hevc')
        , @('Film.2022.HEVC.Remux', 'hevc')
        , @('Film.2022.H.265-GRP', 'hevc')
        , @('Film.2022.x-265', 'hevc')
        , @('Film.2022.x264-GRP', 'h264')
        , @('Film.2022.H.264-GRP', 'h264')
        , @('Film.2022.AVC-Dorian', 'h264')
        , @('Film.2022.DVDRip.XviD-BSR', 'mpeg4')
        , @('Film.2022.DivX', 'mpeg4')
        , @('Film.2022.AV1.1080p', 'av1')
        , @('Film.2022.MPEG-2.Remux', 'mpeg2video')
        , @('Film.2022.VC-1.Remux', 'vc1')
        , @('Film.2022.H.266', 'vvc')
        , @('Film.2022.VP9', 'vp9')
        , @('Dark.S01.2160p.x264.x265-4SF', 'h264+hevc')
        , @('Film.2022.AVCHD.1080p', '')
        , @('Film.2022.x2640', '')
        , @('Film.2022.HDRip', '')
        , @('Film.2022.1080p.BluRay', '')
        , @('Ärx264', '')
    )
    if ($cases.Count -ne 22 -or $cases[0].Count -ne 2) { throw "cases unrolled: $($cases.Count) x $($cases[0].Count)" }
    foreach ($c in $cases)
    {
        $got = (@($m.Invoke($null, @([string]$c[0]))) | ForEach-Object { $_.Item1 }) -join '+'
        [pscustomobject]@{ Name = $c[0]; Want = $c[1]; Got = $got }
    }
}
$claims = @(Invoke-Sta $claimProbe @($dll))
$claimWrong = @($claims | Where-Object { $_.Want -cne $_.Got })
Report ('{0} names, with and without a claim' -f $claims.Count) ($claims.Count -eq 22 -and $claimWrong.Count -eq 0) (
    ($claimWrong | ForEach-Object { '{0} want [{1}] got [{2}]' -f $_.Name, $_.Want, $_.Got }) -join ' | ')

''
'--- the rows on an invented library ---'
$rowProbe = {
    param($dll, $withCodec)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll
    $scan = [JfLint.Scans.MediaTagScan]
    $bind = [System.Reflection.BindingFlags]'NonPublic,Static'
    $build = $scan.GetMethod('CodecRows', $bind)
    $entryType = $scan.GetNestedType('CodecEntry', 'NonPublic')
    if (-not $build -or -not $entryType) { throw 'CodecRows/CodecEntry not found' }
    $listOpen = [System.Type]::GetType('System.Collections.Generic.List`1')
    $entries = [Activator]::CreateInstance($listOpen.MakeGenericType($entryType))
    $m = '/m/Movies/1080p'; $s = '/m/Series/1080p'
    # id, label, path, isEpisode, codec
    $rows = @(
        # movies: folder and file are one name
        , @('fma', 'Fullmetal', "$m/Fullmetal.2022.1080P.WEB.H265-WAYNE/fullmetal.2022.1080p.web.h265-wayne.mkv", $false, 'h264')
        , @('eva', 'Evangelion', "$m/Evangelion.2012.2160p.x264-STARS/stars-evangelion-2160p.mkv", $false, 'hevc')
        , @('ok1', 'RightMovie', "$m/Right.2020.1080p.x265-GRP/right.2020.1080p.x265-grp.mkv", $false, 'hevc')
        , @('ok2', 'SameFamily', "$m/Same.2020.HEVC-GRP/same.2020.h265-grp.mkv", $false, 'hevc')
        , @('two', 'TwoClaims', "$m/Two.2020.x264.x265-GRP/two.mkv", $false, 'hevc')
        # an episode whose own file name is wrong, in a folder that is right
        , @('ted1', 'Ted', "$s/Ted.S01.2160p.HEVC-TVS/tvs-ted-avc-s01e01.mkv", $true, 'hevc')
        , @('ted2', 'Ted', "$s/Ted.S01.2160p.HEVC-TVS/tvs-ted-hevc-s01e02.mkv", $true, 'hevc')
        # a folder wrong for all its files, file names right: one folder row, no file rows
        , @('sim1', 'Simpsons', "$s/Simpsons.S13.720p.x265-UL/Simpsons.S13E01.720p.x264.mkv", $true, 'h264')
        , @('sim2', 'Simpsons', "$s/Simpsons.S13.720p.x265-UL/Simpsons.S13E02.720p.x264.mkv", $true, 'h264')
        , @('sim3', 'Simpsons', "$s/Simpsons.S13.720p.x265-UL/Simpsons.S13E03.720p.x264.mkv", $true, 'h264')
        # a folder right for most, one odd bonus file with no claim of its own: nothing
        , @('rem1', 'Remington', "$s/Remington.S01.DVDRip.x264-BUX/S01E01 - Pilot.mkv", $true, 'h264')
        , @('rem2', 'Remington', "$s/Remington.S01.DVDRip.x264-BUX/S01E02 - Two.mkv", $true, 'h264')
        , @('rem3', 'Remington', "$s/Remington.S01.DVDRip.x264-BUX/S01E00a - Special.mkv", $true, 'mpeg4')
        # a folder with a separator-written claim, wrong for all
        , @('sep1', 'Sep', "$s/Sep.S02.H.265-GRP/Sep.S02E01.mkv", $true, 'h264')
        # half wrong is not most: nothing
        , @('hal1', 'Half', "$s/Half.S01.x265/Half.S01E01.mkv", $true, 'h264')
        , @('hal2', 'Half', "$s/Half.S01.x265/Half.S01E02.mkv", $true, 'hevc')
    )
    if ($rows.Count -ne 16 -or $rows[0].Count -ne 5) { throw "rows unrolled: $($rows.Count) x $($rows[0].Count)" }
    foreach ($r in $rows)
    {
        $codec = if ($withCodec) { [string]$r[4] } else { $null }
        $null = $entries.Add([Activator]::CreateInstance($entryType, [object[]]@($r[0], $r[1], $r[2], [bool]$r[3], $codec)))
    }
    $lang = [JfLint.Session]::Open('en').Lang
    @($build.Invoke($null, @($entries, $lang))) | ForEach-Object {
        [pscustomobject]@{ Id = $_.ItemId; Rank = $_.Rank; Series = $_.Series; Finding = $_.Finding; Path = $_.JellyfinFolder; Placeholder = $_.IsPlaceholder; TabKey = $_.TabKey }
    }
}
$made = @(Invoke-Sta $rowProbe @($dll, $true))
foreach ($m in $made) { '    {0,-11} {1}' -f $m.Series, $m.Finding }
function Rows($id) { return , @($made | Where-Object { $_.Id -eq $id }) }
# The codec group's rank: fourth of five, after HDR, DV/HDR10+ and resolution.
$codecRank = 3
function Want([string]$label, [string]$id, [string]$finding)
{
    $r = Rows $id
    Report $label ($r.Count -eq 1 -and $r[0].Finding -ceq $finding -and $r[0].Rank -eq $codecRank -and $r[0].TabKey -eq 'NameVsFile') (
        ($r | ForEach-Object { $_.Finding }) -join ' | ')
}
Want 'movie: H265 over h264 is one row' 'fma' 'the name says H265, but the file is h264'
Want 'movie: folder claim alone counts' 'eva' 'the name says x264, but the file is hevc'
Report 'movie: right claim is not listed' ((Rows 'ok1').Count -eq 0) 'reported'
Report 'movie: HEVC folder + h265 file is ONE family' ((Rows 'ok2').Count -eq 0) 'reported'
Report 'movie: two families are skipped' ((Rows 'two').Count -eq 0) 'reported'
Want 'episode: a wrong file name is a file row' 'ted1' 'the file name says avc, but the file is hevc'
Report 'episode: its right neighbour is not listed' ((Rows 'ted2').Count -eq 0) 'reported'
$sim = @($made | Where-Object { $_.Series -eq 'Simpsons' })
Report 'folder wrong for all: ONE row, on the folder' ($sim.Count -eq 1 -and $sim[0].Id -eq 'sim1' -and $sim[0].Path -ceq '/m/Series/1080p/Simpsons.S13.720p.x265-UL') (
    ($sim | ForEach-Object { '{0} {1}' -f $_.Id, $_.Path }) -join ' | ')
Report '... saying how many files contradict it' ($sim.Count -eq 1 -and $sim[0].Finding -ceq 'the folder name says x265, but 3 of 3 files in it are h264') (
    ($sim | ForEach-Object { $_.Finding }) -join ' | ')
Report 'folder wrong for one odd file: nothing' (@($made | Where-Object { $_.Series -eq 'Remington' }).Count -eq 0) 'reported'
Want 'folder claim written H.265' 'sep1' 'the folder name says H.265, but 1 of 1 files in it are h264'
Report 'half wrong is not most: nothing' (@($made | Where-Object { $_.Series -eq 'Half' }).Count -eq 0) 'reported'
Report 'five rows, no placeholder' (@($made | Where-Object { -not $_.Placeholder }).Count -eq 5 -and @($made | Where-Object { $_.Placeholder }).Count -eq 0) (
    '{0} rows' -f $made.Count)

''
'--- a route without the codec ---'
$none = @(Invoke-Sta $rowProbe @($dll, $false))
Report 'says "not checked" instead of nothing found' ($none.Count -eq 1 -and $none[0].Placeholder -and $none[0].Rank -eq $codecRank -and $none[0].Finding -like '*not checked*') (
    ($none | ForEach-Object { '{0}|{1}|{2}' -f $_.Placeholder, $_.Rank, $_.Finding }) -join ' ; ')

$finishProbe = {
    param($dll, $codecRank)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll
    $scan = [JfLint.Scans.MediaTagScan]
    $bind = [System.Reflection.BindingFlags]'NonPublic,Static'
    $finish = $scan.GetMethod('Finish', $bind)
    $lang = [JfLint.Session]::Open('en').Lang
    $rows = [System.Collections.Generic.List[JfLint.Row]]::new()
    $rows.Add([JfLint.Row]@{ TabKey = 'NameVsFile'; Finding = $lang.T('TabNameVsFileCodecUnknown'); Rank = $codecRank; IsPlaceholder = $true })
    $keys = [string[]]@('TabNameVsFileGroupHdrLies', 'TabNameVsFileGroupFormatLies', 'TabNameVsFileGroupResolution',
                        'TabNameVsFileGroupCodec', 'TabNameVsFileGroupHdrSilent', 'TabNameVsFileGroupUhdSdr')
    @($finish.Invoke($null, @($rows, 'NameVsFile', 'TabNameVsFileEmpty', $lang, $keys))) | ForEach-Object {
        [pscustomobject]@{ Rank = $_.Rank; Group = $_.Group; Finding = $_.Finding; Placeholder = $_.IsPlaceholder }
    }
}
$fin = @(Invoke-Sta $finishProbe @($dll, $codecRank))
$codecGroup = @($fin | Where-Object Rank -eq $codecRank)
Report 'the group counts 0, not its placeholder' ($codecGroup.Count -eq 1 -and $codecGroup[0].Group -ceq 'The codec in the name is wrong (0)') (
    ($codecGroup | ForEach-Object { '{0} / {1}' -f $_.Group, $_.Finding }) -join ' | ')
Report '... and keeps its own text' ($codecGroup.Count -eq 1 -and $codecGroup[0].Finding -like '*not checked*') (
    ($codecGroup | ForEach-Object { $_.Finding }) -join ' | ')
Report 'the other five groups are held open as before' (@($fin | Where-Object { $_.Rank -ne $codecRank -and $_.Placeholder -and $_.Finding -eq [char]0x2014 + ' nothing found ' + [char]0x2014 }).Count -eq 5) (
    ($fin | ForEach-Object { '{0}:{1}' -f $_.Rank, $_.Finding }) -join ' | ')

if ($Live)
{
    ''
    '--- the live library over HTTP (reported, not judged) ---'
    $liveProbe = {
        param($dll)
        Set-StrictMode -Version Latest
        $ErrorActionPreference = 'Stop'
        Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
        Add-Type -Path $dll
        $s = [JfLint.Session]::Open('en')
        $st = [JfLint.ScanState]::new()
        $o = [JfLint.ScanOptions]@{ FirstStage = 3 }
        $w = [System.Diagnostics.Stopwatch]::StartNew()
        $rows = @($s.Run('mediatags', $st, $o)) | Where-Object { $_.TabKey -eq 'NameVsFile' -and $_.Group -like 'The codec in the name*' }
        $w.Stop()
        [pscustomobject]@{ Seconds = [math]::Round($w.Elapsed.TotalSeconds, 1); Rows = @($rows | ForEach-Object { '{0}|{1}|{2}' -f $_.IsPlaceholder, $_.Series, $_.Finding }) }
    }
    # Not $live: PowerShell names are case-insensitive, so that IS the -Live switch (trap 17).
    $liveResult = @(Invoke-Sta $liveProbe @($dll))[-1]
    '  {0} codec row(s) in {1:N1} s' -f @($liveResult.Rows).Count, $liveResult.Seconds
    @($liveResult.Rows) | ForEach-Object { '    ' + $_ }
}

''
if ($failed -gt 0) { '  FAILED  {0} check(s)' -f $failed; exit 1 }
'  all checks passed'
