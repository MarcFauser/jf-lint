#Requires -Version 7.0
<#
    The "folders holding nothing" tab.

    One stage only - there is no plugin route for it yet - so what has to be checked is not
    that two stages agree but that the rule itself is the right one. Four things:

      1. it finds what was found on the disk by hand   (positive control)
      2. it does NOT report a folder that holds films  (the control that can fail)
      3. no row offers to delete anything              (safety, and easy to break later)
      4. every row links to its item

    Point 2 is the one worth having. A check that reported every folder would pass point 1
    perfectly and be worthless, and that is exactly the shape of a guard that cannot fire.

    Why this one drives the EXE rather than loading the dll into a runspace like its
    neighbours: [JfLint.Session]::Open compiles the .csx config with Roslyn, and PowerShell 7.6
    has already loaded a Microsoft.CodeAnalysis of its own, so the load fails with "the located
    assembly's manifest definition does not match the assembly reference". That is not specific
    to this check - the same three lines fail for every acceptance script that starts a session
    - but a check that cannot run is worth nothing, and --scan/--out is the same code path
    without the conflict.

    Read-only. The scan took 1.9 s on 2026-12-21 (Jellyfin 12.4 on NVMe). In August 2026 this
    said "about nine minutes", on a different server setup; the two are not a comparison.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'

# Refuse to test a stale build. jf-lint.cmd would rebuild by itself, but then the check would
# be judging code that appeared after it started rather than the build it was pointed at.
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

$out = Join-Path $root 'tmp\check-childless.json'
if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Force }

$w = [System.Diagnostics.Stopwatch]::StartNew()
# Kept rather than sent to Out-Null. When the scan fails, this text IS the diagnosis - the tool
# names the server and says it could not be reached - and discarding it left the check
# reporting a symptom with the cause gone. Measured 2026-08-24 with the server down: six lines
# of log, of which the only content was "the scan wrote no output at all". Nothing in there
# said why, so the failure was indistinguishable from a broken scan.
$scanSaid = & (Join-Path $root 'jf-lint.cmd') --scan childless --out $out 2>&1 | Out-String
$w.Stop()

if (-not (Test-Path -LiteralPath $out)) {
    '  FAILED  the scan wrote no output at all'
    foreach ($line in @($scanSaid -split "`r?`n" | Where-Object { $_.Trim().Length -gt 0 })) {
        '          {0}' -f $line.Trim()
    }
    exit 1
}

# Read the raw text and convert it here rather than trusting a helper: @(Invoke-...) style
# wrapping is what once turned an empty result into a count of one.
$rows = @(ConvertFrom-Json ([System.IO.File]::ReadAllText($out)))
$real = @($rows | Where-Object { -not $_.IsPlaceholder })

'  {0} rows in {1:N1} s' -f $real.Count, $w.Elapsed.TotalSeconds
foreach ($g in (@($real | ForEach-Object { $_.Group }) | Group-Object | Sort-Object Count -Descending)) {
    '    {0,-16} {1,4}' -f $g.Name, $g.Count
}
''

$fail = 0
$names = @($real | ForEach-Object { $_.Series })

# 1. Positive control, measured against the DISK rather than against the scan. First on
#    2026-08-10, before the check existed: 96 folders under Movies with nothing playable below
#    them, 95 holding only a checksum.blake2s and one a 9.7 GB release that was never extracted.
#    Again on 2026-12-21, walking every folder under the 27 Movies paths on the shares: 2,218
#    folders, 94 with no video file below them, every one holding nothing but checksum.blake2s,
#    all on one disk (its Movies\1080p and Movies\720p) - and the scan's 94 rows were the same
#    94 folders, name for name. The number moves when the library does, so this asks for the
#    order of magnitude and for two folders by name.
$movies = @($real | Where-Object { $_.Group -eq 'Movies' }).Count
if ($movies -ge 90) { '  ok      Movies: {0} rows (the disk said 94 on 2026-12-21)' -f $movies }
else { '  FAILED  Movies: {0} rows, expected about 94' -f $movies; $fail++ }

# One from each quality folder, both seen on the disk on 2026-12-21 holding nothing but
# checksum.blake2s. The two named here until then were fixed in the library and are no longer
# findings: the user deleted Transformers.2007...-EFQ on 2026-09-30, and
# Captain.Marvel.2019...-PsO has its film unpacked now. A name that goes red here is a folder
# that was cleaned up - check it on the disk, then replace it with one that still is a finding.
foreach ($name in 'Dragon.Wars.BluRay.720p.AC3.German.x264',
                  'Wir.Waren.Helden.German.2002.DTS.BluRay.1080p.x264-x264Crew') {
    if ($names -contains $name) { '  ok      found {0}' -f $name }
    else { '  FAILED  did not find {0}' -f $name; $fail++ }
}

# What this list can no longer show. Transformers held a Tonspur subfolder and nothing else,
# which is why the rule is "nothing playable below it" and not "no children": counting
# children cleared Transformers while the folder showed nothing all the same, 95 against 96.
# On 2026-12-21 no empty folder on the disk had a subfolder (0 of 94), and the scan switched
# to "no children" on purpose (every item below a folder counted as content, folders too)
# passed this check with the same 94 rows. That case is not in the library any more, so nothing here can catch it.

# 2. The control that can fail. This folder holds films (20 in August 2026, 27 video files on
#    the disk on 2026-12-21), so a check that listed every folder, or one that only looked one
#    level down, would report it.
$wrong = @($names | Where-Object { $_ -like 'Bud.Spencer*' })
if ($wrong.Count -eq 0) { '  ok      the Bud Spencer collection folder is not reported' }
else { '  FAILED  reported a folder that holds films: {0}' -f $wrong[0]; $fail++ }

# 3. Safety. The fix for these is on the disk; removing the library entry changes nothing and
#    the next scan brings it straight back. A row that cannot be fixed by deleting must not
#    offer to delete - Victims is what the removal acts on.
$victims = @($real | Where-Object { @($_.Victims).Count -gt 0 }).Count
if ($victims -eq 0) { '  ok      no row offers to delete anything' }
else { '  FAILED  {0} row(s) carry victims' -f $victims; $fail++ }

# 4. And the link has to point somewhere, which is the other half of the same decision.
$noId = @($real | Where-Object { [string]::IsNullOrEmpty($_.ItemId) }).Count
if ($noId -eq 0) { '  ok      every row links to its item' }
else { '  FAILED  {0} row(s) have no item id' -f $noId; $fail++ }

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
