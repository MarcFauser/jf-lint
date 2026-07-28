// Types for jf-lint, compiled on demand by jf-lint-types.ps1.
//
// Why C# and not a PowerShell class: a type from Add-Type is a real .NET type in the
// AppDomain, so EVERY runspace can resolve it by name - including the ones behind
// ForEach-Object -Parallel. A PowerShell class lives in the session state of the file
// that declares it, and a fresh runspace simply cannot find it ("Unable to find type").
// That is why GetPathMappings, which builds its objects inside a -Parallel block, can
// use a declared type here but could not with a PowerShell class.
//
// Declaring every setting - including the ones nobody fills in - is the point: an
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
