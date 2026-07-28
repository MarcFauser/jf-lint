# Declares the jf-lint types and loads them, compiling only when this file changed.
#
# Dot-source this before anything that uses [JFLintConfig] - the config files do it on
# their first line, so they stay self-contained (". .\jf-lint-config.ps1; GetConfig"
# works on its own).
#
# The C# sits right here rather than in a separate .cs: it is a plain set of property
# bags, and keeping it in one file means the declaration and the loader cannot drift
# apart or go missing. The .dll beside this file is a BUILD CACHE, not a source: it is
# git-ignored and rebuilt automatically whenever THIS file is newer. Loading it costs
# ~16 ms; compiling costs ~400 ms and happens only after an edit.
#
# Why C# and not a PowerShell class: a type from Add-Type is a real .NET type in the
# AppDomain, so EVERY runspace can resolve it by name - including the ones behind
# ForEach-Object -Parallel, where the config builds its path mappings. A PowerShell class
# lives in the session state of the file that declares it and is invisible there
# ("Unable to find type").

$script:JFLintTypeSource = @'
// Declaring every setting - including optional ones nobody fills in - is the point: an
// omitted property does not exist, and under Set-StrictMode reading one that does not
// exist is an ERROR, not an empty value.
//
// Use a nullable type (int?, an enum?) wherever "not set" has to stay distinguishable
// from a legitimate zero-ish value. A plain int cannot be null and would read as 0.
// For a fixed set of allowed values use an enum: PowerShell converts a string on
// assignment, rejects anything else, and [enum]::GetNames() can list the choices - all
// of which [ValidateSet] does not give you.

public class JFLintConfig
{
    // ---------------- required ----------------
    public string ServerUrl { get; set; }
    public string ApiKey    { get; set; }

    // ---------------- optional: leave empty to accept the default ----------------

    // The library query runs user-scoped, because /Items without a user context can
    // return an inconsistent set that silently omits items. Set ONE of these to pin a
    // specific user (UserName is resolved via /Users); leave both empty and the first
    // administrator is picked automatically.
    public string UserName { get; set; }
    public string UserId   { get; set; }

    // Everything.exe, for the WPF "Everything" search buttons (search by series name /
    // by season folder name). Empty = those buttons stay hidden.
    public string EverythingPath { get; set; }

    // UI language, two letters, matching a file in lang/ (en, de, ...). Empty = the
    // system's UI language, falling back to English. The -Language switch overrides it.
    // Deliberately NOT an enum: the valid values are whatever lang/*.json exists, so a
    // fixed list here would reject a language file added later.
    public string Language { get; set; }

    // For the "unassigned folders" tab: the media folder names to look for at the root
    // of every share returned by GetPathMappings. A name that is not present on a share
    // is simply skipped, so one list can cover disks with different contents. Empty =
    // that tab does not scan.
    public string[] MediaFolders { get; set; }
}

// One Jellyfin(Linux) <-> Windows(SMB) folder mapping. Built inside a -Parallel block in
// the real config, which is exactly why this is a C# type and not a PowerShell class.
public class JFLintPathMapping
{
    public string LocalPath    { get; set; }
    public string JellyfinPath { get; set; }
}
'@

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

    $selfPath = Join-Path $PSScriptRoot 'jf-lint-types.ps1'
    $dllPath  = Join-Path $PSScriptRoot 'jf-lint-types.dll'

    $upToDate = (Test-Path -LiteralPath $dllPath -PathType Leaf) -and
                (Get-Item -LiteralPath $dllPath).LastWriteTimeUtc -ge (Get-Item -LiteralPath $selfPath).LastWriteTimeUtc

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
        Add-Type -TypeDefinition $script:JFLintTypeSource -OutputAssembly $dllPath
        Add-Type -Path $dllPath
    }
    catch
    {
        Add-Type -TypeDefinition $script:JFLintTypeSource
    }
}

Import-JFLintTypes
