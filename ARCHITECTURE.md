# Architecture: jf-lint (Jellyfin Lint)

> **This describes the PowerShell tool, which was removed on 2026-09-23.** The C# tool that
> replaced it is described in [PORTING.md](PORTING.md) and [README.md](README.md). What is kept
> here is the Jellyfin behaviour it records - queries, fields, and what they cost, measured
> against the server - which still holds for whatever asks. The PowerShell files named below
> are in the git history.

PowerShell 7+ tooling that lists the episodes Jellyfin itself knows to be "missing" -
read over the Jellyfin API, grouped by series and season, or alternatively in an
interactive `Out-GridView` window or a WPF window with one tab per check.

> Paths in this document are **placeholders**: `nas-example`, `_jellyfin.example`,
> `\\nas\D$`. The real ones live in `jf-lint-config.ps1`, which is not in the repo.

## Files

- `jf-lint.ps1` - the main script
- `jf-lint-config.template.ps1` - template for the config (provides `GetConfig()`)
- `jf-lint-config.ps1` - the real config, loaded by dot-sourcing.
  NOT in the repo (it is in `.gitignore`) - copy the template there and fill in the values.
- `jf-lint.cmd` - double-click launcher
- `lang/en.json`, `lang/de.json` - UI strings (see "Language")
- `CHANGELOG.md` - change history (Keep a Changelog). The version itself lives in
  `$script:Version` in the main script, and nowhere else.
- `_git_hooks/pre-commit` - versioned hook template; aborts the commit when `jf-lint.ps1`
  is committed without a `CHANGELOG.md` entry (`git commit --no-verify` bypasses it)
- `install-git-hooks.ps1` - copies `_git_hooks/*` into `.git/hooks/`
  (run once after a clone or copy, since `.git/hooks` is not versioned)

Script and config sit in the same folder by default. The config is looked for next to the
script, or passed with `-ConfigPath`.

## Reading with progress

The missing-episode query is read page by page (`StartIndex`/`Limit`, 500 per page). The
first response carries `TotalRecordCount`, from which `Write-Progress` shows the percentage
read instead of several seconds of silence.

## Totals at series level

Series headers show `<missing> / <total>`. The episodes present per series come from ONE
bulk query over the Series items (`RecursiveItemCount`, fast, ~3 s); total = present +
missing. Do NOT set `EnableUserData=false` - it nulls `RecursiveItemCount`.

Per-season totals are deliberately NOT fetched: the API is too slow for it and, worse, it
does not answer the question. Measured 2026-07-29 against 10.11.11: one query per series
averages **136 ms** (sample of 25 across the whole size range, max 1.9 s), which is
**~71 s for 522 series**. All seasons at once
(`IncludeItemTypes=Season&Fields=RecursiveItemCount`) does complete now, but takes
**56.6 s** for 2,151 seasons - and returns `RecursiveItemCount = 0`. Season headers
therefore show only the missing count.

## Core mechanism

With "Display missing episodes within seasons" enabled on a TV library, Jellyfin creates a
virtual item (`LocationType: Virtual`) for every episode the metadata provider
(TheTVDB/TMDB) lists but that is missing locally. Those greyed-out episodes are exactly
what the script queries:

```
GET /Items?Recursive=true&IncludeItemTypes=Episode&IsMissing=true
          &Fields=PremiereDate&SortBy=SeriesSortName,ParentIndexNumber,IndexNumber
          &userId=<id>
```

`IsMissing=true` returns the missing episodes. In principle those should be aired ones
only - in practice Jellyfin also returns episodes with an air date in the future and ones
with no date at all (TBA). So after reading, the result is filtered on `PremiereDate` as
well: only episodes with a real date of today or earlier survive. Future and TBA episodes
(including whole series consisting only of those) drop out - you cannot have them yet
anyway. The filter runs before the counts, so the `<missing> / <total>` headers count aired
episodes only.
Auth header: `Authorization: MediaBrowser Token="<ApiKey>"`.

## Why episodes only, no movies

A series has a complete, numbered episode list at the provider, and Jellyfin fills the gaps
in it with virtual items. Movies have no such container: Jellyfin does not treat TMDB
collection membership as a target set and creates no virtual "missing movie" items.
Confirmed empirically: `IsMissing` for `Movie` returns 0, and the children of every BoxSet
are exclusively present files (`LocationType: FileSystem`). Finding missing sequels would
need an external source (TMDB collections, i.e. what Radarr does) and is deliberately out
of scope.

## User context

`/Items` without a user context can return an inconsistent set that silently omits items.
The missing-episode query is therefore user-scoped. Resolution order: config `UserId`,
config `UserName` (resolved via `/Users`), otherwise the first administrator. Note that
`/Users` is assigned to a variable first and piped afterwards - piping `Invoke-RestMethod`
directly hands the list on as a single non-enumerated object, and `Where-Object` /
`Select -First 1` then do not do what they look like they do.

**Several checks query deliberately WITHOUT `userId`, and that is the whole point.** With
a user context Jellyfin merges the per-folder series entries; measured 2026-07-30, 1,585
series without a user against 522 with one. The checks that look for merged, split or
orphaned entries would lose most of their findings in that merge - six of the seven
"folder produced no file" hits vanish, and the seventh then reports a healthy-looking
`ChildCount`.

## Output (`-OutView`)

For `GridView` and `WPF` a flat row per episode is built (`Series, Season, Episode, Code,
Title, Aired`); `Console` uses the raw items directly.

- `Console` (default): console output grouped series → season → episode
  (`Sxx Eyy  Title  (date)`), sorted client-side.
- `GridView`: the flat rows into `Out-GridView` - sortable and filterable, but no groups.
- `WPF`: a window with one tab per check. Column widths are computed by the DataGrid only
  once data rows are realized - with groups collapsed there are none, and every column
  collapses to its minimum. So binding happens FLAT first, then **one synchronous
  `UpdateLayout()`** is forced (realize rows, measure columns) and only then grouping is
  applied. That keeps the widths and makes the moment deterministic; an earlier version
  hung the grouping off a `ContextIdle` callback, where the dispatcher decides when it
  happens, and a silently ungrouped tab is worse than narrow columns. `MinWidth` per column
  as a second line of defence.
  **`VirtualizingPanel.IsVirtualizingWhenGrouping="True"` is mandatory on every grouped
  grid**: WPF turns UI virtualization OFF for a grouped `ItemsControl` by default. Without
  the attribute, grouping ~5k rows took **9.2 s instead of 1.2 s**, and a column drag cost
  **148 ms per step instead of 9 ms**.
  WPF needs an STA thread - pwsh runs MTA by default, so the window is built and shown in
  its own STA runspace (`Show-MissingWpf`). Binding works directly against the
  `PSCustomObject` rows (PSObject implements `ICustomTypeDescriptor`).

## The tabs, and the table that drives them

`$script:tab_ui` holds one entry per tab: the `x:Name`s of its TabItem, grid and search
box, its language key and whether it loads at start-up. `$script:tab_order` is the only
place the display order is written down, applied by removing and re-adding
`TabControl.Items` at runtime. `$script:scans` holds one entry per scan, keyed by name,
with the tabs it fills.

**Nothing is named after a position** - not the `x:Name`s, not the language keys, not the
keys in the state file. A tab can move without touching any of it. Every generic loop
derives from those tables rather than from a hand-written list, because a hand-written list
silently skips whatever is added next: that is how one tab ended up with no ellipsis, no
zoomed context menu and no stored column widths, three separate times. Two guards throw at
start-up rather than fail quietly - an unknown language key, and a tab that no scan fills.

The naming convention is `Area_Role` for both the `x:Name` and the variable behind it:
`Grid_Unknown`, `Filter_DeadEnd`, `Split_Mismatch_Top`, `$btn_mismatch_ok`.

## Talking to the JFLint plugin, with a fallback chain

Two questions cannot be asked over `/Items` at all, and a third would cost a full library
transfer. The
[JFLint plugin](https://github.com/MarcFauser/jellyfin-plugin-jflint) answers them on the
server. Every question exists as a pair of routes: `X` via `ILibraryManager` and `XDB`
straight off the database. Per question the tool walks three stages, fastest first:

| stage | route | typical |
|---|---|---:|
| 1 | `GET /JFLint/<Kind>DB` (from the database) | 15-80 ms |
| 2 | `GET /JFLint/<Kind>` (via `ILibraryManager`) | ~6 s |
| 3 | fetch what is needed and compute it here | 22-47 s |

Stage 2 is not redundant: the database route is not a promised plugin contract and can fall
victim to a future schema change. Stage 3 carries a server without the plugin. **When a
stage is skipped the tool says so** - one console line per check, yellow for stage 2 and
red for stage 3, naming the reason. Silence means every check came off the database route.
Without that, a degraded run would merely look inexplicably slow.

Two cases are explicitly not failures, or must not fall through: `200` with `[]` means "the
library is clean" and is the wanted answer; `401`/`403` **abort** instead of quietly
dropping to stage 3 - an expired key should look broken, not slow.

The pairing has a second purpose beyond redundancy: the two implementations must return the
same set for the same library, which makes each a check on the other. Measured against the
finished plugin, the locally computed fallback returned the identical 350 rows.

## Loading and refreshing (WPF only)

**Every tab loads in the background**, tab 1 included. The window opens immediately, each
tab header shows its own progress (`… (loading… 42 %)`) and binds as soon as *its* scan
returns; a slow tab never holds up a fast one. One scan may fill several tabs - the layout
scan fills three, because all of its questions come out of the same pass over the library,
and the rows carry the key of the tab they belong to.

Driving it: the `$script:scans` table, `$start_one_scan` / `$start_scans` (which stop a
still-running round of the same scan first), a `DispatcherTimer` polling everything that
runs, and `$bind_scan` binding the finished rows. Initial load, **Refresh** (all tabs) and
**Refresh tab** (the active one) all go through `$start_scans` - there is exactly one load
path, and the window never closes to reload. Filter text, sorting, column widths, splitter
position and the active tab therefore survive by themselves.

One scan is not automatic: the subtitle checks walk every library root over SMB and take
about 96 s, so they sit behind a button.

Three traps that must be respected here:

- **Set stored column widths in `LoadingRow`, not before.** A `DataGridColumn` only accepts
  a new `Width` once the grid has laid out real cells; before that it shows its `MinWidth`
  and the assignment is lost. At start-up every group is collapsed, so not a single cell
  exists and widths restored from the state file would have no effect.
  `$apply_stored_widths` therefore sets them again in the `LoadingRow` event, exactly once
  per grid - otherwise an edge the user has dragged since would snap back on the next
  refresh.
- **Bind first, sort afterwards.** Replacing an already-bound `ItemsSource` makes the
  DataGrid discard the new view's `SortDescriptions`. It does not happen on the very first
  bind - a mistake here therefore only shows up on the first refresh.
- **No `GetNewClosure()` in handlers that assign views.** A closure gets its own private
  module scope; even `$script:view_x = …` inside it does not reach the real script scope,
  and the sort and filter handlers keep working on the old view. The scan scriptblocks run
  in their own MTA runspaces and may use neither `Write-Progress`/`Write-Host` nor `exit` -
  progress goes exclusively through the `$State` hashtable.

`Set-StrictMode` and `$ErrorActionPreference` are **per runspace**, not per file. Neither is
inherited, so both lines appear at the top of every scriptblock that runs in one. Without
them a StrictMode violation is a non-terminating error: inside a `Where-Object` it drops
that one row and the scan carries on, so a tab ends up short and nothing looks broken.

## Sorting a column that holds a sentence

Where a finding reads like "150 subtitle file(s) in "Subs" next to 26 video(s)", sorting the
text puts 150 between 13 and 190. Those rows carry a numeric `SortKey` and the column sorts
on it via `SortMemberPath`. What the key means depends on the tab - subtitle files plus
videos, a season number, an episode-row count - and a tab whose finding is a folder name
keeps text sorting, because there alphabetical is the right answer.

## Toolbar and double-click (WPF only)

A toolbar whose buttons act on the **selected** row: **Open folder** (Explorer), **Copy
folder** (Windows path to the clipboard), **Open URL** (Jellyfin season link in the
browser), **Copy URL**, plus two **Everything** buttons - "series" searches for the series
name derived from the release folder name (`Get-SeriesSearchTerm`: everything before the
first year or `Sxx`), "season" for the whole season folder name. `Start-EverythingSearch`
calls `Everything.exe -newwindow -search "<term>"` (path from config `EverythingPath`; if it
is missing, the button says so).

The logic lives in reusable functions in the STA scope: `Get-SeasonUrl` (builds the web link
from `SeasonId`/`ServerId`), `Resolve-SeasonFolder` (server query plus `ConvertTo-LocalPath`,
returns the Windows folder) and `Set-Clipboard-Text` (`[System.Windows.Clipboard]`, needs the
STA thread). All button handlers and the double-click are plain scriptblocks (no
`GetNewClosure()`) so that they can see those functions and the runspace variables. Every
action reports through `Set-Status` (status line plus console); it is passed a language key,
never finished text - see "Language".

Double-clicking an episode row opens that season's folder in Explorer. The missing episode
is virtual (no file of its own), and the season objects often have no folder at all (the
episodes present live in one release folder per season). So on click, a **present** episode
of the same season is looked up via the row's `SeriesId` (`IsMissing=false`, `Fields=Path`)
and the folder of its file is opened. If the season has no present episode (purely virtual)
nothing happens, as intended. A double-click on a group header hits no `DataGridRow` (the
handler walks the visual tree from `e.OriginalSource` up to the `DataGridRow`), so series
and season headers do nothing.

**A folder that no longer exists opens its nearest existing ancestor.** Such a path is
usually wrong only in its last part or two - a release folder renamed, a season folder never
created - so `Open-FolderOrParent` climbs until something exists and names both paths in the
status line. It stops at the share root.

Jellyfin runs on Linux and returns server-side paths (`/…/nas-example/…`).
`ConvertTo-LocalPath` translates them back into a Windows path (UNC or drive letter) for
Explorer using the config's `PathMappings` (longest matching prefix). The handler is a plain
scriptblock (NOT `GetNewClosure()`) - only that way does it see both the function
`ConvertTo-LocalPath` and the variables in the runspace scope; a closure copies variables,
not functions. The mappings are built in WPF mode only (`GetPathMappings`, ~0.3 s, needs
SMB) and passed to `Show-MissingWpf`.

Specials (season 0, `ParentIndexNumber = 0`) are filtered out by default;
`-IncludeSpecials` includes them.

## Language

All UI strings live in `lang/<culture>.json`. `Get-UiLanguage` loads `en.json` first (base
**and** fallback) and lays the requested culture's file over it - a translation therefore
only has to contain the keys it actually translates. Order: `-Language` beats the config
(`Language = 'de'`), the config beats `CurrentUICulture`. If a key is missing everywhere its
own name is left standing, so the gap shows itself instead of hiding.

The XAML carries `{{key}}` placeholders, replaced on load and XML-escaped in the process (an
`&` in a translation cannot tear the markup apart). In code the strings come from
`$Lang.<key>`; the scan runspaces get the table as an argument of their own, because they
build their group labels themselves.

**Only the status line is bilingual.** `Set-Status` takes a key plus format arguments and
writes the translated text into the window but the **English** one to the console
(`[jf-lint] …`). For that, the plain English table `$LangEn` is passed into the STA runspace
alongside `$Lang`. Everything meant to be handed on is therefore English regardless of the
language setting: the console output, the Ctrl+D diagnosis block (whose texts are fixed in
the code, not in the language files) and the `Console`/`GridView` output.

The type column shows `Kind` (translated), while the diagnosis and the fetcher query work
with `Type` (`Movie`/`Series`, untranslated) - otherwise the analysis would depend on the
language setting.

## Config structure (`GetConfig()` returns a typed object)

- `ServerUrl` (string)
- `ApiKey` (string)
- `UserId` / `UserName` (optional) - pins the user for the query
- `EverythingPath` (optional) - path to `Everything.exe` for the Everything buttons
- `MediaFolders` (optional) - the folder names looked for at the root of every share

Optionally a function `GetPathMappings()` in the config PS1 (only for opening folders in WPF
mode): returns an array of `@{ LocalPath; JellyfinPath }`. The real config builds it
dynamically from the NAS admin shares (`D$..Z$` plus a `drive-info.txt` naming the disk,
which is the sub-folder Jellyfin mounts). If the function is missing or returns `@()`,
opening folders is silently disabled.

## Parameters

- `-ServerUrl`, `-ApiKey` - optional, override the config
- `-ConfigPath` - alternative config
- `-IncludeSpecials` - also lists missing specials (season 0)
- `-Language` - two-letter UI language, e.g. `en` or `de`
- `-SequentialScans` - WPF only, load the tabs one after another so the printed times say
  what each scan costs on its own
- `-OutView` - `Console` (default) / `GridView` / `WPF`

## Code style (please keep to it)

- Allman braces, braces at the same level
- Single quotes for strings without variables, double quotes only for interpolation
- **Everything written is English** - code, comments, host output, commit messages and every
  document in the repo. UI text is the one exception, and only because it goes through the
  language files.
- `$null = …` to discard output, not `[void](…)` - it can be extended to the right with a
  pipe without moving a bracket.

## Requirements

- PowerShell 7+
- "Display missing episodes within seasons" enabled on the TV library and a metadata refresh
  run, otherwise the virtual items do not exist.
- `Out-GridView` (part of `Microsoft.PowerShell.Utility`) for `-GridView`.
- The [JFLint plugin](https://github.com/MarcFauser/jellyfin-plugin-jflint) is optional:
  without it the affected tabs fall back to computing their findings locally, which is
  correct but slow.
