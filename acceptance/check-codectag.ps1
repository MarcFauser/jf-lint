#Requires -Version 7.0
<#
    The "Codec with a separator" tab.

    Two halves, and only the first one judges:

      invented   the tag pattern, the common-ancestor rule and the row building run on names
                 and paths made up here. Nobody can rename those away, which matters because
                 the tab exists so that the real ones get renamed - a check that bets on the
                 library still holding a tagged folder goes red on the day the work is done.
      live       stage 1 (the plugin's path route) against stage 3 (the tool's own /Items
                 query). They must report the same series; an empty library on both sides is
                 reported as "nothing to compare" rather than passed, because agreeing over an
                 empty set proves nothing.

    Stage 2 is not run: the library half of the route costs about 32 s whatever it returns.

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

'--- the tag pattern on invented names ---'
$patternProbe = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll
    $bind = [System.Reflection.BindingFlags]'NonPublic,Static'
    $tag = [JfLint.Scans.CodecTagScan].GetField('Tag', $bind).GetValue($null)
    $must = @('Royal.Pains.S08.720p.WEB-DL.DD5.1.H.264-ViSUM', 'Film-h-265-GRP', 'A h.265 B',
              'A_h_264_B', 'A.H..264', 'A -h.265', 'Ends.With.H.264', 'H.265', 'Film.2027.H.266-VVC',
              'Old.h_263.Rip', 'x.264', 'x-265', 'Anime.X_266', '[1080p H.264]', 'Show (h.265)')
    $mustNot = @('Royal.Pains.S01.WEB.h264-P2P', 'x264', 'Show.h2645', 'Which.264', 'H.2640',
                 'H.26', 'H264', 'AVC', '1080p', 'H.2660', 'Bäh.264', 'Graßx.265')
    foreach ($n in $must) { [pscustomobject]@{ Name = $n; Want = $true; Got = $tag.IsMatch($n) } }
    foreach ($n in $mustNot) { [pscustomobject]@{ Name = $n; Want = $false; Got = $tag.IsMatch($n) } }
}
$vectors = @(Invoke-Sta $patternProbe @($dll))
$wrong = @($vectors | Where-Object { $_.Want -ne $_.Got })
Report ('{0} names, tagged and untagged' -f $vectors.Count) ($vectors.Count -eq 27 -and $wrong.Count -eq 0) (
    ($wrong | ForEach-Object { '{0} want {1} got {2}' -f $_.Name, $_.Want, $_.Got }) -join ' | ')

''
'--- the folder the route is asked for ---'
$ancestorProbe = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll
    $bind = [System.Reflection.BindingFlags]'NonPublic,Static'
    $m = [JfLint.Scans.CodecTagScan].GetMethod('CommonAncestor', $bind)
    $cases = @(
        @{ Roots = @('/a/b/c', '/a/b/d'); Want = '/a/b' }
        @{ Roots = @('/a/b', '/a/bc'); Want = '/a' }          # whole segments, not characters
        @{ Roots = @('/a/b'); Want = '/a/b' }
        @{ Roots = @('/x', '/y'); Want = $null }              # only "/" in common - the route refuses a bare root
        @{ Roots = @(); Want = $null }
    )
    foreach ($c in $cases)
    {
        $list = [System.Collections.Generic.List[string]]::new()
        foreach ($r in $c.Roots) { $list.Add($r) }
        [pscustomobject]@{ Roots = ($c.Roots -join ','); Want = $c.Want; Got = $m.Invoke($null, @(, $list)) }
    }
}
$anc = @(Invoke-Sta $ancestorProbe @($dll))
$ancWrong = @($anc | Where-Object { $_.Want -ne $_.Got })
Report ('{0} sets of library roots' -f $anc.Count) ($anc.Count -eq 5 -and $ancWrong.Count -eq 0) (
    ($ancWrong | ForEach-Object { '[{0}] want {1} got {2}' -f $_.Roots, $_.Want, $_.Got }) -join ' | ')

''
'--- the rows on an invented library ---'
$rowProbe = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll
    $scan = [JfLint.Scans.CodecTagScan]
    $bind = [System.Reflection.BindingFlags]'NonPublic,Static'
    $build = $scan.GetMethod('BuildRows', $bind)
    $entryType = $scan.GetNestedType('Entry', 'NonPublic')
    if (-not $build -or -not $entryType) { throw 'BuildRows/Entry not found' }

    # The open generic by name - see check-flatten for why not a type literal.
    $listOpen = [System.Type]::GetType('System.Collections.Generic.List`1')
    $entries = [Activator]::CreateInstance($listOpen.MakeGenericType($entryType))
    $rows = @(
        # One series, two releases: the tag in the first FOLDER, the second only in a FILE. One
        # row, both folders on it, and it counts as a folder finding.
        , @('s1', 'Series', 'Show', '/m/Series/720p/Show.S01.H.264-GRP')
        , @('e1', 'Episode', 'E1', '/m/Series/720p/Show.S01.H.264-GRP/Show.S01E01.H.264-GRP.mkv')
        , @('e2', 'Episode', 'E2', '/m/Series/720p/Show.S01.H.264-GRP/Show.S01E02.h264-GRP.mkv')
        , @('s2', 'Series', 'Show', '/m/Series/720p/Show.S02.WEB.h264-GRP')
        , @('e3', 'Episode', 'E3', '/m/Series/720p/Show.S02.WEB.h264-GRP/Show.S02E01.WEB.h-265-GRP.mkv')
        # Only file names - including a stacked second part, which the database holds as a
        # Video row and which must count as a file.
        , @('s3', 'Series', 'Other', '/m/Series/720p/Other.S01.1080p')
        , @('e4', 'Episode', 'E4', '/m/Series/720p/Other.S01.1080p/Other.S01E01.x264.mkv')
        , @('e5', 'Episode', 'E5', '/m/Series/720p/Other.S01.1080p/Other.S01E02 h 264.mkv')
        , @('v1', 'Video', 'P2', '/m/Series/720p/Other.S01.1080p/Other.S01E03-part2.h.264.mkv')
        # The tag on a per-episode folder below an untagged release.
        , @('s4', 'Series', 'Third', '/m/Series/720p/Third.S01')
        , @('e6', 'Episode', 'E6', '/m/Series/720p/Third.S01/Third.S01E01_h_265/Third.S01E01.mkv')
        # A film, and a clean film that must not appear.
        , @('m1', 'Movie', 'Film', '/m/Movies/1080p/Film.2020.1080p.WEB-DL.H.265-X/film.mkv')
        , @('m2', 'Movie', 'Clean', '/m/Movies/1080p/Clean.2020.x264/clean.mkv')
        # A library ROOT whose own name carries the tag - it is not a release and must not mark
        # what lies in it.
        , @('m3', 'Movie', 'Plain', '/m/Tagged.H.264.Root/Plain/plain.mkv')
        # A release nothing gives a name to - the folder name stands in.
        , @('v2', 'Video', 'X', '/m/Series/720p/Nameless.H.264/extra.mkv')
    )
    # Each inner list keeps its leading comma above: without it the lines unroll into one flat
    # list of strings (powershell-traps, trap 6) and every constructor call gets one string.
    if ($rows.Count -ne 15 -or $rows[0].Count -ne 4) { throw "rows unrolled: $($rows.Count) x $($rows[0].Count)" }
    foreach ($r in $rows) { $null = $entries.Add([Activator]::CreateInstance($entryType, [object[]]$r)) }

    $roots = [System.Collections.Generic.List[string]]::new()
    foreach ($r in '/m/Series/720p', '/m/Movies/1080p', '/m/Tagged.H.264.Root') { $roots.Add($r) }

    $lang = [JfLint.Session]::Open('en').Lang
    @($build.Invoke($null, @($entries, $roots, $lang))) | ForEach-Object {
        [pscustomobject]@{
            Rank = $_.Rank; Series = $_.Series; Folder = $_.JellyfinFolder; Finding = $_.Finding
            More = (@($_.MoreFolders) -join ';'); Placeholder = $_.IsPlaceholder; Group = $_.Group
        }
    }
}
$made = @(Invoke-Sta $rowProbe @($dll))
$real = @($made | Where-Object { -not $_.Placeholder })
foreach ($m in $real) { '    rank {0}  {1,-16} {2}' -f $m.Rank, $m.Series, $m.Finding }

# The comma keeps the list whole: a bare return unrolls an empty one to $null (trap 6).
function Row($name) { return , @($real | Where-Object { $_.Series -eq $name }) }
$show = Row 'Show'
Report 'two releases of one series = one row' ($show.Count -eq 1) ('{0} row(s)' -f $show.Count)
Report 'folder tag counts, file tags summed' (
    $show.Count -eq 1 -and $show[0].Rank -eq 0 -and $show[0].Finding -eq 'tag in 1 folder name(s) and 2 of 3 file name(s)') (
    ($show | ForEach-Object { '{0}: {1}' -f $_.Rank, $_.Finding }) -join ' | ')
Report 'and it carries both folders' (
    $show.Count -eq 1 -and $show[0].Folder -eq '/m/Series/720p/Show.S01.H.264-GRP' -and
    $show[0].More -eq '/m/Series/720p/Show.S02.WEB.h264-GRP') (
    ($show | ForEach-Object { '{0} + [{1}]' -f $_.Folder, $_.More }) -join ' | ')
$other = Row 'Other'
Report 'file names only = the lower group' (
    $other.Count -eq 1 -and $other[0].Rank -eq 1 -and $other[0].Finding -eq 'tag in 0 folder name(s) and 2 of 3 file name(s)') (
    ($other | ForEach-Object { '{0}: {1}' -f $_.Rank, $_.Finding }) -join ' | ')
$third = Row 'Third'
Report 'a tagged per-episode folder is a folder' (
    $third.Count -eq 1 -and $third[0].Rank -eq 0 -and $third[0].Finding -eq 'tag in 1 folder name(s) and 0 of 1 file name(s)') (
    ($third | ForEach-Object { '{0}: {1}' -f $_.Rank, $_.Finding }) -join ' | ')
$film = Row 'Film'
Report 'a film is listed like a series' ($film.Count -eq 1 -and $film[0].Rank -eq 0) ('{0} row(s)' -f $film.Count)
Report 'an untagged film is not' ((Row 'Clean').Count -eq 0) 'reported'
Report 'a tagged library ROOT marks nothing' ((Row 'Plain').Count -eq 0) 'reported'
Report 'a nameless release goes by its folder' ((Row 'Nameless.H.264').Count -eq 1) (
    ($real | ForEach-Object { $_.Series }) -join ', ')
Report 'five rows, nothing else' ($real.Count -eq 5) ('{0} rows' -f $real.Count)
Report 'no placeholder when both groups are filled' (@($made | Where-Object { $_.Placeholder }).Count -eq 0) 'placeholder present'

''
'--- the live library, stage 1 against stage 3 ---'
$liveProbe = {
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
    $rows = @($s.Run('codectag', $st, $o)) | Where-Object { -not $_.IsPlaceholder }
    $w.Stop()
    [pscustomobject]@{
        Seconds = [math]::Round($w.Elapsed.TotalSeconds, 1)
        Rows = @($rows | ForEach-Object { '{0}|{1}|{2}' -f $_.Rank, $_.Series, $_.Finding }) | Sort-Object
        Fallbacks = @($st.Fallbacks).Count
    }
}
$route = @(Invoke-Sta $liveProbe @($dll, 1))[-1]
$own = @(Invoke-Sta $liveProbe @($dll, 3))[-1]
'  via the plugin route : {0,3} row(s) in {1,5:N1} s   (fallbacks {2})' -f @($route.Rows).Count, $route.Seconds, $route.Fallbacks
'  computed here        : {0,3} row(s) in {1,5:N1} s   (fallbacks {2})' -f @($own.Rows).Count, $own.Seconds, $own.Fallbacks
@($route.Rows) | ForEach-Object { '    ' + $_ }

Report 'the route reports no fallback' ($route.Fallbacks -eq 0) 'the plugin did not answer'
Report 'stage 3 reports one' ($own.Fallbacks -gt 0) 'then the measurement did not measure stage 3'

if (@($route.Rows).Count -eq 0 -and @($own.Rows).Count -eq 0)
{
    '  the same series both ways                    not compared - both stages are empty, which is'
    '                                               the state this tab works towards, not a result'
}
else
{
    function Ident($line) { $p = @($line -split '\|'); return '{0}|{1}' -f $p[0], $p[1] }
    $a = @(@($route.Rows) | ForEach-Object { Ident $_ })
    $b = @(@($own.Rows) | ForEach-Object { Ident $_ })
    $only = @(@($a | Where-Object { $_ -notin $b }) + @($b | Where-Object { $_ -notin $a }))
    Report 'the same series both ways' ($only.Count -eq 0) ($only -join ' | ')

    # The counts may differ where v12 hides a row from the object model (alternate versions,
    # owned parts) - reported with both numbers, not judged.
    $diff = @(@($route.Rows) | Where-Object { $_ -notin @($own.Rows) })
    '  rows counted differently                     {0} (reported, not judged)' -f $diff.Count
    $diff | Select-Object -First 5 | ForEach-Object { '    route: ' + $_ }
}

''
if ($failed -gt 0) { '  FAILED  {0} check(s)' -f $failed; exit 1 }
'  all checks passed'
