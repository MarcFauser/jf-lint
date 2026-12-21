#Requires -Version 7.0
<#
    "Audio language" (5.0.0 / 2026-09-28): movies and episodes without an audio track in the
    language picked in the tab.

    Five checks, each able to fail on its own:
      1. the language rules - which setting names which language, which track tags count for it,
         which say nothing - against fixed vectors;
      2. the grouping, through the shipped Run with a made-up fetch injected as the cache, so
         every case is one whose answer is known: a match anywhere keeps a file out, no track at
         all puts it in the FIRST group (6.2.1) - with its own sentence for a file that has no
         stream of any kind - other languages only in the second, an unnamed or "und" track in
         the last, a virtual entry nowhere; all three headings in the order they are shown; for
         two languages, once with two groups left empty, and with a fetch the server already
         filtered, which may be regrouped under its own language only (5.1.0);
      3. the live stages: stage 1 without the button must either answer from the plugin or say
         why it did not - never bind a zero - and where it answers, it must agree with stage 3
         (HTTP) on every item both returned, by id;
      4. stage 3 against an independent computation over the same request;
      5. the plugin's language filter (AudioStreamsDB?withoutLanguage, JFLint 12.41) against the
         rule over the whole library - the one part of the rule that lives twice.

    Read-only: queries only, no writes. Sections 3 and 4 fetch every track over HTTP, about two
    and a half minutes each.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'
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

    if ($mode -eq 'rules')
    {
        $tags = $L::Tags('de')
        $matchTag = $L.GetMethod('Matches', $hidden)
        $unstated = $L.GetMethod('Unstated', $hidden)
        foreach ($c in 'de', 'DE', ' de ', 'deu', 'ger', 'fre', 'chi', 'haw', 'xx', '')
        {
            [pscustomobject]@{ What = "Canonical('$c')"; Got = [string]($L::Canonical($c) ?? '') }
        }
        [pscustomobject]@{ What = 'Canonical(null)'; Got = [string]($L::Canonical($null) ?? '') }
        [pscustomobject]@{ What = 'Tags(de)'; Got = (@($tags) | Sort-Object) -join ',' }
        [pscustomobject]@{ What = 'Tags(zh)'; Got = (@($L::Tags('zh')) | Sort-Object) -join ',' }
        foreach ($c in 'deu', 'DEU', 'ger', 'de', 'de-DE', 'de_AT', 'eng', 'und', 'dut', '')
        {
            [pscustomobject]@{ What = "Matches('$c', de)"; Got = [string]$matchTag.Invoke($null, @($c, $tags)) }
        }
        [pscustomobject]@{ What = 'Matches(null, de)'; Got = [string]$matchTag.Invoke($null, @($null, $tags)) }
        foreach ($c in 'und', 'UND', '', '  ', 'deu', 'mul')
        {
            [pscustomobject]@{ What = "Unstated('$c')"; Got = [string]$unstated.Invoke($null, @(, $c)) }
        }
        [pscustomobject]@{ What = 'Unstated(null)'; Got = [string]$unstated.Invoke($null, @(, $null)) }
        [pscustomobject]@{ What = 'Name(de, de)'; Got = $L::Name('de', 'de') }
        [pscustomobject]@{ What = 'Name(de, en)'; Got = $L::Name('de', 'en') }
        [pscustomobject]@{ What = 'All(en) has de once'; Got = [string]@($L::All('en') | Where-Object Code -eq 'de').Count }
        return
    }

    $s = [JfLint.Session]::Open('en')

    if ($mode -eq 'synthetic')
    {
        $tTrack = $asm.GetType('JfLint.Scans.AudioTrack', $true)
        $tItem = $asm.GetType('JfLint.Scans.AudioItem', $true)
        $tFetch = $asm.GetType('JfLint.Scans.AudioFetch', $true)
        function New-List($type) { , [Activator]::CreateInstance([System.Collections.Generic.List`1].MakeGenericType($type)) }
        function New-AudioItem([string]$id, [string]$path, [int]$streams, [object[]]$langs)
        {
            $tracks = New-List $tTrack
            for ($i = 0; $i -lt $langs.Count; $i++)
            {
                $tracks.Add([Activator]::CreateInstance($tTrack, [object[]]@($i, $langs[$i], 'ac3', $null, '5.1', 6)))
            }
            # The concatenation in brackets: the comma binds tighter than "+" (powershell-traps, 15).
            [Activator]::CreateInstance($tItem, [object[]]@($id, ('Label ' + $id), $path, $streams, $tracks))
        }
        # path, stream count, track languages. E has a video stream and no audio; N has no stream
        # at all, which is a file Jellyfin never read - same group, different sentence.
        $cases = [ordered]@{
            A = @('/x/a.mkv', 2, @('deu'))
            B = @('/x/b.mkv', 3, @('eng', 'jpn'))
            C = @('/x/c.mkv', 3, @('eng', 'und'))
            D = @('/x/d.mkv', 2, @(, $null))
            E = @('/x/e.mkv', 1, @())
            F = @('/x/f.mkv', 2, @('de'))
            G = @('/x/g.mkv', 3, @('ger', 'eng'))
            H = @('', 0, @('eng'))
            I = @('/x/i.mkv', 3, @('eng', 'de-DE'))
            N = @('/x/n.mkv', 0, @())
        }
        # $filteredFor is the language the made-up fetch claims the SERVER already filtered for,
        # or '' for a fetch holding every file.
        function Invoke-Regroup([string]$runName, [string]$language, [string[]]$ids, [string]$filteredFor)
        {
            $items = New-List $tItem
            foreach ($id in $ids) { $items.Add((New-AudioItem $id $cases[$id][0] $cases[$id][1] ([object[]]$cases[$id][2]))) }
            $filter = if ($filteredFor) { $filteredFor } else { $null }
            $fetch = [Activator]::CreateInstance($tFetch, [object[]]@($items, [System.Collections.Generic.List[JfLint.ScanFallback]]::new(), $filter))
            $cache = [JfLint.Scans.AudioTrackCache]::new()
            $cache.GetType().GetProperty('Last', [System.Reflection.BindingFlags]'NonPublic,Instance').SetValue($cache, $fetch)
            # FirstStage 2 and no button: should the cache NOT be used, the fresh fetch cannot reach
            # the plugin or HTTP and ends in "not measured" - which is what the filtered case wants.
            $o = [JfLint.ScanOptions]@{ AudioLanguage = $language; AudioCache = $cache; RegroupOnly = $true; FirstStage = 2 }
            $st = [JfLint.ScanState]::new()
            $got = @($s.Run('audiolang', $st, $o))
            foreach ($r in $got)
            {
                [pscustomobject]@{ Run = $runName; Id = $r.ItemId; Rank = $r.Rank; Placeholder = $r.IsPlaceholder; Group = $r.Group; Finding = $r.Finding; NotMeasured = $false }
            }
            if ($st.NotMeasured) { [pscustomobject]@{ Run = $runName; Id = ''; Rank = -1; Placeholder = $false; Group = ''; Finding = ''; NotMeasured = $true } }
        }
        $all = [string[]]@($cases.Keys)
        Invoke-Regroup 'de/10' 'de' $all ''
        Invoke-Regroup 'en/10' 'en' $all ''
        Invoke-Regroup 'de/2' 'de' ([string[]]@('A', 'B')) ''
        Invoke-Regroup 'de/filtered de' 'de' ([string[]]@('A', 'B')) 'de'
        Invoke-Regroup 'en/filtered de' 'en' ([string[]]@('A', 'B')) 'de'
        # The two sentences of the last group, carried in the Id and Finding slots of one row.
        [pscustomobject]@{ Run = 'texts'; Id = $s.Lang.T('TabAudioLangNoTracks'); Rank = 0; Placeholder = $false; Group = ''; Finding = $s.Lang.T('TabAudioLangNoStreams'); NotMeasured = $false }
        return
    }

    if ($mode -eq 'unknown')
    {
        # A language this tool knows and the server's list does not (ISO 639-3 only), without the
        # button: the tab must say the plugin does not know it, not that it sends no tracks.
        $st = [JfLint.ScanState]::new()
        $o = [JfLint.ScanOptions]@{ AudioLanguage = 'agq'; AudioCache = [JfLint.Scans.AudioTrackCache]::new() }
        $rows = @($s.Run('audiolang', $st, $o) | Where-Object { -not $_.IsPlaceholder })
        return [pscustomobject]@{
            Known = [string]([JfLint.Scans.AudioLanguages]::Canonical('agq') ?? '')
            Rows = $rows.Count
            NotMeasured = if ($st.NotMeasured) { $st.NotMeasured.English } else { $null }
            Want = $s.Lang.InEnglish.T('TabAudioLangPluginUnknown')
        }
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

function Invoke-Sta($mode, $stage, $viaButton)
{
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
foreach ($pair in $expect)
{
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
# The two "filtered" runs hand over a fetch the server already filtered for German: under German
# it is regrouped (A has a German track, so the plugin should not have sent it - it is logged and
# left out), under English it must NOT be - it lacks every file with a German track - and with
# neither plugin nor HTTP in reach the run ends in "not measured".
# Ranks since 6.2.1: 0 no audio track, 1 other languages only, 2 a track that names none.
# Headings are all three in the order the rows come back, which is the order on screen - the
# order is the point of 6.2.1, so it is checked as an order and not only through rank numbers.
$runs = [ordered]@{
    'de/10' = @{ Ranks = @{ E = 0; N = 0; B = 1; C = 2; D = 2 }; Placeholders = 0; NotMeasured = $false
                 Headings = @('No audio track (2)', 'No German audio track (1)', 'Language not stated (2)')
    }
    'en/10' = @{ Ranks = @{ E = 0; N = 0; A = 1; F = 1; D = 2 }; Placeholders = 0; NotMeasured = $false
                 Headings = @('No audio track (2)', 'No English audio track (2)', 'Language not stated (1)')
    }
    'de/2' = @{ Ranks = @{ B = 1 }; Placeholders = 2; NotMeasured = $false
                Headings = @('No audio track (0)', 'No German audio track (1)', 'Language not stated (0)')
    }
    'de/filtered de' = @{ Ranks = @{ B = 1 }; Placeholders = 2; NotMeasured = $false
                          Headings = @('No audio track (0)', 'No German audio track (1)', 'Language not stated (0)')
    }
    'en/filtered de' = @{ Ranks = @{}; Placeholders = 0; NotMeasured = $true; Headings = @() }
}
$syn = @(Invoke-Sta 'synthetic' 1 $false)
foreach ($run in $runs.Keys)
{
    $all = @($syn | Where-Object Run -eq $run)
    $mine = @($all | Where-Object { -not $_.NotMeasured })
    $real = @($mine | Where-Object { -not $_.Placeholder })
    $want = $runs[$run]
    $bad = @()
    $skipped = @($all | Where-Object NotMeasured).Count -gt 0
    if ($skipped -ne $want.NotMeasured) { $bad += "not measured: $skipped, want $($want.NotMeasured)" }
    foreach ($id in $want.Ranks.Keys)
    {
        $row = @($real | Where-Object Id -eq $id)
        if ($row.Count -ne 1) { $bad += "$id appears $($row.Count)x" }
        elseif ($row[0].Rank -ne $want.Ranks[$id]) { $bad += "$id rank $($row[0].Rank), want $($want.Ranks[$id])" }
    }
    foreach ($row in $real) { if (-not $want.Ranks.ContainsKey($row.Id)) { $bad += "$($row.Id) should not appear (rank $($row.Rank))" } }
    $ph = @($mine | Where-Object Placeholder).Count
    if ($ph -ne $want.Placeholders) { $bad += "$ph placeholder(s), want $($want.Placeholders)" }
    # The headings in the order the rows come back; a heading repeats on every row of its group.
    $headings = [System.Collections.Generic.List[string]]::new()
    foreach ($row in $mine) { if ($headings.Count -eq 0 -or $headings[$headings.Count - 1] -cne $row.Group) { $headings.Add($row.Group) } }
    $shown = ($headings -join ' | ')
    $wantShown = ($want.Headings -join ' | ')
    if ($shown -cne $wantShown) { $bad += "headings '$shown', want '$wantShown'" }
    if ($bad.Count -gt 0) { $fail++ }
    '  {0,-15} {1} row(s), {2} placeholder(s), "{3}"{4}   {5}' -f $run, $real.Count, $ph, $shown, $(if ($skipped) { ', not measured' } else { '' }),
        $(if ($bad.Count -eq 0) { 'OK' } else { '!! ' + ($bad -join '; ') })
}
# The no-audio group says which of its two things a file is: E was read and has no audio, N was never read.
$texts = @($syn | Where-Object Run -eq 'texts')[0]
$e = @($syn | Where-Object { $_.Run -eq 'de/10' -and $_.Id -eq 'E' })
$n = @($syn | Where-Object { $_.Run -eq 'de/10' -and $_.Id -eq 'N' })
$textsOk = $e.Count -eq 1 -and $n.Count -eq 1 -and $e[0].Finding -ceq $texts.Id -and $n[0].Finding -ceq $texts.Finding -and $texts.Id -cne $texts.Finding
if (-not $textsOk) { $fail++ }
'  no-audio group: read, no audio "{0}"; never read "{1}"   {2}' -f $(if ($e) { $e[0].Finding } else { '<none>' }), $(if ($n) { $n[0].Finding } else { '<none>' }), $(if ($textsOk) { 'OK' } else { '!!' })
if ($syn.Count -eq 0) { '  !! the synthetic runs returned nothing'; $fail++ }
''

# ------------------------------------------------------------------ 3. the stages
'--- 3. stage 1 without the button against stage 3 (HTTP), language de ---'
$s1 = @(Invoke-Sta 'live' 1 $false)[-1]
if ($s1.NotMeasured)
{
    '  stage 1: measured nothing, 0 rows bound - "{0}"' -f $s1.NotMeasured
    if (@($s1.Rows).Count -ne 0) { '  !! and yet {0} rows came back' -f @($s1.Rows).Count; $fail++ }
    '  (the plugin on this server has no usable AudioStreamsDB, so there is nothing to compare stage 3 with)'
}
else
{
    '  stage 1: {0} rows from the plugin route{1}' -f @($s1.Rows).Count, $(if ($s1.Fallbacks) { ' - fallbacks: ' + $s1.Fallbacks } else { '' })
}

$watch = [System.Diagnostics.Stopwatch]::StartNew()
$s3 = @(Invoke-Sta 'live' 3 $true)[-1]
$watch.Stop()
$rows3 = @($s3.Rows)
'  stage 3: {0} rows in {1:N0} s - no audio track {2}, no track in de {3}, language not stated {4}' -f $rows3.Count, $watch.Elapsed.TotalSeconds,
    @($rows3 | Where-Object Rank -eq 0).Count, @($rows3 | Where-Object Rank -eq 1).Count, @($rows3 | Where-Object Rank -eq 2).Count
if ($s3.NotMeasured -or $rows3.Count -eq 0) { '  !! stage 3 did not answer: {0}' -f $s3.NotMeasured; $fail++ }

if (-not $s1.NotMeasured)
{
    $by3 = @{}
    foreach ($r in $rows3) { $by3[$r.Id] = $r }
    $common = 0; $differ = 0; $only1 = 0
    foreach ($r in @($s1.Rows))
    {
        if (-not $by3.ContainsKey($r.Id)) { $only1++; continue }
        $common++
        $o = $by3[$r.Id]
        if ($o.Rank -ne $r.Rank -or $o.Finding -cne $r.Finding)
        {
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
foreach ($it in @($resp.Items))
{
    if (-not $it.ContainsKey('Path') -or [string]::IsNullOrEmpty($it.Path)) { continue }
    $streams = if ($it.ContainsKey('MediaStreams') -and $it.MediaStreams) { @($it.MediaStreams) } else { @() }
    $audio = @($streams | Where-Object { $_['Type'] -eq 'Audio' })
    $tags = @($audio | ForEach-Object { if ($_.ContainsKey('Language') -and $_['Language']) { ([string]$_['Language']).Trim() } else { '' } })
    $bare = @($tags | ForEach-Object { ($_ -split '[-_]')[0].ToLowerInvariant() })
    # 0 no audio track, 1 other languages only, 2 a track that names none (6.2.1).
    if ($audio.Count -eq 0) { $expected[$it.Id] = 0 }
    elseif (@($bare | Where-Object { $_ -in $wanted }).Count -gt 0) { continue }
    elseif (@($bare | Where-Object { $_ -eq '' -or $_ -eq 'und' }).Count -gt 0) { $expected[$it.Id] = 2 }
    else { $expected[$it.Id] = 1 }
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

# ------------------------------------------------------------------ 5. the plugin's filter
# The one part of the rule that lives twice: the plugin leaves out, on the server, the files with a
# track in the language, and this tool decides the same thing for the HTTP stage. Checked over the
# whole library: the route unfiltered, the rule applied here, against the route filtered - for two
# languages, the English name as a third spelling, and an unknown language, which must be refused
# rather than answered with an empty list ("every file has a track in it").
'--- 5. AudioStreamsDB?withoutLanguage against the rule, over the whole library ---'
function Get-Route([string]$query)
{
    try { return @{ Status = 200; Rows = @((Invoke-WebRequest -UseBasicParsing -Headers $h -Uri ($u + '/JFLint/AudioStreamsDB' + $query)).Content | ConvertFrom-Json -AsHashtable) } }
    catch [Microsoft.PowerShell.Commands.HttpResponseException] { return @{ Status = [int]$_.Exception.Response.StatusCode; Rows = @() } }
}
$unfiltered = Get-Route ''
if ($unfiltered.Status -ne 200)
{
    '  AudioStreamsDB answers HTTP {0} - not on this server, section skipped' -f $unfiltered.Status
}
else
{
    $allRows = @($unfiltered.Rows)
    $never = @($allRows | Where-Object { $_['StreamCount'] -eq 0 }).Count
    '  unfiltered: {0} rows, {1} of them without any stream' -f $allRows.Count, $never
    foreach ($case in @(@('de', @('de', 'deu', 'ger')), @('en', @('en', 'eng')), @('German', @('de', 'deu', 'ger'))))
    {
        $keep = @{}
        foreach ($row in $allRows)
        {
            $hit = @(@($row['AudioStreams']) | Where-Object { $_ -and $_['Language'] -and (([string]$_['Language']).Trim() -split '[-_]')[0].ToLowerInvariant() -in $case[1] }).Count
            if ($hit -eq 0) { $keep[[string]$row['Id']] = $true }
        }
        $filtered = Get-Route ('?withoutLanguage=' + [uri]::EscapeDataString($case[0]))
        $got = @{}
        foreach ($row in @($filtered.Rows)) { $got[[string]$row['Id']] = $true }
        $onlyServer = @($got.Keys | Where-Object { -not $keep.ContainsKey($_) }).Count
        $onlyRule = @($keep.Keys | Where-Object { -not $got.ContainsKey($_) }).Count
        $ok = $filtered.Status -eq 200 -and $keep.Count -gt 0 -and $keep.Count -lt $allRows.Count -and $onlyServer + $onlyRule -eq 0
        if (-not $ok) { $fail++ }
        '  withoutLanguage={0,-7} HTTP {1}: server {2}, rule {3}; only server {4}, only rule {5}   {6}' -f $case[0], $filtered.Status, $got.Count, $keep.Count, $onlyServer, $onlyRule, $(if ($ok) { 'OK' } else { '!!' })
    }
    $unknown = Get-Route '?withoutLanguage=xx'
    $refused = $unknown.Status -eq 400
    if (-not $refused) { $fail++ }
    '  withoutLanguage=xx      HTTP {0}, refused   {1}' -f $unknown.Status, $(if ($refused) { 'OK' } else { '!!' })

    # And what the tab makes of such a refusal. agq (Aghem) is one of the 58 codes .NET knows and
    # Jellyfin's list does not - measured by the plugin session on 2026-09-29, agq answers 400.
    $agq = @(Invoke-Sta 'unknown' 1 $false)[-1]
    $said = $agq.Known -eq 'agq' -and $agq.Rows -eq 0 -and $agq.NotMeasured -ceq $agq.Want
    if (-not $said) { $fail++ }
    '  tab for agq, no button: known here "{0}", {1} rows, "{2}"   {3}' -f $agq.Known, $agq.Rows, $agq.NotMeasured, $(if ($said) { 'OK' } else { '!! want "' + $agq.Want + '"' })
}
''
'--- examples from stage 3 ---'
foreach ($rank in 0, 1, 2)
{
    $rows3 | Where-Object Rank -eq $rank | Select-Object -First 3 | ForEach-Object { '  [{0}] {1}  <- {2}' -f $rank, $_.Finding, (Split-Path $_.Path -Leaf) }
}
''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
