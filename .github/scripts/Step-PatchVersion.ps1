#Requires -Version 7.0
<#
.SYNOPSIS
    Raises the patch version for a dependency update and records it in CHANGELOG.md.

.DESCRIPTION
    Used by .github/workflows/dependency-release.yml after a Dependabot pull request was merged:
    every commit raises the version, and a rebuild with a newer .NET SDK (which brings a newer runtime
    into the standalone build) or a newer package is a patch. Writes <Version> in JfLint.csproj, a
    line in the CHANGELOG's version list and a section under [Unreleased], and prints the new version.
    The files keep their line endings and have no BOM; nothing else in them is touched.
#>
param(
    [Parameter(Mandatory)][string]$Reason,
    [string]$Root = (Join-Path $PSScriptRoot '..\..'),
    [string]$Date = [DateTime]::UtcNow.ToString('yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture)
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$utf8 = [System.Text.UTF8Encoding]::new($false)

$csprojPath = Join-Path $Root 'JfLint\JfLint.csproj'
$changelogPath = Join-Path $Root 'CHANGELOG.md'
$csproj = [System.IO.File]::ReadAllText($csprojPath)
$match = [regex]::Match($csproj, '<Version>(\d+)\.(\d+)\.(\d+)</Version>')
if (-not $match.Success) { throw 'no <Version>x.y.z</Version> in JfLint.csproj' }
$old = '{0}.{1}.{2}' -f $match.Groups[1].Value, $match.Groups[2].Value, $match.Groups[3].Value
$new = '{0}.{1}.{2}' -f $match.Groups[1].Value, $match.Groups[2].Value, ([int]$match.Groups[3].Value + 1)

$changelog = [System.IO.File]::ReadAllText($changelogPath)
$nl = if ($changelog.Contains("`r`n")) { "`r`n" } else { "`n" }
$top = [regex]::Match($changelog, '(?m)^## \[(\d+\.\d+\.\d+)\]')
if (-not $top.Success -or $top.Groups[1].Value -ne $old) { throw "JfLint.csproj says $old, the newest CHANGELOG section says $($top.Groups[1].Value)" }
$listAnchor = '- [Unreleased](#unreleased)'
$sectionAnchor = '## [Unreleased]'
if (-not $changelog.Contains($listAnchor) -or -not $changelog.Contains($sectionAnchor + $nl)) { throw 'CHANGELOG.md lacks the [Unreleased] entries this script inserts after' }

$listLine = '- [{0}](#{1}---{2}) - {2}' -f $new, $new.Replace('.', ''), $Date
$section = '## [{0}] - {1}{2}{2}### Changed{2}{2}- {3}{2}' -f $new, $Date, $nl, $Reason
$changelog = ([regex]::new([regex]::Escape($listAnchor))).Replace($changelog, $listAnchor + $nl + $listLine, 1)
$changelog = ([regex]::new([regex]::Escape($sectionAnchor + $nl))).Replace($changelog, $sectionAnchor + $nl + $nl + $section, 1)
$csproj = $csproj.Replace($match.Value, "<Version>$new</Version>")

[System.IO.File]::WriteAllText($csprojPath, $csproj, $utf8)
[System.IO.File]::WriteAllText($changelogPath, $changelog, $utf8)
$new
