#Requires -Version 7.0
<#
.SYNOPSIS
    Starts jf-lint on a machine that has PowerShell but no .NET SDK.

.DESCRIPTION
    The last stage of the launcher chain, and the reason the C# carries no NuGet
    dependency: Roslyn ships with PowerShell 7, so Add-Type can compile the very same
    sources the exe is built from - but it cannot restore packages, so anything outside
    the runtime would break exactly the machines this file exists for.

    The compiled assembly is cached beside the sources and rebuilt only when a .cs is
    newer, the same pattern jf-lint-types.ps1 has always used. Measured: compiling ~3,200
    lines takes 1.8 s, loading the cached DLL 53 ms - which is less than PowerShell needs
    to parse the old jf-lint.ps1.

    This file holds no logic on purpose. Anything it did would be a second implementation
    to keep in step, which is the thing the rewrite exists to get rid of.
#>
# No param() block, on purpose, and this is not a style choice - measured 2026-08-02.
# PowerShell binds named parameters BEFORE anything reaches ValueFromRemainingArguments, so
# a "--out" argument is read as the parameter -out and dies with "the parameter name 'out'
# is ambiguous, possible matches -OutVariable -OutBuffer". Dropping [CmdletBinding()] does
# not help either; the binder tries the same thing. Only a script with no param() at all
# passes every token through verbatim in $args - including --out, --verbose and anything
# else that happens to prefix-match a common parameter.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$sourceDir = Join-Path $PSScriptRoot 'JfLint'
$cacheDll = Join-Path $PSScriptRoot 'jf-lint.cache.dll'
# bin\ and obj\ are excluded, and that is not tidiness: the SDK generates .cs files in
# obj\ (AssemblyInfo, AssemblyAttributes) that would be compiled a second time here and
# collide, and they are rewritten on every build so they would also always look newer
# than the cache. Measured the hard way.
$sources = @(Get-ChildItem -LiteralPath $sourceDir -Filter '*.cs' -Recurse -File |
    Where-Object { $_.FullName -notmatch '\\(bin|obj)\\' })
if ($sources.Count -eq 0) { throw "no sources under $sourceDir" }

$newest = ($sources | Sort-Object LastWriteTimeUtc -Descending)[0].LastWriteTimeUtc
$upToDate = (Test-Path -LiteralPath $cacheDll) -and
            (Get-Item -LiteralPath $cacheDll).LastWriteTimeUtc -ge $newest

# WPF has to be loaded before it can be referenced, and the references must be the PATHS
# of the loaded assemblies: passing the short name 'WindowsBase' resolves to a 4.0.0.0
# reference assembly and the build dies with CS1705. Measured, twice.
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml
$null = [System.Windows.Controls.DataGrid]

# The reference set, and every part of this line was paid for by a failed build:
#
#   * -ReferencedAssemblies REPLACES PowerShell's default set, it does not extend it.
#     Passing only the WPF assemblies therefore loses System.Threading, and a plain
#     `lock` fails with "Missing compiler required member 'System.Threading.Monitor.Exit'".
#   * Leaving -ReferencedAssemblies off keeps the defaults but WPF stays invisible
#     (CS0234 on System.Windows.Controls), even after Add-Type -AssemblyName.
#   * The four WPF assemblies must go in by PATH: their short names resolve to the 4.0
#     reference assemblies and the build dies with CS1705. Framework assemblies have no
#     such twin, so short names are right for them - and a short name cannot go stale
#     the way a hard-coded list of paths would.
#
# So: paths for WPF, short names for everything else that is loaded.
$wpfNames = 'PresentationFramework', 'PresentationCore', 'WindowsBase', 'System.Xaml'
$loaded = [System.AppDomain]::CurrentDomain.GetAssemblies() |
    Where-Object { -not $_.IsDynamic -and $_.Location }
$refs = @(
    ($loaded | Where-Object { $_.GetName().Name -in $wpfNames } | ForEach-Object { $_.Location })
    ($loaded | Where-Object { $_.GetName().Name -notin $wpfNames } | ForEach-Object { $_.GetName().Name })
) | Sort-Object -Unique

if ($upToDate)
{
    Add-Type -Path $cacheDll
}
else
{
    # -Path with the file LIST, never the concatenated text: the sources use file-scoped
    # namespaces (`namespace JfLint;`), and joining them puts the second file's `using`
    # directives after a namespace declaration, which does not compile. Measured - and it
    # would have looked like a broken source file rather than a broken launcher.
    $paths = @($sources | ForEach-Object { $_.FullName })
    try
    {
        # -OutputAssembly does NOT overwrite ("The file ... already exists").
        Remove-Item -LiteralPath $cacheDll -Force -ErrorAction SilentlyContinue
        Add-Type -Path $paths -ReferencedAssemblies $refs -OutputAssembly $cacheDll
        Add-Type -Path $cacheDll
    }
    catch
    {
        # A failed -OutputAssembly leaves a half-written file behind, and the NEXT run
        # would load that and die with "Bad IL format" - an error about the cache, not
        # about the mistake that caused it. Measured. So the cache goes first, then the
        # in-memory compile, which also covers the other case this catch is for: a second
        # instance holding the DLL open.
        Remove-Item -LiteralPath $cacheDll -Force -ErrorAction SilentlyContinue
        Add-Type -Path $paths -ReferencedAssemblies $refs
    }
}

exit ([JfLint.Program]::Run([string[]]@($args)))
