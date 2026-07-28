# jf-lint configuration. Copy this file to jf-lint-config.ps1 and fill in your values.
#
# Only values live here. WHICH settings exist, and of what type, is declared once in
# jf-lint-types.cs - see the comments there for why that is C# and not a PowerShell
# class. The line below compiles it on first use and loads it from a cache afterwards,
# so this file works on its own (". .\jf-lint-config.ps1; GetConfig").

. (Join-Path $PSScriptRoot 'jf-lint-types.ps1')

function GetConfig()
{
    $config = [JFLintConfig]::new()

    # ---- required ----
    $config.ServerUrl = 'http://192.168.1.10:8096'
    $config.ApiKey    = 'your-api-key-here'

    # ---- optional: leave commented out to accept the default ----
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
function GetPathMappings()
{
    return @(
        [JFLintPathMapping]@{ LocalPath = '\\NAS\media'; JellyfinPath = '/media' }
    )
}
