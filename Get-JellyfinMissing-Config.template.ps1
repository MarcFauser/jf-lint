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
