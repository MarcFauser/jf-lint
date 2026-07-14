# Get-JellyfinMissing

Lists the episodes Jellyfin knows are **missing** from your collection - the ones
Jellyfin greys out in the UI when "Display missing episodes within seasons" is
enabled on a TV library.

The script asks Jellyfin (via the API) for the virtual placeholder items
(`LocationType = Virtual`) it created for every episode the metadata provider lists
but that you don't have a file for, then prints them grouped by series and season -
or in an interactive, sortable/filterable `Out-GridView` window.

Specials (season 0) are excluded by default.

## Requirements

- PowerShell 7+
- A Jellyfin API key (Dashboard -> API Keys)
- "Display missing episodes within seasons" enabled on the TV library, and a
  metadata refresh run, so the virtual items exist

## Setup

1. Copy the config template and fill in your values:

   ```powershell
   Copy-Item Get-JellyfinMissing-Config.template.ps1 Get-JellyfinMissing-Config.ps1
   ```

   Set `ServerUrl` and `ApiKey`. Optionally pin a `UserId`/`UserName`; otherwise the
   first administrator is used for the query. The real config is git-ignored.

   Optional: to open an episode's folder in Explorer on double-click (WPF view),
   implement `GetPathMappings()` in the config to map Jellyfin's server-side paths
   to Windows paths (UNC or drive). See the template. Omit it to disable that.

2. (Optional) Install the git hook that guards the changelog:

   ```powershell
   ./install-git-hooks.ps1
   ```

## Usage

```powershell
# Grouped console output, without specials
./Get-JellyfinMissing.ps1

# Window with collapsible per-series groups
./Get-JellyfinMissing.ps1 -OutView WPF

# Flat, sortable/filterable Out-GridView window
./Get-JellyfinMissing.ps1 -OutView GridView

# Include specials (season 0)
./Get-JellyfinMissing.ps1 -OutView WPF -IncludeSpecials
```

In the WPF view, a toolbar acts on the selected episode: open/copy its season
folder, and open/copy the Jellyfin season URL. Double-clicking a row opens the
folder too.

Double-click launcher: `list-missing.cmd` opens the WPF view.

## Why only episodes, not movies

Jellyfin does **not** track missing movies (sequels / "part 2"). A series has a
complete, numbered episode list from the provider, so Jellyfin can fill the gaps
with virtual items. A movie has no such container: Jellyfin never pulls the full
TMDB collection membership as a target set, so `IsMissing` for movies returns
nothing and collections only list movies you already own. Finding missing sequels
needs an external tool (TMDB collections, i.e. what Radarr does).

## Parameters

See the script's help for the full list:

```powershell
Get-Help ./Get-JellyfinMissing.ps1 -Detailed
```

Key ones: `-OutView Console|GridView|WPF`, `-IncludeSpecials`,
`-ServerUrl`/`-ApiKey`/`-ConfigPath`.

## Notes

- See [ARCHITECTURE.md](ARCHITECTURE.md) for design details.
