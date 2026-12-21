#Requires -Version 7.0
<#
.SYNOPSIS
    Publishes the release layout, packs both zips and starts each one. Exit code 0 means both
    zips are fit to publish.

.DESCRIPTION
    The one build the release and the Dependabot workflow share, so a dependency update is merged
    only if it passes exactly what a release has to pass:

        dotnet publish ... -p:JfLintReleaseLayout=true    (warnings are errors in JfLint.csproj)
        New-ReleaseZips.ps1                               both zips, nothing that must not ship
        Test-ReleaseZip.ps1, once per zip                 unpacked, started, history written

    The zips end up in -OutDir as jf-lint-vX.Y.Z-win-x64.zip and ...-standalone.zip.
#>
param(
    [string]$OutDir = 'out',
    [string]$Root = (Join-Path $PSScriptRoot '..\..')
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Root = (Resolve-Path -LiteralPath $Root).Path
$null = New-Item -ItemType Directory -Force -Path $OutDir
$OutDir = (Resolve-Path -LiteralPath $OutDir).Path
$app = Join-Path $OutDir 'app'
if (Test-Path -LiteralPath $app) { throw "$app already exists - start from an empty output folder" }

dotnet publish (Join-Path $Root 'JfLint\JfLint.csproj') -c Release -r win-x64 -p:JfLintReleaseLayout=true -o $app
if ($LASTEXITCODE) { throw "publish exit $LASTEXITCODE" }

& (Join-Path $PSScriptRoot 'New-ReleaseZips.ps1') -Publish $app -OutDir $OutDir -Root $Root

$version = [regex]::Match([System.IO.File]::ReadAllText((Join-Path $Root 'JfLint\JfLint.csproj')), '<Version>(\d+\.\d+\.\d+)</Version>').Groups[1].Value
foreach ($zip in "jf-lint-v$version-win-x64.zip", "jf-lint-v$version-win-x64-standalone.zip")
{
    "--- $zip"
    & (Join-Path $PSScriptRoot 'Test-ReleaseZip.ps1') -Zip (Join-Path $OutDir $zip) -WorkDir (Join-Path $OutDir 'smoke')
    if ($LASTEXITCODE) { throw "$zip failed $LASTEXITCODE check(s)" }
}
