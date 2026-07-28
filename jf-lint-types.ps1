# Loads the jf-lint types from jf-lint-types.cs, compiling them only when they changed.
#
# Dot-source this before anything that uses [JFLintConfig] - the config files do it on
# their first line, so they stay self-contained (". .\jf-lint-config.ps1; GetConfig"
# works on its own).
#
# The .dll next to the .cs is a BUILD CACHE, not a source file: it is git-ignored and
# rebuilt automatically whenever the .cs is newer. Loading it costs ~16 ms; compiling
# costs ~400 ms and happens only after an edit.

function Import-JFLintTypes
{
    # Inside the function on purpose, NOT at file level. This file is dot-sourced, so
    # file-level settings would run in the CALLER's scope and silently override what the
    # main script chose (measured: a caller with StrictMode off has it on afterwards).
    # Inside a function they guard this loader's own work - file I/O, Remove-Item,
    # Add-Type - and stop at its boundary.
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'

    # Already loaded? Nothing to do - and nothing CAN be done: .NET cannot unload or
    # replace a type once it is in the AppDomain.
    if ('JFLintConfig' -as [type]) { return }

    $csPath  = Join-Path $PSScriptRoot 'jf-lint-types.cs'
    $dllPath = Join-Path $PSScriptRoot 'jf-lint-types.dll'

    if (-not (Test-Path -LiteralPath $csPath -PathType Leaf))
    {
        throw "Type definitions not found: $csPath"
    }

    $upToDate = (Test-Path -LiteralPath $dllPath -PathType Leaf) -and
                (Get-Item -LiteralPath $dllPath).LastWriteTimeUtc -ge (Get-Item -LiteralPath $csPath).LastWriteTimeUtc

    if ($upToDate)
    {
        Add-Type -Path $dllPath
        return
    }

    # Rebuild. -OutputAssembly refuses to overwrite ("The file ... already exists"), so
    # the stale one has to go first. That fails while another jf-lint instance still
    # holds it - compiling into memory always works and costs the same, it just does not
    # leave a cache behind.
    try
    {
        Remove-Item -LiteralPath $dllPath -Force -ErrorAction SilentlyContinue
        Add-Type -TypeDefinition (Get-Content -LiteralPath $csPath -Raw) -OutputAssembly $dllPath
        Add-Type -Path $dllPath
    }
    catch
    {
        Add-Type -TypeDefinition (Get-Content -LiteralPath $csPath -Raw)
    }
}

Import-JFLintTypes
