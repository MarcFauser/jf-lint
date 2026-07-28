# jf-lint configuration. Copy this file to jf-lint-config.ps1 and fill in your values.
#
# The settings are a CLASS, not a loose hashtable, and that is deliberate. Every setting
# is DECLARED below, including the optional ones you never fill in. Three things follow
# from that, none of which a hashtable with commented-out lines gives you:
#
#   * A setting you leave empty reads as $null. Left OUT of a hashtable it does not
#     exist at all, and under Set-StrictMode reading an absent property is an ERROR, not
#     an empty value - which is how the "unassigned folders" tab once died mid-run.
#   * A typo in a setting name fails loudly. A misspelled key in a hashtable is simply
#     ignored, and the setting silently has no effect.
#   * The types bind. [string[]]$MediaFolders stays a string array. A [int]$x = 5 on a
#     plain PSObject would happily turn into a string on the very next assignment.

class JFLintConfig
{
    # ---------------- required ----------------
    [string]$ServerUrl
    [string]$ApiKey

    # ---------------- optional: leave empty to accept the default ----------------

    # The library query runs user-scoped, because /Items without a user context can
    # return an inconsistent set that silently omits items. Set ONE of these to pin a
    # specific user (UserName is resolved via /Users); leave both empty and the first
    # administrator is picked automatically.
    [string]$UserName
    [string]$UserId

    # Everything.exe, for the WPF "Everything" search buttons (search by series name /
    # by season folder name). Empty = those buttons stay hidden.
    [string]$EverythingPath

    # UI language, two letters, matching a file in lang/ (en, de, ...). Empty = the
    # system's UI language, falling back to English. The -Language switch overrides it.
    [string]$Language

    # For the "unassigned folders" tab: the media folder names to look for at the root
    # of every share returned by GetPathMappings. A name that is not present on a share
    # is simply skipped, so one list can cover disks with different contents. Empty =
    # that tab does not scan.
    [string[]]$MediaFolders
}

function GetConfig()
{
    $config = [JFLintConfig]::new()

    $config.ServerUrl = 'http://192.168.1.10:8096'
    $config.ApiKey    = 'your-api-key-here'

    # $config.UserName       = 'jellyfin-user'
    # $config.UserId         = ''
    # $config.EverythingPath = 'C:\Program Files\Everything\Everything.exe'
    # $config.Language       = 'de'
    # $config.MediaFolders   = @('Movies', 'Series', 'Anime Movies', 'Anime Series')

    return $config
}

# Jellyfin(Linux) <-> Windows(SMB) folder mappings, only used by -OutView WPF:
# double-clicking an episode opens its folder in Explorer. Jellyfin (often on Linux)
# reports server-side paths; map them to a Windows-reachable path (UNC or drive letter).
# Each entry maps a Jellyfin path prefix to the matching local path; the longest
# matching prefix wins. Return @() (or omit this function) to disable the feature.
#
# Deliberately NOT the config class: these come back from a -Parallel block in the real
# config, and a parallel runspace does NOT know classes defined in the calling file
# (measured - "Unable to find type"). They are also always fully populated, so there is
# nothing here for a declaration to protect.
function GetPathMappings()
{
    return @(
        [PSCustomObject]@{ LocalPath = '\\NAS\media'; JellyfinPath = '/media' }
    )
}
