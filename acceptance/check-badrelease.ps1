#Requires -Version 7.0
<#
    The "bad release" tab.

    One stage, so what has to be checked is not that two stages agree but that the RULE is
    right. Five things, and the middle two are the ones worth having:

      1. it finds the four releases found by hand      (positive control)
      2. it does NOT report the two .ts files          (the guard that can fail)
      3. it does NOT report High Lane / Horizon Line   (the other guard that can fail)
      4. the two groups are separated
      5. every row links to its item, and none offers to delete anything

    Points 2 and 3 are the reason this file exists. A matcher that reported every film would
    pass point 1 perfectly and be worthless - and both of these were REAL false positives during
    development, not hypotheticals:

      - Cherry.2000.1987...h264-msd.ts and Wing.Commander.1999...h264-msd.ts are HDTV recordings
        stored as MPEG transport streams. The .ts EXTENSION made them look like telesyncs, and
        the first version of the scan reported both.
      - "LiNE" was very nearly added next to LD, and it matches the TITLES High Lane and
        Horizon Line. It is not in the token list, and point 3 is what keeps it out.

    KNOWN LIMIT of points 2 and 3: they prove those four titles are not REPORTED, not that they
    are still in the library. All four were measured present on 2026-08-25. If any of them ever
    leaves the library its guard becomes vacuous without failing - a silent hole, so if one is
    removed on purpose, replace it with another film of the same shape rather than deleting the
    line.

    Read-only. Fast: about three seconds, one library query.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'

. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

$out = Join-Path $root 'tmp\check-badrelease.json'
if (Test-Path -LiteralPath $out) { [System.IO.File]::Delete($out) }

$w = [System.Diagnostics.Stopwatch]::StartNew()
# Kept rather than discarded: when the scan fails, this text IS the diagnosis - it names the
# server and says it could not be reached.
$scanSaid = & (Join-Path $root 'jf-lint.cmd') --scan badrelease --out $out 2>&1 | Out-String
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

# Read the raw text and convert here rather than trusting a helper: @(Invoke-...) style wrapping
# is what once turned an empty result into a count of one.
$rows = @(ConvertFrom-Json ([System.IO.File]::ReadAllText($out)))
$real = @($rows | Where-Object { -not $_.IsPlaceholder })

'  {0} rows in {1:N1} s' -f $real.Count, $w.Elapsed.TotalSeconds
foreach ($g in (@($real | ForEach-Object { $_.Group }) | Group-Object | Sort-Object Count -Descending))
{
    '    {0,-46} {1,4}' -f $g.Name, $g.Count
}
''

$fail = 0

# Everything the rule looked at, so the guards below can search one place. Folder AND file,
# because the scan reads both - a guard that only looked at the file name would pass while the
# scan matched on the folder.
$haystacks = @($real | ForEach-Object {
    $windows = $_.JellyfinFolder.Replace([char]47, [char]92)
    [System.IO.Path]::GetFileName([System.IO.Path]::GetDirectoryName($windows)) + '|' +
    [System.IO.Path]::GetFileName($windows)
})

# 1. Positive control. Measured by hand against the whole library on 2026-08-25: exactly four
#    entries carry a picture tag, and these are they. Named individually rather than counted,
#    because a count would still pass if the rule found four different ones.
foreach ($name in 'Oppenheimer', 'M3GAN', 'Ich.Einfach.Unverbesserlich.4', 'Der.Super.Mario.Galaxy.Film')
{
    $hit = @($haystacks | Where-Object { $_ -like "*$name*" })
    if ($hit.Count -gt 0) { '  ok      found {0}' -f $name }
    else { '  FAILED  did not find {0}' -f $name; $fail++ }
}

# 2. The extension guard. Both are HDTV recordings that merely END in .ts.
foreach ($name in 'Cherry.2000', 'Wing.Commander')
{
    $wrong = @($haystacks | Where-Object { $_ -like "*$name*" })
    if ($wrong.Count -eq 0) { '  ok      {0} is not reported (.ts is an extension, not a tag)' -f $name }
    else { '  FAILED  reported an HDTV .ts file: {0}' -f $wrong[0]; $fail++ }
}

# 3. The title guard. "Line" is part of the name in both, and LiNE is not a token for exactly
#    this reason.
foreach ($name in 'High.Lane', 'Horizon.Line')
{
    $wrong = @($haystacks | Where-Object { $_ -like "*$name*" })
    if ($wrong.Count -eq 0) { '  ok      {0} is not reported (the word is in the title)' -f $name }
    else { '  FAILED  matched a word inside a title: {0}' -f $wrong[0]; $fail++ }
}

# 4. Two groups, and both populated. The counts move with the library, so this asks that the
#    split exists and that the severe group is not empty rather than for exact numbers.
$groups = @(@($real | ForEach-Object { $_.Group }) | Select-Object -Unique)
if ($groups.Count -eq 2) { '  ok      both groups present' }
else { '  FAILED  expected two groups, found {0}' -f $groups.Count; $fail++ }

# Counted by GROUP rather than by the wording of the finding. The rows arrive sorted by rank,
# so the first row's group is the severe one - and that holds in either language, where a match
# on the sentence would not. An earlier version of this line matched on "recording of a
# screening", and shortening that sentence to fit its column would have broken the check for a
# reason that has nothing to do with what it is checking.
$firstGroup = $real[0].Group
$picture = @($real | Where-Object { $_.Group -eq $firstGroup }).Count
if ($picture -ge 4) { '  ok      {0} picture-tag rows (four were measured on 2026-08-25)' -f $picture }
else { '  FAILED  {0} picture-tag rows, expected at least four' -f $picture; $fail++ }

# 5. The link has to point somewhere, and nothing here may offer a deletion: the fix for a bad
#    release is a better file, and dropping the library entry would change nothing while the
#    next scan brings it straight back.
$noId = @($real | Where-Object { [string]::IsNullOrEmpty($_.ItemId) }).Count
if ($noId -eq 0) { '  ok      every row links to its item' }
else { '  FAILED  {0} row(s) have no item id' -f $noId; $fail++ }

$victims = @($real | Where-Object { @($_.Victims).Count -gt 0 }).Count
if ($victims -eq 0) { '  ok      no row offers to delete anything' }
else { '  FAILED  {0} row(s) carry victims' -f $victims; $fail++ }

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
