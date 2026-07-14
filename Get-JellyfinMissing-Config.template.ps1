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
    }

    return $config
}
