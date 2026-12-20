#Requires -Version 7.0
<#
    Does "Subtitles" find a subtitle's video the way Jellyfin 12.1 does, and read its language
    only from what follows the video's name?

    Four parts:
      1. the language rule on invented remainders, through reflection on the shipped build:
         the flags "forced", "foreign", "default" (contained, any case) and "cc", "hi", "sdh"
         (equal) are skipped, the first language from the end wins, titles are walked through,
         and "hi" is Hindi only until another language follows
      2. the video rule on invented names: the subtitle's name starts with the video's name and
         a dot or nothing follows - a hyphen does not count, nor does a longer episode number
      3. the scan against the real disk, from the command line: both groups hold exactly the
         files an independent PowerShell walk finds in the same run (measure-subs-attach.ps1,
         own walk, own matching, own pairing), compared by full path. Until 4.0.2 this part
         compared against a fixed list of names, which the cleanup of the same day made stale
         three times: 20 files, then 19, then none
      4. a folder built in tmp\ with one file per branch, handed to the folder check - the part
         that still says something when the library holds no finding at all
    On 3.2.1 part 3 was red: the group did not exist, and the language group held 17 rows, 15 of
    them files that belong to no video. Parts 1 and 2 cannot run on 3.2.1 - the language rule
    took a whole name then, and the video rule did not exist.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$exe = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.exe'
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

# ---- parts 1 and 2: the rules on invented names, in their own runspace so the build is loaded fresh
$sb = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    $asm = [System.Reflection.Assembly]::LoadFrom($dll)
    $scan = $asm.GetType('JfLint.Scans.SubtitleScan', $true)
    $flags = [System.Reflection.BindingFlags]'NonPublic, Static'
    $language = $scan.GetMethod('NameLanguagePart', $flags)
    $belongs = $scan.GetMethod('BelongsTo', $flags)
    if (-not $language -or -not $belongs) { return 'the rules do not exist in this build' }
    $map = $scan.GetMethod('LanguageMap', $flags).Invoke($null, @())

    # Pairs, not a hashtable: its keys ignore case, and '.de.forced' next to '.de.FORCED' is
    # exactly the difference one case is about (powershell-traps, trap 17).
    $langCases = @(
        , @('.de.forced', 'de')
        , @('.forced.de', 'de')
        , @('.de', 'de')
        , @('.de.default.forced', 'de')
        , @('.de.foreign', 'de')
        , @('.de.FORCED', 'de')
        , @('.de.sdh', 'de')
        , @('.en.cc', 'en')
        , @('.en.hi', 'en')
        , @('.hi', 'hi')
        , @('.hi.en.de', 'de')
        , @('.en.forced.de', 'de')
        , @('.de.Kommentar', 'de')
        , @('.Kommentar.forced', '')
        , @('.forced', '')
        , @('', '')
        , @('.x264-excited-forced', '')
    )
    $videoCases = @(
        , @('show.s01e01.de.forced', 'show.s01e01', $true)
        , @('SHOW.S01E01.de', 'show.s01e01', $true)
        , @('show.s01e01', 'show.s01e01', $true)
        , @('show.s01e01-forced', 'show.s01e01', $false)
        , @('show.s01e010.de', 'show.s01e01', $false)
        , @('show.s01e0', 'show.s01e01', $false)
    )
    $lang = foreach ($c in $langCases)
    {
        $got = $language.Invoke($null, @($c[0], $map))
        [pscustomobject]@{ Case = $c[0]; Got = $(if ($null -eq $got) { '' } else { [string]$got }); Want = $c[1] }
    }
    $video = foreach ($c in $videoCases)
    {
        [pscustomobject]@{ Case = $c[0] + ' | ' + $c[1]; Got = [bool]$belongs.Invoke($null, @($c[0], $c[1])); Want = $c[2] }
    }
    [pscustomobject]@{ Lang = @($lang); Video = @($video) }
}
$rs = [runspacefactory]::CreateRunspace(); $rs.Open()
$ps = [powershell]::Create(); $ps.Runspace = $rs
$null = $ps.AddScript($sb.ToString()).AddArgument($dll)
$r1 = @($ps.Invoke())[0]
foreach ($err in $ps.Streams.Error) { "  ERROR: $err" }
$ps.Dispose(); $rs.Close()

if ($r1 -is [string]) { '  !! ' + $r1 }
else
{
    '  --- part 1, the language after the video name ({0} cases)' -f $r1.Lang.Count
    foreach ($c in $r1.Lang)
    {
        '  {0,-24} {1,-8} expected {2,-8} {3}' -f ('"' + $c.Case + '"'), ('"' + $c.Got + '"'), ('"' + $c.Want + '"'), $(if ($c.Got -ceq $c.Want) { 'OK' } else { '!! NO' })
    }
    '  --- part 2, which video a subtitle belongs to ({0} cases)' -f $r1.Video.Count
    foreach ($c in $r1.Video)
    {
        '  {0,-40} {1,-6} expected {2,-6} {3}' -f $c.Case, $c.Got, $c.Want, $(if ($c.Got -eq $c.Want) { 'OK' } else { '!! NO' })
    }
}

# ---- part 3: the real disk, against an independent walk run now - not against a list of
# names, which went stale three times on 2026-09-28 alone as the library was cleaned up
$measured = Join-Path $root 'tmp\probe-subs-video.measure.json'
if (Test-Path -LiteralPath $measured) { Remove-Item -LiteralPath $measured }
$null = pwsh -NoProfile -File (Join-Path $PSScriptRoot 'measure-subs-attach.ps1') -OutJson $measured
$m = [System.IO.File]::ReadAllText($measured) | ConvertFrom-Json

$out = Join-Path $root 'tmp\probe-subs-video.rows.json'
if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out }
$null = & $exe --scan subtitles --lang en --out $out | Out-String
$all = @([System.IO.File]::ReadAllText($out) | ConvertFrom-Json | Where-Object { -not $_.IsPlaceholder })
function Compare-Paths([string]$label, [object[]]$rows, [string[]]$want)
{
    $got = @($rows | ForEach-Object { $_.JellyfinFolder })
    $missing = @($want | Where-Object { $got -cnotcontains $_ })
    $extra = @($got | Where-Object { $want -cnotcontains $_ })
    '  {0,-34} scan {1,3}, walk {2,3}: {3}' -f $label, $got.Count, $want.Count, $(if ($missing.Count -eq 0 -and $extra.Count -eq 0 -and $got.Count -eq $want.Count) { 'OK' } else { '!! NO' })
    foreach ($x in $missing) { '      only in the walk: ' + $x }
    foreach ($x in $extra) { '      only in the scan: ' + $x }
}
$unattached = @($all | Where-Object { $_.Group -like '*attaches to no video*' })
$language = @($all | Where-Object { $_.Group -like '*different languages*' })
'  --- part 3, the real disk: the scan against an independent walk over {0:N0} files' -f $m.filesWalked
Compare-Paths 'attaches to no video, by path' $unattached @($m.unattached)
Compare-Paths 'language, by path' $language @($m.language)
if ($unattached.Count + $language.Count -eq 0)
{
    '    (both empty: an agreement over nothing proves nothing about the scan - part 4 is the part'
    '     that shows it can list each kind of file)'
}

# ---- part 4: a folder built for it, because the disk has no case of every branch - on
# 2026-09-28 not one .idx lacked its .sub, so "left out" could only ever have stayed silent.
# Real files in tmp\, handed to the folder check through reflection, deleted afterwards.
$case = Join-Path $root 'tmp\probe-subs-video-case'
$made = [System.Collections.Generic.List[string]]::new()
$idxBody = "# VobSub index file, v7 (do not modify this line!)`nsize: 720x576`nid: {0}, index: 0`n"
$files = [ordered]@{
    'show.s01e01.mkv'            = ''
    'show.s01e01.de.idx'         = ($idxBody -f 'de')   # attached, header agrees   -> nothing
    'show.s01e01.de.sub'         = ''                    # its payload               -> nothing
    'show.s01e01.en.idx'         = ($idxBody -f 'en')   # no .sub                   -> left out
    'show.s01e01.fr.idx'         = ($idxBody -f 'de')   # header de, name fr        -> mismatch
    'show.s01e01.fr.sub'         = ''
    'show.s01e01.idx'            = ($idxBody -f 'de')   # nothing after the name    -> no language
    'show.s01e01.sub'            = ''
    'show.s01e01.multi.idx'      = (($idxBody -f 'fr') + "timestamp: 00:00:01:000, filepos: 000000000`n" + "id: en, index: 1`n")   # two tracks -> nothing
    'show.s01e01.multi.sub'      = ''
    'show.s01e01-forced.srt'     = ''                    # hyphen                    -> no video
    'show.s01e01.de.forced.sub'  = ''                    # lone .sub, attached       -> nothing
    'other.de.idx'               = ($idxBody -f 'de')   # paired, but no video      -> no video
    'other.de.SUB'               = ''                    # paired: the .idx speaks   -> nothing
    'Case.de.idx'                = ($idxBody -f 'de')   # pairing is ordinal        -> left out
    'case.de.sub'                = ''                    # unpaired, no video        -> no video
}
try
{
    if (-not (Test-Path -LiteralPath $case)) { $null = New-Item -ItemType Directory -Path $case }
    foreach ($k in $files.Keys)
    {
        $p = Join-Path $case $k
        [System.IO.File]::WriteAllText($p, $files[$k], [System.Text.UTF8Encoding]::new($false))
        $made.Add($p)
    }

    $sb4 = {
        param($dll, $case)
        Set-StrictMode -Version Latest
        $ErrorActionPreference = 'Stop'
        $asm = [System.Reflection.Assembly]::LoadFrom($dll)
        $scan = $asm.GetType('JfLint.Scans.SubtitleScan', $true)
        $rowType = $asm.GetType('JfLint.Row', $true)
        $flags = [System.Reflection.BindingFlags]'NonPublic, Static'
        $lang = $asm.GetType('JfLint.Lang', $true).GetMethod('Load').Invoke($null, @('en'))
        $map = $scan.GetMethod('LanguageMap', $flags).Invoke($null, @())
        $rows = [System.Activator]::CreateInstance([System.Collections.Generic.List``1].MakeGenericType($rowType))
        $byFolder = [System.Collections.Generic.Dictionary[string, System.Collections.Generic.List[System.IO.FileInfo]]]::new([System.StringComparer]::OrdinalIgnoreCase)
        $list = [System.Collections.Generic.List[System.IO.FileInfo]]::new()
        foreach ($f in [System.IO.Directory]::GetFiles($case)) { $list.Add([System.IO.FileInfo]::new($f)) }
        $byFolder[$case] = $list
        $null = $scan.GetMethod('AddAttachmentRows', $flags).Invoke($null, @($rows, $byFolder, $map, $lang))
        $want = [ordered]@{
            'show.s01e01.en.idx'     = $lang.T('TabSubsIdxNoSub')
            'show.s01e01.fr.idx'     = $lang.T('TabSubsLangMismatch', [object[]]@('de', 'fr'))
            'show.s01e01.idx'        = $lang.T('TabSubsLangMissing', [object[]]@('de'))
            'show.s01e01-forced.srt' = $lang.T('TabSubsNoVideo')
            'other.de.idx'           = $lang.T('TabSubsNoVideo')
            'Case.de.idx'            = $lang.T('TabSubsIdxNoSub')
            'case.de.sub'            = $lang.T('TabSubsNoVideo')
        }
        [pscustomobject]@{
            Got  = @(foreach ($r in $rows) { [pscustomobject]@{ Leaf = [System.IO.Path]::GetFileName($r.JellyfinFolder); Finding = $r.Finding } })
            Want = @(foreach ($k in $want.Keys) { [pscustomobject]@{ Leaf = $k; Finding = $want[$k] } })
        }
    }
    $rs = [runspacefactory]::CreateRunspace(); $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $null = $ps.AddScript($sb4.ToString()).AddArgument($dll).AddArgument($case)
    $r4 = @($ps.Invoke())[0]
    foreach ($err in $ps.Streams.Error) { "  ERROR: $err" }
    $ps.Dispose(); $rs.Close()

    '  --- part 4, a folder with one file per branch ({0} files)' -f $files.Count
    foreach ($w in $r4.Want)
    {
        $g = @($r4.Got | Where-Object { $_.Leaf -ceq $w.Leaf })
        $ok = $g.Count -eq 1 -and $g[0].Finding -ceq $w.Finding
        '  {0,-26} {1}{2}' -f $w.Leaf, $(if ($ok) { 'OK' } else { '!! NO' }), $(if ($ok) { '' } else { ' - got: ' + (($g | ForEach-Object Finding) -join ' | ') })
    }
    $extra = @($r4.Got | Where-Object { @($r4.Want.Leaf) -cnotcontains $_.Leaf })
    '  {0,-26} {1}' -f 'no row for the rest', $(if ($extra.Count -eq 0) { 'OK' } else { '!! NO - ' + (($extra | ForEach-Object Leaf) -join ', ') })
}
finally
{
    foreach ($p in $made) { if ([System.IO.File]::Exists($p)) { [System.IO.File]::Delete($p) } }
    if ([System.IO.Directory]::Exists($case)) { [System.IO.Directory]::Delete($case, $false) }
}
