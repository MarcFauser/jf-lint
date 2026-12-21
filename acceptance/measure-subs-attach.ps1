#Requires -Version 7.0
<#
    Independent measurement of what a subtitle scan "like Jellyfin 12.1" would report.
    Own walk (Get-ChildItem), own video matching, own VobSub pairing - only the roots come from
    jf-lint's config. Read-only.

    -OutJson writes the two lists the scan must agree with, as full paths: the subtitles no
    video takes (unattached) and the .idx files whose name and header disagree (language).
    probe-subs-video.ps1 uses it, so the probe compares two implementations instead of a list
    of names that goes stale with every fix in the library.
#>
param([string]$OutJson)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
Add-Type -Path $dll
$session = [JfLint.Session]::Open('en')
$roots = @(foreach ($m in $session.User.GetPathMappings())
{
    if ([string]::IsNullOrEmpty($m.LocalPath)) { continue }
    foreach ($b in @($session.Config.MediaFolders))
    {
        if ([string]::IsNullOrWhiteSpace($b)) { continue }
        $p = Join-Path $m.LocalPath $b
        if (Test-Path -LiteralPath $p -PathType Container) { $p }
    }
})
"roots: $($roots.Count)"

$sw = [System.Diagnostics.Stopwatch]::StartNew()
$all = $roots | ForEach-Object -ThrottleLimit 8 -Parallel {
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Get-ChildItem -LiteralPath $_ -Recurse -File -ErrorAction SilentlyContinue |
        ForEach-Object { [pscustomobject]@{ Dir = $_.DirectoryName; Name = $_.Name; Ext = $_.Extension.ToLowerInvariant(); Full = $_.FullName } }
}
'walked {0:N0} files in {1:N0} s' -f @($all).Count, $sw.Elapsed.TotalSeconds

$videoExt = @('.mkv','.mp4','.avi','.m4v','.ts','.m2ts','.mts','.mov','.wmv','.webm','.mpg','.mpeg','.iso')
$jfSubExt = @('.ass','.mks','.sami','.smi','.srt','.ssa','.sub','.sup','.vtt','.idx')   # NamingOptions v12.1 + .idx
$subFolders = @('subs','subtitles','untertitel')

# language map, same idea as the scan
$map = @{}
foreach ($ci in [System.Globalization.CultureInfo]::GetCultures([System.Globalization.CultureTypes]::NeutralCultures))
{
    $two = $ci.TwoLetterISOLanguageName
    if (-not $two -or $two.Length -ne 2) { continue }
    $map[$two] = $two
    if ($ci.ThreeLetterISOLanguageName) { $map[$ci.ThreeLetterISOLanguageName] = $two }
    if ($ci.EnglishName) { $map[$ci.EnglishName] = $two }
}
foreach ($pair in 'ger=de','fre=fr','dut=nl','chi=zh','cze=cs','gre=el','ice=is','mac=mk','may=ms','rum=ro','slo=sk','alb=sq','arm=hy','baq=eu','bur=my','geo=ka','per=fa','tib=bo','wel=cy','deutsch=de')
{
    $t = $pair.Split('='); $map[$t[0]] = $t[1]
}

function Get-NameLanguage([string]$remainder)
{
    # Jellyfin ExternalPathParser.ParseFile, v12.1 lines 68-135, over the part after the video name
    $lang = $null; $langTwo = $null
    $parts = $remainder.Split('.')
    for ($i = $parts.Count - 1; $i -ge 1; $i--)
    {
        $p = $parts[$i]
        if ($p.IndexOf('default', [StringComparison]::OrdinalIgnoreCase) -ge 0) { continue }
        if ($p.IndexOf('foreign', [StringComparison]::OrdinalIgnoreCase) -ge 0 -or $p.IndexOf('forced', [StringComparison]::OrdinalIgnoreCase) -ge 0) { continue }
        $two = $map[$p]
        if ($two -and $null -eq $lang) { $lang = $p; $langTwo = $two; continue }
        if ($two -and $langTwo -eq 'hi') { $lang = $p; $langTwo = $two; continue }
        # cc / hi / sdh flags and titles: nothing to record here
    }
    return $lang
}

function Get-Header([string]$path)
{
    try
    {
        $n = 0
        foreach ($line in [System.IO.File]::ReadLines($path))
        {
            if (++$n -gt 80) { break }
            $m = [regex]::Match($line, '^\s*id:\s*([A-Za-z]{2,3})\b')
            if ($m.Success) { return $m.Groups[1].Value }
        }
    }
    catch [System.IO.IOException] { } catch [System.UnauthorizedAccessException] { }
    return $null
}

$stats = [ordered]@{ subs = 0; inSubFolder = 0; noVideoFolder = 0; subPaired = 0; idxNoSub = 0; noVideoMatch = 0; attached = 0; attachedIdx = 0; langOk = 0; langMissing = 0; langMismatch = 0; noHeader = 0; multiMatch = 0; deutschPart = 0 }
$lists = @{ noVideoFolder = [System.Collections.Generic.List[string]]::new(); idxNoSub = [System.Collections.Generic.List[string]]::new(); noVideoMatch = [System.Collections.Generic.List[string]]::new(); langMissing = [System.Collections.Generic.List[string]]::new(); langMismatch = [System.Collections.Generic.List[string]]::new(); multiMatch = [System.Collections.Generic.List[string]]::new(); unattached = [System.Collections.Generic.List[string]]::new(); language = [System.Collections.Generic.List[string]]::new() }
$extCount = @{}

foreach ($g in ($all | Group-Object Dir))
{
    $files = @($g.Group)
    $subsHere = @($files | Where-Object { $jfSubExt -contains $_.Ext })
    foreach ($f in @($files | Where-Object { $_.Ext -in '.ssf','.mks','.sami' })) { $extCount[$f.Ext] = 1 + [int]$extCount[$f.Ext] }
    if ($subsHere.Count -eq 0) { continue }
    $stats.subs += $subsHere.Count
    $leaf = Split-Path $g.Name -Leaf
    if ($subFolders -contains $leaf.ToLowerInvariant()) { $stats.inSubFolder += $subsHere.Count; continue }
    $videos = @($files | Where-Object { $videoExt -contains $_.Ext } | ForEach-Object { [System.IO.Path]::GetFileNameWithoutExtension($_.Name) })
    if ($videos.Count -eq 0)
    {
        # counted, and then run through the same pairing and matching: every file here ends
        # up unattached (no video to match), exactly as in the scan
        $stats.noVideoFolder += $subsHere.Count
        $lists.noVideoFolder.Add($g.Name + '  (' + $subsHere.Count + ')')
    }
    $idxKeys = @($subsHere | Where-Object Ext -eq '.idx' | ForEach-Object { [System.IO.Path]::GetFileNameWithoutExtension($_.Name) })
    $subKeys = @($subsHere | Where-Object Ext -eq '.sub' | ForEach-Object { [System.IO.Path]::GetFileNameWithoutExtension($_.Name) })
    foreach ($s in $subsHere)
    {
        $base = [System.IO.Path]::GetFileNameWithoutExtension($s.Name)
        if ($s.Ext -eq '.sub' -and ($idxKeys -ccontains $base)) { $stats.subPaired++; continue }
        if ($s.Ext -eq '.idx' -and -not ($subKeys -ccontains $base)) { $stats.idxNoSub++; $lists.idxNoSub.Add($s.Full); $lists.unattached.Add($s.Full); continue }
        $match = @($videos | Where-Object {
            $base.Length -ge $_.Length -and $base.StartsWith($_, [StringComparison]::OrdinalIgnoreCase) -and ($base.Length -eq $_.Length -or $base[$_.Length] -eq '.')
        } | Sort-Object Length -Descending)
        if ($match.Count -eq 0) { $stats.noVideoMatch++; $lists.noVideoMatch.Add($s.Full); $lists.unattached.Add($s.Full); continue }
        $stats.attached++
        if ($match.Count -gt 1) { $stats.multiMatch++; $lists.multiMatch.Add($s.Full + '  <- ' + ($match -join ' | ')) }
        $remainder = $base.Substring($match[0].Length)
        if (@($remainder.Split('.') | Where-Object { $_ -eq 'deutsch' }).Count -gt 0) { $stats.deutschPart++ }
        if ($s.Ext -ne '.idx') { continue }
        $stats.attachedIdx++
        $h = Get-Header $s.Full
        if (-not $h -or -not $map.ContainsKey($h)) { $stats.noHeader++; continue }
        $n = Get-NameLanguage $remainder
        # a multi-track index names its languages itself; no single one belongs in the name
        $multi = @([System.IO.File]::ReadLines($s.Full) | Where-Object { $_ -match '^\s*id:\s*[A-Za-z]{2,3}\b' }).Count -gt 1
        if ($multi) { $stats.langOk++ }
        elseif (-not $n) { $stats.langMissing++; $lists.langMissing.Add($s.Full + '  [header ' + $h + ']'); $lists.language.Add($s.Full) }
        elseif ($map[$n] -ne $map[$h]) { $stats.langMismatch++; $lists.langMismatch.Add($s.Full + '  [header ' + $h + ', name ' + $n + ']'); $lists.language.Add($s.Full) }
        else { $stats.langOk++ }
    }
}

''
$stats.GetEnumerator() | ForEach-Object { '{0,-14} {1,6}' -f $_.Key, $_.Value }
'extensions Jellyfin does not / the scan does not know: ' + (($extCount.GetEnumerator() | ForEach-Object { $_.Key + '=' + $_.Value }) -join ', ')
foreach ($k in 'idxNoSub','noVideoMatch','langMissing','langMismatch','multiMatch','noVideoFolder')
{
    ''
    "--- $k ($($lists[$k].Count))"
    $lists[$k] | Sort-Object | Select-Object -First 40
}

if ($OutJson)
{
    $doc = [ordered]@{ unattached = @($lists.unattached | Sort-Object); language = @($lists.language | Sort-Object); filesWalked = @($all).Count }
    [System.IO.File]::WriteAllText($OutJson, (ConvertTo-Json -InputObject $doc -Depth 3), [System.Text.UTF8Encoding]::new($false))
}
