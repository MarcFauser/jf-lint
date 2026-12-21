#Requires -Version 7.0
<#
.SYNOPSIS
    Packs a release-layout publish into the two release zips.

.DESCRIPTION
    Takes the output of
        dotnet publish JfLint/JfLint.csproj -c Release -r win-x64 -p:JfLintReleaseLayout=true
    and builds

        jf-lint-vX.Y.Z-win-x64.zip              the app; runs on the installed .NET Desktop Runtime
        jf-lint-vX.Y.Z-win-x64-standalone.zip   the same plus that runtime in bin\dotnet

    Both have the same top level: jf-lint.exe (the window), jf-lint-cli.exe (the same app as a
    console program, for the command line), jf-lint.dll, the host's two .json files, lang\, the
    config template, README, CHANGELOG, LICENSE and THIRD-PARTY-NOTICES.txt. Everything else lives
    in bin\. The script refuses anything else at the top level, and the files that must never ship.
    jf-lint.cmd is the starter of the working copy and is not shipped (since 7.3.0).

    It also refuses to pack a package that THIRD-PARTY-NOTICES.txt does not name with the license
    the package itself states. Dependabot updates are released without a person looking, so a new
    transitive package or a changed license has to stop them here.

    The runtime for the standalone zip is copied from the .NET installation that built the app, in
    the version that SDK bundles (BundledNETCoreAppPackageVersion), as a .NET root: host\fxr,
    shared\Microsoft.NETCore.App, shared\Microsoft.WindowsDesktop.App, with the .NET license files,
    and with WPF's and WinForms' messages in English and German only. jf-lint.exe finds it there
    because of AppHostRelativeDotNet in JfLint.csproj.
#>
param(
    [Parameter(Mandatory)][string]$Publish,
    [Parameter(Mandatory)][string]$OutDir,
    [string]$Root = (Join-Path $PSScriptRoot '..\..'),
    [string]$DotnetRoot = ''
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Root = (Resolve-Path -LiteralPath $Root).Path
$Publish = (Resolve-Path -LiteralPath $Publish).Path
$csproj = [System.IO.File]::ReadAllText((Join-Path $Root 'JfLint\JfLint.csproj'))
$version = [regex]::Match($csproj, '<Version>(\d+\.\d+\.\d+)</Version>').Groups[1].Value
if (-not $version) { throw 'no <Version>x.y.z</Version> in JfLint.csproj' }

if (-not $DotnetRoot)
{
    $DotnetRoot = if ($env:DOTNET_ROOT) { $env:DOTNET_ROOT } else { Split-Path -Parent (Get-Command dotnet).Source }
}
$sdkVersion = (& dotnet --version | Out-String).Trim()
$bundled = Join-Path $DotnetRoot "sdk\$sdkVersion\Microsoft.NETCoreSdk.BundledVersions.props"
if (-not (Test-Path -LiteralPath $bundled)) { throw "no $bundled - is $DotnetRoot the installation of SDK $sdkVersion?" }
$runtimeVersion = [regex]::Match([System.IO.File]::ReadAllText($bundled), '<BundledNETCoreAppPackageVersion>([^<]+)<').Groups[1].Value
if (-not $runtimeVersion) { throw "no BundledNETCoreAppPackageVersion in $bundled" }

$runtimeParts = @(
    "host\fxr\$runtimeVersion",
    "shared\Microsoft.NETCore.App\$runtimeVersion",
    "shared\Microsoft.WindowsDesktop.App\$runtimeVersion"
)
foreach ($part in $runtimeParts)
{
    if (-not (Test-Path -LiteralPath (Join-Path $DotnetRoot $part))) { throw "the SDK bundles .NET $runtimeVersion, but $DotnetRoot has no $part" }
}

$topLevel = 'jf-lint.exe', 'jf-lint-cli.exe', 'jf-lint.dll', 'jf-lint.deps.json', 'jf-lint.runtimeconfig.json',
            'jf-lint-config.template.csx', 'README.md', 'CHANGELOG.md', 'LICENSE', 'THIRD-PARTY-NOTICES.txt', 'bin', 'lang'
$never = 'jf-lint-config.csx', 'jf-lint-config.cache.dll', 'Jellyfin-Lint-WpfState.json', 'Jellyfin-Lint-MismatchOk.json',
         'Jellyfin-Lint-SurplusEpisodeOk.json', 'Jellyfin-Lint-MixedQualityOk.json', 'Jellyfin-Lint-TmdbCollections.json',
         'jf-lint-history.db', 'jf-lint-crash.log'

# Every package that puts a file into the zips has a row in the notices: id, license, file. The
# license is read from the package, as an SPDX expression or as the name of its license file - then
# the text of that file has to be in the notices as well.
$notices = [System.IO.File]::ReadAllText((Join-Path $Root 'THIRD-PARTY-NOTICES.txt'))
$noticesWords = $notices -replace '\s+', ' '
$packageRoot = ((& dotnet nuget locals global-packages --list | Out-String) -replace '^[^:]*:\s*', '').Trim()
$deps = [System.IO.File]::ReadAllText((Join-Path $Publish 'jf-lint.deps.json')) | ConvertFrom-Json -AsHashtable
$noticed = 0
foreach ($target in $deps.targets.Values)
{
    foreach ($library in $target.Keys)
    {
        if ($deps.libraries[$library].type -ne 'package') { continue }
        $files = @(foreach ($group in 'runtime', 'native') { if ($target[$library].ContainsKey($group)) { $target[$library][$group].Keys } })
        if (-not $files.Count) { continue }

        $id, $packageVersion = $library -split '/'
        $folder = Join-Path $packageRoot "$($id.ToLowerInvariant())\$($packageVersion.ToLowerInvariant())"
        $nuspec = [System.IO.File]::ReadAllText((Join-Path $folder "$($id.ToLowerInvariant()).nuspec"))
        $stated = [regex]::Match($nuspec, '<license type="(expression|file)"[^>]*>([^<]+)</license>')
        if (-not $stated.Success) { throw "$library states no license in its nuspec - look at it before it ships" }
        $license = $stated.Groups[2].Value
        foreach ($file in $files)
        {
            $name = [System.IO.Path]::GetFileName($file)
            $row = '(?m)^\s*' + [regex]::Escape($id) + '\s+' + [regex]::Escape($license) + '\s+' + [regex]::Escape($name) + '\s*$'
            if ($notices -notmatch $row) { throw "THIRD-PARTY-NOTICES.txt has no row '$id  $license  $name' ($library)" }
            $noticed++
        }
        if ($stated.Groups[1].Value -eq 'file')
        {
            $words = ([System.IO.File]::ReadAllText((Join-Path $folder $license)) -replace '\s+', ' ').Trim()
            if (-not $noticesWords.Contains($words)) { throw "THIRD-PARTY-NOTICES.txt does not hold the text of $license from $library" }
        }
    }
}
if (-not $noticed) { throw 'no package file found in jf-lint.deps.json - the notices check looked at nothing' }
"notices: $noticed package files, each named with its license"

$keepCultures = @('de')
# A language folder has a culture's name AND holds nothing but resource assemblies. The name
# alone is not enough: "bin" is a predefined culture (Bini), measured on .NET 10.
function Test-LanguageFolder([System.IO.DirectoryInfo]$Folder)
{
    try
    {
        $null = [System.Globalization.CultureInfo]::GetCultureInfo($Folder.Name, $true)
    }
    catch [System.Globalization.CultureNotFoundException]
    {
        return $false
    }
    $files = @(Get-ChildItem -LiteralPath $Folder.FullName -Recurse -Force | Where-Object { -not $_.PSIsContainer })
    $other = @(Get-ChildItem -LiteralPath $Folder.FullName -Recurse -Force | Where-Object { $_.PSIsContainer -or -not $_.Name.EndsWith('.resources.dll', [System.StringComparison]::OrdinalIgnoreCase) })
    return $files.Count -gt 0 -and $other.Count -eq 0
}

$null = New-Item -ItemType Directory -Force -Path $OutDir
$OutDir = (Resolve-Path -LiteralPath $OutDir).Path

foreach ($kind in 'small', 'standalone')
{
    $name = if ($kind -eq 'small') { "jf-lint-v$version-win-x64" } else { "jf-lint-v$version-win-x64-standalone" }
    $stage = Join-Path $OutDir "stage\$name"
    if (Test-Path -LiteralPath $stage) { throw "$stage already exists" }
    $null = New-Item -ItemType Directory -Path $stage

    Copy-Item -Path (Join-Path $Publish '*') -Destination $stage -Recurse
    Copy-Item -LiteralPath (Join-Path $Root 'lang') -Destination $stage -Recurse
    foreach ($file in 'jf-lint-config.template.csx', 'README.md', 'CHANGELOG.md', 'LICENSE', 'THIRD-PARTY-NOTICES.txt')
    {
        Copy-Item -LiteralPath (Join-Path $Root $file) -Destination $stage
    }

    if ($kind -eq 'standalone')
    {
        $runtimeRoot = Join-Path $stage 'bin\dotnet'
        foreach ($part in $runtimeParts)
        {
            $target = Join-Path $runtimeRoot $part
            $null = New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target)
            Copy-Item -LiteralPath (Join-Path $DotnetRoot $part) -Destination $target -Recurse
        }
        foreach ($file in 'LICENSE.txt', 'ThirdPartyNotices.txt')
        {
            Copy-Item -LiteralPath (Join-Path $DotnetRoot $file) -Destination $runtimeRoot
        }

        # Only the languages the window speaks. WPF and WinForms carry their texts in 13
        # languages - measured for 11.0.1: 221 files, 17.1 MB unpacked - and German is kept
        # because some of it reaches the window: the menu of a text box says Kopieren and
        # Einfügen from de\PresentationFramework.resources.dll. English is built into the
        # assemblies and has no folder; a language without one falls back to it. (Roslyn's
        # translations are not shipped at all, see SatelliteResourceLanguages in JfLint.csproj.)
        # Anything here that is not a language folder stops the script instead of being deleted.
        foreach ($part in $runtimeParts)
        {
            foreach ($dir in Get-ChildItem -LiteralPath (Join-Path $runtimeRoot $part) -Directory)
            {
                if (-not (Test-LanguageFolder $dir)) { throw "not a language folder, refusing to touch it: $($dir.FullName)" }
                if ($keepCultures -notcontains $dir.Name) { Remove-Item -LiteralPath $dir.FullName -Recurse -Force }
            }
        }
    }

    $unexpected = @(Get-ChildItem -LiteralPath $stage | Where-Object { $topLevel -notcontains $_.Name })
    if ($unexpected.Count) { throw ('unexpected at the top of {0}: {1}' -f $name, (($unexpected | ForEach-Object Name) -join ', ')) }
    $missing = @($topLevel | Where-Object { -not (Test-Path -LiteralPath (Join-Path $stage $_)) })
    if ($missing.Count) { throw ('missing from {0}: {1}' -f $name, ($missing -join ', ')) }
    $shipped = @(Get-ChildItem -LiteralPath $stage -Recurse -File | Where-Object { $never -contains $_.Name })
    if ($shipped.Count) { throw ('must never ship, found in {0}: {1}' -f $name, (($shipped | ForEach-Object Name) -join ', ')) }

    $zip = Join-Path $OutDir "$name.zip"
    Compress-Archive -LiteralPath $stage -DestinationPath $zip
    $files = @(Get-ChildItem -LiteralPath $stage -Recurse -File)
    '{0}.zip: {1:N1} MB, {2} files, {3:N1} MB unpacked{4}' -f $name, ((Get-Item -LiteralPath $zip).Length / 1MB), $files.Count,
        (($files | Measure-Object Length -Sum).Sum / 1MB), $(if ($kind -eq 'standalone') { ", .NET $runtimeVersion" } else { '' })
}
