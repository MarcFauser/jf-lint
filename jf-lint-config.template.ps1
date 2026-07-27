function GetConfig()
{
    $config = [PSCustomObject]@{
        ServerUrl = 'http://192.168.1.10:8096'
        ApiKey    = 'your-api-key-here'

        # Optional Jellyfin user for the library query. /Items run without a user
        # context can return an inconsistent set that silently omits items, so the
        # query is user-scoped. Leave both unset to auto-pick an administrator.
        # Set UserName (resolved via /Users) or UserId to pin a specific user.
        # UserName = 'jellyfin-user'
        # UserId   = ''

        # Optional: path to Everything.exe for the WPF "Everything" search buttons
        # (search by series name / by season folder name). Omit to disable them.
        # EverythingPath = 'C:\Program Files\Everything\Everything.exe'

        # Optional UI language, two letters, matching a file in lang/ (en, de, ...).
        # Without it the system's UI language is used, falling back to English.
        # The -Language switch overrides this.
        # Language = 'de'

        # Optional, for the "unassigned folders" tab: the media folder names to look
        # for at the root of every share returned by GetPathMappings. A name that is
        # not present on a share is simply skipped - only folders that DO exist are
        # checked against the libraries, so one list can cover disks with different
        # contents. Omit to disable that tab's scan.
        # MediaFolders = @('Movies', 'Series', 'Anime Movies', 'Anime Series')
    }

    return $config
}

# Optional. Only used by -OutView WPF: double-clicking an episode opens its folder
# in Explorer. Jellyfin (often on Linux) reports server-side paths; map them to a
# Windows-reachable path (UNC or drive letter). Each entry maps a Jellyfin path
# prefix to the matching local path; the longest matching prefix wins. Return @()
# (or omit this function) to disable the open-folder feature.
function GetPathMappings()
{
    return @(
        [PSCustomObject]@{ LocalPath = '\\NAS\media'; JellyfinPath = '/media' }
    )
}
