#Requires -Version 7.0
<#
    The "series shows fewer than it holds" tab.

    THE PROBLEM THIS FILE HAD TO SOLVE FIRST: the finding is a fault in the library, not a
    property of it, so once the three broken series are repaired there is nothing left to find
    and every "it reports X" guard becomes unfireable - the same trap check-titleshift fell
    into, where three guards stayed green while the scan was broken in three places.

    An empty result and a prefilter that silently stopped selecting anything look exactly
    alike from the outside. So the scan says its candidate count out loud, and that number is
    what this file checks. It comes from the 375 episodes with a missing or dangling parent,
    which are a NORMAL feature of this library - a healthy series has 19 of them - so it stays
    well above zero whether or not anything is broken. If the field ever stops arriving, or the
    query is mistyped, or an invalid Fields value voids the list, the count collapses to zero
    and this check goes red while the row count would not have moved.

    Four things:

      1. the scan ran and wrote output
      2. it examined a plausible number of candidates    (the guard that survives a repair)
      3. it verified far fewer series than exist          (the whole point of the prefilter)
      4. every reported row is shaped correctly

    Measured 2026-08-30, before the repair: 29 of 1,584 series verified, from 375 episodes,
    3 rows - NCIS: Origins 18 of 18, Redo of Healer 12 of 12, Special 7 12 of 12, all showing
    nothing at all. After a repair the rows go away and points 2 and 3 carry the file.

    And that is not a hope: the three were repaired the same day and this file was run again.
    0 rows, still PASSED, on 26 of 1,584 series from 333 episodes. The drop of exactly 42
    parentless episodes - 375 minus 333 - is the 18 plus 12 plus 12 that came back, which is
    a pleasant way to confirm that the count measures what it claims to.

    Read-only. About 20 s: two library queries plus one request per candidate.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'

. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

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

'  {0} rows in {1:N1} s' -f $real.Count, $w.Elapsed.TotalSeconds
foreach ($r in $real) { '    {0,-44} {1}' -f $r.Series, $r.Finding }
''

$fail = 0

# 1. and 2. The line the scan prints about itself. Parsed rather than assumed - if the wording
#    changes this goes red, which is the correct outcome for a check that depends on it.
$m = [regex]::Match($scanSaid, 'invisible: (\d+) of (\d+) series to verify, from (\d+) episodes')
if (-not $m.Success)
{
    '  FAILED  the scan did not report its candidate count - this check cannot judge anything'
    $fail++
}
else
{
    $kandidaten = [int]$m.Groups[1].Value
    $serien = [int]$m.Groups[2].Value
    $folgen = [int]$m.Groups[3].Value
    '  ok      the scan reported its own numbers: {0} of {1} series, {2} episodes' -f $kandidaten, $serien, $folgen

    # The guard that survives a repair - and the floor is 1, not the 100 and 5 it was written
    # with. Both numbers count a DEFECT in the library, so they are meant to fall: 375 episodes
    # and 29 series on 2026-08-30, 65 and 7 on 2026-09-02 after orphaned entries were removed.
    # The check went red for the one reason a check must never go red, and the numbers were the
    # only thing that had changed.
    #
    # What is actually being asked here is whether the prefilter still SELECTS - the scan's own
    # remark says so ("with nothing wrong this check reports no rows, and then an empty result
    # and a prefilter that silently stopped selecting look exactly alike"). Only zero answers
    # that, so only zero fails. The magnitude is printed and judged nowhere.
    #
    # The day the library holds none of these at all, this stops being answerable from live data
    # and needs an invented case, the way check-flatten's rank 0 got one on 2026-09-02.
    if ($folgen -ge 1) { '  ok      {0} episodes with a missing or dangling parent (375 on 2026-08-30, falling)' -f $folgen }
    else { '  FAILED  no such episodes at all - the ParentId field is not arriving, or the library is finally clean' ; $fail++ }

    if ($kandidaten -ge 1) { '  ok      {0} candidate series (29 on 2026-08-30, falling)' -f $kandidaten }
    else { '  FAILED  no candidate series at all - the prefilter selected nothing' ; $fail++ }

    # 3. The prefilter has to actually filter. Verifying every series would work and cost 64 s
    #    instead of 22; if this ratio ever approaches 1 the saving is gone and nobody would
    #    notice from the results alone.
    if ($serien -ge 500 -and $kandidaten -le ($serien / 10))
    {
        '  ok      the prefilter cut {0} series to {1}' -f $serien, $kandidaten
    }
    else { '  FAILED  prefilter cut {0} to {1} - that is no longer a saving' -f $serien, $kandidaten; $fail++ }
}

# 4. Shape. Cheap, and it fires if the row ever loses the link or the arithmetic goes wrong.
$kaputt = @($real | Where-Object {
    [string]::IsNullOrEmpty($_.ItemId) -or
    [string]::IsNullOrEmpty($_.JellyfinFolder) -or
    $_.Finding -notmatch '^\d+ of \d+ '
})
if ($kaputt.Count -eq 0) { '  ok      every row carries an item id, a folder and a count' }
else { '  FAILED  {0} malformed row(s), e.g. {1}' -f $kaputt.Count, $kaputt[0].Series; $fail++ }

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
