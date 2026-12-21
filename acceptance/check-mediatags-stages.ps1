#Requires -Version 7.0
<#
    The two stages of the media-tag scan must produce the SAME findings.

    Why this exists as its own script: the fast stage reads /JFLint/MediaInfoDB, the slow one
    reads /Items?Fields=MediaStreams over HTTP. They are a real cross-check of each other -
    a database join against DTO serialisation, two transports and two code paths - and that is
    the whole reason the slow stage is kept after the fast one turned out to be 18x quicker.
    A cross-check that nothing verifies is just a slower way to get the same answer.

    What it does NOT check, and the distinction matters: both stages end in Jellyfin's own
    MediaStream.GetVideoColorRange(). If that derivation were wrong, both sides would be
    identically wrong and this script would still pass. It proves the TRANSPORT and the ROW
    SELECTION agree, not that the HDR values are right. For that there is ffprobe on the file,
    which is a third source; see the jellyfin-mediathek skill.

    It is deliberately separate from check-mediatags.ps1, which now runs in about 1 s. Folding
    the slow stage into it would put a minute back onto every routine run for a comparison that
    only needs to happen when the plugin route or the scan changes.

    Cost: about 55 s, almost all of it stage 3.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'

. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

$fail = 0
function Check([string]$what, [bool]$ok, [string]$saw)
{
    if ($ok) { '  ok      {0}' -f $what }
    else { '  FAILED  {0} - saw: {1}' -f $what, $saw; $script:fail++ }
}

$out = @{}
foreach ($stage in 1, 3)
{
    $file = Join-Path $root "tmp\check-mediatags-stage$stage.json"
    if (Test-Path -LiteralPath $file) { [System.IO.File]::Delete($file) }

    $w = [System.Diagnostics.Stopwatch]::StartNew()
    $said = & (Join-Path $root 'jf-lint.cmd') --scan mediatags --stage $stage --out $file 2>&1 | Out-String
    $w.Stop()

    if (-not (Test-Path -LiteralPath $file))
    {
        '  FAILED  stage {0} wrote no output at all' -f $stage
        foreach ($line in @($said -split "`r?`n" | Where-Object { $_.Trim().Length -gt 0 })) { '          {0}' -f $line.Trim() }
        exit 1
    }

    $rows = @(ConvertFrom-Json ([System.IO.File]::ReadAllText($file)))
    $out[$stage] = $rows
    '  stage {0}: {1,5} rows in {2,5:N1} s' -f $stage, $rows.Count, $w.Elapsed.TotalSeconds
}
''

# A row's identity, everything that is shown to the user. Placeholders carry no item and are
# compared by their text, which is what makes an empty group that fills up on one stage only
# show as a difference rather than being skipped.
function Key($r)
{
    '{0}|{1}|{2}|{3}|{4}|{5}' -f $r.TabKey, $r.Rank, $r.ItemId, $r.Series, $r.Finding, $r.JellyfinFolder
}

$a = @($out[1] | ForEach-Object { Key $_ })
$b = @($out[3] | ForEach-Object { Key $_ })

# Neither stage may be empty. Two empty lists agree perfectly and prove nothing - this is the
# guard that keeps "identical" from meaning "both broken".
Check 'both stages returned rows' ($a.Count -gt 0 -and $b.Count -gt 0) ('{0} / {1}' -f $a.Count, $b.Count)
Check 'both stages returned the same count' ($a.Count -eq $b.Count) ('{0} / {1}' -f $a.Count, $b.Count)

$onlyFast = @(Compare-Object $a $b | Where-Object SideIndicator -eq '<=')
$onlySlow = @(Compare-Object $a $b | Where-Object SideIndicator -eq '=>')
Check 'no finding exists only on the fast stage' ($onlyFast.Count -eq 0) `
    (($onlyFast | Select-Object -First 3 | ForEach-Object { $_.InputObject }) -join ' ;; ')
Check 'no finding exists only on the slow stage' ($onlySlow.Count -eq 0) `
    (($onlySlow | Select-Object -First 3 | ForEach-Object { $_.InputObject }) -join ' ;; ')

# Order too, not just the set. SortKey is the SERIES for an episode, so every episode of one
# series shares a key and the tie used to be broken by whatever order the source returned -
# which differed between the two stages at 51 of 145 positions on 2026-09-01. The path is the
# tie-break that fixed it, and this is the check that keeps it fixed.
$samePos = 0
for ($i = 0; $i -lt [Math]::Min($a.Count, $b.Count); $i++) { if ($a[$i] -ne $b[$i]) { $samePos++ } }
Check 'the rows are in the same order on both stages' ($samePos -eq 0) ('{0} position(s) differ' -f $samePos)

''
# POSITIVE CONTROL: the comparison has to be able to fail. Without this, every line above
# passes just as well when Compare-Object is fed something it cannot tell apart.
$broken = @($b)
$broken[0] = $broken[0] + '-DELIBERATELY-ALTERED'
$detected = @(Compare-Object $a $broken).Count
Check 'the comparison detects a planted difference' ($detected -gt 0) ('{0} differences' -f $detected)

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
