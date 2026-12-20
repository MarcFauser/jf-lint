#Requires -Version 7.0
<#
    Does "Year does not fit" read the release folder of a movie that is a DISC rather than a
    video file - a BDMV/VIDEO_TS folder or a disc image?

    Such a movie's path does not end in a video file but in the disc's own folder or image,
    and that leaf is often a label with no year: .../Blackout.2007.BluRay.../BLACKOUT, or
    .../Naufragos...2002.PAL.DVDR.../lod-naufragos_dvdr.img. Until 3.1.7 the scan read that
    leaf, found no year and skipped the movie, so a folder year four years off the match never
    showed. Found 2026-09-27 when a replay of the rule listed Blackout and the tab did not.

    Against the real server, through the command line (jf-lint.exe --scan yearmatch --out):
      1. Blackout - Die totale Finsternis is listed, from its release folder, 4 years apart
      2. Naufragos is NOT listed - its folder says 2002 and the match fits; the case that shows
         the parent is read and judged, not merely listed
      3. the four rows the tab already held are all still there, unchanged in distance
    Nothing is written anywhere but tmp\.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$exe = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.exe'
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

$tmp = Join-Path $root 'tmp'
if (-not (Test-Path -LiteralPath $tmp)) { $null = New-Item -ItemType Directory -Path $tmp }
$out = Join-Path $tmp 'probe-year-disc.rows.json'
if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out }

# a WinExe returns before it has worked unless its output is piped - see the csproj notes
$null = & $exe --scan yearmatch --lang en --out $out | Out-String
if (-not (Test-Path -LiteralPath $out)) { throw 'the scan wrote no rows' }
$rows = @([System.IO.File]::ReadAllText($out) | ConvertFrom-Json | Where-Object { -not $_.IsPlaceholder })

function Find([string]$pathPart) { @($rows | Where-Object { $_.JellyfinFolder -like "*$pathPart*" }) }
function Dist($row) { [int]([regex]::Match($row.Finding, '(\d+) years apart').Groups[1].Value) }

'  rows: {0}' -f $rows.Count
$rows | ForEach-Object { '    {0}  |  {1}' -f $_.Series, $_.Finding }

$blackout = @(Find '/Blackout.2007.BluRay.DL.DTS-HD.5.1.VC-1.1080p/')
$naufragos = @(Find '/Naufragos.Gestrandet.German.DTS.2002.PAL.DVDR')
$known = [ordered]@{
    'Bad.Bank.2000.'                             = 4
    'Amazing.Stories.2020.S01.'                  = 32
    'The.Twilight.Zone.2019.S01.'                = 29
    'Sora.no.Otoshimono.Forte.Angeloid.2020.S02' = 9
}
'  --- what should be true ---'
'  Blackout listed, 4 years apart      : {0}' -f $(if ($blackout.Count -eq 1 -and (Dist $blackout[0]) -eq 4) { 'OK' } else { '!! NO' })
'  Naufragos not listed (it fits)      : {0}' -f $(if ($naufragos.Count -eq 0) { 'OK' } else { '!! NO' })
foreach ($k in $known.Keys)
{
    $r = @(Find $k)
    '  still listed, {0,-3} years: {1,-26}: {2}' -f $known[$k], $k.TrimEnd('.'), $(if ($r.Count -eq 1 -and (Dist $r[0]) -eq $known[$k]) { 'OK' } else { '!! NO' })
}
