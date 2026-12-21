#Requires -Version 7.0
<#
    Runtime and audio in "Duplicate movies" (3.1.0 / 2026-09-24): shown on every copy of a film,
    and only where the copies DIFFER in them.

    Three checks, each able to fail on its own:
      1. the track label, against the value combinations the duplicates actually carry;
      2. the "only where they differ" rule, against an INDEPENDENT computation - raw codec,
         profile, language and channels compared field by field, not the label - so a label that
         swallows a real difference shows up as a mismatch instead of passing silently;
      3. the plugin stage and the HTTP stage agree on the extras for every copy both returned.

    Read-only: queries only, no writes.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

$sb = {
    param($dll, $stage, $labelVectors)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll
    if ($labelVectors)
    {
        $m = [JfLint.Scans.DuplicatesScan].GetMethod('AudioLabel', [System.Reflection.BindingFlags]'NonPublic,Static,Public')
        if (-not $m) { throw 'AudioLabel not found' }
        foreach ($v in $labelVectors) { [string]$m.Invoke($null, [object[]]@($v[0], $v[1], $v[2], $v[3], $v[4])) }
        return
    }
    $s = [JfLint.Session]::Open('en')
    $st = [JfLint.ScanState]::new()
    $o = [JfLint.ScanOptions]::new()
    $o.FirstStage = $stage
    @($s.Run('duplicates', $st, $o)) | Where-Object { $_.TabKey -eq 'DupMovie' -and -not $_.IsPlaceholder } |
        ForEach-Object { [pscustomobject]@{ Path = $_.JellyfinFolder; Finding = $_.Finding } }
}

function Invoke-Sta($stage, $labelVectors)
{
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $null = $ps.AddScript($sb.ToString()).AddArgument($dll).AddArgument($stage).AddArgument($labelVectors)
    $out = @($ps.Invoke())
    foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
    $ps.Dispose(); $rs.Close()
    $out
}

# ------------------------------------------------------------------ 1. the label
'--- 1. the track label ---'
# Every combination below occurs among the duplicates (measured over 465 audio streams on
# 2026-09-24), plus the three edges: no language, "und", and no layout.
$labels = @(
    @{ v = @('deu', 'dts', 'DTS', '5.1', 6);                                  e = 'deu DTS 5.1' },
    @{ v = @('eng', 'dts', 'DTS-HD MA', '7.1', 8);                            e = 'eng DTS-HD MA 7.1' },
    @{ v = @('eng', 'dts', 'DTS-HD MA + DTS:X IMAX', '7.1', 8);               e = 'eng DTS-HD MA + DTS:X IMAX 7.1' },
    @{ v = @('eng', 'dts', 'DTS-ES', '6.1', 7);                               e = 'eng DTS-ES 6.1' },
    @{ v = @('eng', 'truehd', 'Dolby TrueHD + Dolby Atmos', '7.1', 8);        e = 'eng TrueHD Atmos 7.1' },
    @{ v = @('eng', 'truehd', $null, '5.1', 6);                               e = 'eng TrueHD 5.1' },
    @{ v = @('deu', 'eac3', 'Dolby Digital Plus + Dolby Atmos', '5.1', 6);    e = 'deu EAC3 Atmos 5.1' },
    @{ v = @('deu', 'eac3', $null, '7.1', 8);                                 e = 'deu EAC3 7.1' },
    @{ v = @('deu', 'ac3', $null, 'stereo', 2);                               e = 'deu AC3 2.0' },
    @{ v = @('deu', 'ac3', $null, 'mono', 1);                                 e = 'deu AC3 1.0' },
    @{ v = @('eng', 'aac', 'LC', 'stereo', 2);                                e = 'eng AAC 2.0' },
    @{ v = @('eng', 'pcm_s24le', $null, '5.1', 6);                            e = 'eng PCM 5.1' },
    @{ v = @($null, 'ac3', $null, 'stereo', 2);                               e = 'AC3 2.0' },
    @{ v = @('und', 'mp3', $null, 'stereo', 2);                               e = 'MP3 2.0' },
    @{ v = @('deu', 'flac', $null, $null, 2);                                 e = 'deu FLAC 2ch' })
$got = @(Invoke-Sta 1 ([object[]]@($labels | ForEach-Object { , [object[]]$_.v })))
$bad = 0
if ($got.Count -ne $labels.Count) { '  !! {0} answers for {1} vectors' -f $got.Count, $labels.Count; $bad++ }
else
{
    for ($i = 0; $i -lt $labels.Count; $i++)
    {
        $ok = $got[$i] -ceq $labels[$i].e
        if (-not $ok) { $bad++ }
        '  {0,-34} got {1,-34}{2}' -f $labels[$i].e, $got[$i], $(if ($ok) { '' } else { '!! DIFFERS' })
    }
}
'  {0} of {1} labels as expected   {2}' -f ($labels.Count - $bad), $labels.Count, $(if ($bad) { '!!' } else { 'OK' })
''

# ------------------------------------------------------------------ 2. the rule
'--- 2. shown exactly where the copies differ ---'
$cfg = Get-Content (Join-Path $root 'jf-lint-config.csx') -Raw
$u = ([regex]::Match($cfg, 'ServerUrl\s*=\s*"([^"]+)"')).Groups[1].Value.TrimEnd('/')
$k = ([regex]::Match($cfg, 'ApiKey\s*=\s*"([^"]+)"')).Groups[1].Value
$h = @{ Authorization = 'MediaBrowser Token="' + $k + '"' }
$route = @((Invoke-WebRequest -Uri ($u + '/JFLint/DuplicateMovieDB') -Headers $h -UseBasicParsing).Content | ConvertFrom-Json)
$raw = @{}
for ($i = 0; $i -lt $route.Count; $i += 100)
{
    $batch = @($route[$i..([math]::Min($i + 99, $route.Count - 1))] | ForEach-Object Id)
    $resp = (Invoke-WebRequest -Uri ($u + '/Items?Ids=' + ($batch -join ',') + '&Fields=MediaStreams&EnableImages=false') -Headers $h -UseBasicParsing).Content | ConvertFrom-Json
    foreach ($x in $resp.Items) { $raw[$x.Id] = $x }
}
function Field($o, $n) { if ($o.PSObject.Properties[$n]) { [string]$o.$n } else { '' } }
$expectRuntime = @{}; $expectAudio = @{}
foreach ($g in @($route | Group-Object IdentityKey))
{
    $mins = @($g.Group | ForEach-Object { if ($raw.ContainsKey($_.Id) -and $raw[$_.Id].RunTimeTicks) { [math]::Round($raw[$_.Id].RunTimeTicks / 600000000.0) } else { '?' } })
    $sigs = @($g.Group | ForEach-Object {
            $it = $raw[$_.Id]
            (@($it.MediaStreams) | Where-Object Type -eq 'Audio' | Sort-Object Index |
                ForEach-Object { '{0}|{1}|{2}|{3}|{4}' -f (Field $_ 'Codec'), (Field $_ 'Profile'), (Field $_ 'Language'), (Field $_ 'ChannelLayout'), (Field $_ 'Channels') }) -join ';'
        })
    $expectRuntime[$g.Name] = @($mins | Sort-Object -Unique).Count -gt 1
    $expectAudio[$g.Name] = @($sigs | Sort-Object -Unique).Count -gt 1
}

$rows1 = @(Invoke-Sta 1 $null)
'  rows from the plugin stage: {0} (route holds {1})' -f $rows1.Count, $route.Count
function Split-Finding([string]$f)
{
    $body = ($f -split ' — ')[0]
    $parts = @($body -split ' · ')
    $identity = $parts[-1]
    $rest = @($parts[0..($parts.Count - 2)])
    $runtime = @($rest | Where-Object { $_ -match '^(\d+|\?) min$' })
    $audio = @($rest | Where-Object { $_ -notmatch '^\d+x\d+$' -and $_ -notmatch '^\d+ MB$' -and $_ -notmatch '^(\d+|\?) min$' })
    [pscustomobject]@{ Identity = $identity; Runtime = ($runtime -join ''); Audio = ($audio -join ' · ') }
}
$shown = @($rows1 | ForEach-Object { $p = Split-Finding $_.Finding; $p | Add-Member -NotePropertyName Path -NotePropertyValue $_.Path -PassThru })
$mismatch = 0; $rtGroups = 0; $auGroups = 0
foreach ($g in @($shown | Group-Object Identity))
{
    $rtShown = @($g.Group | Where-Object Runtime).Count
    $auShown = @($g.Group | Where-Object Audio).Count
    # all or nothing within a group - a partly shown group is itself a failure
    if (($rtShown -ne 0 -and $rtShown -ne $g.Count) -or ($auShown -ne 0 -and $auShown -ne $g.Count)) { $mismatch++; '  !! partly shown: ' + $g.Name; continue }
    if (-not $expectRuntime.ContainsKey($g.Name)) { $mismatch++; '  !! identity not in the independent set: ' + $g.Name; continue }
    if (($rtShown -gt 0) -ne $expectRuntime[$g.Name]) { $mismatch++; '  !! runtime {0}: shown {1}, expected {2}' -f $g.Name, ($rtShown -gt 0), $expectRuntime[$g.Name] }
    if (($auShown -gt 0) -ne $expectAudio[$g.Name]) { $mismatch++; '  !! audio {0}: shown {1}, expected {2}' -f $g.Name, ($auShown -gt 0), $expectAudio[$g.Name] }
    if ($rtShown) { $rtGroups++ }
    if ($auShown) { $auGroups++ }
}
$groups = @($shown | Group-Object Identity).Count
'  groups {0}: runtime shown in {1}, audio shown in {2}' -f $groups, $rtGroups, $auGroups
# Both directions must occur, or the comparison above proves nothing: a rule that shows
# everything and a rule that shows nothing both agree with an input where every group differs.
if ($rtGroups -eq 0 -or $rtGroups -eq $groups -or $auGroups -eq 0 -or $auGroups -eq $groups) { '  !! one direction never occurs - the rule is not exercised'; $mismatch++ }
'  against the independent computation: {0}' -f $(if ($mismatch) { '!! ' + $mismatch + ' mismatch(es)' } else { 'OK' })
''

# ------------------------------------------------------------------ 3. the stages
'--- 3. stage 1 (DB route) against stage 2 (library route) and stage 3 (HTTP) ---'
foreach ($stage in 2, 3)
{
    $rowsN = @(Invoke-Sta $stage $null)
    $byPathN = @{}
    foreach ($r in $rowsN) { $byPathN[$r.Path] = Split-Finding $r.Finding }
    $common = 0; $differ = 0
    foreach ($r in $shown)
    {
        if (-not $byPathN.ContainsKey($r.Path)) { continue }
        $common++
        $o = $byPathN[$r.Path]
        if ($o.Runtime -cne $r.Runtime -or $o.Audio -cne $r.Audio) { $differ++; if ($differ -le 5) { '  !! {0}: [{1}|{2}] against [{3}|{4}]' -f (Split-Path $r.Path -Leaf), $r.Runtime, $r.Audio, $o.Runtime, $o.Audio } }
    }
    '  stage {0}: {1} rows, {2} copies in both, extras differ on {3}   {4}' -f $stage, $rowsN.Count, $common, $differ, $(if ($common -gt 0 -and $differ -eq 0) { 'OK' } else { '!!' })
}
''

# ------------------------------------------------------------------ 4. the route's own fields
# Section 3 cannot tell whether stage 1 READ the route's fields or fetched them: both give the
# same text, so an agreement there says nothing about the fields. This looks at the route
# itself - are RunTimeTicks and AudioStreams on its rows (JFLint 12.37 and later), and are their
# values Jellyfin's, field by field.
'--- 4. RunTimeTicks and AudioStreams on the plugin routes ---'
foreach ($routeName in 'DuplicateMovieDB', 'DuplicateMovie')
{
    $rr = @((Invoke-WebRequest -Uri ($u + '/JFLint/' + $routeName) -Headers $h -UseBasicParsing).Content | ConvertFrom-Json -AsHashtable)
    $carry = @($rr | Where-Object { $_.ContainsKey('AudioStreams') -and $_.ContainsKey('RunTimeTicks') })
    if ($carry.Count -eq 0) { '  {0}: fields on 0 of {1} rows - plugin older than 12.37, stage 1/2 fetch them instead' -f $routeName, $rr.Count; continue }
    $nullAudio = @($carry | Where-Object { $null -eq $_.AudioStreams }).Count
    $rtSame = 0; $auSame = 0; $shownBad = 0
    foreach ($row in $carry)
    {
        $it = $raw[$row.Id]
        if ($null -eq $it) { continue }
        $rtItem = if ($it.PSObject.Properties['RunTimeTicks']) { $it.RunTimeTicks } else { $null }
        if ([string]$row.RunTimeTicks -ceq [string]$rtItem) { $rtSame++ }
        $a = (@($row.AudioStreams) | Sort-Object { $_['Index'] } | ForEach-Object { '{0}|{1}|{2}|{3}|{4}' -f $_['Codec'], $_['Profile'], $_['Language'], $_['ChannelLayout'], $_['Channels'] }) -join ';'
        $b = (@($it.MediaStreams) | Where-Object Type -eq 'Audio' | Sort-Object Index | ForEach-Object { '{0}|{1}|{2}|{3}|{4}' -f (Field $_ 'Codec'), (Field $_ 'Profile'), (Field $_ 'Language'), (Field $_ 'ChannelLayout'), (Field $_ 'Channels') }) -join ';'
        if ($a -ceq $b) { $auSame++ } elseif ($shownBad++ -lt 3) { '    !! {0}: route [{1}] against Jellyfin [{2}]' -f $row.Id, $a, $b }
    }
    '  {0}: fields on {1} of {2} rows, AudioStreams null on {3}; runtime equal {4}, audio equal {5}   {6}' -f $routeName, $carry.Count, $rr.Count, $nullAudio, $rtSame, $auSame,
        $(if ($carry.Count -eq $rr.Count -and $nullAudio -eq 0 -and $rtSame -eq $carry.Count -and $auSame -eq $carry.Count) { 'OK' } else { '!!' })
}
''
'--- examples: groups with runtime or audio shown ---'
$shown | Where-Object { $_.Runtime -or $_.Audio } | Group-Object Identity | Select-Object -First 6 | ForEach-Object {
    '  ' + $_.Name
    $_.Group | ForEach-Object { '      {0,-8} {1}  <- {2}' -f $_.Runtime, $_.Audio, (Split-Path $_.Path -Leaf) }
}
