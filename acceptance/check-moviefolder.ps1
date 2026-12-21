#Requires -Version 7.0
<#
    "Movie folder not recognised" (7.0.0 / 2026-09-30): release folders Jellyfin did not take for a
    movie, and what on disk keeps it from doing so.

    Three checks, each able to fail on its own:
      1. the list rule, on made-up library rows: a movie hanging off the folder its file lies in
         is flagged, a quality folder is NOT - neither for its recognised movies nor for a stray
         file lying loose in it - and a movie with a dangling parent or no path is passed over.
         The container rule cannot be tested live without a stray file in a quality folder;
      2. the disk reading, on folders made up in tmp\ for every branch: an ordinary subfolder, the
         folders Jellyfin skips (extras names, Subs, a dot folder - in other letter cases than
         Jellyfin's lists), a subfolder hidden by an empty .ignore, one under a .ignore with rules
         (not evaluated, so it must stay visible), a "Sample" folder (not ignored by Jellyfin,
         only its contents are), several videos, no video, a missing folder and a path no mapping
         covers;
      3. the list, live: the scan's own query against the sweep's shared fetch, which must give
         the same rows. The rows themselves are reported, not judged: every one of them is going
         to be repaired, and a check that expects them would go red on the day it is.

    Read-only against the server. The made-up folders are written to tmp\moviefolder-probe and
    removed.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

$probeDir = Join-Path $root 'tmp\moviefolder-probe'

$sb = {
    param($dll, $mode, $probeDir)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll
    $flags = [System.Reflection.BindingFlags]'NonPublic,Static'

    if ($mode -eq 'rule')
    {
        function New-SnapshotRow([string]$id, [string]$type, [string]$path, [string]$parent)
        {
            $i = [JfLint.Scans.SnapshotItem]::new()
            $i.Id = $id; $i.Type = $type; $i.Path = $path; $i.ParentId = $parent
            $i
        }
        $items = [System.Collections.Generic.List[JfLint.Scans.SnapshotItem]]::new()
        $items.Add((New-SnapshotRow 'q' 'Folder' '/lib/Movies/2160p' 'libroot'))
        $items.Add((New-SnapshotRow 'good' 'Movie' '/lib/Movies/2160p/Good.2020/Good (2020).mkv' 'q'))
        $items.Add((New-SnapshotRow 'loose' 'Movie' '/lib/Movies/2160p/loose.mkv' 'q'))
        $items.Add((New-SnapshotRow 'r' 'Folder' '/lib/Movies/2160p/Bad.2021' 'q'))
        $items.Add((New-SnapshotRow 'bad' 'Movie' '/lib/Movies/2160p/Bad.2021/Bad (2021).mkv' 'r'))
        $items.Add((New-SnapshotRow 'rsub' 'Folder' '/lib/Movies/2160p/Bad.2021/Tonspur' 'r'))
        $items.Add((New-SnapshotRow 'a' 'Folder' '/lib/Movies/2160p/Alien Cut' 'q'))
        $items.Add((New-SnapshotRow 'a1' 'Movie' '/lib/Movies/2160p/Alien Cut/one.mkv' 'a'))
        $items.Add((New-SnapshotRow 'a2' 'Movie' '/lib/Movies/2160p/Alien Cut/two.mkv' 'a'))
        $items.Add((New-SnapshotRow 'dangling' 'Movie' '/lib/Movies/2160p/X/x.mkv' 'gone'))
        $items.Add((New-SnapshotRow 'nopath' 'Movie' $null 'r'))
        $result = [JfLint.Scans.MovieFolderScan].GetMethod('Flag', $flags).Invoke($null, @(, $items.AsReadOnly()))
        foreach ($t in $result)
        {
            [pscustomobject]@{ Folder = $t.Item1.Id; Movies = (@($t.Item2 | ForEach-Object Id) -join ',') }
        }
        return
    }

    if ($mode -eq 'disk')
    {
        $lang = [JfLint.Lang]::Load('en')
        $mapping = [JfLint.PathMapping]::new()
        $mapping.LocalPath = $probeDir
        $mapping.JellyfinPath = '/probe'
        $map = [JfLint.PathMap]::new([JfLint.PathMapping[]]@($mapping))
        $inspect = [JfLint.Scans.MovieFolderScan].GetMethod('Inspect', $flags)
        foreach ($name in 'sub', 'skipped', 'ignored', 'rules', 'sample', 'three', 'both', 'novideo', 'missing')
        {
            $r = $inspect.Invoke($null, @($map, ('/probe/' + $name), $lang))
            [pscustomobject]@{ Name = $name; Rank = $r.Item1; Finding = $r.Item2 }
        }
        $r = $inspect.Invoke($null, @($map, '/elsewhere/film', $lang))
        [pscustomobject]@{ Name = 'unmapped'; Rank = $r.Item1; Finding = $r.Item2 }
        return
    }

    $s = [JfLint.Session]::Open('en')
    $own = @($s.Run('moviefolder', [JfLint.ScanState]::new(), [JfLint.ScanOptions]::new()))
    $snapshot = [JfLint.Scans.LibrarySnapshot]::new($s.Client)
    $viaShared = @($s.Run('moviefolder', [JfLint.ScanState]::new(), [JfLint.ScanOptions]::new(), $snapshot))
    foreach ($pair in @(@('own', $own), @('shared', $viaShared)))
    {
        foreach ($r in @($pair[1] | Where-Object { -not $_.IsPlaceholder }))
        {
            [pscustomobject]@{ Source = $pair[0]; Id = $r.ItemId; Rank = $r.Rank; Finding = $r.Finding; Path = $r.JellyfinFolder }
        }
    }
    [pscustomobject]@{ Source = 'meta'; Id = ''; Rank = -1; Finding = [string]$snapshot.Fetched; Path = '' }
}

function Invoke-Sta($mode)
{
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $null = $ps.AddScript($sb.ToString()).AddArgument($dll).AddArgument($mode).AddArgument($probeDir)
    $out = @($ps.Invoke())
    foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
    $ps.Dispose(); $rs.Close()
    $out
}

$fail = 0

# ------------------------------------------------------------------ 1. the list rule
'--- 1. which folders are flagged, on made-up rows ---'
$got = @(Invoke-Sta 'rule')
$gotText = @($got | ForEach-Object { '{0}={1}' -f $_.Folder, $_.Movies }) -join '  '
$wantText = 'r=bad  a=a1,a2'
$ok = $gotText -ceq $wantText
if (-not $ok) { $fail++ }
'  flagged: {0}{1}' -f $gotText, $(if ($ok) { '   OK (quality folder q with its loose file not flagged)' } else { '   !! want ' + $wantText })
''

# ------------------------------------------------------------------ 2. the disk reading
'--- 2. the cause, on made-up folders ---'
$made = [System.Collections.Generic.List[string]]::new()
function New-ProbeDir([string]$rel) { $p = Join-Path $probeDir $rel; $null = New-Item -ItemType Directory -Force -Path $p; $made.Add($p) }
function New-ProbeFile([string]$rel, [string]$text = '') { $p = Join-Path $probeDir $rel; [System.IO.File]::WriteAllText($p, $text); $made.Add($p) }
$null = New-Item -ItemType Directory -Force -Path $probeDir
try
{
    New-ProbeDir 'sub'; New-ProbeFile 'sub\film.mkv'; New-ProbeDir 'sub\Tonspur'
    New-ProbeDir 'skipped'; New-ProbeFile 'skipped\film.mkv'
    foreach ($d in 'SUBS', 'Theme-Music', 'Featurettes', '.hidden', 'extrafanart') { New-ProbeDir "skipped\$d" }
    New-ProbeDir 'ignored'; New-ProbeFile 'ignored\film.mkv'; New-ProbeDir 'ignored\Tonspur'; New-ProbeFile 'ignored\Tonspur\.ignore'
    New-ProbeDir 'rules'; New-ProbeFile 'rules\film.mkv'; New-ProbeDir 'rules\Tonspur'; New-ProbeFile 'rules\Tonspur\.ignore' "*.txt`n"
    New-ProbeDir 'sample'; New-ProbeFile 'sample\film.mkv'; New-ProbeDir 'sample\Sample'
    New-ProbeDir 'three'; foreach ($v in 'a.mkv', 'b.mkv', 'c.mp4') { New-ProbeFile "three\$v" }; New-ProbeFile 'three\notes.txt'
    New-ProbeDir 'both'; New-ProbeFile 'both\a.mkv'; New-ProbeFile 'both\b.mkv'; New-ProbeDir 'both\B'; New-ProbeDir 'both\a'
    New-ProbeDir 'novideo'; New-ProbeFile 'novideo\film.nfo'

    $stale = 'no subfolder and one video: the folder changed after Jellyfin last read it'
    $expect = [ordered]@{
        'sub'      = @(0, 'subfolder(s) "Tonspur" next to 1 video(s)')
        'skipped'  = @(2, $stale)
        'ignored'  = @(2, $stale)
        'rules'    = @(0, 'subfolder(s) "Tonspur" next to 1 video(s)')
        'sample'   = @(0, 'subfolder(s) "Sample" next to 1 video(s)')
        'three'    = @(1, '3 videos - Jellyfin makes each a film of its own')
        'both'     = @(0, 'subfolder(s) "a", "B" next to 2 video(s)')
        'novideo'  = @(2, 'no video in the folder any more: it changed after Jellyfin last read it')
        'missing'  = @(3, 'could not be read: *')
        'unmapped' = @(3, 'no Windows path for it - see GetPathMappings in the config')
    }
    $got = @(Invoke-Sta 'disk')
    foreach ($name in $expect.Keys)
    {
        $row = @($got | Where-Object Name -eq $name)
        $want = $expect[$name]
        $ok = $row.Count -eq 1 -and $row[0].Rank -eq $want[0] -and $row[0].Finding -clike $want[1]
        if (-not $ok) { $fail++ }
        '  {0,-9} [{1}] {2}{3}' -f $name, $(if ($row) { $row[0].Rank } else { '?' }), $(if ($row) { $row[0].Finding } else { '<none>' }),
            $(if ($ok) { '' } else { '   !! want [' + $want[0] + '] ' + $want[1] })
    }
    if ($got.Count -ne $expect.Count) { '  !! {0} answers for {1} folders' -f $got.Count, $expect.Count; $fail++ }
}
finally
{
    # Deepest first, files before their folder; nothing recursive.
    foreach ($p in @($made | Sort-Object { $_.Length } -Descending))
    {
        if (Test-Path -LiteralPath $p -PathType Leaf) { [System.IO.File]::Delete($p) }
        elseif (Test-Path -LiteralPath $p -PathType Container) { [System.IO.Directory]::Delete($p, $false) }
    }
    [System.IO.Directory]::Delete($probeDir, $false)
}
'  made-up folders removed: {0}' -f (-not (Test-Path -LiteralPath $probeDir))
''

# ------------------------------------------------------------------ 3. the list, live
'--- 3. own query against the sweep''s shared fetch ---'
$live = @(Invoke-Sta 'live')
$fetched = @($live | Where-Object Source -eq 'meta')[0].Finding
$own = @($live | Where-Object Source -eq 'own')
$shared = @($live | Where-Object Source -eq 'shared')
$ownKeys = @($own | ForEach-Object { '{0}|{1}|{2}' -f $_.Id, $_.Rank, $_.Finding } | Sort-Object)
$sharedKeys = @($shared | ForEach-Object { '{0}|{1}|{2}' -f $_.Id, $_.Rank, $_.Finding } | Sort-Object)
$same = ($ownKeys -join "`n") -ceq ($sharedKeys -join "`n")
if (-not $same -or $fetched -ne 'True') { $fail++ }
'  own query {0} row(s), shared fetch {1} row(s), shared fetch really used: {2}   {3}' -f $own.Count, $shared.Count, $fetched, $(if ($same -and $fetched -eq 'True') { 'OK' } else { '!!' })
foreach ($r in $own) { '    [{0}] {1}  <- {2}' -f $r.Rank, $r.Finding, ($r.Path -split '/')[-1] }
''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
