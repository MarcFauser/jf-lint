#Requires -Version 7.0
<#
.SYNOPSIS
    Checks the "no better release exists" list of the mixed-quality tab.

.DESCRIPTION
    The decisions on this list are filed under the series' GROUPING KEY, and that key is the
    one thing a repair here changes: adding a customid to split two releases promotes it from
    Tvdb to Custom. So the interesting case is not "does a mark survive a restart" - it is
    "does a mark survive the edit it was made for", and that case has to be BUILT. Waiting for
    it would mean measuring the run in which nothing moved.

    The name is the fallback, and it is only allowed when it points at exactly one finding.
    This library holds three different series called "Doctor Who" and two called "One Piece",
    so the case where it must NOT fire is checked as hard as the one where it must.

    Runs against the built assembly, not a copy of the logic: a copy drifts, and from then on
    the probe tests itself.

.NOTES
    The list lives in the project root, so this probe backs the real file up and puts it back.
    It asserts the restore rather than trusting it.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'

# Refuse to test a stale build: this loads the assembly directly, so the tool's own
# "a source file is newer than this" warning never runs.
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

$store = Join-Path $root 'Jellyfin-Lint-MixedQualityOk.json'
$backup = if (Test-Path -LiteralPath $store) { [System.IO.File]::ReadAllBytes($store) } else { $null }
if ($null -eq $backup) { '  no list on disk yet - the probe writes and removes one' }
else { '  backup: {0} bytes' -f $backup.Length }

$body = {
    param($dll, $store)

    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll

    $fails = 0
    function Check([string] $what, [bool] $ok)
    {
        if ($ok) { "  $what : OK" }
        else { $script:fails++; "  $what : FAILED" }
    }

    function NewRow([string] $key, [string] $name)
    {
        $r = [JfLint.Row]::new()
        $r.TabKey = 'MixedQuality'
        $r.Series = $name
        $r.Finding = '1080p S01-S04 · 720p S05-S09'
        $r.DecisionKey = $key
        $r.FallbackKey = $name
        return $r
    }

    if (Test-Path -LiteralPath $store) { Remove-Item -LiteralPath $store -Force }

    # ---- an empty list matches nothing --------------------------------------------------
    # The control for everything below: if a fresh list already sorted a row into "ok", then
    # a later match would prove nothing about the file having been read.
    $list = [JfLint.Ui.MixedQualityOkList]::Load()
    $one = NewRow 'tvdb:73244' 'The Middle'
    $split = $list.Split(@($one), 'missing')
    Check 'empty list leaves the row pending' ($split.Pending.Count -eq 1 -and $split.Ok.Count -eq 0)

    # ---- mark, save, load ---------------------------------------------------------------
    $marked = $list.Mark(@($one), 'only 720p was ever released')
    $err = $list.Save()
    Check 'mark and save' ($marked -eq 1 -and $null -eq $err -and (Test-Path -LiteralPath $store))

    $back = [JfLint.Ui.MixedQualityOkList]::Load()
    Check 'the file round-trips' ($back.Count -eq 1)

    $again = NewRow 'tvdb:73244' 'The Middle'
    $split = $back.Split(@($again), 'missing')
    Check 'a stored decision is filed under ok' ($split.Ok.Count -eq 1 -and $split.Pending.Count -eq 0)
    Check 'the reason comes back with it' ($again.Reason -eq 'only 720p was ever released')
    Check 'the date came from the mark' ($again.Added -match '^\d{4}-\d{2}-\d{2}$')
    Check 'nothing migrated when the key still fits' (-not $split.Migrated)

    # ---- the key MOVED, which is the case the fallback exists for ------------------------
    # Built rather than waited for: a customid promotes the key from Tvdb to Custom, and a
    # decision filed under the old one would be lost by the very edit it should survive.
    $moved = [JfLint.Ui.MixedQualityOkList]::Load()
    $renamed = NewRow 'custom:the-middle' 'The Middle'
    $split = $moved.Split(@($renamed), 'missing')
    Check 'a moved key is found by name' ($split.Ok.Count -eq 1)
    Check 'and it says it migrated' ([bool]$split.Migrated)

    $null = $moved.Save()
    $after = [JfLint.Ui.MixedQualityOkList]::Load()
    $stillThere = NewRow 'custom:the-middle' 'The Middle'
    $split = $after.Split(@($stillThere), 'missing')
    Check 'the entry was rewritten to the new key' ($split.Ok.Count -eq 1 -and -not $split.Migrated)

    # ---- an AMBIGUOUS name must not act as a fallback ------------------------------------
    # Two findings of the same name is not a hypothetical: this library holds two series
    # called "One Piece" and three called "Doctor Who".
    if (Test-Path -LiteralPath $store) { Remove-Item -LiteralPath $store -Force }
    $amb = [JfLint.Ui.MixedQualityOkList]::Load()
    $null = $amb.Mark(@((NewRow 'tvdb:81797' 'One Piece')), 'the early episodes were never better')
    $twinA = NewRow 'custom:one-piece-a' 'One Piece'
    $twinB = NewRow 'custom:one-piece-b' 'One Piece'
    $split = $amb.Split(@($twinA, $twinB), 'missing')
    Check 'an ambiguous name does not attach the decision' ($split.Pending.Count -eq 2)
    Check 'and nothing was migrated onto the wrong one' (-not $split.Migrated)
    Check 'the orphaned decision is still shown' ($split.Ok.Count -eq 1)

    $orphan = @($split.Ok)[0]
    Check 'it is marked as no longer found' ([bool]$orphan.IsMissing -and $orphan.Finding.EndsWith('(missing)'))

    # ---- taking it back -----------------------------------------------------------------
    $removed = $amb.Unmark(@($orphan))
    Check 'unmark removes it' ($removed -eq 1 -and $amb.Count -eq 0)

    # ---- a row without a key is left alone ----------------------------------------------
    $keyless = [JfLint.Row]::new()
    $keyless.TabKey = 'MixedQuality'
    $keyless.Series = 'No key at all'
    Check 'a row without a key cannot be marked' ($amb.Mark(@($keyless), 'x') -eq 0)

    if ($fails -eq 0) { '  ALL OK' } else { "  $fails CHECK(S) FAILED" }
    $fails
}

$rs = [runspacefactory]::CreateRunspace()
$rs.ApartmentState = 'STA'
$rs.ThreadOptions = 'ReuseThread'
$rs.Open()
$ps = [powershell]::Create()
$ps.Runspace = $rs
$null = $ps.AddScript($body.ToString()).AddArgument($dll).AddArgument($store)
$out = @($ps.Invoke())
foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
$hadError = $ps.Streams.Error.Count -gt 0
$ps.Dispose()
$rs.Close()

$out | Where-Object { $_ -is [string] } | ForEach-Object { $_ }
$failed = @($out | Where-Object { $_ -is [int] })

# ---- put the real list back ----------------------------------------------------------
if ($null -eq $backup)
{
    if (Test-Path -LiteralPath $store) { Remove-Item -LiteralPath $store -Force }
    '  removed the probe''s file, none was there before : {0}' -f (-not (Test-Path -LiteralPath $store))
}
else
{
    [System.IO.File]::WriteAllBytes($store, $backup)
    $now = [System.IO.File]::ReadAllBytes($store)
    $same = $now.Length -eq $backup.Length -and -not (Compare-Object $now $backup)
    '  restored byte-for-byte : {0}' -f $(if ($same) { 'OK' } else { 'FAILED' })
    if (-not $same) { throw 'the real list was not restored' }
}

if ($hadError -or $failed.Count -eq 0 -or $failed[0] -ne 0) { exit 1 }
