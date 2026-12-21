#Requires -Version 7.0
<#
    "Files never read" (6.0.0 / 2026-09-29): movies and episodes without a picture size, and what
    the first kilobyte of each file on disk says.

    Two checks, each able to fail on its own:
      1. the disk reading, on files made up in tmp\ for every branch: all zeros, zeros for the
         first kilobyte and data after it (only the head counts, by design), data at the start,
         an empty file, a file shorter than a kilobyte, a file that is not there, and a path no
         mapping covers. None of these can be repaired away, unlike the three real files;
      2. the list, live: the scan's own query against the sweep's shared fetch, which must give
         the same rows - the tab reads the first in a single refresh and the second in a sweep.
         The rows themselves are reported, not judged: the three zero-filled files are going to
         be replaced, and a check that expects them would go red on the day they are.

    Read-only against the server. The made-up files are written to tmp\unread-probe and removed.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

$probeDir = Join-Path $root 'tmp\unread-probe'

$sb = {
    param($dll, $mode, $probeDir)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll

    if ($mode -eq 'disk')
    {
        $lang = [JfLint.Lang]::Load('en')
        $mapping = [JfLint.PathMapping]::new()
        $mapping.LocalPath = $probeDir
        $mapping.JellyfinPath = '/probe'
        $map = [JfLint.PathMap]::new([JfLint.PathMapping[]]@($mapping))
        $inspect = [JfLint.Scans.UnreadFileScan].GetMethod('Inspect', [System.Reflection.BindingFlags]'NonPublic,Static')
        foreach ($name in 'zeros.mkv', 'zerohead.mkv', 'data.mkv', 'empty.mkv', 'short.mkv', 'missing.mkv')
        {
            $result = $inspect.Invoke($null, @($map, ('/probe/' + $name), $lang))
            [pscustomobject]@{ Name = $name; Rank = $result.Item1; Finding = $result.Item2 }
        }
        $result = $inspect.Invoke($null, @($map, '/elsewhere/film.mkv', $lang))
        [pscustomobject]@{ Name = 'unmapped'; Rank = $result.Item1; Finding = $result.Item2 }
        return
    }

    $s = [JfLint.Session]::Open('en')
    $own = @($s.Run('unread', [JfLint.ScanState]::new(), [JfLint.ScanOptions]::new()))
    $snapshot = [JfLint.Scans.LibrarySnapshot]::new($s.Client)
    $viaShared = @($s.Run('unread', [JfLint.ScanState]::new(), [JfLint.ScanOptions]::new(), $snapshot))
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

# ------------------------------------------------------------------ 1. the disk reading
'--- 1. the first kilobyte, on made-up files ---'
$made = [System.Collections.Generic.List[string]]::new()
function New-ProbeFile([string]$name, [byte[]]$bytes)
{
    $p = Join-Path $probeDir $name
    [System.IO.File]::WriteAllBytes($p, $bytes)
    $made.Add($p)
}
$null = New-Item -ItemType Directory -Force -Path $probeDir
try
{
    # A Matroska file starts with the EBML signature 1A 45 DF A3; the rest is padding.
    $ebml = [byte[]]::new(2048); $ebml[0] = 0x1A; $ebml[1] = 0x45; $ebml[2] = 0xDF; $ebml[3] = 0xA3
    $zeroHead = [byte[]]::new(4096); for ($i = 1024; $i -lt 4096; $i++) { $zeroHead[$i] = 0x55 }
    New-ProbeFile 'zeros.mkv' ([byte[]]::new(2048))
    New-ProbeFile 'zerohead.mkv' $zeroHead
    New-ProbeFile 'data.mkv' $ebml
    New-ProbeFile 'empty.mkv' ([byte[]]::new(0))
    New-ProbeFile 'short.mkv' ([byte[]]::new(10))

    $expect = [ordered]@{
        'zeros.mkv' = @(0, '2048 B, the first 1024 bytes are all zeros')
        'zerohead.mkv' = @(0, '4096 B, the first 1024 bytes are all zeros')
        'data.mkv' = @(1, '2048 B, the first bytes hold data')
        'empty.mkv' = @(0, '0 bytes - the file is empty')
        'short.mkv' = @(0, '10 B, the first 10 bytes are all zeros')
        'missing.mkv' = @(2, 'could not be read: *')
        'unmapped' = @(2, 'no Windows path for it - see GetPathMappings in the config')
    }
    $got = @(Invoke-Sta 'disk')
    foreach ($name in $expect.Keys)
    {
        $row = @($got | Where-Object Name -eq $name)
        $want = $expect[$name]
        $ok = $row.Count -eq 1 -and $row[0].Rank -eq $want[0] -and $row[0].Finding -clike $want[1]
        if (-not $ok) { $fail++ }
        '  {0,-13} [{1}] {2}{3}' -f $name, $(if ($row) { $row[0].Rank } else { '?' }), $(if ($row) { $row[0].Finding } else { '<none>' }),
            $(if ($ok) { '' } else { '   !! want [' + $want[0] + '] ' + $want[1] })
    }
    if ($got.Count -ne $expect.Count) { '  !! {0} answers for {1} files' -f $got.Count, $expect.Count; $fail++ }
}
finally
{
    foreach ($p in $made) { if (Test-Path -LiteralPath $p) { [System.IO.File]::Delete($p) } }
    [System.IO.Directory]::Delete($probeDir, $false)
}
'  made-up files removed: {0}' -f (-not (Test-Path -LiteralPath $probeDir))
''

# ------------------------------------------------------------------ 2. the list, live
'--- 2. own query against the sweep''s shared fetch ---'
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
