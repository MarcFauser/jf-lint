#Requires -Version 7.0
<#
    The two tabs that hold a folder name against the file inside it.

    One scan fills both, so the first thing to check is that the rows actually SPLIT - a scan
    that put everything in one tab would leave the other saying "loading" for ever, and nothing
    on screen would say why.

    After that, three guards, and every one of them is a false positive that really happened
    while this was being built rather than a hypothetical:

      1. Der Zauberer von Oz   1488x1080 in 1080p. The first version measured the WIDTH and
                               reported 42 films, 41 of them 4:3 or narrow-format titles at full
                               height that are filed perfectly well. This is the guard that
                               turned that rule from width into the 16:9-equivalent height.
      2. a DVDRip folder       "DV" is a token for Dolby Vision, and DVDRip contains it. If the
                               matcher ever goes back to a substring search, every DVD rip in
                               the library lands in "name promises HDR" at once.
      3. an HDRip folder       "HDRip" is HD Rip and has nothing to do with HDR. Same failure
                               mode as above, from the other token.

    KNOWN LIMIT, the same one check-badrelease carries: these guards prove those titles are not
    REPORTED, not that they are still in the library. All were measured present on 2026-08-30.
    If one ever leaves, its guard goes quiet without failing - so replace it with another film
    of the same shape rather than deleting the line.

    Read-only, but NOT fast: one query for every movie and episode WITH MediaStreams, which is
    about 90 s. That field is why - it returns every track of every file, and 30,377 episodes of
    it is the most expensive request this tool makes. Both tabs are marked slow for the same
    reason.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'

. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

$out = Join-Path $root 'tmp\check-mediatags.json'
if (Test-Path -LiteralPath $out) { [System.IO.File]::Delete($out) }

$w = [System.Diagnostics.Stopwatch]::StartNew()
$scanSaid = & (Join-Path $root 'jf-lint.cmd') --scan mediatags --out $out 2>&1 | Out-String
$w.Stop()

if (-not (Test-Path -LiteralPath $out))
{
    '  FAILED  the scan wrote no output at all'
    foreach ($line in @($scanSaid -split "`r?`n" | Where-Object { $_.Trim().Length -gt 0 }))
    {
        '          {0}' -f $line.Trim()
    }
    exit 1
}

$rows = @(ConvertFrom-Json ([System.IO.File]::ReadAllText($out)))
$real = @($rows | Where-Object { -not $_.IsPlaceholder })

$hdr  = @($real | Where-Object { $_.TabKey -eq 'NameVsFile' })
$tier = @($real | Where-Object { $_.TabKey -eq 'QualityTier' })
$mix  = @($real | Where-Object { $_.TabKey -eq 'MixedQuality' })

'  {0} rows in {1:N1} s - {2} name vs file, {3} quality tier, {4} mixed quality' -f $real.Count, $w.Elapsed.TotalSeconds, $hdr.Count, $tier.Count, $mix.Count
foreach ($g in (@($real | ForEach-Object { $_.Group }) | Group-Object | Sort-Object Count -Descending))
{
    '    {0,-48} {1,4}' -f $g.Name, $g.Count
}
''

$fail = 0
function Check([string]$what, [bool]$ok, [string]$saw)
{
    if ($ok) { '  ok      {0}' -f $what }
    else { '  FAILED  {0} - saw: {1}' -f $what, $saw; $script:fail++ }
}

# The rows must reach ALL THREE tabs. Without this the split is untested, and a tab no row
# reaches is the failure that shows nothing at all on screen. Three since 2026-09-02: the
# mixed-quality tab is fed by this same pass.
Check 'rows reach all three tabs' ($hdr.Count -gt 0 -and $tier.Count -gt 0 -and $mix.Count -gt 0) ('{0} / {1} / {2}' -f $hdr.Count, $tier.Count, $mix.Count)
Check 'no row lands outside the three tabs' `
    (@($real | Where-Object { $_.TabKey -notin 'NameVsFile', 'QualityTier', 'MixedQuality' }).Count -eq 0) `
    ((@($real | Where-Object { $_.TabKey -notin 'NameVsFile', 'QualityTier', 'MixedQuality' } | ForEach-Object { $_.TabKey }) | Select-Object -Unique) -join ', ')

# Both directions have to exist in each tab, or the group split is not being exercised.
# The codec group is judged apart: until the JFLint plugin reports the codec it holds only a
# placeholder saying so, and a count of groups would flip on the day the plugin arrives. Its
# rules are checked on invented names in check-codecname.ps1.
# The Dolby Vision / HDR10+ group is left out of the row count for the other reason: it holds
# rows only while a name is actually wrong (2 on 2026-09-23), and a check betting on that goes
# red the day the folder is renamed (checks-pinned-to-library-defects). Its rules are checked
# on invented entries in check-hdrformat.ps1; here it only has to be there.
# The UHD group likewise: it is a search list that empties as better copies arrive, and it can
# be switched off (ReportUhdWithoutHdr); check-hdrformat.ps1 judges it on invented entries.
$codecTitle = 'The codec in the name is wrong'
$formatTitle = 'Name promises Dolby Vision or HDR10+'
$uhdTitle = 'Name says UHD, the file is not HDR'
$older = @(@($hdr | Where-Object { $_.Group -notlike "$codecTitle*" -and $_.Group -notlike "$formatTitle*" -and $_.Group -notlike "$uhdTitle*" } | ForEach-Object { $_.Group }) | Select-Object -Unique)
Check 'the name tab has its three older groups' ($older.Count -eq 3) ($older -join ' | ')
$allGroups = @(@($rows | Where-Object { $_.TabKey -eq 'NameVsFile' } | ForEach-Object { $_.Group -replace ' \(\d+\)$', '' }) | Select-Object -Unique)
Check 'all six groups are there, with rows or held open' ($allGroups.Count -eq 6) ($allGroups -join ' | ')

# The scene rule the silent group follows: a UHD.BluRay name carries HDR without saying so, so
# none may be listed as silent. Counted first, so the guard cannot pass on an empty library.
$silentTitle = 'File is HDR, the name says nothing'
$uhdNames = @($real | Where-Object { $_.JellyfinFolder -match '(?i)UHD[.\-_ ]*BLU[.\-_ ]?RAY' })
Check 'no UHD.BluRay name is listed as silent about HDR' (
    @($hdr | Where-Object { $_.Group -like "$silentTitle*" -and $_.JellyfinFolder -match '(?i)UHD[.\-_ ]*BLU[.\-_ ]?RAY' }).Count -eq 0) (
    '{0} listed; UHD.BluRay rows in the tab: {1}' -f @($hdr | Where-Object { $_.Group -like "$silentTitle*" -and $_.JellyfinFolder -match '(?i)UHD[.\-_ ]*BLU[.\-_ ]?RAY' }).Count, $uhdNames.Count)
# Named, because the guard above passes on a library without such a film just as well.
# Blade.Runner.2049.2017.German.AC3D.DL.2160p.UHD.BluRay.x265-SPECTRE is HDR10 and silent.
Check 'does not list Blade.Runner.2049 as silent (UHD.BluRay, rule 17.7)' (
    @($hdr | Where-Object { $_.Group -like "$silentTitle*" -and $_.JellyfinFolder -like '*Blade.Runner.2049*' }).Count -eq 0) 'listed'
$codecRows = @($hdr | Where-Object { $_.Group -like "$codecTitle*" })
$codecNote = @($rows | Where-Object { $_.TabKey -eq 'NameVsFile' -and $_.IsPlaceholder -and $_.Group -like "$codecTitle*" })
Check 'the codec group is filled, or says it was not checked' (
    $codecRows.Count -gt 0 -or ($codecNote.Count -eq 1 -and $codecNote[0].Finding -like '*not checked*')) (
    '{0} rows, {1} placeholder(s): {2}' -f $codecRows.Count, $codecNote.Count, (($codecNote | ForEach-Object { $_.Finding }) -join ' | '))
Check 'the tier tab has two groups' (@(@($tier | ForEach-Object { $_.Group }) | Select-Object -Unique).Count -eq 2) `
    ((@($tier | ForEach-Object { $_.Group }) | Select-Object -Unique) -join ' | ')

''
# Positive controls, named individually. A count would still pass if the rule found different
# films. Measured by hand against the library on 2026-08-30. Blade Runner 2049 was the third
# until 2026-09-23 - a silent 2160p.UHD.BluRay name, which scene rule 17.7 makes right; it is
# the named negative control of that rule further down. Fullmetal Alchemist left on 2026-09-29:
# the H265-WAYNE release with an h264 file inside was replaced by one whose name says H264, so
# the check went red because the library was fixed. The same case is checked on an invented
# name in check-codecname.ps1, which no repair can take away (checks-pinned-to-library-defects).
$namen = @($real | ForEach-Object { $_.JellyfinFolder })
foreach ($n in @('Kingsman.The.Golden.Circle'))
{
    Check ('reports {0}' -f $n) (@($namen | Where-Object { $_ -like "*$n*" }).Count -gt 0) 'not reported'
}

# One per group, so no group can go quiet without a check noticing. Each was measured by hand
# on 2026-08-30: The Man in the High Castle is the single episode whose name promises HDR over
# an SDR stream, Mushi-Shi is named 720p at 1024x576, and Der Schwarm is HDR with a silent name.
foreach ($g in @(
        @{ N = 'The.Man.in.the.High.Castle'; G = 'name promises HDR' }
        @{ N = 'Mushishi';                   G = 'resolution in the name is wrong' }
        @{ N = 'Der.Schwarm';                G = 'HDR with a silent name' }))
        {
    Check ('reports {0} ({1})' -f $g.N, $g.G) `
        (@($namen | Where-Object { $_ -like "*$($g.N)*" }).Count -gt 0) 'not reported'
}

# Episodes have to be in there at all. The scan asked for movies only until 2026-08-30, and
# that gap was invisible: every count looked plausible because movies alone produce findings.
Check 'episodes reach the name tab' `
    (@($hdr | Where-Object { $_.JellyfinFolder -match '(?i)/Series/|/Anime Series/' }).Count -gt 0) 'no episode row'

# And the other way for the tier tab, which is deliberately movies only. Letting episodes in
# gave 1,084 rows against 13 - a series folder's level is chosen once for the whole run while
# its episodes vary, so every one of them was a non-finding. This is the guard that keeps that
# from creeping back in, and it can only fail if it does.
Check 'the tier tab holds no episode' `
    (@($tier | Where-Object { $_.JellyfinFolder -match '(?i)/Series/|/Anime Series/' }).Count -eq 0) `
    ('{0} episode row(s)' -f @($tier | Where-Object { $_.JellyfinFolder -match '(?i)/Series/|/Anime Series/' }).Count)

''
# --- the three guards, all of them real false positives during development ---
foreach ($g in @(
        @{ N = 'Der.Zauberer.von.Oz'; W = 'a 4:3 film at 1488x1080 is properly filed 1080p' }
        @{ N = 'Vom.Winde.verweht';   W = 'same shape, 1480x1080' }))
        {
    Check ('does not report {0} ({1})' -f $g.N, $g.W) `
        (@($namen | Where-Object { $_ -like "*$($g.N)*" }).Count -eq 0) 'reported'
}

# DVDRip and HDRip must not be read as DV / HDR. Both are counted first, so a guard cannot pass
# because the library happens to hold none of them.
$alleDvd = @($namen | Where-Object { $_ -match '(?i)DVDRip' })
$hdrGroupLies = if ($hdr.Count -gt 0) { $hdr[0].Group } else { '' }
$luegen = @($hdr | Where-Object { $_.Group -eq $hdrGroupLies })
Check 'no DVDRip folder is read as a DV tag' `
    (@($luegen | Where-Object { $_.JellyfinFolder -match '(?i)DVDRip' }).Count -eq 0) `
    (($alleDvd | Select-Object -First 1) -join '')
Check 'no HDRip folder is read as an HDR tag' `
    (@($luegen | Where-Object { $_.JellyfinFolder -match '(?i)HDRip' }).Count -eq 0) 'reported'

''
Check 'every row links to its item' (@($real | Where-Object { [string]::IsNullOrEmpty($_.ItemId) }).Count -eq 0) `
    ('{0} without id' -f @($real | Where-Object { [string]::IsNullOrEmpty($_.ItemId) }).Count)
Check 'no row offers to delete anything' (@($real | Where-Object { @($_.Victims).Count -gt 0 }).Count -eq 0) 'has victims'

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
