#Requires -Version 7.0
<#
    The "more episodes than the catalogue has" rule, against the forms that decide it.

    Built the way the four checks of 2026-09-02 had to be rebuilt: the RULE is asserted on
    invented cases, the LIBRARY is only reported. A floor on "Sieben Kontinente S01E08 must be
    found" would turn tidying that entry up into a red run, which is the failure mode this
    project has already had three times.

    Two things are asserted, and the second is the one this check exists for.

    The predicate, both directions - a rule that matches everything and one that matches
    nothing both pass a one-sided check.

    And the KEYING, which is a separate assertion because it is what actually broke. The rule
    shipped its first draft keyed on SeasonId, which is absent on 299 of this library's 30,858
    episodes - among them every episode of the four series the rule had been written for. The
    predicate was correct throughout and simply never saw those rows. No test of a predicate
    can find that; a test of the key can, and needs no library at all.

    Read-only: one query, no writes.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'

. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

$bad = 0

'--- the surplus predicate, on invented cases ---'

# hasFile, hasProviderId, number, ceiling (null = the catalogue said nothing about the season)
$vectors = @(
    @{ a = @($true,  $false, 8, 7);     e = $true;  w = 'the plain case: a file, no id, one above the ceiling' },
    @{ a = @($true,  $false, 52, 11);   e = $true;  w = 'far above - a release that splits the season differently' },
    @{ a = @($true,  $false, 7, 7);     e = $false; w = 'exactly ON the ceiling is not above it' },
    @{ a = @($true,  $false, 3, 7);     e = $false; w = 'below the ceiling, an ordinary episode' },
    @{ a = @($true,  $true,  8, 7);     e = $false; w = 'has an id - something vouched for it, whatever the number' },
    @{ a = @($false, $false, 8, 7);     e = $false; w = 'no file: a virtual entry IS the catalogue, never a finding' },
    @{ a = @($true,  $false, 8, $null); e = $false; w = 'no ceiling at all - the season is unidentified, which is another tab' },
    @{ a = @($false, $true,  8, $null); e = $false; w = 'nothing to say about it in any direction' })

$sb = {
    param($dll, $cases)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -Path $dll
    $bind = [System.Reflection.BindingFlags]'NonPublic,Static,Public'
    $type = [JfLint.Scans.SurplusEpisodeScan]

    $surplus = $type.GetMethod('IsSurplus', $bind, $null, @([bool], [bool], [int], [System.Nullable[int]]), $null)
    if (-not $surplus) { throw 'IsSurplus(bool,bool,int,int?) not found' }
    foreach ($c in $cases)
    {
        [pscustomobject]@{ Kind = 'predicate'; Value = [bool]$surplus.Invoke($null, [object[]]$c) }
    }

    $key = $type.GetMethod('SeasonKeyOf', $bind)
    if (-not $key) { throw 'SeasonKeyOf not found' }
    [pscustomobject]@{ Kind = 'key'; Value = [string]$key.Invoke($null, @([object]'series-1', [object]1)) }
    [pscustomobject]@{ Kind = 'key'; Value = [string]$key.Invoke($null, @($null, [object]1)) }
    [pscustomobject]@{ Kind = 'key'; Value = [string]$key.Invoke($null, @([object]'series-1', $null)) }
    [pscustomobject]@{ Kind = 'key'; Value = [string]$key.Invoke($null, @([object]'series-1', [object]0)) }
}

$rs = [runspacefactory]::CreateRunspace()
$rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
$ps = [powershell]::Create(); $ps.Runspace = $rs
# The comma is load-bearing, twice. $vectors.a flattens eight four-element arrays into 32
# loose values, and without the inner one each case would arrive unrolled again on the far side.
$cases = @($vectors | ForEach-Object { , [object[]]$_.a })
$null = $ps.AddScript($sb.ToString()).AddArgument($dll).AddArgument($cases)
$answers = @($ps.Invoke())
foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
$ps.Dispose(); $rs.Close()

$verdicts = @($answers | Where-Object Kind -eq 'predicate' | ForEach-Object { $_.Value })
$keys = @($answers | Where-Object Kind -eq 'key' | ForEach-Object { $_.Value })

if ($verdicts.Count -ne $vectors.Count)
{
    '  !! the predicate returned {0} answers for {1} vectors' -f $verdicts.Count, $vectors.Count
    $bad++
}
else
{
    foreach ($i in 0..($vectors.Count - 1))
    {
        $ok = $verdicts[$i] -eq $vectors[$i].e
        if (-not $ok) { $bad++ }
        '  file={0,-5} id={1,-5} nr={2,-3} ceiling={3,-4} want {4,-6} got {5,-6} {6}{7}' -f `
            $vectors[$i].a[0], $vectors[$i].a[1], $vectors[$i].a[2],
            $(if ($null -eq $vectors[$i].a[3]) { 'none' } else { $vectors[$i].a[3] }),
            $vectors[$i].e, $verdicts[$i], $vectors[$i].w,
            $(if ($ok) { '' } else { '   !! DIFFERS' })
    }
}

'--- the season key, which is what broke on day one ---'

# series id AND season number, and NEITHER may be optional. The middle two are the assertion:
# a key that quietly comes back non-null from half its parts is one that groups unrelated
# seasons together; one that needs a field the server does not always send drops rows silently.
$wantKeys = @(
    @{ e = 'series-1|1'; w = 'both parts present' },
    @{ e = '';           w = 'no series id - no key, rather than a key on the season alone' },
    @{ e = '';           w = 'no season number - likewise' },
    @{ e = 'series-1|0'; w = 'season ZERO is a real season, not a missing value' })

if ($keys.Count -ne $wantKeys.Count)
{
    '  !! got {0} keys for {1} cases' -f $keys.Count, $wantKeys.Count
    $bad++
}
else
{
    foreach ($i in 0..($wantKeys.Count - 1))
    {
        $ok = $keys[$i] -eq $wantKeys[$i].e
        if (-not $ok) { $bad++ }
        '  want {0,-14} got {1,-14} {2}{3}' -f `
            $(if ($wantKeys[$i].e) { $wantKeys[$i].e } else { '(none)' }),
            $(if ($keys[$i]) { $keys[$i] } else { '(none)' }),
            $wantKeys[$i].w, $(if ($ok) { '' } else { '   !! DIFFERS' })
    }
}

'  {0} of {1} assertions as expected   {2}' -f
    ($vectors.Count + $wantKeys.Count - $bad), ($vectors.Count + $wantKeys.Count),
    $(if ($bad -eq 0) { 'OK' } else { '!! ' + $bad + ' differing' })

# What the library holds today, REPORTED and not asserted - including the two controls that
# found the keying bug. They are worth printing on every run and worth asserting on none: the
# first is a defect waiting to be decided, and deciding it must not turn this check red.
'--- what the library holds today (reported, no floor) ---'
$scan = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll
    $s = [JfLint.Session]::Open('en')
    @($s.Run('surplus', [JfLint.ScanState]::new(), [JfLint.ScanOptions]::new())) |
        Where-Object { -not $_.IsPlaceholder } |
        ForEach-Object { [pscustomobject]@{ Name = $_.Series; Rank = $_.Rank; Code = $_.SortKey; Key = $_.DecisionKey } }
}

$rs = [runspacefactory]::CreateRunspace()
$rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
$ps = [powershell]::Create(); $ps.Runspace = $rs
$null = $ps.AddScript($scan.ToString()).AddArgument($dll)
$rows = @($ps.Invoke())
foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
$ps.Dispose(); $rs.Close()

'    {0,4} row(s), {1} with nothing attached, {2} described' -f `
    $rows.Count, @($rows | Where-Object Rank -eq 0).Count, @($rows | Where-Object Rank -eq 1).Count
$rows | Where-Object Rank -eq 0 | Group-Object Name | Sort-Object Count -Descending |
    Select-Object -First 8 | ForEach-Object { '    {0,3}x  {1}' -f $_.Count, $_.Name }
'    control (+): Sieben Kontinente S01E08 present = {0}' -f `
    (@($rows | Where-Object { $_.Name -like 'Sieben Kontinente*' -and $_.Code -eq 'S01E08' }).Count -eq 1)
'    control (-): Doctor Who contributes {0} row(s)' -f `
    @($rows | Where-Object Name -eq 'Doctor Who').Count

# This one IS asserted, because it is about the rule rather than about the library: a row the
# OK list cannot file is a row the user can never put away, and an empty key is exactly what
# the SeasonId bug produced on the way in.
$keyless = @($rows | Where-Object { -not $_.Key })
if ($rows.Count -gt 0 -and $keyless.Count -gt 0)
{
    '  !! {0} row(s) carry no decision key - they could never be marked' -f $keyless.Count
    $bad++
}
elseif ($rows.Count -gt 0)
{
    '  every row carries a decision key   OK'
}
else
{
    '  no rows today, so the key assertion proved nothing (that is a report, not a pass)'
}

if ($bad -ne 0) { exit 1 }
