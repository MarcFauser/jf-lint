#Requires -Version 7.0
<#
.SYNOPSIS
    Prints the CHANGELOG.md section of one version, for the release notes.

.DESCRIPTION
    The section starts at "## [<version>]" and ends before the next "## [" heading. Fails when the
    version has no section, so a release can never go out with empty notes.
#>
param(
    [Parameter(Mandatory)][string]$Version,
    [string]$Changelog = (Join-Path $PSScriptRoot '..\..\CHANGELOG.md')
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$lines = [System.IO.File]::ReadAllLines((Resolve-Path -LiteralPath $Changelog).Path)
$start = -1
for ($i = 0; $i -lt $lines.Count; $i++)
{
    if ($lines[$i].StartsWith("## [$Version]", [System.StringComparison]::Ordinal)) { $start = $i; break }
}
if ($start -lt 0) { throw "CHANGELOG.md has no section for $Version" }
$end = $lines.Count
for ($i = $start + 1; $i -lt $lines.Count; $i++)
{
    if ($lines[$i].StartsWith('## [', [System.StringComparison]::Ordinal)) { $end = $i; break }
}
$body = @($lines[($start + 1)..($end - 1)])
while ($body.Count -and $body[0].Trim() -eq '') { $body = @($body | Select-Object -Skip 1) }
while ($body.Count -and $body[-1].Trim() -eq '') { $body = @($body | Select-Object -SkipLast 1) }
if (-not $body.Count) { throw "the CHANGELOG.md section for $Version is empty" }
$body -join "`n"
