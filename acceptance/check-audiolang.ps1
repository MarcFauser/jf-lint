#Requires -Version 7.0
<#
    "Audio language" (5.0.0 / 2026-09-28): movies and episodes without an audio track in the
    language picked in the tab.

    Three checks, each able to fail on its own:
      1. the language rules - which setting names which language, which track tags count for it,
         which say nothing - against fixed vectors;
      2. the grouping, through the shipped Run with a made-up fetch injected as the cache, so
         every case is one whose answer is known: a match anywhere keeps a file out, an unnamed
         or "und" track puts it in the middle group, no track at all in the last, a virtual
         entry nowhere - for two languages, and once with two groups left empty;
      3. the live stages: stage 1 without the button must either answer from the plugin or say
         why it did not - never bind a zero - and where it answers, it must agree with stage 3
         (HTTP) on every item both returned, by id.

    Read-only: queries only, no writes. Section 3 fetches every track over HTTP, about two
    minutes.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net10.0-windows\jf-lint.dll'
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

$sb = {
    param($dll, $mode, $stage, $viaButton)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll
    $asm = [JfLint.Session].Assembly
    $L = [JfLint.Scans.AudioLanguages]
    $hidden = [System.Reflection.BindingFlags]'NonPublic,Static'

    if ($mode -eq 'rules') {
        $tags = $L::Tags('de')
        $matchTag = $L.GetMethod('Matches', $hidden)
        $unstated = $L.GetMethod('Unstated', $hidden)
        foreach ($c in 'de', 'DE', ' de ', 'deu', 'ger', 'fre', 'chi', 'haw', 'xx', '') {
            [pscustomobject]@{ What = "Canonical('$c')"; Got = [string]($L::Canonical($c) ?? '') }
        }
        [pscustomobject]@{ What = 'Canonical(null)'; Got = [string]($L::Canonical($null) ?? '') }
        [pscustomobject]@{ What = 'Tags(de)'; Got = (@($tags) | Sort-Object) -join ',' }
        [pscustomobject]@{ What = 'Tags(zh)'; Got = (@($L::Tags('zh')) | Sort-Object) -join ',' }
        foreach ($c in 'deu', 'DEU', 'ger', 'de', 'de-DE', 'de_AT', 'eng', 'und', 'dut', '') {
            [pscustomobject]@{ What = "Matches('$c', de)"; Got = [string]$matchTag.Invoke($null, @($c, $tags)) }
        }
        [pscustomobject]@{ What = 'Matches(null, de)'; Got = [string]$matchTag.Invoke($null, @($null, $tags)) }
        foreach ($c in 'und', 'UND', '', '  ', 'deu', 'mul') {
            [pscustomobject]@{ What = "Unstated('$c')"; Got = [string]$unstated.Invoke($null, @(, $c)) }
        }
        [pscustomobject]@{ What = 'Unstated(null)'; Got = [string]$unstated.Invoke($null, @(, $null)) }
        [pscustomobject]@{ What = 'Name(de, de)'; Got = $L::Name('de', 'de') }
        [pscustomobject]@{ What = 'Name(de, en)'; Got = $L::Name('de', 'en') }
        [pscustomobject]@{ What = 'All(en) has de once'; Got = [string]@($L::All('en') | Where-Object Code -eq 'de').Count }
        return
    }

    $s = [JfLint.Session]::Open('en')

    if ($mode -eq 'synthetic') {
        $tTrack = $asm.GetType('JfLint.Scans.AudioTrack', $true)
        $tItem = $asm.GetType('JfLint.Scans.AudioItem', $true)
        $tFetch = $asm.GetType('JfLint.Scans.AudioFetch', $true)
        function New-List($type) { , [Activator]::CreateInstance([System.Collections.Generic.List`1].MakeGenericType($type)) }
        function New-AudioItem([string]$id, [string]$path, [object[]]$langs) {
            $tracks = New-List $tTrack
            for ($i = 0; $i -lt $langs.Count; $i++) {
                $tracks.Add([Activator]::CreateInstance($tTrack, [object[]]@($i, $langs[$i], 'ac3', $null, '5.1', 6)))
            }
            # The concatenation in brackets: the comma binds tighter than "+" (powershell-traps, 15).
            [Activator]::CreateInstance($tItem, [object[]]@($id, ('Label ' + $id), $path, $tracks))
        }
        $cases = [ordered]@{
            A = @('/x/a.mkv', @('deu'))
            B = @('/x/b.mkv', @('eng', 'jpn'))
            C = @('/x/c.mkv', @('eng', 'und'))
            D = @('/x/d.mkv', @(, $null))
            E = @('/x/e.mkv', @())
            F = @('/x/f.mkv', @('de'))
            G = @('/x/g.mkv', @('ger', 'eng'))
            H = @('', @('eng'))
            I = @('/x/i.mkv', @('eng', 'de-DE'))
        }
        function Invoke-Regroup([string]$language, [string[]]$ids) {
            $items = New-List $tItem
            foreach ($id in $ids) { $items.Add((New-AudioItem $id $cases[$id][0] ([object[]]$cases[$id][1]))) }
            $fetch = [Activator]::CreateInstance($tFetch, [object[]]@($items, [System.Collections.Generic.List[JfLint.ScanFallback]]::new()))
            $cache = [JfLint.Scans.AudioTrackCache]::new()
            $cache.GetType().GetProperty('Last', [System.Reflection.BindingFlags]'NonPublic,Instance').SetValue($cache, $fetch)
            $o = [JfLint.ScanOptions]@{ AudioLanguage = $language; AudioCache = $cache; RegroupOnly = $true }
            $st = [JfLint.ScanState]::new()
            foreach ($r in @($s.Run('audiolang', $st, $o))) {
                [pscustomobject]@{ Run = $language + '/' + $ids.Count; Id = $r.ItemId; Rank = $r.Rank; Placeholder = $r.IsPlaceholder; Group = $r.Group; Total = $r.GroupTotal }
            }
        }
        $all = [string[]]@($cases.Keys)
        Invoke-Regroup 'de' $all
        Invoke-Regroup 'en' $all
        Invoke-Regroup 'de' ([string[]]@('A', 'B'))
        return
    }

    # live
    $st = [JfLint.ScanState]::new()
    $o = [JfLint.ScanOptions]@{ AudioLanguage = 'de'; FirstStage = $stage; ViaButton = $viaButton; AudioCache = [JfLint.Scans.AudioTrackCache]::new() }
    $rows = @($s.Run('audiolang', $st, $o) | Where-Object { -not $_.IsPlaceholder } |
            ForEach-Object { [pscustomobject]@{ Id = $_.ItemId; Rank = $_.Rank; Finding = $_.Finding; Path = $_.JellyfinFolder } })
    [pscustomobject]@{
        NotMeasured = if ($st.NotMeasured) { $st.NotMeasured.English } else { $null }
        Fallbacks = (@($st.Fallbacks | ForEach-Object { 'stage {0}: {1}' -f $_.Stage, $_.Reason }) -join '; ')
        Rows = $rows
    }
}

function Invoke-Sta($mode, $stage, $viaButton) {
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $null = $ps.AddScript($sb.ToString()).AddArgument($dll).AddArgument($mode).AddArgument($stage).AddArgument($viaButton)
    $out = @($ps.Invoke())
    foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
    $ps.Dispose(); $rs.Close()
    $out
}

$fail = 0

# ------------------------------------------------------------------ 1. the rules
'--- 1. the language rules ---'
# Pairs, not a hash literal: its keys ignore case, and "Canonical('de')" beside "Canonical('DE')"
# is exactly the distinction being tested. Looked up through an ordinal dictionary for the same reason.
$expect = @(
    @("Canonical('de')", 'de'), @("Canonical('DE')", 'de'), @("Canonical(' de ')", 'de'),
    @("Canonical('deu')", 'de'), @("Canonical('ger')", 'de'), @("Canonical('fre')", 'fr'),
    @("Canonical('chi')", 'zh'), @("Canonical('haw')", 'haw'), @("Canonical('xx')", ''),
    @("Canonical('')", ''), @('Canonical(null)', ''),
    @('Tags(de)', 'de,deu,ger'), @('Tags(zh)', 'chi,zh,zho'),
    @("Matches('deu', de)", 'True'), @("Matches('DEU', de)", 'True'), @("Matches('ger', de)", 'True'),
    @("Matches('de', de)", 'True'), @("Matches('de-DE', de)", 'True'), @("Matches('de_AT', de)", 'True'),
    @("Matches('eng', de)", 'False'), @("Matches('und', de)", 'False'), @("Matches('dut', de)", 'False'),
    @("Matches('', de)", 'False'), @('Matches(null, de)', 'False'),
    @("Unstated('und')", 'True'), @("Unstated('UND')", 'True'), @("Unstated('')", 'True'),
    @("Unstated('  ')", 'True'), @('Unstated(null)', 'True'), @("Unstated('deu')", 'False'), @("Unstated('mul')", 'False'),
    @('Name(de, de)', 'Deutsch'), @('Name(de, en)', 'German'), @('All(en) has de once', '1'))
$got = @(Invoke-Sta 'rules' 1 $false)
$seen = [System.Collections.Generic.Dictionary[string, string]]::new([StringComparer]::Ordinal)
foreach ($g in $got) { $seen[$g.What] = $g.Got }
foreach ($pair in $expect) {
    $value = if ($seen.ContainsKey($pair[0])) { $seen[$pair[0]] } else { '<missing>' }
    $ok = $value -ceq $pair[1]
    if (-not $ok) { $fail++ }
    '  {0,-26} {1,-12}{2}' -f $pair[0], $value, $(if ($ok) { '' } else { '!! want ' + $pair[1] })
}
if ($got.Count -ne $expect.Count) { '  !! {0} answers for {1} expectations' -f $got.Count, $expect.Count; $fail++ }
''

# ------------------------------------------------------------------ 2. the grouping
'--- 2. the grouping, through Run with an injected fetch ---'
# id -> rank; an id not listed must not appear at all. H is a virtual entry and appears nowhere.
$runs = [ordered]@{
    'de/9' = @{ Ranks = @{ B = 0; C = 1; D = 1; E = 2 }; Placeholders = 0; FirstGroup = 'No German audio track (1)' }
    'en/9' = @{ Ranks = @{ A = 0; F = 0; D = 1; E = 2 }; Placeholders = 0; FirstGroup = 'No English audio track (2)' }
    'de/2' = @{ Ranks = @{ B = 0 }; Placeholders = 2; FirstGroup = 'No German audio track (1)' }
}
$syn = @(Invoke-Sta 'synthetic' 1 $false)
foreach ($run in $runs.Keys) {
    $mine = @($syn | Where-Object Run -eq $run)
    $real = @($mine | Where-Object { -not $_.Placeholder })
    $want = $runs[$run]
    $bad = @()
    foreach ($id in $want.Ranks.Keys) {
        $row = @($real | Where-Object Id -eq $id)
        if ($row.Count -ne 1) { $bad += "$id appears $($row.Count)x" }
        elseif ($row[0].Rank -ne $want.Ranks[$id]) { $bad += "$id rank $($row[0].Rank), want $($want.Ranks[$id])" }
    }
    foreach ($row in $real) { if (-not $want.Ranks.ContainsKey($row.Id)) { $bad += "$($row.Id) should not appear (rank $($row.Rank))" } }
    $ph = @($mine | Where-Object Placeholder).Count
    if ($ph -ne $want.Placeholders) { $bad += "$ph placeholder(s), want $($want.Placeholders)" }
    $first = @($mine | Where-Object Rank -eq 0 | Select-Object -First 1)
    $firstGroup = if ($first.Count -gt 0) { $first[0].Group } else { '<none>' }
    if ($firstGroup -cne $want.FirstGroup) { $bad += "first heading '$firstGroup', want '$($want.FirstGroup)'" }
    if ($bad.Count -gt 0) { $fail++ }
    '  {0,-5} {1} row(s), {2} placeholder(s), "{3}"   {4}' -f $run, $real.Count, $ph, $firstGroup, $(if ($bad.Count -eq 0) { 'OK' } else { '!! ' + ($bad -join '; ') })
}
if ($syn.Count -eq 0) { '  !! the synthetic runs returned nothing'; $fail++ }
''

# ------------------------------------------------------------------ 3. the stages
'--- 3. stage 1 without the button against stage 3 (HTTP), language de ---'
$s1 = @(Invoke-Sta 'live' 1 $false)[-1]
if ($s1.NotMeasured) {
    '  stage 1: measured nothing, 0 rows bound - "{0}"' -f $s1.NotMeasured
    if (@($s1.Rows).Count -ne 0) { '  !! and yet {0} rows came back' -f @($s1.Rows).Count; $fail++ }
    '  (the plugin does not send AudioStreams yet, so there is nothing to compare stage 3 with)'
} else {
    '  stage 1: {0} rows from the plugin route{1}' -f @($s1.Rows).Count, $(if ($s1.Fallbacks) { ' - fallbacks: ' + $s1.Fallbacks } else { '' })
}

$watch = [System.Diagnostics.Stopwatch]::StartNew()
$s3 = @(Invoke-Sta 'live' 3 $true)[-1]
$watch.Stop()
$rows3 = @($s3.Rows)
'  stage 3: {0} rows in {1:N0} s - no track in de {2}, language not stated {3}, no audio track {4}' -f $rows3.Count, $watch.Elapsed.TotalSeconds,
    @($rows3 | Where-Object Rank -eq 0).Count, @($rows3 | Where-Object Rank -eq 1).Count, @($rows3 | Where-Object Rank -eq 2).Count
if ($s3.NotMeasured -or $rows3.Count -eq 0) { '  !! stage 3 did not answer: {0}' -f $s3.NotMeasured; $fail++ }

if (-not $s1.NotMeasured) {
    $by3 = @{}
    foreach ($r in $rows3) { $by3[$r.Id] = $r }
    $common = 0; $differ = 0; $only1 = 0
    foreach ($r in @($s1.Rows)) {
        if (-not $by3.ContainsKey($r.Id)) { $only1++; continue }
        $common++
        $o = $by3[$r.Id]
        if ($o.Rank -ne $r.Rank -or $o.Finding -cne $r.Finding) {
            $differ++
            if ($differ -le 5) { '  !! {0}: stage 1 [{1}] {2} against stage 3 [{3}] {4}' -f $r.Path, $r.Rank, $r.Finding, $o.Rank, $o.Finding }
        }
    }
    $by1 = @{}
    foreach ($r in @($s1.Rows)) { $by1[$r.Id] = $true }
    $only3 = @($rows3 | Where-Object { -not $by1.ContainsKey($_.Id) }).Count
    # Ids only in one stage are reported, not failed: the route reads raw and includes alternate
    # versions the object model hides on v12. The ids BOTH returned have to agree.
    '  by id: {0} in both, {1} differ; only stage 1 {2}, only stage 3 {3}   {4}' -f $common, $differ, $only1, $only3,
        $(if ($common -gt 0 -and $differ -eq 0) { 'OK' } else { '!!' })
    if ($common -eq 0 -or $differ -gt 0) { $fail++ }
}
''

# ------------------------------------------------------------------ 4. independent
# Stage 3 against a computation that shares no code with the scan: its own request, its own
# stream filter, its own reading of the rule. Section 2 proves the rule on made-up tracks; this
# proves the scan hands it the real ones - a stream filter or an adapter that dropped tracks
# would pass section 2 and fail here.
'--- 4. stage 3 against an independent computation over the same request ---'
$cfg = Get-Content (Join-Path $root 'jf-lint-config.csx') -Raw
$u = ([regex]::Match($cfg, 'ServerUrl\s*=\s*"([^"]+)"')).Groups[1].Value.TrimEnd('/')
$k = ([regex]::Match($cfg, 'ApiKey\s*=\s*"([^"]+)"')).Groups[1].Value
$h = @{ Authorization = 'MediaBrowser Token="' + $k + '"' }
$resp = (Invoke-WebRequest -UseBasicParsing -Headers $h -Uri ($u + '/Items?Recursive=true&IncludeItemTypes=Movie,Episode' +
        '&Fields=Path,MediaStreams,SeriesName&EnableImages=false&Limit=200000&collapseBoxSetItems=false')).Content | ConvertFrom-Json -AsHashtable
$wanted = @('de', 'deu', 'ger')
$expected = @{}
foreach ($it in @($resp.Items)) {
    if (-not $it.ContainsKey('Path') -or [string]::IsNullOrEmpty($it.Path)) { continue }
    $streams = if ($it.ContainsKey('MediaStreams') -and $it.MediaStreams) { @($it.MediaStreams) } else { @() }
    $audio = @($streams | Where-Object { $_['Type'] -eq 'Audio' })
    $tags = @($audio | ForEach-Object { if ($_.ContainsKey('Language') -and $_['Language']) { ([string]$_['Language']).Trim() } else { '' } })
    $bare = @($tags | ForEach-Object { ($_ -split '[-_]')[0].ToLowerInvariant() })
    if ($audio.Count -eq 0) { $expected[$it.Id] = 2 }
    elseif (@($bare | Where-Object { $_ -in $wanted }).Count -gt 0) { continue }
    elseif (@($bare | Where-Object { $_ -eq '' -or $_ -eq 'und' }).Count -gt 0) { $expected[$it.Id] = 1 }
    else { $expected[$it.Id] = 0 }
}
$total = @($resp.Items).Count
if ($total -ne $resp.TotalRecordCount) { '  !! {0} items against TotalRecordCount {1}' -f $total, $resp.TotalRecordCount; $fail++ }
$got3 = @{}
foreach ($r in $rows3) { $got3[$r.Id] = $r.Rank }
$missing = @($expected.Keys | Where-Object { -not $got3.ContainsKey($_) })
$extra = @($got3.Keys | Where-Object { -not $expected.ContainsKey($_) })
$rankDiff = @($expected.Keys | Where-Object { $got3.ContainsKey($_) -and $got3[$_] -ne $expected[$_] })
'  independent: {0} items, {1} findings (0: {2}, 1: {3}, 2: {4})' -f $total, $expected.Count,
    @($expected.Values | Where-Object { $_ -eq 0 }).Count, @($expected.Values | Where-Object { $_ -eq 1 }).Count, @($expected.Values | Where-Object { $_ -eq 2 }).Count
'  against stage 3: missing {0}, extra {1}, other group {2}   {3}' -f $missing.Count, $extra.Count, $rankDiff.Count,
    $(if ($expected.Count -gt 0 -and $missing.Count + $extra.Count + $rankDiff.Count -eq 0) { 'OK' } else { '!!' })
foreach ($id in @($missing + $extra + $rankDiff | Select-Object -First 5)) { '    !! {0}: expected {1}, stage 3 {2}' -f $id, $expected[$id], $got3[$id] }
if ($expected.Count -eq 0 -or $missing.Count + $extra.Count + $rankDiff.Count -gt 0) { $fail++ }
''
'--- examples from stage 3 ---'
foreach ($rank in 0, 1, 2) {
    $rows3 | Where-Object Rank -eq $rank | Select-Object -First 3 | ForEach-Object { '  [{0}] {1}  <- {2}' -f $rank, $_.Finding, (Split-Path $_.Path -Leaf) }
}
''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
