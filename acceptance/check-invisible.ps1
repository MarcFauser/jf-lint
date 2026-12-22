#Requires -Version 7.0
<#
    The "series shows fewer than it holds" tab.

    THE RULE IS JUDGED ON AN INVENTED LIBRARY, the live numbers only reported - since 2026-12-22.
    The finding is a fault in the library, not a property of it, so once the broken series are
    repaired there is nothing left to find. This file first leaned on the prefilter's candidate
    count instead: 29 of 1,584 series on 2026-08-30, from 375 episodes with a missing or dangling
    parent. That number is a defect count too - it fell to 7 series, and in December to 0 - and the
    check went red over a clean library.

    It also claimed that a zero would mean "the ParentId field is not arriving". It would not: an
    episode without the field IS an episode without a parent, so a lost field makes every series a
    candidate and the ratio below goes red. Zero means clean, and nothing else.

    What the invented library asks, end to end through the shipped scan (invented-library.ps1):

      1. a series that lists none of its episodes, and one that lists some, are reported - the
         worst first
      2. a series whose episodes merely lack a parent but are all listed is not
      3. the expensive question is asked of the suspects ONLY - that is the whole point of the
         prefilter, and it is read off the requests

    On the live library: the scan still says its own numbers, the prefilter still filters, and
    every reported row is shaped correctly. None of the three can go red by tidying.

    Read-only. Two library queries plus one request per candidate.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'

. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
. (Join-Path $PSScriptRoot 'invented-library.ps1')
Assert-FreshBuild $dll

$fail = 0

'--- the rule on an invented library ---'
Import-InventedLibrary $dll

# One episode: its series, the parent it hangs off ('' for none) and whether a file backs it.
function Episode([string]$Id, [string]$Series, [string]$Parent, [bool]$File = $true)
{
    $e = @{ Id = $Id; Type = 'Episode'; Name = $Id; SeriesId = $Series; SeriesName = 'Serie ' + $Series }
    if ($Parent) { $e.ParentId = $Parent }
    if ($File) { $e.Path = '/m/{0}.S01.German-GRP/{1}.mkv' -f $Series, $Id }
    return $e
}

$library = @(
    @{ Id = 'fine-s1'; Type = 'Season'; Name = 'Season 1' }, @{ Id = 'virtual-s1'; Type = 'Season'; Name = 'Season 1' }
    @{ Id = 'flat'; Type = 'Series'; Name = 'Serie flat' }

    # Nothing hangs off anything and nothing is listed. The server does name one entry under
    # "lost" - a missing episode, which has no path and does not count.
    (Episode 'lost-1' 'lost' ''), (Episode 'lost-2' 'lost' ''), (Episode 'lost-3' 'lost' ''), (Episode 'lost-v' 'lost' '' $false)
    # More of the same, so it has to come first.
    (Episode 'gone-1' 'gone' ''), (Episode 'gone-2' 'gone' ''), (Episode 'gone-3' 'gone' ''), (Episode 'gone-4' 'gone' '')
    # The parent is an id that no longer exists: one of three is still listed.
    (Episode 'half-1' 'half' 'deleted'), (Episode 'half-2' 'half' 'deleted'), (Episode 'half-3' 'half' 'deleted')
    # Parentless and healthy, like Cosmo & Wanda: the server lists all of them. A suspect, no row.
    (Episode 'quirk-1' 'quirk' ''), (Episode 'quirk-2' 'quirk' '')

    # Never asked about: a proper season, episodes straight under their series, and a series whose
    # only parentless entry is a missing episode.
    (Episode 'fine-1' 'fine' 'fine-s1'), (Episode 'fine-2' 'fine' 'fine-s1')
    (Episode 'flat-1' 'flat' 'flat')
    (Episode 'virtual-1' 'virtual' 'virtual-s1'), (Episode 'virtual-2' 'virtual' '' $false))

$made = New-InventedSession -Items $library -ListedUnder @{
    lost = @('lost-v'); gone = @(); half = @('half-2'); quirk = @('quirk-1', 'quirk-2')
    fine = @(); flat = @(); virtual = @()
}

$lang = $made.Session.Lang
$got = @(Get-InventedRow $made 'invisible' | ForEach-Object { '{0} of {1}|{2}|{3}|{4}|{5}' -f $_.Rank, $_.GroupTotal, $_.ItemId, $_.Series, $_.JellyfinFolder, $_.Finding })
Compare-Invented 'the series that hide episodes' -Invented $made -Fail ([ref]$fail) -Got $got -Want @(
    '0 of 2|gone|Serie gone|/m/gone.S01.German-GRP|' + $lang.T('TabInvisibleFinding', '4', '4', '0')
    '0 of 2|lost|Serie lost|/m/lost.S01.German-GRP|' + $lang.T('TabInvisibleFinding', '3', '3', '0')
    '1 of 1|half|Serie half|/m/half.S01.German-GRP|' + $lang.T('TabInvisibleFinding', '2', '3', '1'))

$askedAbout = @($made.Server.Asked | ForEach-Object { [regex]::Match($_, '[?&]parentId=([^&]+)') } |
    Where-Object { $_.Success } | ForEach-Object { $_.Groups[1].Value } | Sort-Object)
Compare-Invented 'the series asked about one by one' -Invented $made -Fail ([ref]$fail) -Got $askedAbout -Want @('gone', 'half', 'lost', 'quirk')

''
'--- the real library ---'
$out = Join-Path $root 'tmp\check-invisible.json'
if (Test-Path -LiteralPath $out) { [System.IO.File]::Delete($out) }

$w = [System.Diagnostics.Stopwatch]::StartNew()
# Kept, and here it is not only for diagnosis: the candidate count is IN this text.
$scanSaid = & (Join-Path $root 'jf-lint.cmd') --scan invisible --out $out 2>&1 | Out-String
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

'  live    {0} rows in {1:N1} s (reported, not judged)' -f $real.Count, $w.Elapsed.TotalSeconds
foreach ($r in $real) { '    {0,-44} {1}' -f $r.Series, $r.Finding }

# 1. The line the scan prints about itself. Parsed rather than assumed - if the wording changes
#    this goes red, which is the correct outcome for a check that depends on it.
$m = [regex]::Match($scanSaid, 'invisible: (\d+) of (\d+) series to verify, from (\d+) episodes')
if (-not $m.Success)
{
    '  FAILED  the scan did not report its candidate count - this check cannot judge anything'
    $fail++
}
else
{
    $candidates = [int]$m.Groups[1].Value
    $series = [int]$m.Groups[2].Value
    '  live    {0} candidate series, from {1} episodes with a missing or dangling parent (29 and 375 on 2026-08-30)' -f $candidates, [int]$m.Groups[3].Value

    # 2. The prefilter has to actually filter. Verifying every series would work and cost 64 s
    #    instead of 22; if this ratio ever approaches 1 the saving is gone and nobody would
    #    notice from the results alone. It is also what a ParentId that stopped arriving looks
    #    like, and an empty library query fails on the 500.
    if ($series -ge 500 -and $candidates -le ($series / 10))
    {
        '  ok      the prefilter cut {0} series to {1}' -f $series, $candidates
    }
    else { '  FAILED  prefilter cut {0} to {1} - that is no longer a saving' -f $series, $candidates; $fail++ }
}

# 3. Shape. Cheap, and it fires if the row ever loses the link or the arithmetic goes wrong.
$malformed = @($real | Where-Object {
    [string]::IsNullOrEmpty($_.ItemId) -or
    [string]::IsNullOrEmpty($_.JellyfinFolder) -or
    $_.Finding -notmatch '^\d+ of \d+ '
})
if ($malformed.Count -eq 0) { '  ok      every row carries an item id, a folder and a count' }
else { '  FAILED  {0} malformed row(s), e.g. {1}' -f $malformed.Count, $malformed[0].Series; $fail++ }

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
