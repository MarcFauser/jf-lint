#Requires -Version 7.0
<#
.SYNOPSIS
    Dissolves a release that has one folder per episode into flat files.

.DESCRIPTION
    Scene releases often ship one folder per episode, each holding the video, the group's
    .nfo and a Subs folder. Jellyfin reads those folders as SEASONS and stacks everything
    onto season 1, so the files have to move up one level - and four things get lost on
    the way if nobody takes care of them: the episode title (it only exists in the folder
    name), the season number (the file often carries just Exx), the subtitles, and the
    scene .nfo (which Jellyfin reads and mis-identifies the item from).

    Naming follows the rules the user laid down, see the mediathek-flachmachen skill:
      - release tags stay untouched, only the missing parts are added
      - the episode token is replaced IN PLACE by SxxExx followed by the title
      - three digits (SxxExxx) only when THIS season has more than 99 episodes
      - case follows the file: an all-lowercase name gets s01e01, otherwise S01E01
      - a redundant season marker in the release name is dropped (…live.2.e05 -> …s02e05)

    Subtitle language is READ, never assumed: from the id: line of a VobSub .idx, or from
    a language tag already in the name. If neither says anything, the run is refused.

    Nothing is written before the whole plan validates. A plan that is only half valid
    must not be half executed. Empty folders are reported, not deleted - that is the
    user's call, and it has to happen BEFORE Jellyfin is notified.

.PARAMETER Path
    The release folder that contains one sub-folder per episode.

.PARAMETER Season
    Season number for these episodes. Defaults to the Sxx found in the folder name.

.PARAMETER SeasonMap
    Sends single episodes to a different season, as @{ 14 = '2x1'; 15 = '2x2' } - the key is
    the number the folder carries, the value is <season>x<episode> in the catalogue. Needed
    when a German release counts straight through (S01E01..S01E21) while the catalogue splits
    the same episodes into seasons. Without it that case is two operations - flatten first,
    renumber afterwards - which touches every affected file twice and leaves a state in
    between where any NFO written by the first pass claims a number the second pass removed.
    A key that matches no episode folder refuses the whole run; a typo there would otherwise
    look like a clean run that quietly left one episode behind.

.PARAMETER MultiPart
    Episode numbers that are ONE episode spread over several files - a two-parter the
    catalogue lists under a single number, as -MultiPart 6. Their folders must each carry a
    "Teil N" / "Part N", and every file a matching marker right behind the episode token
    ("...s02e06a"). The parts are then named "...-partN" with the marker LAST, which is what
    Jellyfin's stacking rule requires, and they end up as one entry with additional parts.

    Never guessed, because two videos on one episode number are far more often a mistake
    than a two-parter - that refusal stays exactly as sharp as it was.

    All parts must share one stack key character for character, so the title is decided once
    for the whole episode: if every part carries the same one it is used, and if they differ
    they are numbered and joined in part order - "Teil.1.Der.Wurm" plus
    "Teil.2.Brennendes.Inferno" becomes "1.Der.Wurm.-.2.Brennendes.Inferno" on both files, so
    the two halves stay readable as two. Nothing is composed that was not in the folder
    names; the provider lists such an episode the same way, as "(1) ... / (2) ...".

.PARAMETER Variants
    Episodes that exist TWICE - a broadcast version and an alternate cut, each in its own
    folder - as @{ 1 = 'CGI-Neu'; 17 = 'Extended-+2min' }. The key is the episode number,
    the value is the label for the ALTERNATE cut; the broadcast version is labelled
    "Sendefassung". Both keep their files and end up as

        …s19e01.Castrovalva.Teil.1-1080p-var-A-CGI-Neu.mkv
        …s19e01.Castrovalva.Teil.1-1080p-var-B-Sendefassung.mkv

    Jellyfin 12 merges files sharing S{season}E{episode} into one entry with a version
    picker, and the picker shows what is left after the common prefix of all siblings is
    removed - so everything before the -var- has to match character for character, and the
    label has to come last. That is why the folder's own marker ("ALTERNATiVE.VERSiON") is
    cut out of the title, and why "var-" carries a separator: with "var1-"/"var2-" the
    common prefix collapses to nothing and the picker shows the whole file name.

    Which folder holds the alternate cut is read from the marker in the FILE name
    (.alt/.alternative/.ext/.ex), not from the folder - releases spell the folder marker
    differently, the file marker is consistent. Exactly one of the two folders must carry
    it, or the run refuses rather than guess.

    A is the alternate cut on purpose: among files of equal resolution Jellyfin takes the
    alphabetically first as the primary version.

.PARAMETER Apply
    Actually move files. Without it the script only prints the plan.

.PARAMETER Undo
    Path to a journal written by an earlier -Apply run. Moves every file back to where
    it came from and verifies the sizes, then leaves the journal alone.

.EXAMPLE
    .\Flatten-EpisodeFolders.ps1 -Path '\\server\share\Show.S02.German...'
    .\Flatten-EpisodeFolders.ps1 -Path '...' -Apply
    .\Flatten-EpisodeFolders.ps1 -Path '...' -MultiPart 6 -Apply
    .\Flatten-EpisodeFolders.ps1 -Undo '.\tmp\flatten-Show.S02...-20260802-011530.json'

.NOTES
    Every -Apply run writes a journal of "from -> to" into tmp\ BEFORE the first file is
    touched, so a rename is always reversible. Demanded by the user on 2026-08-02.
#>
[CmdletBinding(DefaultParameterSetName = 'Flatten')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Flatten')]
    [string]$Path,

    [Parameter(ParameterSetName = 'Flatten')]
    [ValidateRange(0, 99)]
    [int]$Season = -1,

    [Parameter(ParameterSetName = 'Flatten')]
    [hashtable]$SeasonMap,

    [Parameter(ParameterSetName = 'Flatten')]
    [int[]]$MultiPart,

    [Parameter(ParameterSetName = 'Flatten')]
    [hashtable]$Variants,

    [Parameter(ParameterSetName = 'Flatten')]
    [switch]$Apply,

    [Parameter(Mandatory, ParameterSetName = 'Undo')]
    [string]$Undo
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Where a release name starts. The episode title is whatever sits between the episode
# token and the first of these - everything from here on is a tag and stays untouched.
$script:TagWords = @(
    'German', 'GERMAN', 'English', 'ENGLiSH', 'MULTi', 'DL', 'DUBBED', 'Dubbed',
    'UNCUT', 'Uncut', 'COMPLETE', 'Complete', 'AC3', 'AC3D', 'DD51', 'DTS', 'EAC3',
    '1080p', '720p', '2160p', '480p', 'WEB', 'WEBRip', 'BluRay', 'BDRip', 'DVDRip',
    'HDTV', 'x264', 'x265', 'H264', 'H265', 'HEVC', 'XViD', 'ANiME', 'AmazonHD'
)

$subtitleExtensions = @('.idx', '.sub', '.srt', '.ass', '.ssa', '.sup', '.vtt')

$script:JournalDir = Join-Path $PSScriptRoot 'tmp'

# ---------------------------------------------------------------- undo

if ($PSCmdlet.ParameterSetName -eq 'Undo')
{
    if (-not (Test-Path -LiteralPath $Undo -PathType Leaf)) { throw "journal not found: $Undo" }
    $entries = @(Get-Content -LiteralPath $Undo -Raw | ConvertFrom-Json)

    # Check the whole reversal before undoing anything - same rule as the forward run.
    $trouble = [System.Collections.Generic.List[string]]::new()
    foreach ($e in $entries)
    {
        if (-not (Test-Path -LiteralPath $e.To))   { $trouble.Add("gone, cannot move back: $(Split-Path $e.To -Leaf)") }
        elseif (Test-Path -LiteralPath $e.From)    { $trouble.Add("original path is occupied again: $($e.From)") }
    }
    if ($trouble.Count -gt 0)
    {
        Write-Host 'REFUSED - nothing was touched:' -ForegroundColor Red
        $trouble | ForEach-Object { "    $_" }
        exit 1
    }

    foreach ($e in $entries)
    {
        $parent = Split-Path $e.From -Parent
        if (-not (Test-Path -LiteralPath $parent)) { $null = New-Item -ItemType Directory -Path $parent }
        Move-Item -LiteralPath $e.To -Destination $e.From
        if ((Get-Item -LiteralPath $e.From).Length -ne $e.Size) { throw "size mismatch after undo: $($e.From)" }
    }
    Write-Host ("Undone: {0} file(s) moved back, every size verified." -f $entries.Count) -ForegroundColor Green
    return
}

# ---------------------------------------------------------------- helpers

function Get-SeasonFromName([string]$name)
{
    # Sxx anywhere in the release folder name, but not the SxxExx of a single episode.
    $m = [regex]::Match($name, '(?i)\bS(\d{2})\b(?!E\d)')
    if ($m.Success) { return [int]$m.Groups[1].Value }
    return -1
}

function Get-EpisodeTitle([string]$folderName, [int]$tokenEnd)
{
    # Everything between the episode token and the first release tag.
    $rest = $folderName.Substring($tokenEnd).Trim('.')
    $cut = $rest.Length
    foreach ($tag in $script:TagWords)
    {
        $i = $rest.IndexOf(".$tag.", [StringComparison]::Ordinal)
        if ($i -lt 0 -and $rest.StartsWith("$tag.", [StringComparison]::Ordinal)) { $i = 0 }
        if ($i -ge 0 -and $i -lt $cut) { $cut = $i }
    }
    return $rest.Substring(0, $cut).Trim('.')
}

# One episode spread over several FILES - a two-parter the catalogue lists under a single
# number. Jellyfin stacks those into one entry carrying "additional parts", but only when
# the files sit in ONE folder and differ solely by a trailing part marker. Measured against
# v12.1 on 2026-09-21: Emby.Naming's VideoFileStackingRules accept cd|dvd|part|pt|disc|disk
# plus a digit or a-d, and the marker must be the LAST thing before the extension - so
# "…-part1-1080p.mkv" does NOT stack while "…-1080p-part1.mkv" does. Everything in front of
# it is the stack key and has to match character for character across the parts.
#
# Opt-in through -MultiPart, never guessed. Two videos on one episode number are far more
# often a mistake than a two-parter, and that refusal is worth keeping sharp.
# A split episode arrives in one of two shapes, and which one decides where the part number
# has to be read from:
#
#   A  one folder per part, "…S02E06.Teil.1.Der.Wurm…" / "…Teil.2.Brennendes.Inferno…",
#      each holding a single video whose own marker is a bare letter ("…s02e06a")
#   B  ONE folder, several videos, the marker in the FILE name
#      ("tvr-royal-pains-s01e01-teil-1-720p.mkv")
#
# B is what a group produces when it splits a double-length pilot; A when it treats the
# halves as separate episodes that the catalogue happens to list under one number.
function Get-FolderPartNumber([string]$folderName)
{
    $m = [regex]::Match($folderName, '(?i)(?<![a-z])(?:Teil|Part|Pt)[. _-]*(\d+)(?![\d])')
    if ($m.Success) { return [int]$m.Groups[1].Value }
    return 0
}

# A release that ships an episode twice puts the two in SEPARATE folders, unlike a
# two-parter, which shares one. Both names carry the same episode number, so the marker is
# the only thing telling them apart - in the file name for the video and its companions, in
# the folder name for the title.
#
# The forms are not invented here, they are the ones actually present in the three Doctor
# Who releases this was built for: file ".alt" ".alternative" ".ext" ".ex", folder
# "ALTERNATiVE.VERSiON" and "EXTENDED" (the lower-case i is the scene's own spelling, and
# the match is case-insensitive anyway).
function Get-FileVariantMarker([string]$stem)
{
    # The separator in FRONT belongs to the match for the same reason as in the part marker:
    # cutting "alt" out of "…s19e01.alt-1080p" without it leaves a stray dot.
    $m = [regex]::Match($stem, '(?i)[. _-](alt|alternative|ext|ex)(?=[. _-]|$)')
    if ($m.Success) { return $m }
    return $null
}

# The folder marker has to leave the TITLE, or the two names differ before the -var- and
# Jellyfin shows the whole file name in the version picker instead of just the label.
# Anchored at the end because that is where it sits once the title has been cut out of the
# folder name; a marker anywhere else is not part of the title and needs no removing.
function Get-TitleWithoutVariant([string]$title)
{
    if ([string]::IsNullOrWhiteSpace($title)) { return $title }
    return ($title -replace '(?i)[. _-]*(ALTERNATIVE[. _-]*VERSION|EXTENDED[. _-]*VERSION|EXTENDED|ALTERNATIVE)[. _-]*$', '')
}

function Get-FilePartMarker([string]$stem)
{
    # The separator in FRONT is part of the match on purpose: cutting "teil-1" out of
    # "…s01e01-teil-1-720p" without it leaves "…s01e01--720p" with a doubled dash.
    $m = [regex]::Match($stem, '(?i)[. _-](?:Teil|Part|Pt|CD|Dis[ck])[. _-]*(\d+)(?![\d])')
    if (-not $m.Success) { return $null }
    return [pscustomobject]@{ Number = [int]$m.Groups[1].Value; Index = $m.Index; Length = $m.Length }
}

function Get-TitleWithoutPart([string]$title, [int]$part)
{
    # "Teil.1.Der.Wurm" -> "Der.Wurm";  "Mit.den.eigenen.Waffen.Teil.1" -> "Mit.den.eigenen.Waffen"
    $rx = '(?i)(?<![a-z])(?:Teil|Part|Pt)[. _-]*' + $part + '(?![\d])'
    return ([regex]::Replace($title, $rx, '')).Trim('.', ' ', '-', '_')
}

function Get-SubtitleLanguage([System.IO.FileInfo]$file)
{
    # VobSub carries the language in the index file itself.
    if ($file.Extension -eq '.idx')
    {
        $line = Select-String -LiteralPath $file.FullName -Pattern '^id:\s*([a-z]{2,3})' | Select-Object -First 1
        if ($line) { return $line.Matches[0].Groups[1].Value.ToLowerInvariant() }
    }
    # A .sub belongs to its .idx and inherits from it.
    if ($file.Extension -eq '.sub')
    {
        $idx = [System.IO.Path]::ChangeExtension($file.FullName, '.idx')
        if (Test-Path -LiteralPath $idx) { return Get-SubtitleLanguage (Get-Item -LiteralPath $idx) }
    }
    # Otherwise: a language tag already present in the name.
    $m = [regex]::Match($file.BaseName, '(?i)\.(de|deu|ger|german|en|eng|english|ja|jpn)(\.forced)?$')
    if ($m.Success)
    {
        switch -Regex ($m.Groups[1].Value.ToLowerInvariant())
        {
            '^(de|deu|ger|german)$' { return 'de' }
            '^(en|eng|english)$'    { return 'en' }
            '^(ja|jpn)$'            { return 'ja' }
        }
    }
    return $null   # unknown - the caller refuses, it does not guess
}

function Get-OwnNameSuffix([string]$baseName, [string]$stem)
{
    # What a companion file has to keep of its own name once twenty folders become one.
    # Named exactly like the video it adds nothing. Named differently - tvmaze.nfo,
    # media-info.txt - it keeps its name, or two of them land on the same target. And where
    # the name merely EXTENDS the video's, as a duplicate download does with "…-intention(1)",
    # only the extra part is kept so the release name is not written twice.
    if ($baseName -ieq $stem) { return '' }

    if ($baseName.StartsWith($stem, [StringComparison]::OrdinalIgnoreCase))
    {
        $rest = $baseName.Substring($stem.Length).Trim('.', '-', '_', ' ')
        if ($rest.Length -gt 0) { return ".$rest" }
    }

    return ".$baseName"
}

function Test-IsSceneNfo([string]$file)
{
    # Ours parse as <episodedetails>; the group's are ASCII art in CP437.
    try
    {
        $xml = [xml](Get-Content -LiteralPath $file -Raw)
        return ($xml.DocumentElement.Name -notin 'episodedetails', 'movie', 'tvshow')
    }
    catch { return $true }
}

# ---------------------------------------------------------------- build the plan

if (-not (Test-Path -LiteralPath $Path -PathType Container)) { throw "not a folder: $Path" }
$root = (Get-Item -LiteralPath $Path).FullName
$rootName = Split-Path $root -Leaf

if ($Season -lt 0)
{
    $Season = Get-SeasonFromName $rootName
    if ($Season -lt 0) { throw "no season number in '$rootName' - pass -Season" }
}

$dirs = @(Get-ChildItem -LiteralPath $root -Directory | Where-Object Name -ne 'Subs' | Sort-Object Name)
if ($dirs.Count -eq 0) { throw "no episode folders under '$rootName'" }

$episodeFolders = @($dirs | Where-Object { $_.Name -match '(?i)(?<![a-z])E(\d{2,3})(?![\d])' })

function Get-FolderEpisodeNumber([string]$name)
{
    return [int]([regex]::Match($name, '(?i)(?<![a-z])E(\d{2,3})(?![\d])').Groups[1].Value)
}

# -SeasonMap: source episode number -> target season and number. Validated in full before
# anything is planned, because a bad entry here does not produce an error later - it
# produces a file that stays where it was, in a run that reports success.
$targets = @{}
if ($SeasonMap)
{
    $known = @{}
    foreach ($d in $episodeFolders) { $known[(Get-FolderEpisodeNumber $d.Name)] = $d.Name }

    foreach ($key in $SeasonMap.Keys)
    {
        # @{14='2x1'} gives an Int32 key, @{'14'='2x1'} a String. Same episode either way.
        $from = 0
        if (-not [int]::TryParse([string]$key, [ref]$from)) { throw "-SeasonMap: '$key' is not an episode number" }
        $m = [regex]::Match([string]$SeasonMap[$key], '^(\d{1,2})x(\d{1,3})$')
        if (-not $m.Success) { throw "-SeasonMap[$key]: expected '<season>x<episode>', got '$($SeasonMap[$key])'" }
        if (-not $known.ContainsKey($from)) { throw "-SeasonMap[$key]: no episode folder carries E$from" }
        $targets[$from] = [pscustomobject]@{ Season = [int]$m.Groups[1].Value; Episode = [int]$m.Groups[2].Value }
    }
}

# -Variants: episode number -> label for the ALTERNATE cut. Validated in full up front for
# the same reason as -SeasonMap: a bad entry here does not fail later, it produces a pair of
# files that keep their old names in a run reporting success.
#
# Two folders carry the same episode number, and only one of them holds the alternate cut.
# Which one is decided by the marker in the FILE name, not the folder: the folder says
# "ALTERNATiVE.VERSiON" in one release and "EXTENDED" in another, while the file is
# consistently ".alt"/".alternative"/".ext"/".ex".
$variantOf = @{}
if ($Variants)
{
    $byEpisode = @{}
    foreach ($d in $episodeFolders)
    {
        $n = Get-FolderEpisodeNumber $d.Name
        if (-not $byEpisode.ContainsKey($n)) { $byEpisode[$n] = [System.Collections.Generic.List[object]]::new() }
        $byEpisode[$n].Add($d)
    }

    foreach ($key in $Variants.Keys)
    {
        $from = 0
        if (-not [int]::TryParse([string]$key, [ref]$from)) { throw "-Variants: '$key' is not an episode number" }
        $label = [string]$Variants[$key]
        if ([string]::IsNullOrWhiteSpace($label)) { throw "-Variants[$key]: the label must not be empty" }
        # The label ends up in a file name; anything Windows refuses there has to go now.
        if ($label -match '[\\/:*?"<>|]') { throw "-Variants[$key]: '$label' contains a character a file name cannot hold" }
        if (-not $byEpisode.ContainsKey($from)) { throw "-Variants[$key]: no episode folder carries E$from" }

        $folders = @($byEpisode[$from])
        if ($folders.Count -ne 2) { throw "-Variants[$key]: expected 2 folders for E$from, found $($folders.Count)" }

        # Exactly one of the two must hold a marked video - otherwise there is no way to say
        # which cut is which, and guessing is what this refusal exists to prevent.
        $marked = @($folders | Where-Object {
            $vs = @(Get-ChildItem -LiteralPath $_.FullName -File | Where-Object Extension -in '.mkv', '.mp4', '.avi')
            $vs.Count -eq 1 -and (Get-FileVariantMarker $vs[0].BaseName) })
        if ($marked.Count -ne 1)
        {
            throw "-Variants[$key]: E$from needs exactly one folder whose video carries a variant marker, found $($marked.Count)"
        }

        # A sorts before B, and Jellyfin picks the alphabetically first name as the primary
        # version among files of equal resolution. The ALTERNATE cut therefore gets A - it is
        # the one the user wants offered first - and the broadcast version B.
        $plain = @($folders | Where-Object { $_.FullName -ne $marked[0].FullName })[0]
        $variantOf[$marked[0].FullName] = [pscustomobject]@{ Slot = 'A'; Label = $label }
        $variantOf[$plain.FullName]     = [pscustomobject]@{ Slot = 'B'; Label = 'Sendefassung' }
    }
}

# Episode count decides the width, per TARGET season - the user's rule is three digits only
# in the season that really has more than 99 episodes, not across the release.
#
# The COUNT alone is not enough. A -SeasonMap can send a single folder to S00E142, and a
# season holding one episode would then be formatted two digits wide: "S00E14". The number
# is wrong, nothing refuses, and the file lands on the slot of a different special. So the
# widest NUMBER decides as well, not just how many episodes there are.
$widthBySeason = @{}
$maxEpBySeason = @{}
foreach ($d in $episodeFolders)
{
    $n = Get-FolderEpisodeNumber $d.Name
    $s = if ($targets.ContainsKey($n)) { $targets[$n].Season }  else { $Season }
    $e = if ($targets.ContainsKey($n)) { $targets[$n].Episode } else { $n }
    if (-not $widthBySeason.ContainsKey($s)) { $widthBySeason[$s] = 0; $maxEpBySeason[$s] = 0 }
    $widthBySeason[$s]++
    if ($e -gt $maxEpBySeason[$s]) { $maxEpBySeason[$s] = $e }
}
foreach ($s in @($widthBySeason.Keys))
{
    $widthBySeason[$s] = if ($widthBySeason[$s] -gt 99 -or $maxEpBySeason[$s] -gt 99) { 3 } else { 2 }
}

$seasonsUsed = [System.Collections.Generic.HashSet[int]]::new()

$plan     = [System.Collections.Generic.List[object]]::new()
$claims   = [System.Collections.Generic.List[object]]::new()
$skipped  = [System.Collections.Generic.List[string]]::new()
$ignored  = [System.Collections.Generic.List[string]]::new()
$extraDir = [System.Collections.Generic.List[string]]::new()
$problems = [System.Collections.Generic.List[string]]::new()

# Jellyfin recognises extras ONLY by these folder names - ExtraRuleType.DirectoryName,
# compared case-insensitively but otherwise exactly. They hold no episode and never did;
# refusing on them means refusing on a folder the server itself treats as special.
# Source: jellyfin-mediathek skill, chapter jellyfin-dateinamen.
$jellyfinExtraFolders = @(
    'trailers', 'backdrops', 'theme-music', 'behind the scenes', 'deleted scenes',
    'interviews', 'scenes', 'samples', 'shorts', 'featurettes', 'extras', 'extra',
    'other', 'clips'
)

# A multi-part episode needs one decision a single folder cannot make: all its files must
# share ONE stack key, so whatever title ends up in the name has to be identical across
# every part. Each folder holds only its own half of it, so the title is decided here, once,
# for all parts together - and only what is left after the part marker is dropped counts.
#
# Two cases, and neither invents anything:
#   all parts agree ("Der.grosse.Fall.Teil.1" / ".Teil.2")   -> that one title
#   they differ     ("Teil.1.Der.Wurm" / "Teil.2.Brennendes.Inferno")
#                                                            -> both, joined in part order
# The joined form is what the provider itself shows for such an episode - Scorpion S02E06
# is listed as "(1) Der Wurm / (2) Brennendes Inferno" - so nothing is composed that was not
# already in the folder names. Sorting by part number is what makes it reproducible; the
# order Get-ChildItem happens to return is not a fact about the episode.
$partSet   = [System.Collections.Generic.HashSet[int]]::new()
$partTitle = @{}
$partShape = @{}
if ($MultiPart) { foreach ($e in $MultiPart) { $null = $partSet.Add($e) } }
if ($partSet.Count -gt 0)
{
    $foldersOf = @{}
    foreach ($dir in $dirs)
    {
        $pm = [regex]::Match($dir.Name, '(?i)(?<![a-z])(?:S\d{2})?E(\d{2,3})(?![\d])')
        if (-not $pm.Success) { continue }
        $pe = [int]$pm.Groups[1].Value
        if (-not $partSet.Contains($pe)) { continue }
        if (-not $foldersOf.ContainsKey($pe)) { $foldersOf[$pe] = [System.Collections.Generic.List[object]]::new() }
        $foldersOf[$pe].Add($dir)
    }

    # How many FOLDERS claim the episode decides the shape, and the shape decides where the
    # part number is read from. Guessing from the file names instead would misread shape A,
    # where a bare trailing letter is the marker and could be anything.
    foreach ($pe in @($foldersOf.Keys))
    {
        $ds = @($foldersOf[$pe])
        if ($ds.Count -gt 1)
        {
            # --- shape A: one folder per part, marker in the FOLDER name ---
            $named = [System.Collections.Generic.List[object]]::new()
            $bad = $false
            foreach ($d in $ds)
            {
                $pn = Get-FolderPartNumber $d.Name
                if ($pn -eq 0) { $problems.Add("-MultiPart E${pe}: no 'Teil N'/'Part N' in folder: $($d.Name)"); $bad = $true; continue }
                $dm = [regex]::Match($d.Name, '(?i)(?<![a-z])(?:S\d{2})?E(\d{2,3})(?![\d])')
                $named.Add([pscustomobject]@{
                    Part  = $pn
                    Title = Get-TitleWithoutPart (Get-EpisodeTitle $d.Name ($dm.Index + $dm.Length)) $pn
                })
            }
            if ($bad) { continue }
            $partShape[$pe] = 'folders'
            $withTitle = @($named | Sort-Object Part | Where-Object { -not [string]::IsNullOrWhiteSpace($_.Title) })
            $distinct  = @($withTitle | ForEach-Object Title | Sort-Object -Unique)
            $partTitle[$pe] = switch ($distinct.Count)
            {
                0       { '' }
                1       { $distinct[0] }
                # Differing titles are numbered and separated, "1.Der.Wurm.-.2.Brennendes.Inferno",
                # so the two halves stay readable as two. Run together they blur into one long
                # title nobody can split again. Both forms were measured against the live server
                # on 2026-09-21: the episode still resolves to S02E06 and keeps the provider's
                # title, so neither the digits nor the dash upset the episode parser.
                default { (@($withTitle | ForEach-Object { '{0}.{1}' -f $_.Part, $_.Title }) -join '.-.') }
            }
        }
        else
        {
            # --- shape B: one folder, several videos, marker in the FILE name ---
            # Here the title question does not arise: one folder means one title, and every
            # part takes it. That is also why B cannot produce a differing-title join.
            $d  = $ds[0]
            $vs = @(Get-ChildItem -LiteralPath $d.FullName -File | Where-Object Extension -in '.mkv', '.mp4', '.avi')
            if ($vs.Count -lt 2)
            {
                # One part is not a stack. Putting "-part1" on a file with no sibling would be
                # worse than refusing - it claims a second half that does not exist.
                $problems.Add("-MultiPart E${pe}: only one video in '$($d.Name)' and no second part folder"); continue
            }
            $marks = @($vs | ForEach-Object { Get-FilePartMarker $_.BaseName })
            if (@($marks | Where-Object { $null -eq $_ }).Count -gt 0)
            {
                $problems.Add("-MultiPart E${pe}: not every video in '$($d.Name)' carries a part marker"); continue
            }
            $nums = @($marks | ForEach-Object Number)
            if (@($nums | Sort-Object -Unique).Count -ne $nums.Count)
            {
                $problems.Add("-MultiPart E${pe}: two videos claim the same part number in '$($d.Name)'"); continue
            }
            $partShape[$pe] = 'files'
            $dm = [regex]::Match($d.Name, '(?i)(?<![a-z])(?:S\d{2})?E(\d{2,3})(?![\d])')
            $partTitle[$pe] = Get-EpisodeTitle $d.Name ($dm.Index + $dm.Length)
        }
    }
    foreach ($pe in $partSet) { if (-not $foldersOf.ContainsKey($pe)) { $problems.Add("-MultiPart E${pe}: no folder claims this episode") } }
}

foreach ($dir in $dirs)
{
    # A folder carrying an .ignore file is not ours to touch. The user marks notes to himself
    # that way - the folder NAME is the note ("# S01E08 bei Disney+ geschnitten!") and the
    # empty .ignore keeps Jellyfin out of it. Without this the run refuses on a folder that
    # holds no video and is not supposed to, and the refusal returns with every new release.
    if (Test-Path -LiteralPath (Join-Path $dir.FullName '.ignore'))
    {
        $ignored.Add($dir.Name)
        continue
    }

    # An extras folder is the server's own business, not a broken episode folder.
    if ($jellyfinExtraFolders -contains $dir.Name.ToLowerInvariant())
    {
        $extraDir.Add($dir.Name)
        continue
    }

    $m = [regex]::Match($dir.Name, '(?i)(?<![a-z])(?:S\d{2})?E(\d{2,3})(?![\d])')
    if (-not $m.Success)
    {
        # OVAs and specials do not belong in a season - they get their own S00 folder.
        $skipped.Add($dir.Name)
        continue
    }
    $epNo  = [int]$m.Groups[1].Value

    $tgtSeason = $Season
    $tgtEpNo   = $epNo
    if ($targets.ContainsKey($epNo)) { $tgtSeason = $targets[$epNo].Season; $tgtEpNo = $targets[$epNo].Episode }
    $width = $widthBySeason[$tgtSeason]
    $null  = $seasonsUsed.Add($tgtSeason)

    # No title is not an error. Some releases put nothing but tags after the episode token
    # - "Chicago.Fire.S01E01.German.DL.1080p…" - and then there is simply nothing to rescue:
    # the file keeps its own name and only moves up a level. Refusing those would refuse the
    # easiest case of all.
    $title = Get-EpisodeTitle $dir.Name ($m.Index + $m.Length)

    # The two folders of a variant pair must agree on everything before the -var-, and the
    # title is the one place where they do not: one folder reads "…Teil.1.ALTERNATiVE.VERSiON"
    # where the other reads "…Teil.1". Cut here rather than further down, so every use of
    # $title below - the stem, the comparison against what the file already carries - sees the
    # same text for both cuts. In the third release the marker sits behind "German" instead
    # and never reaches the title at all; that one comes out unchanged, which is why this is a
    # removal and not a rewrite.
    $variant = if ($variantOf.ContainsKey($dir.FullName)) { $variantOf[$dir.FullName] } else { $null }
    if ($variant) { $title = Get-TitleWithoutVariant $title }

    # For a part of a multi-part episode the title is not this folder's own - it is the one
    # all parts agreed on above, which may well be empty. Taking the folder's title here
    # would give each part a different stack key and undo the whole point.
    $isPart = $partSet.Contains($epNo) -and $partTitle.ContainsKey($epNo)
    $shapeB = $isPart -and $partShape[$epNo] -eq 'files'
    $partNo = 0
    if ($isPart)
    {
        # Shape A reads the part from the FOLDER; shape B from each file, further down.
        if (-not $shapeB) { $partNo = Get-FolderPartNumber $dir.Name }
        $title = $partTitle[$epNo]
    }

    $videos = @(Get-ChildItem -LiteralPath $dir.FullName -File | Where-Object Extension -in '.mkv', '.mp4', '.avi')

    # Shape B is the ONE case where several videos in a folder are legitimate - they are the
    # halves of a single episode. Every other folder holding two videos is the mistake this
    # refusal was built for, and it stays refused exactly as before.
    if (-not $shapeB -and $videos.Count -ne 1)
    {
        $problems.Add("expected 1 video in '$($dir.Name)', found $($videos.Count)"); continue
    }
    $video = $videos[0]
    $stem  = $video.BaseName

    # Find the episode token in the FILE name, with or without a season marker in front.
    #
    # The lookbehind bars a DIGIT as well as a letter, and that is not tidiness. The optional
    # "(\d{1,2})\." at the front is there to swallow a redundant season marker (…live.2.e05),
    # and with only [a-z] barred the match may start INSIDE a number: in
    # "tribes.of.europa.2021.s01e01.german…" it began at the "21", read it as that marker, and
    # planned "tribes.of.europa.20s01e01.german…" - a year cut in half, on 15 files, in a run
    # that reported no problem at all. Caught by the dry run on 2026-09-18.
    #
    # The season marker may be SEPARATED from the episode by one character: 3MiNA writes
    # "…-s01.e01_BluRay1080p". Without the "[.\-_]?" the match starts at the "e01" and the
    # "s01." in front of it survives, so the new name carries the season TWICE -
    # "…-s01.S01E01.Prinzessin.von.Vers_…". One character, and only one: "show.s01.extra.e01"
    # must NOT tie the two together, because there the s01 belongs to whatever sits between.
    $t = [regex]::Match($stem, '(?i)(?<![a-z0-9])(?:(\d{1,2})\.)?(S(\d{2})[.\-_]?)?E(\d{2,3})(?![\d])')
    if (-not $t.Success)
    {
        # Some groups give the file no name of its own. "tvs-sttng-dd20-dl-18p-bd-x264-103.mkv"
        # is a hash with the episode buried in it, and everything that identifies the episode -
        # season, number, title, tags - sits in the FOLDER name instead. There are then no
        # release tags in the file worth preserving, and the folder name already IS the release
        # name: the file simply takes it, unchanged. That keeps the rule the user set - only add
        # what is missing, invent nothing - because nothing is composed here at all.
        #
        # Only when the folder carries a SEASON marker of its own. A folder with a bare "E05"
        # would need a season inserted, and inserting one into a name this branch has not
        # otherwise examined is exactly the guess the refusal exists to prevent.
        if ($dir.Name -notmatch '(?i)(?<![a-z])S\d{2}E\d{2,3}(?![\d])')
        {
            $problems.Add("no episode token in file: $($video.Name)"); continue
        }

        # This branch takes the FOLDER name verbatim, and two part folders have two different
        # names - so the parts could never share a stack key. Refuse instead of producing two
        # entries that merely look renamed.
        if ($isPart)
        {
            $problems.Add("-MultiPart E${epNo}: file has no episode token of its own: $($video.Name)"); continue
        }

        # This branch takes the FOLDER name verbatim, and that name still carries the old
        # season and number - there is nothing here that could honour a remap.
        if ($targets.ContainsKey($epNo))
        {
            $problems.Add("-SeasonMap cannot be applied to '$($video.Name)': the file has no episode token of its own"); continue
        }

        $newStem = $dir.Name
    }
    else
    {
        # Without a remap the two numbers must agree - that check is what catches a file
        # sitting in the wrong folder.
        #
        # With a -SeasonMap the user has said where this folder goes, and the file may carry
        # EITHER number. A German release counting straight through has folder E14 and file
        # e14; a Christmas special already carries its catalogue number, so the folder says
        # E13 (scene numbering, last of the season) while the file says s00e142. Both are the
        # user's instruction. Only a THIRD number is a contradiction, and that still refuses.
        $fileEp  = [int]$t.Groups[4].Value
        $allowed = if ($targets.ContainsKey($epNo)) { @($epNo, $tgtEpNo) } else { @($epNo) }
        if ($allowed -notcontains $fileEp)
        {
            $problems.Add("folder says E$epNo but file says E${fileEp}: $($video.Name)"); continue
        }

        # Case follows the file, as the user asked.
        $lower = $stem -ceq $stem.ToLowerInvariant()
        $token = if ($lower) { 's{0:d2}e{1}' -f $tgtSeason, ([int]$tgtEpNo).ToString("d$width") }
                 else        { 'S{0:d2}E{1}' -f $tgtSeason, ([int]$tgtEpNo).ToString("d$width") }

        # Some groups put the whole release name in the FILE, title included, while
        # others give it a bare hash and keep everything in the folder. Rescuing the
        # folder's title into a file that already carries it writes it twice:
        # "…S12E01.Ein.Lager.zum.Geburtstag.Ein.Lager.zum.Geburtstag.GERMAN.DOKU…"
        # Found on 2026-09-14 in three of fourteen seasons of one series, where the
        # remaining eleven came from a group that names files "ind-storagewars-s01e01".
        # So "is there a title to add" is not a property of the FOLDER alone - it is
        # the difference between the two names.
        # A part file carries a marker of its own right behind the episode token -
        # "…s02e06a-1080p". It has to go, for two separate reasons: left in place it would
        # end up between token and title ("…s02e06.Der.Wurma-1080p"), and it would keep the
        # two names apart so they could never form a single stack.
        $cutLen  = $t.Length
        $cutMark = $null
        if ($isPart -and -not $shapeB)
        {
            $fm = [regex]::Match($stem.Substring($t.Index + $t.Length), '^[.\-_]?([a-d]|[1-9])(?![a-z0-9])')
            if (-not $fm.Success)
            {
                $problems.Add("-MultiPart E${epNo}: no part marker behind the episode token: $($video.Name)"); continue
            }
            # Folder and file have to agree, exactly as they do for the episode number above -
            # a file whose marker contradicts its folder is the one case where a silent rename
            # would swap two halves of an episode, and nothing downstream could notice.
            $mark   = $fm.Groups[1].Value.ToLowerInvariant()
            $fileNo = if ($mark -cmatch '[a-d]') { [int][char]$mark - 96 } else { [int]$mark }
            if ($fileNo -ne $partNo)
            {
                $problems.Add("-MultiPart E${epNo}: folder says part $partNo, file says $fileNo`: $($video.Name)"); continue
            }
            $cutLen += $fm.Length
        }
        elseif ($shapeB)
        {
            # Shape B: the number is the file's own - "…-teil-1-720p" - and no folder marker
            # exists to contradict it. It need not sit next to the token either, which is why
            # it is cut separately below instead of being folded into the token's length.
            $cutMark = Get-FilePartMarker $stem
            if (-not $cutMark)
            {
                $problems.Add("-MultiPart E${epNo}: no part marker in file: $($video.Name)"); continue
            }
            $partNo = $cutMark.Number
            if ($cutMark.Index -lt ($t.Index + $t.Length) -and ($cutMark.Index + $cutMark.Length) -gt $t.Index)
            {
                $problems.Add("-MultiPart E${epNo}: part marker overlaps the episode token: $($video.Name)"); continue
            }
        }

        # The variant marker goes the same way and for the same reason as a part marker: left
        # in place it would sit between token and title, and it would keep the two cuts apart
        # where the whole point is that they agree up to the -var-. Only the marked folder has
        # one; the broadcast version is marked by its absence and nothing is cut there.
        $cutVar = $null
        if ($variant -and $variant.Slot -eq 'A')
        {
            $cutVar = Get-FileVariantMarker $stem
            if (-not $cutVar)
            {
                $problems.Add("-Variants E${epNo}: no variant marker in file: $($video.Name)"); continue
            }
            if ($cutVar.Index -lt ($t.Index + $t.Length) -and ($cutVar.Index + $cutVar.Length) -gt $t.Index)
            {
                $problems.Add("-Variants E${epNo}: variant marker overlaps the episode token: $($video.Name)"); continue
            }
        }

        $after    = $stem.Substring($t.Index + $cutLen).TrimStart('.')
        $hasTitle = -not [string]::IsNullOrWhiteSpace($title) -and
                    $after.StartsWith($title, [StringComparison]::OrdinalIgnoreCase)
        $nothingToAdd = [string]::IsNullOrWhiteSpace($title) -or $hasTitle

        # The whole match goes, including a redundant season marker like the "2." in
        # "…live.2.e05" - s02 already says it.
        $insert = if ($nothingToAdd) { $token } else { "$token.$title" }

        # Up to two cuts, applied back to front so the earlier index is still valid when the
        # later one has already been removed.
        $cuts = @([pscustomobject]@{ Index = $t.Index; Length = $cutLen; Insert = $insert })
        if ($cutMark) { $cuts += [pscustomobject]@{ Index = $cutMark.Index; Length = $cutMark.Length; Insert = '' } }
        if ($cutVar)  { $cuts += [pscustomobject]@{ Index = $cutVar.Index;  Length = $cutVar.Length;  Insert = '' } }
        $newStem = $stem
        foreach ($c in @($cuts | Sort-Object Index -Descending))
        {
            $newStem = $newStem.Remove($c.Index, $c.Length).Insert($c.Index, $c.Insert)
        }

        # An unchanged name is only suspicious when there WAS something to add. Without a
        # title - or with one the file already has - the move up IS the whole change.
        if ($newStem -eq $stem -and -not $nothingToAdd -and -not $isPart)
        {
            $problems.Add("rename would change nothing: $($video.Name)"); continue
        }

        # Last of all, after every release tag: the stacking rule only fires when the marker
        # is the final thing before the extension. "…-part1-1080p.mkv" does not stack.
        if ($isPart) { $newStem = "$newStem-part$partNo" }

        # The variant suffix wants the same place for a different reason: Jellyfin's version
        # picker strips the common prefix of all sibling files and shows the rest, so what
        # distinguishes them has to come last or the label is buried. "var-" and not "var"
        # because the prefix is pulled back to the last separator - with "var1-"/"var2-" it
        # collapses to nothing and the picker shows the whole file name.
        #
        # A stack and a variant both need the final position and cannot have it at once. That
        # combination does not occur in this library and is refused rather than silently given
        # a name that stacks wrongly.
        if ($variant)
        {
            if ($isPart)
            {
                $problems.Add("-Variants E${epNo}: cannot combine with -MultiPart - both need the last position in the name"); continue
            }
            $newStem = '{0}-var-{1}-{2}' -f $newStem, $variant.Slot, $variant.Label
        }
    }

    $plan.Add([pscustomobject]@{ From = $video.FullName; To = Join-Path $root "$newStem$($video.Extension)"; Size = $video.Length; Kind = 'video' })
    $claims.Add([pscustomobject]@{ Season = $tgtSeason; Episode = $tgtEpNo; Part = $partNo
                                   Variant = $(if ($variant) { $variant.Slot } else { '-' }); Name = $video.Name
    })

    # Shape B: the remaining halves. They share this folder, its title and its episode number
    # - only the part number differs, and each file carries its own. Handled here rather than
    # by looping the whole block, so the single-video path above stays exactly as it was.
    $partStems = @{}
    if ($shapeB)
    {
        $partStems[$partNo] = [pscustomobject]@{ New = $newStem; Old = $stem }
        foreach ($half in @($videos | Select-Object -Skip 1))
        {
            $hStem = $half.BaseName
            $hT = [regex]::Match($hStem, '(?i)(?<![a-z0-9])(?:(\d{1,2})\.)?(S(\d{2})[.\-_]?)?E(\d{2,3})(?![\d])')
            if (-not $hT.Success) { $problems.Add("-MultiPart E${epNo}: no episode token in file: $($half.Name)"); continue }
            if ([int]$hT.Groups[4].Value -ne $epNo) { $problems.Add("-MultiPart E${epNo}: file says E$($hT.Groups[4].Value): $($half.Name)"); continue }
            $hMark = Get-FilePartMarker $hStem
            if (-not $hMark) { $problems.Add("-MultiPart E${epNo}: no part marker in file: $($half.Name)"); continue }
            if ($hMark.Index -lt ($hT.Index + $hT.Length) -and ($hMark.Index + $hMark.Length) -gt $hT.Index)
            {
                $problems.Add("-MultiPart E${epNo}: part marker overlaps the episode token: $($half.Name)"); continue
            }

            $hLower = $hStem -ceq $hStem.ToLowerInvariant()
            $hToken = if ($hLower) { 's{0:d2}e{1}' -f $tgtSeason, ([int]$tgtEpNo).ToString("d$width") }
                      else         { 'S{0:d2}E{1}' -f $tgtSeason, ([int]$tgtEpNo).ToString("d$width") }
            $hAfter = $hStem.Substring($hT.Index + $hT.Length).TrimStart('.')
            $hHas   = -not [string]::IsNullOrWhiteSpace($title) -and
                      $hAfter.StartsWith($title, [StringComparison]::OrdinalIgnoreCase)
            $hInsert = if ([string]::IsNullOrWhiteSpace($title) -or $hHas) { $hToken } else { "$hToken.$title" }

            $hCuts = @(
                [pscustomobject]@{ Index = $hT.Index; Length = $hT.Length; Insert = $hInsert }
                [pscustomobject]@{ Index = $hMark.Index; Length = $hMark.Length; Insert = '' })
            $hNew = $hStem
            foreach ($c in @($hCuts | Sort-Object Index -Descending))
            {
                $hNew = $hNew.Remove($c.Index, $c.Length).Insert($c.Index, $c.Insert)
            }
            $hNew = "$hNew-part$($hMark.Number)"

            $plan.Add([pscustomobject]@{ From = $half.FullName; To = Join-Path $root "$hNew$($half.Extension)"; Size = $half.Length; Kind = 'video' })
            $claims.Add([pscustomobject]@{ Season = $tgtSeason; Episode = $tgtEpNo; Part = $hMark.Number
                                           Variant = '-'; Name = $half.Name
            })
            $partStems[$hMark.Number] = [pscustomobject]@{ New = $hNew; Old = $hStem }
        }
    }

    # In shape B a companion file belongs either to ONE half - a subtitle named "…teil-2…" -
    # or to the release as a whole, like the group's .nfo. Both need a different stem from the
    # one used above: the release-wide files must lose the "-partN" they would otherwise
    # inherit from the first half, and they have to be compared against a stem with the marker
    # removed, or "…-720p.txt" looks unrelated to "…-teil-1-720p" and gets its whole old name
    # appended.
    $compNew = $newStem
    $compOld = $stem
    if ($shapeB)
    {
        $compNew = $newStem.Substring(0, $newStem.Length - "-part$partNo".Length)
        $compOld = $stem.Remove($cutMark.Index, $cutMark.Length)
    }

    # Every video is excluded, not just the first - in shape B the others are halves that
    # already have their own plan entry, and leaving them in here would file them a second
    # time as companion "extra" files.
    $videoPaths = @($videos | ForEach-Object { $_.FullName })
    foreach ($file in Get-ChildItem -LiteralPath $dir.FullName -File | Where-Object { $_.FullName -notin $videoPaths })
    {
        $ext = $file.Extension.ToLowerInvariant()

        # Which half this companion belongs to: its own, if the name says so ("…teil-2.srt"),
        # otherwise the release. A marker naming a part with no video is refused rather than
        # quietly filed somewhere - that is a subtitle for a half that is not here.
        $fNew = $compNew
        $fOld = $compOld
        if ($shapeB)
        {
            $fMark = Get-FilePartMarker $file.BaseName
            if ($fMark)
            {
                if (-not $partStems.ContainsKey($fMark.Number))
                {
                    $problems.Add("-MultiPart E${epNo}: companion names part $($fMark.Number), which has no video: $($file.Name)"); continue
                }
                $fNew = $partStems[$fMark.Number].New
                $fOld = $partStems[$fMark.Number].Old
            }
        }

        if ($ext -eq '.nfo')
        {
            # Two .nfo in one folder is common - the group's plus a tvmaze.nfo, or a duplicate
            # download - and both neutralise to .txt, so they need their own names just like
            # any other companion file.
            $own = Get-OwnNameSuffix $file.BaseName $fOld
            $target = if (Test-IsSceneNfo $file.FullName) { "$fNew$own.txt" } else { "$fNew$own.nfo" }
            $plan.Add([pscustomobject]@{ From = $file.FullName; To = Join-Path $root $target; Size = $file.Length; Kind = 'nfo' })
        }
        elseif ($ext -in $subtitleExtensions)
        {
            $lang = Get-SubtitleLanguage $file
            if (-not $lang) { $problems.Add("cannot determine subtitle language: $($file.Name)"); continue }
            $forced = if ($file.BaseName -match '(?i)forced') { '.forced' } else { '' }
            $plan.Add([pscustomobject]@{ From = $file.FullName; To = Join-Path $root "$fNew.$lang$forced$ext"; Size = $file.Length; Kind = "sub($lang)" })
        }
        else
        {
            $own = Get-OwnNameSuffix $file.BaseName $fOld
            $plan.Add([pscustomobject]@{ From = $file.FullName; To = Join-Path $root "$fNew$own$ext"; Size = $file.Length; Kind = 'extra' })
        }
    }

    $subsDir = Join-Path $dir.FullName 'Subs'
    if (Test-Path -LiteralPath $subsDir -PathType Container)
    {
        foreach ($file in Get-ChildItem -LiteralPath $subsDir -File)
        {
            $ext = $file.Extension.ToLowerInvariant()
            if ($ext -notin $subtitleExtensions) { $problems.Add("unexpected file in Subs: $($file.Name)"); continue }
            $lang = Get-SubtitleLanguage $file
            if (-not $lang) { $problems.Add("cannot determine subtitle language: $($file.Name)"); continue }
            $forced = if ($file.BaseName -match '(?i)forced') { '.forced' } else { '' }

            # Same rule as for the companions above - a subtitle in Subs may name its half.
            $sNew = $compNew
            if ($shapeB)
            {
                $sMark = Get-FilePartMarker $file.BaseName
                if ($sMark)
                {
                    if (-not $partStems.ContainsKey($sMark.Number))
                    {
                        $problems.Add("-MultiPart E${epNo}: subtitle names part $($sMark.Number), which has no video: $($file.Name)"); continue
                    }
                    $sNew = $partStems[$sMark.Number].New
                }
            }
            $plan.Add([pscustomobject]@{ From = $file.FullName; To = Join-Path $root "$sNew.$lang$forced$ext"; Size = $file.Length; Kind = "sub($lang)" })
        }
    }
}

# ---------------------------------------------------------------- validate

foreach ($dupe in @($plan | Group-Object To | Where-Object Count -gt 1)) { $problems.Add("target collision: $(Split-Path $dupe.Name -Leaf)") }

# Two videos on the same SxxExx do NOT collide as paths - the episode title is part of the
# name, so the two files differ. Jellyfin still stacks them onto one episode, which is the
# very thing this script exists to undo. Found on 2026-09-04 by deliberately mapping an
# episode onto an occupied slot: the run reported success and planned two files on S01E01.
#
# The part number joins the key so that -MultiPart, and only -MultiPart, can put two videos
# on one episode. Everything else keeps Part = 0 and groups exactly as before, so the guard
# is not one bit weaker than it was; two parts carrying the SAME number still collide.
# The variant slot joins the key for the same reason as the part number: -Variants, and only
# -Variants, may put two videos on one episode, and they are two CUTS of it rather than two
# different episodes. Everything else carries '-' and groups exactly as before; two files
# landing on the same slot still collide.
foreach ($clash in @($claims | Group-Object { 'S{0:d2}E{1:d3}P{2:d2}V{3}' -f $_.Season, $_.Episode, $_.Part, $_.Variant } | Where-Object Count -gt 1))
{
    # Grouped on a 3-digit key so 1 and 01 cannot drift apart; reported at the natural width.
    $first = @($clash.Group)[0]
    $where = if ($first.Part -gt 0) { ' part {0}' -f $first.Part } else { '' }
    if ($first.Variant -ne '-') { $where += ' variant {0}' -f $first.Variant }
    $problems.Add(('two videos claim S{0:d2}E{1:d2}{2}: ' -f $first.Season, $first.Episode, $where) +
                  (@($clash.Group | ForEach-Object Name) -join ', '))
}
foreach ($hit in @($plan | Where-Object { Test-Path -LiteralPath $_.To })) { $problems.Add("target exists: $(Split-Path $hit.To -Leaf)") }

Write-Host ''
Write-Host "Release : $rootName" -ForegroundColor Cyan
# @() around the filter: with an empty plan this is $null, and .Count on $null throws under
# StrictMode - which killed the run BEFORE it could print why the plan was empty. A header
# must never be able to hide the diagnosis it is supposed to introduce.
$videoCount = @($plan | Where-Object Kind -eq 'video').Count
# Folders and videos were always the same number - one video per folder - so counting videos
# and calling them folders was harmless. Shape B ends that: two halves share a folder, and a
# header reading "13 episode folder(s)" over twelve of them would measure one thing and name
# another. Counted separately, and both are printed only when they actually differ.
$folderCount = @($plan | Where-Object Kind -eq 'video' |
                 ForEach-Object { Split-Path $_.From -Parent } | Sort-Object -Unique).Count
# Read the seasons off what was PLANNED, not off $Season - with a -SeasonMap there is more
# than one, and $width no longer survives the loop as a single value either.
$sorted = @($seasonsUsed | Sort-Object)
$seasonText = switch ($sorted.Count)
{
    0       { "Season $Season" }
    1       { "Season $($sorted[0])" }
    default { 'Seasons ' + ($sorted -join ', ') }
}
$digits = if ($sorted.Count -eq 0) { '2' }
          else { (@($sorted | ForEach-Object { $widthBySeason[$_] } | Sort-Object -Unique)) -join '/' }
$header = if ($videoCount -eq $folderCount)
{
    '{0}, {1} episode folder(s), {2} file(s), episode numbers {3} digits' -f
        $seasonText, $folderCount, $plan.Count, $digits
}
else
{
    '{0}, {1} episode folder(s) holding {2} video(s), {3} file(s), episode numbers {4} digits' -f
        $seasonText, $folderCount, $videoCount, $plan.Count, $digits
}
Write-Host $header -ForegroundColor Cyan

if ($targets.Count -gt 0)
{
    $shown = @($targets.Keys | Sort-Object | ForEach-Object {
        'E{0} -> S{1:d2}E{2:d2}' -f $_, $targets[$_].Season, $targets[$_].Episode })
    Write-Host ('Remapped by -SeasonMap: ' + ($shown -join '   ')) -ForegroundColor Cyan
}

if ($skipped.Count -gt 0)
{
    Write-Host 'Skipped (no episode number - specials/OVAs belong in their own S00 folder):' -ForegroundColor Yellow
    $skipped | ForEach-Object { "    $_" }
}

# Reported, not silent: "left alone" and "was not there" must not look the same.
if ($ignored.Count -gt 0)
{
    Write-Host 'Left alone (.ignore present - your own marker folders):' -ForegroundColor Yellow
    $ignored | ForEach-Object { "    $_" }
}

if ($extraDir.Count -gt 0)
{
    Write-Host "Left alone (Jellyfin extras folder - the server reads these itself):" -ForegroundColor Yellow
    $extraDir | ForEach-Object { "    $_" }
}

if ($problems.Count -gt 0)
{
    Write-Host ''
    Write-Host 'REFUSED - fix these first, nothing was touched:' -ForegroundColor Red
    $problems | ForEach-Object { "    $_" }
    exit 1
}

$plan | Group-Object { Split-Path $_.From -Parent } | ForEach-Object {
    $_.Group | ForEach-Object { '  {0,-11} {1}' -f $_.Kind, (Split-Path $_.To -Leaf) }
}

if (-not $Apply)
{
    Write-Host ''
    Write-Host 'Dry run - nothing moved. Re-run with -Apply.' -ForegroundColor Yellow
    return
}

# ---------------------------------------------------------------- apply

# The journal goes down BEFORE the first move. A rename without a way back is a rename
# you only get one attempt at.
if (-not (Test-Path -LiteralPath $script:JournalDir)) { $null = New-Item -ItemType Directory -Path $script:JournalDir }
$stamp   = [datetime]::UtcNow.ToString('yyyyMMdd-HHmmss', [cultureinfo]::InvariantCulture)
$journal = Join-Path $script:JournalDir "flatten-$rootName-$stamp.json"
$json = ConvertTo-Json -InputObject @($plan | Select-Object From, To, Size, Kind) -Depth 4
[System.IO.File]::WriteAllText($journal, $json, [System.Text.UTF8Encoding]::new($false))
$check = @(Get-Content -LiteralPath $journal -Raw | ConvertFrom-Json)
if ($check.Count -ne $plan.Count) { throw "journal did not round-trip ($($check.Count) of $($plan.Count)) - refusing to move anything" }
Write-Host ''
Write-Host "Journal: $journal  ($($check.Count) entries, read back and verified)" -ForegroundColor DarkCyan

foreach ($step in $plan)
{
    Move-Item -LiteralPath $step.From -Destination $step.To
    $after = (Get-Item -LiteralPath $step.To).Length
    if ($after -ne $step.Size) { throw "size mismatch after move: $($step.To) - $after vs $($step.Size)" }
}
Write-Host ''
Write-Host ("Moved {0} file(s), every size verified." -f $plan.Count) -ForegroundColor Green
Write-Host ("Undo with:  .\Flatten-EpisodeFolders.ps1 -Undo '{0}'" -f $journal) -ForegroundColor DarkGray

Write-Host ''
Write-Host 'Now-empty folders. Delete them BEFORE telling Jellyfin anything -' -ForegroundColor Yellow
Write-Host 'a refresh over a folder that is still there leaves a dead entry behind.' -ForegroundColor Yellow
foreach ($dir in Get-ChildItem -LiteralPath $root -Directory)
{
    $left = @(Get-ChildItem -LiteralPath $dir.FullName -Recurse -File).Count
    '  [{0,-14}] {1}' -f $(if ($left -eq 0) { 'empty' } else { "HAS $left FILE(S)" }), $dir.Name
}
