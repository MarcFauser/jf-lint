#Requires -Version 7.0
<#
    "External audio" (7.0.0 / 2026-09-30): audio tracks Jellyfin never offers - in a subfolder, or
    next to a video whose name they do not start with.

    Two checks, each able to fail on its own:
      1. the walk, on a tree made up in tmp\ with a case for every rule: a track in a subfolder,
         a theme-music folder (also in capitals - Jellyfin compares without case), a subfolder
         hidden by an empty .ignore in it or ABOVE it, one under a .ignore with rules (not
         evaluated, so it must stay visible), a subfolder whose parent holds no video, a dot
         folder, and beside a video: tracks that belong to it (".de.ac3" and the bare name), a
         theme song, one named after another video, and one joined with a hyphen, which is no
         delimiter for Jellyfin;
      2. the walk, live, over every library root: reported, not judged. The rows are going to be
         repaired, and a check that expects them would go red on the day they are. It takes about
         two minutes, like the subtitle walk; -SkipLive leaves it out.

    Read-only everywhere. The made-up tree is written to tmp\extaudio-probe and removed.
#>
[CmdletBinding()]
param([switch]$SkipLive)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

$probeDir = Join-Path $root 'tmp\extaudio-probe'

$sb = {
    param($dll, $mode, $probeDir)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll

    if ($mode -eq 'tree')
    {
        $lang = [JfLint.Lang]::Load('en')
        $inspect = [JfLint.Scans.ExternalAudioScan].GetMethod('InspectRoot', [System.Reflection.BindingFlags]'NonPublic,Static')
        foreach ($r in $inspect.Invoke($null, @($probeDir, $lang)))
        {
            [pscustomobject]@{ Rank = $r.Rank; Finding = $r.Finding; Rel = $r.JellyfinFolder.Substring($probeDir.Length + 1) }
        }
        return
    }

    $s = [JfLint.Session]::Open('en')
    foreach ($r in @($s.Run('extaudio', [JfLint.ScanState]::new(), [JfLint.ScanOptions]::new())))
    {
        [pscustomobject]@{ Rank = $r.Rank; Placeholder = $r.IsPlaceholder; Group = $r.Group; Finding = $r.Finding; Path = $r.JellyfinFolder }
    }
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

# ------------------------------------------------------------------ 1. the walk, made up
'--- 1. the rules, on a made-up tree ---'
$made = [System.Collections.Generic.List[string]]::new()
function New-ProbeDir([string]$rel) { $p = Join-Path $probeDir $rel; $null = New-Item -ItemType Directory -Force -Path $p; $made.Add($p) }
function New-ProbeFile([string]$rel, [string]$text = '') { $p = Join-Path $probeDir $rel; [System.IO.File]::WriteAllText($p, $text); $made.Add($p) }
$null = New-Item -ItemType Directory -Force -Path $probeDir
try
{
    New-ProbeDir 'subfolder'; New-ProbeFile 'subfolder\Film.mkv'; New-ProbeDir 'subfolder\Tonspur'; New-ProbeFile 'subfolder\Tonspur\track.dts'; New-ProbeFile 'subfolder\Tonspur\track.txt'
    New-ProbeDir 'theme'; New-ProbeFile 'theme\Film.mkv'; New-ProbeDir 'theme\theme-music'; New-ProbeFile 'theme\theme-music\theme.opus'
    New-ProbeDir 'themecaps'; New-ProbeFile 'themecaps\Film.mkv'; New-ProbeDir 'themecaps\THEME-MUSIC'; New-ProbeFile 'themecaps\THEME-MUSIC\song.mp3'
    New-ProbeDir 'ignored'; New-ProbeFile 'ignored\Film.mkv'; New-ProbeDir 'ignored\Tonspur'; New-ProbeFile 'ignored\Tonspur\.ignore'; New-ProbeFile 'ignored\Tonspur\track.dts'
    New-ProbeDir 'above'; New-ProbeFile 'above\.ignore' "  `n"; New-ProbeFile 'above\Film.mkv'; New-ProbeDir 'above\Tonspur'; New-ProbeFile 'above\Tonspur\track.ac3'
    New-ProbeDir 'rules'; New-ProbeFile 'rules\Film.mkv'; New-ProbeDir 'rules\Tonspur'; New-ProbeFile 'rules\Tonspur\.ignore' "*.txt`n"; New-ProbeFile 'rules\Tonspur\track.eac3'
    New-ProbeDir 'novideo'; New-ProbeDir 'novideo\Tonspur'; New-ProbeFile 'novideo\Tonspur\track.dts'
    New-ProbeDir 'dot'; New-ProbeFile 'dot\Film.mkv'; New-ProbeDir 'dot\.stash'; New-ProbeFile 'dot\.stash\track.dts'
    New-ProbeDir 'beside'
    foreach ($f in 'Film.mkv', 'Other Film.mkv', 'Film.de.ac3', 'Film.ac3', 'theme.mp3', 'Other Film.en.dts', 'Third.en.ac3', 'Film-forced.ac3', 'Film.nfo') { New-ProbeFile "beside\$f" }

    $expect = @(
        '0|1 audio file(s) in "Tonspur" next to 1 video(s)|subfolder\Tonspur'
        '0|1 audio file(s) in "Tonspur" next to 1 video(s)|rules\Tonspur'
        '1|no video in this folder whose name it starts with, followed by a dot|beside\Film-forced.ac3'
        '1|no video in this folder whose name it starts with, followed by a dot|beside\Third.en.ac3'
    )
    $got = @(Invoke-Sta 'tree' | ForEach-Object { '{0}|{1}|{2}' -f $_.Rank, $_.Finding, $_.Rel } | Sort-Object)
    $missing = @($expect | Where-Object { $_ -cnotin $got })
    $extra = @($got | Where-Object { $_ -cnotin $expect })
    foreach ($g in $got) { '  {0}{1}' -f $g, $(if ($g -cin $expect) { '' } else { '   !! not expected' }) }
    foreach ($m in $missing) { '  !! missing: {0}' -f $m }
    if ($missing.Count -gt 0 -or $extra.Count -gt 0) { $fail++ } else { '  {0} rows as expected, nothing else  OK' -f $got.Count }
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
'  made-up tree removed: {0}' -f (-not (Test-Path -LiteralPath $probeDir))
''

# ------------------------------------------------------------------ 2. the walk, live
if ($SkipLive) { '--- 2. live walk skipped (-SkipLive) ---' }
else
{
    '--- 2. the walk over every library root, live ---'
    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    $live = @(Invoke-Sta 'live')
    $watch.Stop()
    $real = @($live | Where-Object { -not $_.Placeholder })
    '  {0} row(s) in {1:F0} s' -f $real.Count, $watch.Elapsed.TotalSeconds
    foreach ($grp in @($live | Group-Object Rank | Sort-Object Name))
    {
        '  {0}' -f $grp.Group[0].Group
        foreach ($r in @($grp.Group | Where-Object { -not $_.Placeholder })) { '    {0}  <- {1}' -f $r.Finding, $r.Path }
    }
}
''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
