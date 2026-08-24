#Requires -Version 7.0
<#
    Positive control for the "same group, other occurrence" exemption in
    acceptance\check-csharp-log.ps1.

    The live run cannot prove it: on a day where both implementations happen to pick the same
    representative, the exemption never fires and the check is green for a reason that has
    nothing to do with it. Measured 2026-08-24 - "same group, other occurrence shown : 0".

    So the comparison loop is lifted OUT OF THE SHIPPING FILE by text and fed made-up rows.
    Same trick the check itself uses on the PowerShell scriptblock, and for the same reason:
    a copy of the logic would drift and then test itself.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = [System.IO.Path]::GetDirectoryName($PSScriptRoot)
$src = [System.IO.File]::ReadAllText((Join-Path $root 'acceptance\check-csharp-log.ps1'))

$from = $src.IndexOf('function Pattern([string]$msg)')
$to = $src.IndexOf("'  same group, other occurrence shown")
if ($from -lt 0 -or $to -lt 0 -or $to -le $from) { '  FAILED  could not lift the loop out'; exit 1 }

$block = [scriptblock]::Create(
    $src.Substring($from, $to - $from) + "`n[pscustomobject]@{ Diffs = `$diffs; Same = `$sameGroup }")

$fields = [ordered]@{ Group = 'Group'; Series = 'Series'; Finding = 'Finding'; SortKey = 'SortKey'
                     JellyfinFolder = 'JellyfinFolder'; Sort1 = 'Rank'; IsPlaceholder = 'IsPlaceholder' }

function PsRow($finding, $folder, $sortKey) {
    [pscustomobject]@{ Group = 'Errors (2)'; Series = 'Errors'; Finding = $finding
                       SortKey = $sortKey; JellyfinFolder = $folder; Sort1 = 0; IsPlaceholder = $false } }

function CsRow($finding, $folder, $sortKey) {
    [pscustomobject]@{ Group = 'Errors (2)'; Series = 'Errors'; Finding = $finding
                       SortKey = $sortKey; JellyfinFolder = $folder; Rank = 0; IsPlaceholder = $false } }

$fail = 0
function Case([string]$what, $psRows, $csRows, [int]$wantDiffs, [int]$wantSame) {
    $ps = @($psRows); $cs = @($csRows)

    # [-1], not the bare call: the lifted block also prints its "row N field X" report, so the
    # pipeline carries those lines and the counts object is the LAST thing on it.
    $r = @(& $block)[-1]
    $ok = ($r.Diffs -eq $wantDiffs) -and ($r.Same -eq $wantSame)
    if ($ok) { '  ok      {0}' -f $what }
    else { '  FAILED  {0} - diffs {1} (want {2}), same {3} (want {4})' -f $what, $r.Diffs, $wantDiffs, $r.Same, $wantSame
           $script:fail++ }
}

$key = '999997 2026-08-23 23:29:13.399 +02:00'

# A) nothing differs at all.
Case 'identical rows pass' `
    (PsRow 'No series found for remote id: "326359"' '/JFLint/A' $key) `
    (CsRow 'No series found for remote id: "326359"' '/JFLint/A' $key) 0 0

# B) THE CASE THIS EXISTS FOR: another line out of the same group. Message and the path read
#    off it both differ, and neither is a defect.
Case 'other occurrence, message AND path exempt' `
    (PsRow 'No series found for remote id: "326359"' '/JFLint/FileNameTitleDB' $key) `
    (CsRow 'No series found for remote id: "tt39140468"' '/JFLint/DuplicateEpisodeDB' $key) 0 1

# C) THE ONE THAT MUST STILL FAIL: same line, different path. Nothing excuses that - it would
#    be a bug in extracting the path, which is what this check is for.
Case 'same message, different path is REPORTED' `
    (PsRow 'No series found for remote id: "326359"' '/JFLint/A' $key) `
    (CsRow 'No series found for remote id: "326359"' '/JFLint/B' $key) 1 0

# D) a different message altogether is not "the same group".
Case 'different pattern is REPORTED' `
    (PsRow 'No series found for remote id: "326359"' '/JFLint/A' $key) `
    (CsRow 'The WebRootPath was not found: "/x"' '/JFLint/A' $key) 1 0

# E) SortKey is not exempt even on an exempt row: two occurrences tie BECAUSE their stamps are
#    equal, so a differing key means something else moved.
Case 'other occurrence but SortKey differs is REPORTED' `
    (PsRow 'No series found for remote id: "326359"' '/JFLint/A' $key) `
    (CsRow 'No series found for remote id: "tt39140468"' '/JFLint/A' '999997 2026-08-23 23:31:00.000 +02:00') 1 1

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
