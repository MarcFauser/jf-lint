#Requires -Version 7.0
<#
    The Jellyfin-12 name-merge rule on invented cases.

    Why invented: this check exists for a defect the library does NOT currently have - 11
    candidates, zero colliding names, measured 2026-09-10. A probe that asserted a row here
    would be red on a healthy library and green on a broken parser, which is backwards. So the
    rule is asserted on made-up input and the library is only reported.

    Two halves, and the second is the one that cannot be reasoned out:

    * IsCandidate - which ids protect a series. Tmdb must NOT, because Series.GetUserDataKeys
      inserts only Imdb, Tvdb and Custom (v12.0, lines 187-200). A series with a tmdbid looks
      identified and is not.
    * NameKey - the comparer. Jellyfin groups on Name.ToLowerInvariant(), which CA1308 forbids
      here, so an equivalent had to be found. "Strasse" vs "STRAẞE" is the pair that separates
      the candidates: lower-casing calls it equal, ToUpperInvariant and OrdinalIgnoreCase do
      not. The probe asserts the comparer the scan actually holds, so the two cannot drift.

    No server, no library.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'

. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

# ids a series carries -> is it a candidate for the name fallback?
$idVectors = @(
    @{ n = '(gar keine Ids)';        ids = @{};                                    e = $true;  w = 'the plain case' }
    @{ n = 'nur Tmdb';               ids = @{ Tmdb = '1399' };                     e = $true;  w = 'TMDB does NOT protect - the whole point' }
    @{ n = 'nur Imdb';               ids = @{ Imdb = 'tt0944947' };                e = $false; w = 'Imdb protects' }
    @{ n = 'nur Tvdb';               ids = @{ Tvdb = '121361' };                   e = $false; w = 'Tvdb protects' }
    @{ n = 'nur Custom';             ids = @{ Custom = 'v-1983' };                 e = $false; w = 'Custom protects - the merge-id plugin' }
    @{ n = 'Tmdb + Imdb';            ids = @{ Tmdb = '1399'; Imdb = 'tt0944947' }; e = $false; w = 'one protecting id is enough' }
    @{ n = 'Imdb LEER';              ids = @{ Imdb = '' };                         e = $true;  w = 'an empty value is not an id' }
    @{ n = 'Imdb nur Leerzeichen';   ids = @{ Imdb = '   ' };                      e = $true;  w = 'whitespace is not an id either' }
    @{ n = 'Tmdb + leeres Tvdb';     ids = @{ Tmdb = '1399'; Tvdb = '' };          e = $true;  w = 'the blank must not shadow the gap' }
    @{ n = 'TvRage + AniList';       ids = @{ TvRage = '1'; AniList = '2' };       e = $true;  w = 'other providers do not protect' })

# name pairs -> does Jellyfin's key collapse them into one?
$nameVectors = @(
    @{ a = 'Akte X';        b = 'AKTE X';        e = $true;  w = 'plain case difference' }
    @{ a = 'V';             b = 'v';             e = $true;  w = 'the users V franchise, single letter' }
    @{ a = 'Straße';        b = 'STRAẞE';        e = $true;  w = 'capital sharp S - separates the comparers' }
    @{ a = 'Straße';        b = 'Strasse';       e = $false; w = 'ss is NOT the same name' }
    @{ a = 'Café';          b = 'CAFÉ';          e = $true;  w = 'accents fold' }
    @{ a = 'Manhattan S01'; b = 'Manhattan S02'; e = $false; w = 'different names stay apart' }
    @{ a = 'İstanbul';      b = 'istanbul';      e = $false; w = 'dotted capital I does not fold' }
    @{ a = 'Lucifer';       b = 'Lucifer';       e = $true;  w = 'identical' })

$sb = {
    param($dll, $idJson, $nameJson)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -Path $dll
    $t = [JfLint.Scans.LayoutScan]

    $mi = $t.GetMethod('IsCandidate', [System.Reflection.BindingFlags]'NonPublic,Static,Public')
    if (-not $mi) { throw 'IsCandidate not found' }
    $fk = $t.GetField('NameKey', [System.Reflection.BindingFlags]'NonPublic,Static,Public')
    if (-not $fk) { throw 'NameKey not found' }
    $cmp = $fk.GetValue($null)

    $out = @()
    foreach ($v in ($idJson | ConvertFrom-Json))
    {
        $d = [System.Collections.Generic.Dictionary[string, string]]::new()
        foreach ($p in $v.PSObject.Properties) { $d[$p.Name] = [string]$p.Value }
        $out += [bool]$mi.Invoke($null, @([object]$d))
    }
    foreach ($v in ($nameJson | ConvertFrom-Json)) { $out += [bool]$cmp.Equals([string]$v.a, [string]$v.b) }

    # The comparer must agree with Jellyfin's own ToLowerInvariant on every pair, which is
    # what justifies using it instead. Reported as one extra boolean at the end.
    $einig = $true
    foreach ($v in ($nameJson | ConvertFrom-Json))
    {
        if ($cmp.Equals([string]$v.a, [string]$v.b) -ne ([string]$v.a).ToLowerInvariant().Equals(([string]$v.b).ToLowerInvariant(), 'Ordinal')) { $einig = $false }
    }
    $out += $einig

    $out
}

$idJson = ($idVectors | ForEach-Object { $_.ids }) | ConvertTo-Json -Depth 4 -AsArray
$nameJson = ($nameVectors | ForEach-Object { @{ a = $_.a; b = $_.b } }) | ConvertTo-Json -Depth 4 -AsArray

$rs = [runspacefactory]::CreateRunspace()
$rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
$ps = [powershell]::Create(); $ps.Runspace = $rs
$null = $ps.AddScript($sb.ToString()).AddArgument($dll).AddArgument($idJson).AddArgument($nameJson)
$got = @($ps.Invoke())
foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
$ps.Dispose(); $rs.Close()

$bad = 0
'--- IsCandidate: welche Id schuetzt vor dem Namensfallback? ---'
'{0,-26} {1,-7} {2,-7} {3}' -f 'Ids', 'want', 'got', 'checks'
for ($i = 0; $i -lt $idVectors.Count; $i++)
{
    $ok = $got[$i] -eq $idVectors[$i].e
    if (-not $ok) { $bad++ }
    '{0,-26} {1,-7} {2,-7} {3}{4}' -f $idVectors[$i].n, $idVectors[$i].e, $got[$i], $idVectors[$i].w, $(if ($ok) { '' } else { '   <<< WEICHT AB' })
}

''
'--- NameKey: welche Namen zieht Jellyfin zusammen? ---'
'{0,-18} {1,-18} {2,-7} {3,-7} {4}' -f 'A', 'B', 'want', 'got', 'checks'
for ($i = 0; $i -lt $nameVectors.Count; $i++)
{
    $g = $got[$idVectors.Count + $i]
    $ok = $g -eq $nameVectors[$i].e
    if (-not $ok) { $bad++ }
    '{0,-18} {1,-18} {2,-7} {3,-7} {4}{5}' -f $nameVectors[$i].a, $nameVectors[$i].b, $nameVectors[$i].e, $g, $nameVectors[$i].w, $(if ($ok) { '' } else { '   <<< WEICHT AB' })
}

''
$einig = $got[$idVectors.Count + $nameVectors.Count]
if (-not $einig) { $bad++ }
'  comparer agrees with Jellyfins ToLowerInvariant on all pairs: {0}{1}' -f $einig, $(if ($einig) { '' } else { '   <<< WEICHT AB' })
'  {0} of {1} as expected {2}' -f ($idVectors.Count + $nameVectors.Count + 1 - $bad), ($idVectors.Count + $nameVectors.Count + 1), $(if ($bad -eq 0) { '- OK' } else { '- !! ' + $bad + ' differing' })

# Reported, never asserted: zero rows here is the HEALTHY state, and it is what the library
# shows today. A probe that demanded a row would be a bet on a defect.
$out = Join-Path $root 'tmp\verify-layout.json'
''
if (Test-Path -LiteralPath $out)
{
    $rows = @((Get-Content -LiteralPath $out -Raw | ConvertFrom-Json))
    $merge = @($rows | Where-Object { $_.PSObject.Properties['Group'] -and $_.Group -match 'zusammenzieht|collapses' })
    '  library, for information only: {0} name-merge row(s) of {1}' -f $merge.Count, $rows.Count
}
else
{
    '  (no tmp\verify-layout.json - run: jf-lint --scan layout --out tmp\verify-layout.json)'
}
