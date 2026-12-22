# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/).

## Versions

- [Unreleased](#unreleased)
- [7.4.1](#741---2026-12-22) - 2026-12-22
- [7.4.0](#740---2026-12-21) - 2026-12-21
- [7.3.4](#734---2026-12-21) - 2026-12-21
- [7.3.3](#733---2026-12-21) - 2026-12-21
- [7.3.2](#732---2026-12-21) - 2026-12-21
- [7.3.1](#731---2026-12-21) - 2026-12-21
- [7.3.0](#730---2026-12-21) - 2026-12-21
- [7.2.2](#722---2026-12-21) - 2026-12-21
- [7.2.1](#721---2026-12-21) - 2026-12-21
- [7.2.0](#720---2026-12-21) - 2026-12-21
- [7.1.4](#714---2026-12-21) - 2026-12-21
- [7.1.3](#713---2026-12-21) - 2026-12-21
- [7.1.2](#712---2026-12-20) - 2026-12-20
- [7.1.1](#711---2026-12-20) - 2026-12-20
- [7.1.0](#710---2026-12-20) - 2026-12-20
- [7.0.3](#703---2026-12-20) - 2026-12-20
- [7.0.2](#702---2026-10-04) - 2026-10-04
- [7.0.1](#701---2026-09-30) - 2026-09-30
- [7.0.0](#700---2026-09-30) - 2026-09-30
- [6.3.0](#630---2026-09-29) - 2026-09-29
- [6.2.2](#622---2026-09-29) - 2026-09-29
- [6.2.1](#621---2026-09-29) - 2026-09-29
- [6.2.0](#620---2026-09-29) - 2026-09-29
- [6.1.0](#610---2026-09-29) - 2026-09-29
- [6.0.0](#600---2026-09-29) - 2026-09-29
- [5.1.3](#513---2026-09-29) - 2026-09-29
- [5.1.2](#512---2026-09-29) - 2026-09-29
- [5.1.1](#511---2026-09-29) - 2026-09-29
- [5.1.0](#510---2026-09-29) - 2026-09-29
- [5.0.0](#500---2026-09-28) - 2026-09-28
- [4.0.3](#403---2026-09-28) - 2026-09-28
- [4.0.2](#402---2026-09-28) - 2026-09-28
- [4.0.1](#401---2026-09-28) - 2026-09-28
- [4.0.0](#400---2026-09-28) - 2026-09-28
- [3.2.1](#321---2026-09-28) - 2026-09-28
- [3.2.0](#320---2026-09-27) - 2026-09-27
- [3.1.7](#317---2026-09-27) - 2026-09-27
- [3.1.6](#316---2026-09-27) - 2026-09-27
- [3.1.5](#315---2026-09-27) - 2026-09-27
- [3.1.4](#314---2026-09-26) - 2026-09-26
- [3.1.3](#313---2026-09-26) - 2026-09-26
- [3.1.2](#312---2026-09-24) - 2026-09-24
- [3.1.1](#311---2026-09-24) - 2026-09-24
- [3.1.0](#310---2026-09-24) - 2026-09-24
- [3.0.1](#301---2026-09-24) - 2026-09-24
- [3.0.0](#300---2026-09-24) - 2026-09-24
- [2.2.1](#221---2026-09-23) - 2026-09-23
- [2.2.0](#220---2026-09-23) - 2026-09-23
- [2.1.0](#210---2026-09-18) - 2026-09-18
- [1.6.0](#160---2026-08-23) - 2026-08-23
- [1.5.0](#150---2026-07-31) - 2026-07-31
- [1.4.3](#143---2026-07-31) - 2026-07-31
- [1.4.2](#142---2026-07-31) - 2026-07-31
- [1.4.1](#141---2026-07-31) - 2026-07-31
- [1.4.0](#140---2026-07-31) - 2026-07-31
- [1.3.2](#132---2026-07-31) - 2026-07-31
- [1.3.1](#131---2026-07-30) - 2026-07-30
- [1.3.0](#130---2026-07-30) - 2026-07-30
- [1.2.1](#121---2026-07-30) - 2026-07-30
- [1.2.0](#120---2026-07-30) - 2026-07-30
- [1.1.0](#110---2026-07-30) - 2026-07-30
- [1.0.0](#100---2026-07-14) - 2026-07-14

## [Unreleased]

## [7.4.1] - 2026-12-22

Acceptance scripts only; the program does what 7.4.0 does.

### Added

- `acceptance/invented-library.ps1`: a made-up Jellyfin server inside the process, put behind the
  tool's own `HttpClient`. A check on it runs end to end through the shipped code, needs no config,
  key or server, and cannot go red because somebody tidied the library.

### Changed

- Seven checks judge on an invented library instead of on defects of the real one: `check-badrelease`,
  `check-episodemovie`, `check-flatten`, `check-invisible`, `probe-year-disc`, `probe-surplus-empty`
  and `probe-undo-names-all`. All seven were red because the user had repaired what they counted. The
  live library is reported beside them. 57 faults put into the scans and the window one at a time
  were all caught.
- `probe-surplus-empty` and `probe-undo-names-all` run from a folder of their own and no longer open
  the user's list of filed decisions.
- `check-flatten` exits with 1 when the invented library comes out wrong, and `check-episodemovie`
  when one of its stages dies.
- `run-all.ps1` no longer counts the two helper scripts as green checks.

### Fixed

- `probe-copy-rows` reported an intact clipboard as lost, because it read it once, right after writing
  it. It asks for up to three seconds now.
- The same probe took a clipboard it could not read at the start for an empty one, and would have
  cleared it at the end. It leaves it alone now and says so.
- `probe-ask-dialog`, `probe-copy-rows`, `probe-lost-messages` and `probe-tab-loading` saved the
  position of their offscreen window over the user's, so the tool forgot where it had stood. They
  save nothing now.

## [7.4.0] - 2026-12-21

### Added

- **A start that fails says why, in a message box.** `jf-lint.exe` is a window program without a
  console, so a double-click without a config ended after 0.2 s with nothing on the screen - the
  first thing anybody does who has just unzipped it. Now it names the two files, the folder and the
  three steps. A mistake in the config shows the compiler's message with the line, a missing
  `ServerUrl` or `ApiKey` is named, and a window that an error closes says so and where the crash
  log is. In English or German like the window. `--scan`, `--selftest` and `--screenshot` never
  show one: a script has nobody to press OK.
- **`THIRD-PARTY-NOTICES.txt` in both zips**, with the licenses of Roslyn, Microsoft.Data.Sqlite,
  SQLitePCLRaw and SQLite, which the zips carry and until now did not name. Packing stops when a
  package is missing there or states another license, so an automatic update cannot ship one
  unnoticed.

### Changed

- README: what to expect from Windows at the first start (the programs are not code-signed), how
  to check a download, and no fixed number of checks and tabs any more - it said 31 and 36 and had
  been wrong for a while.
- The release test starts both zips the way a new user does, without a config and with a typo in
  it, and reads the message boxes. The 7.3.0 zip fails exactly those two cases.

### Fixed

- **Most checks in the window failed with "could not reach ... within 5 s" although the server was
  there.** The window starts about thirty checks at once, and since the move to .NET 11 (7.1.0) they
  used up the threads that were also needed to open their connections: 23 of 29 failed on a machine
  with 16 cores. .NET 10 did the same on a small machine, 11 of 29 with four cores. Every check now
  has a thread of its own and none fails, with 16 cores or with four. A single check on the
  command line was never affected.
- Acceptance: `check-sweep-threads` runs a full sweep in a process that is told it has four cores,
  and `probe-rowmenu` looks the menu entries up by name - since "Copy rows" was added it had been
  reading the entry above the one it meant.

## [7.3.4] - 2026-12-21

### Changed

- **The last six brace findings are gone, so every script in the repository now follows the brace
  rules of the PSScriptAnalyzer settings.** In `Flatten-EpisodeFolders.ps1` three multi-line
  `@{ }` closed behind their last entry and now close on a line of their own; in
  `probe-cell-scroll.ps1` one line got its spaces inside the braces. Layout only: same tokens and
  same syntax tree as before, and `check-flatten-naming` and `probe-cell-scroll` pass. No release
  of its own.

## [7.3.3] - 2026-12-21

### Changed

- **The acceptance scripts put their braces on lines of their own**, as the PSScriptAnalyzer
  settings ask (`PSPlaceOpenBrace` and `PSPlaceCloseBrace`, `OnSameLine = $false`): 484 findings
  in 54 of the 74 scripts, now none. Layout only. Every changed script has the same tokens apart
  from newlines and the same syntax tree as before (the comparison caught a `ForEach-Object`
  block moved to its own line on purpose), line endings stay as they were, every other analyzer
  rule counts exactly as before, and `check-childless`, `check-titleshift` and `check-evidence`
  pass. The two `for` loops that shared one line in `probe-path-clip.ps1` were unfolded by hand.
  No release of its own.

## [7.3.2] - 2026-12-21

### Changed

- **`check-childless` and `check-titleshift` judge the rule on invented cases, and only report the
  live library.** 7.3.1 had tied them to today's library again, which is how they went red in the
  first place - fixing a finding is what the tabs are for. `check-childless` feeds six made-up
  folders to the rule; `check-titleshift` runs the whole scan on a made-up library of 17 episodes.
  Each case was broken on purpose and went red on the fault it is written for - ten breaks in all,
  among them the "folders only below it" case and the episode-marker and hyphen breaks that the
  real library could no longer show. On the live rows they keep only what tidying cannot turn red.
- `ChildlessFolderScan`: the rule (`HoldingNothing`) sits apart from the two queries, and
  `LibrarySnapshot` has an internal constructor over rows that are already there, both for the
  checks above. The tool behaves as before: the scan lists the same 94 folders. No release of its
  own.

## [7.3.1] - 2026-12-21

### Fixed

- **Two acceptance checks measured the library of August 2026.** `check-childless` asked for two
  folders that have since been fixed (Transformers deleted on 2026-09-30, Captain Marvel's film
  unpacked); it now names two folders that the disk showed as empty on 2026-12-21, where 94
  folders held nothing but `checksum.blake2s` - the same 94 the scan lists. `check-titleshift`
  expected at least 240 rows and three series that were fixed on 2026-09-24; its bounds were
  measured again against deliberate breaks of the extractor (48 rows healthy, 38 without the
  umlaut step), and a new guard catches the false row that break produces. Both checks say what
  they can no longer see: the library holds no case for the "nothing playable below it" rule of
  the first, nor for the episode-marker and hyphen breaks of the second. No release of its own:
  the program did not change.

## [7.3.0] - 2026-12-21

### Added

- **`jf-lint-cli.exe`, the command line that works in a console.** The same program as
  `jf-lint.exe`, built as a console program: its log appears in the console, the shell waits for
  it, and the exit code is 0 or 1. `jf-lint.exe` is a window program, and Windows does not attach
  one to the console it was started from - measured in real console windows, `jf-lint.exe --scan`
  and `jf-lint.cmd --scan` showed nothing at all, from cmd and from pwsh; only a redirect did. The
  README's command-line examples now use `jf-lint-cli.exe`. Both exes are made by the same SDK
  task and differ only in that one flag.

### Changed

- **The release zips no longer carry `jf-lint.cmd`.** It stays in the repository as the starter of
  a working copy, and there it now hands the command line to `jf-lint-cli.exe`, so its output
  shows too. In a release, `jf-lint.exe` opens the window and `jf-lint-cli.exe` is the command line.
- The tool finds its folder by `jf-lint-config.template.csx` next to `lang\en.json` instead of
  `jf-lint.cmd`, which is not in the zips any more.
- The release test starts `jf-lint-cli.exe` for the scan and `jf-lint.exe` for `--selftest`, checks
  that one is a console and the other a window program, and where each took its runtime from.

## [7.2.2] - 2026-12-21

### Fixed

- **The CHANGELOG entry of an automatic update names the packages.** Dependabot's weekly group
  titles its commit "Bump the dependencies group with N update(s)"; the package and versions are
  only in the body - "Bumps X from a to b" for one package, "Updates `X` from a to b" for each of
  several. The entry now lists those. No release of its own: the program did not change, and the
  next release carries this entry along.

## [7.2.1] - 2026-12-21

### Changed

- **Rebuilt for a dependency update** (Dependabot): Bump the dependencies group with 1 update (#2).
  That update is Microsoft.CodeAnalysis.CSharp (Roslyn) from 5.6.0 to 5.13.0, the compiler that
  compiles `jf-lint-config.csx` at start. The first release made entirely by the automatic path:
  tested, merged, versioned and published without a hand on it. (This sentence was added in
  7.2.2; the generated line above did not name the package.)

## [7.2.0] - 2026-12-21

### Added

- **`jf-lint.cmd --selftest`** writes one run into a throwaway history database beside
  `jf-lint.exe`, with the same code the window uses after a scan, reads it back and deletes it.
  No config, server or window needed. If SQLite cannot load, it says why, down to the missing
  `e_sqlite3.dll`. The release workflow runs it on both zips, so SQLite is now tested before a
  release instead of only resolved.

### Changed

- **Dependency updates are automatic.** Dependabot opens one pull request a week for the .NET
  SDK, the NuGet packages and the GitHub Actions together. A workflow merges it into the current
  main, builds, packs and starts both zips exactly as a release does, and only if all of that
  passes merges it, raises the version and, for the SDK or a package, publishes the release. A
  failing update stays open as a pull request. Until now each update waited for a merge by hand.
- The release workflow and the update workflow share one script for building, packing and
  starting the zips (`Invoke-ReleaseBuild.ps1`), so an update passes the same test a release does.

## [7.1.4] - 2026-12-21

### Fixed

- **A config that does not compile is reported in English on every Windows.** The compiler's
  message took Windows' display language: under de-DE, CS0103 came out as "Der Name ... ist im
  aktuellen Kontext nicht vorhanden" inside an otherwise English log. `ConfigLoader` now formats
  it with the invariant culture.

### Changed

- **Roslyn's translations are no longer shipped**, in no build: after the fix above nothing reads
  them. 7.1.3 had its German ones in `bin\de\`; the 13 language folders of a Debug build are gone
  too. WPF's German texts in the standalone runtime stay, because they reach the window (a text
  box's menu says Kopieren and Einfügen).

## [7.1.3] - 2026-12-21

### Changed

- **Both release zips have one clean layout.** `jf-lint.exe` and `jf-lint.dll` sit at the top
  next to `jf-lint.cmd`, `lang\` and the config template; Roslyn, SQLite and everything else they
  bring are in `bin\`, and the standalone zip keeps its .NET runtime in `bin\dotnet\`. Both zips
  come from one publish and are the same program. The standalone zip used to hold one
  single-file exe that unpacked 426 files into `%TEMP%\.net\jf-lint\` on its first start and ran
  from there; it now runs where it was unzipped and unpacks nothing. The layout is made by the
  .NET host's own means (`localPath` in `jf-lint.deps.json`, `AppHostRelativeDotNet`), not by code
  in the tool, and needs the .NET 11 SDK to build. The standalone runtime keeps WPF's messages in
  English and German only, as Roslyn's already were. Zip sizes: 5.3 MB and 75.4 MB (7.1.1: 7.0 MB
  and 67.2 MB).
- **The tool finds its folder from `jf-lint.dll` alone.** The extra starts at the exe, the base
  directory and the working directory are gone: they only existed for the single-file layout and
  for probes run from a foreign directory, and a fallback could only ever find a folder that
  belongs to something else.
- **Every probe and the acceptance harness load the Debug build of their own tree.** Ten probes
  and `run-all.ps1` used to take the newest `jf-lint.dll` anywhere below the root, which could be
  a Release publish or a copy in `tmp\`.
- **The release workflow starts each zip before it publishes it** (`Test-ReleaseZip.ps1`): with a
  server that does not exist, from another folder, and with the host's trace on. It checks that
  the config compiles with Roslyn from `bin\`, that the cache is written beside `jf-lint.exe`,
  and where hostfxr and the Desktop runtime came from. Broken on purpose before it was trusted.
- **The workflows use `actions/checkout` v7 and `actions/setup-dotnet` v6**, the current
  releases, instead of v4 on Node 20. Dependabot now watches the Actions too, majors included; an
  update that only touches the workflows raises the version without a release, because the
  released files do not change.

## [7.1.2] - 2026-12-20

### Fixed

- **Release notes no longer break mid-sentence.** GitHub renders every newline in a release body
  as a line break, so the notes of v7.1.1, taken line for line from this file, broke wherever the
  CHANGELOG wraps. `Get-ReleaseNotes.ps1` now joins a wrapped line onto the list item or paragraph
  it continues, and leaves code fences, headings, tables, quotes and nested items alone. Checked
  on a sample with each of those shapes and on the 7.1.1 section: its 21 lines become 6 with the
  same words, and the previous version of the script fails both checks.

## [7.1.1] - 2026-12-20

### Added

- **Release zips on GitHub.** A pushed tag `vX.Y.Z` builds two zips in GitHub Actions from a
  clean checkout and attaches them to a release: `jf-lint-vX.Y.Z-win-x64.zip` needs the .NET 11
  Desktop Runtime, `jf-lint-vX.Y.Z-win-x64-standalone.zip` needs nothing installed. The workflow
  refuses a tag that is not the `<Version>` in `JfLint.csproj` and refuses to pack the config or a
  personal list. The README says where to download them, `RELEASING.md` how they are made.
- **Dependabot** watches the .NET SDK in `global.json` (pinned to 11.0.101, rolling forward to the
  latest patch) and the NuGet packages. Merging one of its pull requests raises the patch version,
  writes the CHANGELOG entry, tags and releases (`.github/workflows/dependency-release.yml`).

### Fixed

- **The tool looks for its folder from the assembly first, then from the exe.** `Paths.Root`
  started at the base directory and then the working directory. A probe loads `jf-lint.dll` into
  pwsh, where the base directory is pwsh's own folder, so the root came from the working
  directory: a probe run from another checkout's directory wrote its test entries into that
  checkout's lists. The standalone build unpacks its assemblies into `%TEMP%\.net\jf-lint\`, so
  there it is the exe's folder that holds `lang\` and the config. Both measured: a dll loaded from
  a second tree, with this repository as the working directory, now resolves its own tree, and
  both release builds started from `C:\Windows` through their `jf-lint.cmd` compiled the config
  beside them.
- **`jf-lint.cmd` starts a `jf-lint.exe` beside it** before looking for the Debug build, which a
  release zip does not have.

## [7.1.0] - 2026-12-20

### Changed

- **jf-lint runs on .NET 11** (`net11.0-windows`, `Microsoft.Data.Sqlite` 11.0.1) and needs the
  .NET 11 Desktop Runtime. .NET 11 is supported until 2028-11-14, the same day as .NET 10.
- **17 string comparisons name `StringComparison.Ordinal`.** .NET 11 adds `char` overloads
  (`LastIndexOf('\\')`, `StartsWith('.')`) that CA1307 flags; the comparison was ordinal before
  and stays so.
- **The acceptance harness runs in a portable PowerShell 7.7** unpacked under
  `tmp\pwsh-<version>\`. The probes load `jf-lint.dll` into their own process, and PowerShell 7.6
  runs on .NET 10: it loads the dll and then fails on the first type with
  `Unable to find type [JfLint.Session]`, which is how 59 of 73 went red on the first run.
  `run-all.ps1` picks the portable pwsh by itself (`-PowerShell` overrides it) and refuses to start
  with one that is too old; a single probe started that way refuses with the reason.
- **`Jellyfin-Lint-MixedQualityOk.json` is gitignored**, the last personal list the tool writes
  that was missing there.

## [7.0.3] - 2026-12-20

### Added

- **A license: GNU AGPL v3.0**, the same as the JFLint plugin, ahead of publishing the repository.
- **The README says how the project started**: a friend asked for help with his Jellyfin library.

### Changed

- **`acceptance/probe-ask-dialog.ps1` uses invented session names** (`alice`, `LIVINGROOM`)
  instead of a real user and device name.
- **`Jellyfin-Lint-SurplusEpisodeOk.json` is gitignored** like the other personal lists the tool
  writes; it was the only one missing.

## [7.0.2] - 2026-10-04

### Changed

- **"Poster from the media folder" is now called "Wrong posters", and its explanation names all
  four groups.** The name only fitted the first two. Its last group - a landscape picture in the
  poster slot, a frame from the video stored when the first scan found no match - held 70 movies
  on 2026-10-04, and nobody looked for them under a name about local files; they were found by
  hand on *Girls United*. The explanation still called "no poster at all" the last group, which
  it has not been since the landscape group came in, and it said nothing about the cure: a
  refresh with `imageRefreshMode=FullRefresh` and `replaceAllImages=true`. A refresh that only
  fills images keeps the frame, and that is how all 70 got there. One refresh each with images
  left 7: three for which no provider the library uses has a poster, one local file (*Oxygen*,
  below), and three without any provider id.
- **The explanation also names the case the tab cannot see as local.** A plugin that badges
  posters saves the badged copy into the metadata folder, so a local file it started from no
  longer looks local here and lands in the landscape group instead. Seen on *Oxygen*: a release
  screenshot sheet named like the video, which no refresh could replace until the file was
  renamed.

## [7.0.1] - 2026-09-30

### Fixed

- **"Movie folder not recognised" told you to report the folder, and that does not work.** Its
  last group - nothing on disk explains it any more - said "report the folder". Reporting a
  release folder refreshes only its existing `Folder` item; whether it is a movie is decided when
  the quality folder ABOVE it reads its children again. Measured the same night: eleven folders
  reported in one call, and the eight with a sibling in that call were fixed, because Jellyfin
  moves the refresher of two siblings onto their common parent and reads that too; the three
  that stood alone in their quality folder stayed plain folders for seven minutes and more, with
  the server log showing only their own refresh. The heading and the tab's explanation now name
  the quality folder.

## [7.0.0] - 2026-09-30

### Added

- **New tab "Movie folder not recognised": release folders Jellyfin did not take for a movie.**
  It then makes the folder a plain folder and each video in it a film of its own, looked up by the
  file name instead of the folder name, and the folder's NFO and images belong to no film. Found
  by hand on 2026-09-29 while looking at *Gladiator II*, whose audio subfolder did exactly that;
  no tab showed it. The test needs no disk: a movie whose parent is the very folder its file lies
  in (`MovieResolver.FindMovie`, v12.1). A quality folder does not pass it, even with a stray file
  in it, because it also holds recognised movies whose files lie deeper. The rows come out of the
  library fetch every refresh makes anyway; a refresh of this tab alone asks for itself, 0.9 s.
- **One look into each listed folder says why**, in the order Jellyfin checks: a subfolder that
  is not an extras folder, not one Jellyfin ignores (Subs, dot folders, ...) and not hidden by an
  empty `.ignore`; otherwise more than one video; otherwise nothing on disk explains it any more
  and the folder only needs reporting. Measured on 2026-09-30 over 2,336 movies: 13 folders -
  *Hitman* (EFQ) with its `Tonspur` folder, *Alien³ - The Legacy Cut* with three videos, and
  eleven in the last group: ten of the VECTOR folders flattened on 2026-09-29 and not yet reported,
  and *Captain Marvel* (PsO).
- **New tab "External audio": audio tracks Jellyfin never offers.** Two groups: tracks in a
  subfolder, where Jellyfin never looks (`MediaInfoResolver.GetExternalFiles` reads only the
  video's own folder), and tracks beside a video whose name none of them starts with, followed by
  a dot. Theme songs, dot folders and anything an empty `.ignore` hides are left out. Behind a
  button, the same walk over SMB as the subtitle tab; measured with warm caches 3.5 s. On
  2026-09-30: *Hitman*'s `Tonspur` in the first group, and eight loose tracks in six movie folders
  in the second - *Crank* alone has three (`english.ac3`, `english.dts`, `german.ac3`).
- `acceptance/check-moviefolder.ps1`: the list rule on made-up rows (quality folder with a stray
  file not flagged), the cause on folders made up in `tmp\` for every branch, and live the own
  query against the shared fetch. `acceptance/check-extaudio.ps1`: the walk over a made-up tree
  with one case per rule, and live over the library, reported. Each broken once on purpose - the
  quality-folder exclusion, the `.ignore` test - and each went red on exactly that case.

### Changed

- The subtitle scan's library roots, its walk, its video extensions and its "belongs to this
  video" rule are shared with the external-audio scan now instead of private to it. Nothing about
  the subtitle tab changes.

## [6.3.0] - 2026-09-29

### Added

- **A cut path fades in at its left edge.** Where the path column cuts off the start of a path,
  its first 20 px go from 30 % to full opacity, so the edge reads as "continues to the left"
  rather than as a letter chopped in half - the user's idea, 30 % rather than transparent "so it
  does not go completely white". A path that fits whole is not faded. The fade sits on a border
  around the text, not on the cell, so the selection highlight keeps its full colour (new
  `PathColumn`, still a `DataGridTextColumn`, so saved widths, sorting and copying are untouched).
  Measured interleaved on "Audio language", a scrollbar step costs the same with it (median
  13.5-24.6 ms against 14.5-24.7 without); what the masks cost the graphics card cannot be
  measured offscreen.
- `probe-path-clip.ps1` checks the fade: a mask exactly where a path is cut, and on rendered
  pixels a light cut edge against dark text further in - broken on purpose to a mask that fades
  nothing, that last check went red while "a mask is set" stayed green.

## [6.2.2] - 2026-09-29

### Changed

- **Path columns show the whole path right-aligned and cut off the start - no "…" any more.**
  The user asked why the text could not simply stand there and be clipped on the left. Until now
  a cell of its own (`HeadTrimText`) computed the cut with about ten text layouts per cell and put
  an ellipsis in front; while a scrollbar drag lands on unbuilt rows that was most of the cost of
  a step. A cheaper way to compute the cut was built and verified first (glyph widths plus a
  measured safety margin - laid out, text runs up to 0.60 px wider than its glyph widths add up
  to), and it was exactly as fast as simply letting the cell clip: measured interleaved on the
  2,314 rows of "Audio language", 11.6-24.0 ms a step clipped against 11.8-26.5 ms for the
  computed cut, and 20-44 ms before. So the cell class is gone and the columns are plain text
  columns with a style. The tooltip shows the whole path now.
- `acceptance\probe-path-clip.ps1` replaces `probe-head-trim.ps1`.

## [6.2.1] - 2026-09-29

### Changed

- **"Audio language" shows "No audio track" first.** It holds the fewest files - 3 of 2,314
  for German on the reference library - and the worst news: a file without sound, or one
  Jellyfin never managed to read. The other two follow in their old order, "No German audio
  track" and then "Language not stated". The tab header counts the first group in red, so the
  red number is now the one that matters most. Asked for by the user.

## [6.2.0] - 2026-09-29

### Changed

- **Spinning the wheel goes much further.** Each further notch in a spin adds 1 to the
  multiplier instead of 0.6, and the ceiling is 10 notches' worth instead of 4 - 480 px a
  notch, about one viewport. Top to bottom of the 2,314 rows of "Audio language" (41,649 px)
  took about 220 notches and now takes about 90. A single notch still moves exactly what
  Windows says; five spun notches go 720 px instead of 528.

### Fixed

- **Dragging the scrollbar thumb through a long list was sluggish.** The grids built every row
  a drag landed on from scratch (`VirtualizationMode=Standard`). They reuse row containers
  again (`Recycling`, WPF's default): measured on "Audio language" with jumps of 1.5
  viewports, the median per step went from 33-41 ms to 16-23 ms, the slowest tenth from 60 ms
  to 24-37 ms, and the rows kept alive from 180-570 to 56. A shorter `CacheLength` was tried
  and measured worse.
- **The "one row drawn indented" of 1.4.3 has a cause, and it is gone for good.** It was the
  reason for `Standard`, and it was reproduced offscreen for the first time: under
  `Recycling`, in the two-level grouping of "Missing episodes", a row moved into another group
  sometimes came back with its row header visible at 6 px - the binding that hides it looks
  up the DataGrid and had not resolved - and its cells 6 px to the right. `RowHeaderWidth` is
  now 0, so that header takes no room whatever its visibility: 0 rows out of line in 2,025
  placements, against 21-25 steps with one before. The one-level "Audio language" never
  showed it. New `acceptance\probe-row-alignment.ps1` measures it and breaks it on purpose.
- **probe-scroll-smooth went red at random.** The window's checks bound their rows on the UI
  thread while it measured, and a stall broke a spin - or even the deliberate notches, 144
  against 240. The window has a `SkipScans` switch for such probes now, and the probe reads
  the offset once per rendered frame instead of between pumps. It also pins the acceleration
  exactly: 1+2+3+4+5 notches for five spun ones, and 95 for fourteen, where no ceiling would
  give 105.

## [6.1.0] - 2026-09-29

### Changed

- **The language picker of "Audio language" puts the languages this Windows is set up for at the
  top**, above a line, and keeps them in the alphabetical list below as well. Three places count,
  because none alone says it: the language list under Settings
  (`HKCU\Control Panel\International\User Profile`, `Languages`), the display language and the
  regional format. On the user's machine that list held only `en-DE`, the display language was
  `en-US`, and German came in through the regional format `de-DE` - so German and English, the
  two the user named. The line is a disabled entry: the keyboard skips it and a click cannot pick it.
- **The picker is rounded like the search box**, grey at rest, purple under the mouse and with the
  Jellyfin gradient while open; the list opens in a rounded panel of its own.
- `probe-audiolang-tab.ps1` checks the new layout: "none" first, exactly the Windows languages
  above one line, all 251 below it, and a line that cannot be picked. Its first version of that
  last check read the entry while the tab was not selected - a TabControl only builds the
  selected tab - so the entry did not exist and `[bool]$null` passed as "cannot be picked" even
  with the line made pickable on purpose. It now selects the tab and fails when there is no entry;
  broken the same way again, it went red.

## [6.0.0] - 2026-09-29

### Added

- **New tab "Files never read": movies and episodes Jellyfin recorded no picture size for.**
  Such a file never gave up a video stream, so it does not play while its entry looks normal, and
  no other tab listed it - "Audio language" showed the three on the reference library only
  indirectly, as files without a track. The list comes out of the library fetch every refresh
  makes anyway, so a sweep pays nothing for it; a refresh of this tab alone asks for itself, 33 s
  for the same fields. Measured on 2026-09-29: of 29,424 movies and episodes with a path, exactly
  three have neither width nor height.
- **The first kilobyte of each listed file says which fault it is** (read without a read-ahead
  buffer, so one kilobyte is what crosses the share). Three groups: the file starts with nothing
  but zeros, or is empty - replace it; the file has data and Jellyfin still read nothing - its
  probe failed on a real file; and not checked on disk, with the reason (no path mapping, or the
  error of opening it). On 2026-09-29 all three are in the first group: *Bailey* 2751 MB, *The
  Wolf's Call* 7249 MB, *Numb3rs* S03E01 260 MB.
- `acceptance/check-unread.ps1`: the disk reading on files made up in `tmp\` for every branch
  (zeros, zeros only in the first kilobyte, data, empty, shorter than a kilobyte, missing,
  unmapped), and live the scan's own query against the sweep's shared fetch, which must give the
  same rows. The three real files are reported, not expected: they are going to be replaced. With
  the empty-file branch broken on purpose, the check went red on exactly that file.

## [5.1.3] - 2026-09-29

### Fixed

- `check-mediatags.ps1` no longer expects *Fullmetal Alchemist: The Final Alchemy* in the codec
  group. The `H265-WAYNE` release with an h264 file inside was replaced by `H264-ZeroTwo`, whose
  name matches its file, so the tab rightly dropped it and the check went red for a library that
  had been fixed. The same case stays checked on an invented name in `check-codecname.ps1`, which
  no repair can take away. Nothing in the tool changed.

## [5.1.2] - 2026-09-29

### Fixed

- **The tab strip no longer reshuffles when a tab is clicked.** WPF's `TabPanel` moves the row
  holding the selected tab down to the content, so with 36 tabs in four rows every click moved
  the tab one was about to click next. It has no switch for that. The strip now uses a panel of
  its own, `FixedRowTabPanel`, which keeps the rows in table order and otherwise does what
  `TabPanel` did: as few rows as fit, the tabs evened out between them (its first version filled
  greedily and stretched the three tabs left for the last row into wide bars), every row flush
  on both sides, and one column when the strip sits at the side. The gradient bar on the selected
  tab still marks it. New `acceptance/probe-tab-rows.ps1`: selecting the first, a middle and the
  last tab moves no header; with the stock `TabPanel` swapped back in, all 36 moved.

## [5.1.1] - 2026-09-29

### Fixed

- **"Audio language" no longer says the plugin "sends no audio tracks" when it only does not
  know the language.** Jellyfin's language list is shorter than the one this tool offers: of its
  251 codes, 58 are answered with 400 - codes from ISO 639-3 such as `agq` and `ksh`, counted by
  the plugin session against `iso6392.txt` at v12.1 on 2026-09-29. The tab now says that the
  plugin does not know the language, and the button still works it out over HTTP with this
  tool's list. `check-audiolang.ps1` section 5 checks that sentence for `agq`.
- Noted, not changed here: on Jellyfin 12 `ga` resolves to the language Ga (`gaa`) rather than
  Irish, because the server's lookup matches display names first. The plugin would then keep
  files with Irish tracks; this tool's rule still leaves them out and logs the disagreement. The
  library holds no Irish tracks today.

## [5.1.0] - 2026-09-29

### Changed

- **"Audio language" reads the plugin's new `AudioStreamsDB` (JFLint 12.41) instead of
  `MediaInfoDB`.** `MediaInfoDB` starts from the video stream, so a file Jellyfin recorded no
  stream for was never in its answer - on 2026-09-29 three files, exactly the ones "No audio
  track" is for, and the group was empty on the plugin path while HTTP listed them. The new route
  starts from the movies and episodes. It also leaves out, on the server, the files that have a
  track in the language (`withoutLanguage`); the rule is still applied here, because the HTTP
  stage needs it anyway, and a row the plugin kept although this tool counts it as a match is
  logged instead of dropped quietly. A fetch the server filtered for one language is regrouped
  only under that language; another one asks the plugin again. Against a JFLint older than 12.41
  the route answers 404 and the tab says so, as it did before 12.39.
- Measured on 12.41 (median of 5 after a warm-up, 2026-09-29 01:13): the route for `de` sends
  2,314 rows, 1.2 MB in 1.7 s, against 18.9 MB in 2.0 s for `MediaInfoDB?includeAudio=true` -
  the time goes into reading every track on the server, not into the transfer. `MediaInfoDB`
  without the switch is back at 13.2 MB and 1.2 s, so a full sweep now fetches 14.4 MB for both
  checks instead of 37.8 MB. Plugin against HTTP by id: 2,305 in both, 0 differing, 9 only in the
  plugin (alternate versions, which HTTP folds away), 0 only over HTTP.

### Added

- **"No audio track" tells a file Jellyfin never read from one without audio**: "Jellyfin knows
  no stream at all - the file was never read successfully". The plugin route and HTTP both say how
  many streams a file has. On 2026-09-29 that was all three files in the group, and all three
  are zeros throughout the start, middle and end sampled on disk (1 MB each): *Bailey* 2.9 GB,
  *The Wolf's Call* 7.6 GB, *Numb3rs* S03E01 273 MB.
- `check-audiolang.ps1` section 5: the plugin's language filter against the rule over the whole
  library, for `de`, `en` and the English name `German`, plus an unknown language that must be
  refused with 400. Section 2 gained the never-read case and a fetch filtered for one language,
  which must be regrouped under that language only. `probe-audiolang-tab.ps1` step 6: a fetch
  filtered for German is not regrouped under French; with that guard disabled on purpose it went
  red on exactly that. Section 5 on 12.41: `de` 2,314 = 2,314, `en` 8,520 = 8,520, `German` the
  same as `de`, `xx` refused with 400.

## [5.0.0] - 2026-09-28

### Added

- **New tab "Audio language": movies and episodes without an audio track in a chosen
  language.** The language comes from the new config setting `AudioLanguage` and can be picked
  in the tab itself, from every language .NET knows, named in the window's language. The pick is
  remembered in the window state and wins over the config, "none" included; with no language the
  tab stays empty and says so. Three groups, because "no German track" is three statements:
  every track names another language (the finding); a track names no language or says `und`, so
  it may well be the wanted one and that cannot be told from here; Jellyfin knows no audio track
  at all. A track counts for the language in its two-letter, ISO 639-2/T and /B form and with a
  region (`de`, `deu`, `ger`, `de-DE`) - 64 episode tracks in the library carry a bare `de`.
- **It starts with the other checks, but answers only from the plugin.** Once `MediaInfoDB`
  sends `AudioStreams` - requested from the plugin session on 2026-09-28, not released yet - the
  tab fills in about a second. Without the field it measures nothing and says why; the button
  beside the picker then asks Jellyfin over HTTP, `Fields=MediaStreams` over every movie and
  episode, 157 s on 2026-09-28. Picking another language regroups the last answer instead of
  asking again, and a pick made while the check runs is carried over to its end. For `de` over
  HTTP: 419 files without a German track, 1,883 with an unnamed track and no German one, 3 with
  no audio track.
- `--audio-language xx` on the command line. A console run counts as asking, like the button,
  so there the check takes the HTTP route when it has to.
- `acceptance/check-audiolang.ps1`: the language rules on fixed vectors, the grouping through the
  shipped code with an injected fetch, stage 1 against stage 3 by id, and stage 3 against an
  independent computation over the same request. `acceptance/probe-audiolang-tab.ps1`: the
  picker, the two ways of measuring nothing, the regroup from the cache, and a pick during a run;
  with the carry-over disabled on purpose it went red on exactly that.

### Fixed

- **A tab that has never been filled no longer shows "(0)" in its header.** `SetLoading`
  repainted the header with a count before the first answer came back, and again after a check
  that failed - "measured, nothing found" where nothing had been measured, which is the
  distinction the history and the window title keep apart. Such a tab now keeps its plain name,
  tinted while it loads. Found through the new tab, which measures nothing until a language is
  picked.

## [4.0.3] - 2026-09-28

### Fixed

- **"Subtitles" no longer calls a multi-language VobSub index languageless.** An `.idx` with
  several tracks names each track's language in its header (`id: fr`, `id: en`, `id: es`), and
  Jellyfin 12.1 shows every track with its own, so no single language belongs in the file name.
  The check compared only the first header line and would have listed such a file forever. It
  now reads the whole header - only where it would otherwise report a row, because the later
  tracks sit behind thousands of timestamp lines - and leaves multi-track files alone. One of
  1,919 indexes in the Subs folders of the day was such a file. `measure-subs-attach.ps1`
  follows the same rule, and `probe-subs-video.ps1` gained a two-track index in its built
  folder that must produce no row.

## [4.0.2] - 2026-09-28

### Changed

- **`probe-subs-video.ps1` compares the scan with an independent walk run in the same pass,
  not with a list of names.** The list went stale three times in one day while the library was
  cleaned up - 20 files, then 19, then none after the last renames and Doctor Who S03's
  `Subs\` was flattened. `measure-subs-attach.ps1` gained `-OutJson` for it and now runs a
  folder without a video through the same pairing and matching as the scan, instead of only
  counting it. When both groups are empty the probe says that the agreement proves nothing and
  points at part 4, the folder built with one file per branch. Nothing that runs has changed.

## [4.0.1] - 2026-09-28

### Changed

- **`probe-subs-video.ps1` expects the library as it stands after the first fixes.** Dumbo's and
  Buddy haut den Lukas' subtitles were renamed to carry `.de` / `.de.forced` after the video's
  name, so the language group is empty and "attaches to no video" holds 19 files instead of 20.
  The rerun showed exactly those three files gone and nothing else moved. Nothing that runs has
  changed.

## [4.0.0] - 2026-09-28

### Added

- **"Subtitles" finds a subtitle's video the way Jellyfin does, and names the ones it attaches
  to none.** Jellyfin 12.1 attaches a file to a video only when its name starts with the video's
  name and a dot or nothing follows, and it leaves out a VobSub index without its `.sub`
  (`MediaInfoResolver.GetExternalFiles`). A new group, "Subtitles Jellyfin attaches to no video",
  lists both. On the day it holds 20 files - Avatar's four `Untertitel_..._exp.idx`, five
  Sharknado films with `...-1080p-forced.idx`, `...x264-excited-forced.idx` where the hyphen is
  no delimiter, a Doctor Who `.sub` - and no index without its payload. An independent walk over
  the same 76,168 files found the same 20, compared by name.

### Changed

- **The language check reads only what follows the video's name**, as Jellyfin's
  `ExternalPathParser` does, and walks through titles instead of stopping at the first part
  that is not a flag. The language group went from 17 rows to 2 - Dumbo and Buddy haut den Lukas,
  whose subtitles are named exactly like their video; the other 15 belong to no video and stand
  in the new group now. A release name ending in "German" can no longer pass for a subtitle's
  language. Of the 3,145 attached `.idx` files, 3,143 name the language their header names.
  `probe-subs-video.ps1` replaces `probe-subs-forced.ps1`: the language rule on 17 invented
  remainders, the video rule on 6 names, the scan against the disk by name, and a folder built
  with one file per branch - broken once on purpose, it went red where it had to.

## [3.2.1] - 2026-09-28

### Fixed

- **"Subtitles" called every `.de.forced.idx` a file without a language.** The check read only
  the last part of the name, and there it found `forced`. Jellyfin 12.1 walks the parts from the
  end and sets its flags aside first - a part containing `forced`, `foreign` or `default`, or one
  equal to `cc`, `hi` or `sdh` (`ExternalPathParser.ParseFile`, `NamingOptions`) - and the check
  does the same now; `hi` counts as Hindi unless a language follows, as in Jellyfin. The language
  group went from 783 rows to 17: 766 were `.de.forced` or `.en.forced`, and every one of those
  headers names the same language as its file. The 17 left are real - a hyphen is no delimiter
  for Jellyfin, so `...x264-excited-forced.idx` has no language part at all. Also corrected: the
  check's comment still said Jellyfin ignores the `id:` header. 12.1 probes the `.idx` and takes
  the header's language first, the file name only when the header gives none
  (`MediaInfoResolver.MergeMetadata`) - on the server the stream reads `de`, where the file name
  would have given `deu`.
  `probe-subs-forced.ps1` checks the rule on invented names and the scan against the disk.

## [3.2.0] - 2026-09-27

### Changed

- **"Duplicate episodes" leaves out versions kept on purpose.** A number whose files all carry
  the user's `-var-` mark, each a different one (`-var-A-CGI-Neu` / `-var-B-Sendefassung`), is a
  decision already taken, not a copy to resolve. On the day 25 of 197 groups were such versions -
  Doctor Who 21, Raumschiff Enterprise 3, The Flash 1 - and 21 of them stood as plain copies,
  because the edition words the tab knew were not in their names. A third, unmarked file keeps
  the number in the tab, and so do two files with the same mark. The log says how many numbers
  were left out. Alternate cuts stay as they were for now. `probe-dup-var.ps1` checks the rule on
  invented files and the scan against the server: on 3.1.7 the tab held 50 `-var-` rows, now none,
  with Buck Rogers and Knight Rider still there.

## [3.1.7] - 2026-09-27

### Fixed

- **"Year does not fit" never judged a movie that is a disc.** Its path ends in the disc's own
  folder or image rather than a video file - `.../Blackout.2007.BluRay.../BLACKOUT`,
  `.../Naufragos...2002.PAL.DVDR.../lod-naufragos_dvdr.img` - and the scan read that leaf, found no
  year and skipped the movie. A movie leaf without a year now falls back to the folder above;
  a disc whose BDMV sits straight in the release folder keeps its leaf, which carries the year.
  Measured over 2333 movies: two are discs, one of them 4 years off its match. Found when a replay
  of the rule listed Blackout and the tab did not. `probe-year-disc.ps1` runs the scan from the
  command line: on 3.1.6 Blackout was missing; now it is listed, Naufragos is read and fits, and
  the four rows the tab already held are unchanged.

## [3.1.6] - 2026-09-27

### Fixed

- **"Take back" named only the first twelve decisions it would undo**, then "... 71". The cap
  dates from 2026-08-06, when the names were joined into one string for a message box; the
  question has had a scrolling list since, and 3.1.4 made it grow with the window, so the cap
  only left the room empty and hid 71 of the 83 Voyager decisions it was about to throw away.
  Every selected entry is named now. `probe-undo-names-all.ps1` files every open row of the
  surplus tab, takes them all back with a Confirm that answers no, and counts the lines it was
  handed: on 3.1.5 it got 13 for 83, the last one "... 71".

## [3.1.5] - 2026-09-27

### Fixed

- **"More episodes than the catalogue has" showed a bare grid when everything was filed.**
  The scan says "— nothing found —" only when it finds nothing; here it found the 83 Voyager
  specials, the lower list took all of them, and the upper grid had no heading and no line.
  The scan now hands its empty line to the window through the tab table (`OkEmptyRow`), and
  the window adds it when nothing real is left above. `probe-surplus-empty.ps1` checks both
  directions against the real window: every decision filed gives exactly that one line, one
  decision taken back gives the row and no placeholder. On 3.1.4 the first case showed 0 rows.

## [3.1.4] - 2026-09-26

### Fixed

- **The yes/no dialog's list did not grow with the window either** - the restart question
  lists the sessions it would interrupt. Same cause as in 3.1.3, a `StackPanel` with the list
  capped at 260; now a `Grid` with the list in the star row, the cap dropped after the first
  render. Without a list the question takes the star row, so the buttons stay at the bottom
  edge in both shapes. `probe-ask-dialog.ps1` checks it with forty lines and a window 300 px
  taller: on 3.1.3 the list stayed at 260 with 300 empty below.

## [3.1.3] - 2026-09-26

### Fixed

- **The removal dialog's list did not grow with the window.** It sat in a `StackPanel` with a
  fixed height of 260, so a maximised dialog showed 423 entries in the same small box and left
  the rest empty below the buttons. The dialog is a `Grid` now with the list in the one star
  row: it still opens at the old size, then drops the fixed height once it has rendered, and
  the buttons stay at the bottom edge. `probe-ask-dialog.ps1` makes the window 300 px taller
  and checks that the list takes it - on 3.1.2 it stayed at 260 with 300 empty below.

## [3.1.2] - 2026-09-24

### Fixed

- **A tab's own Refresh showed the data of the last full sweep again.** `StartScan` arms the
  sweep flag for the history row and then asked that same flag whether a sweep was open - so
  it always was, and a single-tab refresh got the snapshot of the previous full refresh, which
  nothing but the next full refresh replaces. Seen on "Title belongs elsewhere": two series
  fixed on the server stayed listed, while the scan's rule on the server's current answer found
  nothing for them. The decision is now read before the flag is set, so a tab's Refresh asks
  the server again, as the comments always said it did.

## [3.1.1] - 2026-09-24

### Changed

- **Runtime and audio in "Duplicate movies" come from the plugin route where it carries them.**
  JFLint 12.37 puts `RunTimeTicks` and `AudioStreams` on every row of `DuplicateMovie` and
  `DuplicateMovieDB`; the extra `/Items?Ids=` query (0.9 s) now runs only for rows without them -
  an older plugin, or the HTTP stage. `AudioStreams` alone decides it: the plugin never sends it
  as null, while a null runtime is a real value. Scan with 12.37: 0.4 s.
  `check-dupmovie-extras.ps1` gained a fourth part, because the third could not tell the two
  sources apart - both give the same text. It now also checks stage 2, and looks at the routes
  themselves: are the fields there, and are their values Jellyfin's, field by field.

- **Known, and left visible: `DuplicateMovieDB` sends the raw ISO 639-2/B language codes** - `ger`, `fre`, `chi`, `cze`
  on 220 of 465 tracks - where Jellyfin's API and the library route send the /T codes `deu`,
  `fra`, `zho`, `ces`. Jellyfin maps them when it builds the stream
  (`MediaStreamRepository.cs` lines 115-124 at `v12.1`, `TryGetISO6392TFromB`); the database
  route reads the column. So the tab shows `ger DTS 5.1` in normal operation. Left visible here
  and reported to the plugin, where it gets fixed - not mapped away on this side. The check
  goes red on it in parts 3 and 4, which is the point of those parts.

## [3.1.0] - 2026-09-24

### Added

- **Runtime and audio tracks in "Duplicate movies", where the copies differ in them.** Two 1080p
  releases of one film look alike by resolution and size; a PAL speed-up, another cut or a
  missing original track is what tells them apart. Shown on EVERY copy of such a group so they
  can be compared, and on none where the copies agree. Runtime in whole minutes, compared as
  shown, so two encodes a few seconds apart stay quiet. Each track as language, format and
  channels (`deu DTS-HD MA 7.1, eng AC3 2.0`), built from what the duplicates actually carry -
  465 audio streams measured on 2026-09-24: the DTS profile is the name, Atmos becomes a suffix
  on TrueHD and EAC3, AAC's `LC` is dropped, `und` counts as no language. 95 groups that day:
  runtime shown in 35, audio in 66 - among them *Delete* (84 against 83 min), which is two
  different parts matched to one IMDb id.
  Fetched after the fact for the duplicates only (`/Items?Ids=` with `MediaStreams`), so it
  works the same behind the plugin route and the HTTP fallback and needs no plugin port: 0.9 s
  for 202 files, of which 54 ms are the runtime and the rest is Jellyfin serialising every
  stream. `acceptance/check-dupmovie-extras.ps1` holds the label against 15 measured
  combinations, the "only where they differ" rule against an independent comparison of the raw
  fields, and the two stages against each other; broken on purpose (every group shown), it
  reported 90 mismatches.

## [3.0.1] - 2026-09-24

### Fixed

- **The source line for Jellyfin's cut characters.** The pattern sits on line **154** of
  `NamingOptions.cs` at tag `v12.1`; line 152, named in 3.0.0, in the code and in the acceptance
  check, is only `CleanStrings =`. Found by the plugin session while reviewing its port. The
  comment now also says which four of the six `CleanStrings` patterns half C follows and why the
  other two (156, an episode range cut at any non-word character; 157, a leading `[group]`) are
  left out: none of either shape among the 122 unidentified entries the tab does not find,
  measured 2026-09-24. Nothing that runs changed.

## [3.0.0] - 2026-09-24

A major release by the user's rule that a good new ability raises the major, not the minor.

### Added

- **"Title is the file name" also finds the stub Jellyfin keeps when it cuts a file name
  short.** Without a match Jellyfin does not show the whole file name: its first `CleanStrings`
  pattern cuts it before the first release marker, so `black-1080p.divorce.s01e01…` becomes
  "black" and `Futurama.1999.S08E11.German…` becomes "Futurama". Neither looks like a file
  name, so the tab missed both. A title that is the START of its file or folder name, going on
  at one of Jellyfin's cut characters (` _,.()[]-`, `NamingOptions.cs` line 152 at tag `v12.1`),
  now counts for an entry with no provider id. With ids it stays out: 727 well named entries
  look exactly like that (`A Quiet Place` in `A Quiet Place (2018).mkv`). 55 new rows on
  2026-09-24, every one an unidentified episode - Disenchantment 20, Futurama 29, Archer 3,
  Time 2, Detectorists 1 - and no series, season or film. Found at Divorce, whose first season
  was nine episodes called "black" while the other two seasons stood in the tab.
  **Seen only on the fallback until the plugin has the rule:** with JFLint installed the tab
  shows the plugin's `FileNameTitle` route, which replaces the local computation rather than
  adding to it. `acceptance/check-filetitle.ps1` names the difference by id ("only here") until
  the port is installed, and holds the rule against 14 invented vectors the port can reuse.

## [2.2.1] - 2026-09-23

### Changed

- **The version is raised with every commit**, not only with those that change what runs:
  patch for a fix or for a commit that touches nothing that runs, minor for a new ability, major
  for a broken interface. No tags. Written next to `<Version>` in `JfLint.csproj`, the one place
  the version lives. This release is the first commit under that rule.

## [2.2.0] - 2026-09-23

Everything since 2.1.0, released in one step because the version had not been raised along the
way. From here on each change that reaches the build raises it in the same commit.

### Added

- **"Name says UHD, the file is not HDR" in "Name disagrees with the file", switchable.** A name
  with the `UHD.BluRay` disc tag over an SDR stream. By the scene rules that tag implies HDR (see
  below), so the picture is either tone-mapped - allowed only as INTERNAL, with the reason in the
  NFO (7.24, 22.2) - or the UHD disc was SDR itself, and then the release is right; only the
  scene NFO tells which. *Parasite* (2019) is the second kind: its NFO says the German Mediabook
  discs carry the SDR master. So it is a search list for a better copy rather than a fault,
  sits last, and `ReportUhdWithoutHdr = false` in the config switches it off - the group then
  says so instead of "nothing found". A name that also carries an HDR tag stays in the HDR
  group; `UHD` without `BluRay` (a 35 mm fan scan, `PeacockUHD`) is not the disc tag. 4 on
  2026-09-23: Downsizing, both Evangelion 3.33 releases, Parasite. The setting is declared in
  `Config.cs` and shown in the template; left out, the group is on. The rule change that goes
  with it - a `UHD.BluRay` name is no longer "silent about HDR" - is under Changed.

- **A Dolby Vision / HDR10+ group in "Name disagrees with the file".** A name promising a
  format the stream does not carry, where the stream IS HDR - so the SDR group above it does
  not see it: `DV` (also `DoVi`, `Dolby.Vision`) over a stream without Dolby Vision, `HDR10+`
  (also `HDR10Plus`) over one without HDR10+. Matched on the raw folder and file names, because
  the token split drops the `+` and takes `Dolby.Vision` apart. Only the promise, not the
  silence: this library writes HDR10+ as plain `HDR`, so a name saying HDR over HDR10+ is
  right. Measured on 2026-09-23 over all 29,491 files: a name saying HDR (without DV) over a
  Dolby Vision stream does not occur at all, 1,157 names with DV over a Dolby Vision stream are
  right, and 2 are not - two episodes of *The Man in the High Castle* S01 whose folder says
  `DV.HDR` and which are plain HDR10. All 9 names with HDR10+ are right. The group sits second,
  after "promises HDR, is SDR", since both overstate; the ranks are named constants now, because
  five groups renumber as soon as one is added in the middle. `acceptance/check-hdrformat.ps1`
  checks the rule on 14 invented entries, including DVDRip and HDRip, which must stay silent
  rather than claim anything; the DV condition was broken on purpose once and the three right
  DV cases went red. `check-mediatags.ps1` requires all five groups to be present, with rows or
  held open, instead of counting rows in a group that empties once the name is fixed.

- **A codec group in "Name disagrees with the file".** Names whose codec claim the file
  contradicts - `Fullmetal.Alchemist.The.Final.Alchemy…H265-WAYNE` over an h264 stream was the
  case that asked for it. A claim is a family, not a spelling: x265, h265, H.265 and HEVC are
  one claim, x264, h264, H.264 and AVC another, XviD/DivX, AV1, MPEG-2, VC-1, VP9 and H.266
  the rest, compared against Jellyfin's own codec name. For an episode the folder and the file
  are judged apart, and that is measured: of 307 episodes whose folder and file claim different
  codecs, the file was right in 300 - *Die Simpsons* S13-S20 say x265 over h264, *Gargoyles*
  S02 says x264 over XviD - and the resolution rule ("one right claim is enough") would have
  hidden every one. So a wrong file name is a row per file, a folder wrong for MOST of its files
  a row per folder, and a folder wrong for only a few is left alone, since those files come from
  another release (a crossover episode, a bonus special). A movie is folder and file at once
  and gets one row; a name claiming two codecs is skipped. The group sits between the
  resolution and the silent-HDR groups. Measured on 2026-09-23 over HTTP: 23 rows - 2 films,
  10 episode files, 11 folders - the same set an independent count of 29,444 files gave.
  **The fast route does not carry the codec yet**: until the JFLint plugin reports it, the
  group says "not checked" instead of a zero that would read as a clean library; the plugin
  change has been handed to its session. `acceptance/check-codecname.ps1` judges the patterns
  and the rules on invented names (18 checks: 22 names, 13 on the rows, 4 on a route without
  the codec), with `-Live` it reports the real
  library over HTTP; the majority rule was broken on purpose once and three checks went red.
  `check-mediatags.ps1` now judges the codec group apart, so it does not flip when the plugin
  arrives.

- **A "Season before year" tab.** Series folders whose name puts the season in front of the
  year, `Lucifer.S01.2016…` instead of `Lucifer.2016.S01…`. Jellyfin cuts the series name at
  the year, looks the folder up as "Lucifer S01" and often finds nothing - and the "Year does
  not fit" tab cannot see it, because an unidentified entry has no provider year to compare.
  Two groups: the folders left unidentified because of it on top, the identified ones below,
  where it is only the form. Each row suggests the repaired name, keeping the separator the
  name already uses. Measured on 2026-09-23: 6 of 1,685 series folders, one of them
  unidentified. `acceptance/check-seasonyear.ps1` judges the pattern, the suggestion and the
  rows on invented names only (20 + 5 + 7 checks) and reports the live library without a
  floor, so the check stays green once the real folders are renamed.

- **A "Codec with a separator" tab.** Films and series whose folder or file names write the
  codec with a separator between the h or x and the number - `.H.264`, `-h-265-`, `_h_266`,
  `x.265`, `[H.264]`, in any mix: the H.26x family and its x26x encoders. The last digit is
  open, so H.266 and whatever follows it are caught without a change, and `x` with a
  separator is in although no name carries it today (0 of 34,202 paths) - it is the same
  fault the day one does. The guards say what may not stand next to the tag, a letter or
  digit of any script in front and a digit behind, rather than listing what may: the
  library holds only `.H.264-` and `.H.264.` today, and a list of those would miss `_h_264`
  and `[H.264]`. The tab was first called "H.264 with a separator", which undersold the
  H.265 it always found. Such a name is unclean whether or not Jellyfin identified the entry;
  in a series folder it can also break identification, because Jellyfin's expression for
  three-digit episode numbers reads the 264 as season 2, episode 64 and makes everything in
  front of it the series name. `h264` and `x264` without a separator are not reported. One
  row per series or film with every affected release folder on it, as in the flatten tab -
  folder names in the upper group, findings only in file names below. Stacked second parts
  and extras count as files, since the database holds them as rows of their own.

  Read through the plugin's path route in ONE call on the folder all libraries share: 0.8 s,
  against 32.8 s for the tool's own `/Items` query. Not one call per library root, because
  the route's library half costs about 32 s per call whatever it returns - 104 roots would
  have made the fallback take the better part of an hour. The collections library is left
  out of the roots: its location is Jellyfin's data directory, and kept in it shrank the
  shared folder to `/`, which the route refuses.

- **`check-codectag` in the acceptance suite.** The pattern, the common-ancestor rule and the
  rows are checked on invented names and paths, since the real ones are being renamed out of
  the tab; the live half compares stage 1 with stage 3 and reports an empty library as "not
  compared" rather than passing it. Forced red once on purpose with a single-separator
  pattern, once with the old 264/265-only one (the H.266 and H.263 names caught it) and once
  with the old h-only, ASCII-guarded one (the x names and the umlaut names caught it), and
  the live half caught the collections root for real.

- `Flatten-EpisodeFolders.ps1` leaves two kinds of folder alone instead of refusing on
  them, and reports both rather than skipping silently - "left alone" and "was not there"
  must not look the same.

  A folder holding a `.ignore` file is the user's own marker: the folder NAME carries the
  note (`# S01E08 (und evtl. weitere) bei Disney+ geschnitten!`) and the empty `.ignore`
  keeps Jellyfin out. Measured on the server: 0 items under two such folders, against 43
  as a positive control for the release they sit in.

  A folder from Jellyfin's extras list is the server's own business. The list is not
  invented here, it is `ExtraRuleType.DirectoryName` - compared case-insensitively but
  otherwise exactly: `trailers backdrops theme-music behind the scenes deleted scenes
  interviews scenes samples shorts featurettes extras extra other clips`. Gargoyles S01
  carries a `theme-music` folder with a theme track; serverwide there are 498 of those.

  Both refusals were correct as far as they went - the folders hold no video, and that is
  what the guard tests. They were also guaranteed to return with the next release, because
  nothing about them is going to change. The guard against a genuinely broken episode
  folder is untouched and still refuses exactly as before.

- `Flatten-EpisodeFolders.ps1` learned `-MultiPart`, for one episode spread over several
  files - a two-parter the catalogue lists under a single number. Until now the script
  refused those outright: its guard counts every video as its own claim on an episode
  number, and two claims on one number stopped the whole run. That guard was built against
  two *different* episodes landing on one number and is worth keeping, so the part number
  simply joins its key. Everything else keeps part 0 and groups exactly as before; two
  parts carrying the same number still collide.

  Jellyfin has supported this since long before it was documented - a maintainer called it
  impossible in jellyfin/jellyfin#8750 in 2022 before a user found the feature and wrote
  the missing docs. Measured against v12.1: `MovieResolver` dispatches `tvshows` to
  `ResolveVideos<Episode>`, which sets `AdditionalParts` for episodes exactly as for
  movies, and `StackResolver` runs before the version grouping, so a stack wins over the
  alternate-version merge. The stacking rule wants the marker LAST, after every release
  tag, so `…-1080p-part1.mkv` stacks while `…-part1-1080p.mkv` does not.

  A split episode arrives in one of two shapes, and `-MultiPart` now handles both. **A** is
  one folder per part with the marker in the folder name (`…S02E06.Teil.1.Der.Wurm…`), each
  holding a single video whose own marker is a bare letter (`…s02e06a`). **B** is ONE folder
  holding several videos with the marker in the file name
  (`tvr-royal-pains-s01e01-teil-1-720p.mkv`) - what a group produces when it splits a
  double-length pilot. How many folders claim the episode decides the shape; guessing from
  file names instead would misread A, where a trailing letter could be anything.

  Shape B brought two consequences that are not obvious. Companion files had to learn which
  half they belong to: a subtitle naming one (`…teil-2.srt`) follows it, while the group's
  .nfo belongs to the release and must lose the `-partN` it would otherwise inherit from the
  first half - and be compared against a stem with the marker removed, or `…-720p.txt` looks
  unrelated to `…-teil-1-720p` and gets its whole old name appended. A companion naming a
  part with no video is refused rather than filed somewhere plausible. And the header's
  count was quietly wrong: it counted videos and called them folders, which was harmless
  while the two were always equal. It now says "12 episode folder(s) holding 13 video(s)",
  and only when they actually differ.

  Two things the naive version got wrong, both caught by deliberately breaking the guards
  on synthetic releases: the file's own marker (`…s02e06a`) has to be cut out with the
  token, or it ends up glued to the title as `…Der.Wurma-1080p`; and the title has to be
  decided once for the whole episode, because the parts must share a stack key character
  for character. Parts that agree on a title keep it; parts that differ get all of them,
  numbered and separated in part order - "1.Der.Wurm.-.2.Brennendes.Inferno" - so the halves
  stay readable as halves instead of blurring into one long title nobody can split again.
  The provider lists such an episode the same way, as "(1) ... / (2) ...". Both the digits
  and the dash were measured against the live server: the episode still resolves to S02E06
  and keeps the provider's title, so neither upsets the episode parser. Folder and file must
  agree on which part they are, since a silent swap there would exchange two halves of an
  episode with nothing downstream able to notice.

### Changed

- **A `UHD.BluRay` name is no longer "silent about HDR".** Read in the scene rules on
  2026-09-23: *High Definition x264 and Ultra High Definition x265 Standards* Revision 5.0
  (2020), 1.1.3 tags the disc as `UHD.BluRay` and 17.7 allows the `HDR` tag only when an SDR
  release came first - an HDR encode of a UHD disc is named without it, and asking for the tag
  asked for what the rules forbid. 55 of 60 silent `UHD` names in the library are HDR streams.
  The 2020 WEB rules say the opposite, 18.7: all HDR content must be tagged, so a silent WEB name
  stays listed. The group went from 86 to 31, all of them WEB or WEBRip. `check-hdrformat.ps1`
  holds both rules on invented names and the UHD group including its switched-off form; the
  skip was broken on purpose once and both UHD cases went red. In `check-mediatags.ps1`
  *Blade Runner 2049*, a positive control for the silent group since 2026-08-30, is now the named
  negative control of rule 17.7.

- The "scan … finished in" line in the app log names the tab it filled:
  `scan 'codectag' finished in 0.8 s, 7 row(s) - tab "Codec with a separator"`. The key alone
  ("noid", "layout") told someone reading the window nothing. A scan that feeds several tabs
  lists all of them - `layout` gives three. In English, like every log line; the app-log tab
  adds the name the tab strip shows when the window runs in another language
  (`"Codec with a separator" (de: "Codec mit Trenner")`), while the console and the crash
  log keep the English line alone. A difference in case only is not shown. For that a log
  entry now carries an optional window text beside its English one, and the tab's message
  column shows that.

- The "Episode without season" diagnosis printed `season=(none)` as though it had been
  measured. It never was: the tab selects on a missing season, so that half is a constant
  sitting next to `episode=`, which is a real value - and the two read exactly alike. A
  reader who takes it for a measurement concludes Jellyfin could not parse the file name at
  all, when the episode number may be right there. It now says
  `season=(none - this tab selects on that)`, in both halves of the tool, and the comment
  above it no longer claims both numbers were parsed.

  Noticed while checking a Kyle XY report that turned out to be stale: the ten rows were
  items Jellyfin had created but not yet assigned, minutes after the release was flattened.
  Re-running the tab's own query afterwards returned zero rows server-wide, with an injected
  season-less item as a positive control to show the filter was still sharp.

- `Flatten-EpisodeFolders.ps1` learned `-Variants`, for an episode a release ships twice -
  a broadcast version and an alternate cut, each in its own folder. The run refused those
  outright before: two folders carrying the same episode number are two claims on one slot,
  which is the mistake that guard was built for. The variant slot now joins its key, exactly
  as the part number does for `-MultiPart`; everything else carries `-` and groups as before.

  Jellyfin 12 merges files sharing `S{season}E{episode}` into one entry with a version
  picker, and `BaseItem.GetMediaSourceName` shows what is left after the common prefix of all
  siblings is stripped. So the distinguishing part has to come LAST and everything before it
  has to match character for character - which the two folders do not: one reads
  `…Teil.1.ALTERNATiVE.VERSiON`, the other `…Teil.1`. The folder marker is therefore cut out
  of the title. The separator in `var-` is not decoration either: the prefix is pulled back
  to the last separator, so `var1-`/`var2-` collapses it to nothing and the picker shows the
  whole file name.

  Which of the two folders holds the alternate cut is read from the FILE marker
  (`.alt`/`.alternative`/`.ext`/`.ex`), not the folder - across three releases the folder
  says `ALTERNATiVE.VERSiON` in two and `EXTENDED` in the third, while the file marker is
  consistent. Exactly one of the pair must carry it, or the run refuses instead of guessing.
  `A` goes to the alternate cut because Jellyfin takes the alphabetically first name as the
  primary version among files of equal resolution.

  Measured on Doctor Who 1963 S19, S23 and S26: 21 pairs, 42 files renamed and moved with
  their subtitles, file count and byte total identical at both ends, 58 empty folders
  removed. What the pairs actually differ in was established first, because equal runtime
  does not mean equal content - S19E21 runs one second shorter and is cut differently
  throughout (offset 10 s at 5 min, 28 s at 12 min), and S23E03 is 12 s *shorter* than the
  broadcast version while still being the director's cut.

### Removed

- **The PowerShell tool** (`powershell\jf-lint.ps1` with its launcher, config template and
  types) and the six `acceptance\check-csharp-*.ps1` scripts that compared it with the C#
  tool row by row, together with `probe-log-exemption.ps1`, which tested a rule inside one of
  them. The comparisons had done their job - every check had been shown to match
  the tool it replaced - and keeping two implementations in step had become work of its own:
  five PowerShell queries were found stale on 2026-09-20, only one of them visible to the
  harness. `check-lang.ps1` and `check-boxset-flag.ps1` keep their C# half; the two box-set
  probes read server and key from the tool's own config instead of the PowerShell one. The
  pre-commit hook matches the C# sources only, and README.md describes the C# tool.
  ARCHITECTURE.md, which describes the PowerShell tool, carries a note saying so. The files
  are in the history.

- **41 language keys nothing uses any more**, from both `lang` files - the PowerShell tool's
  sort box, double-click and path-mapping messages, its "Check titles" button and the like.
  `check-lang.ps1` had reported 105 such keys, and 64 of those are in use: passed through a
  ternary, handed to another method, held in a variable, or built at run time as
  `ScanButtonKey + "Tip"`. Deleting by that list would have blanked them in the window. The
  keys removed are the ones that appear as a string literal nowhere in the C# or XAML and are
  built by no table; every remaining value was compared before and after, unchanged.

### Fixed

- The scan button on the "Incomplete collections" tab showed `{{TabCollectionsScanTip}}` as
  its tooltip: the window builds a button's tooltip key as `ScanButtonKey + "Tip"`, and that
  key had never been written. No check could see it - the key is spelled out nowhere, and
  `check-lang.ps1` did not read the scan buttons at all. It now reads the button, its tooltip
  and its status notice from the tab table, found the gap at once, and the key exists in both
  languages. `check-lang` also counts "unused" keys the broad way now (a string literal
  anywhere in the C# or XAML), so its report is 0 where it used to claim 105.

- The "Name ≠ folder" tab knew two spellings of a German umlaut and met a third. Ragnarök
  and Ragnaroek agreed, but an English provider name writes it Ragnarok, with the umlaut
  simply dropped - so *Record of Ragnarok* against its folder `Ragnaroek.S01…` shared no
  word and sat on the tab at 0 %, though the match was right. After the transliteration,
  AE/OE/UE now fold to the bare vowel, on both sides alike, in the word comparison and in the
  substring safety net. Simulated first with the shipped functions over all 70 rows, then
  measured after the build: 70 → 67, the three Ragnarok folders gone, nothing new. The
  PowerShell twin folds the same way; `check-csharp-batch.ps1 mismatch` finds every field of
  all 67 rows identical.

- The copied diagnosis did not say which tab it came from. The same row shape sits on several
  tabs, so a pasted block was a question before it was an answer. It now opens with a
  `Tab      :` line - in English like the rest of the text, and as the tab strip names it
  where that differs (`"Name ≠ folder" (de: "Name ≠ Ordner")`), the rule the log's "scan
  finished" line follows. Once per copy, not per block: all the rows of one copy come from
  one tab. `--diag` on the console names every tab the scan fills, since there is no
  selected one.

- The "Title is the file name" tab missed release names with a one-word episode title,
  `group-show-s01e04.Title`. Such a name has a single dot, which the dotted half of the rule
  does not count, and the hyphen half demanded lower case across the WHOLE name, which the
  title's capital letter breaks. Storage Wars Canada showed 22 of 36 episodes, missing every
  one with a one-word title. The hyphen half now demands lower case only up to the first dot.
  Measured over 45,779 titles, it adds 12 episodes, all release names (Lucifer, Divorce,
  Manhattan), no season, and loses nothing; a German compound such as
  `Kopf-An-Kopf-Rennen` is capitalised before any dot and stays out. The same predicate
  feeds the one-folder-per-episode tab's fallback, where no season changes. The plugin runs
  its own copy of this rule and answers first, so the tab changes once the plugin carries
  the same line - until then `check-filetitle.ps1` reports the two stages apart by those
  rows.

- `assert-fresh-build.ps1` held the config cache against the dll alone, while the tool's
  `ConfigLoader.CacheIsFresh` holds it against the dll AND `jf-lint-config.csx`. After an
  edit to the config with no build after it, the check called the cache fresh, and the next
  `Session.Open` in a probe compiled in PowerShell's process and died with the Roslyn
  mismatch (`Microsoft.CodeAnalysis 5.6.0.0 … does not match`) - the message the warm-up
  exists to keep away. It now takes the later of the two, and says which one made the cache
  stale. Set up for real (config newer than the cache, dll older): rebuilt and opened; the
  same setup against the old comparison reached the Roslyn crash; a second run rebuilt
  nothing.

- `Flatten-EpisodeFolders.ps1` picked the episode-number width from how MANY episodes a
  target season has, never from how LARGE their numbers are. A `-SeasonMap` sending one
  folder to `S00E142` gave that season a single episode, so the width stayed 2 and the name
  came out `S00E14` - a real slot belonging to a different special, with nothing to refuse
  on. The widest number now decides as well as the count. Measured on three Doctor Who
  releases: the header reads "episode numbers 2/3 digits" and the file lands as
  `S00E142.Hereingeschneit`, while the twelve regular episodes beside it stay two digits.

- `Flatten-EpisodeFolders.ps1` refused every Christmas special, and `-SeasonMap` could not
  rescue it because the refusal fires first. The folder follows scene numbering and counts
  the special as the last episode of its season (`S08E13`), while the file already carries
  the catalogue number (`s00e142`); the guard compared the two, found E13 against E142 and
  stopped the run. That comparison is what catches a file sitting in the wrong folder and
  stays exactly as strict without a remap. With one, the user has said where the folder
  goes, so the file may now carry EITHER number - the source, as a German release counting
  straight through does, or the target, as a special does. A third number still refuses.
  Measured across S02, S08 and S09: 283 files moved, folder count and byte total identical
  at both ends, and the three specials sit at S00E2, S00E142 and S00E148 in Jellyfin.

- The PowerShell half of five scans still asked Jellyfin 12 the way Jellyfin 10 answered. A
  user-less query that includes movies gets 204 collection folders handed to it in place of
  678 films, whose paths point into Jellyfin's own data directory. `/Items/Counts` settles
  which is true - 2,345 movies and 1,674 series - and only a query that is user-less for
  series and either user-scoped or `collapseBoxSetItems=false` for movies matches both.
  Each site now mirrors whatever its C# counterpart does, because the two commits that fixed
  the C# side chose differently and for good reasons: `mismatch`, `noid` and `duplicates`
  pass a user for the movie half (a user on the series half would collapse 1,674 rows to 533
  and hide the split across release folders that those tabs are about), while the orphaned-
  extras and stale-path queries take the flag. `check-csharp-batch mismatch` had reported 61
  rows against 72 since 2026-09-10 and is identical row by row again.
  - `noid` was green throughout, and by luck: of the 678 hidden films not one lacks a
    provider id, so the tab could not notice. Measured, with 5 visible films without one as
    the control.
  - `check-boxset-flag` now judges `powershell\jf-lint.ps1` as well. The guard was written on
    2026-09-18 and looked only at `JfLint\`, so the drift it exists to prevent had already
    happened eight days earlier in the half it does not read. Its classifier needed one line
    for the PowerShell spelling of a dynamic type (interpolation rather than concatenation)
    and six more synthetic vectors, so it is proven on that syntax rather than assumed to
    handle it. A statement's span is grown by continuation and `+=` on the same variable
    instead of a fixed line window: too wide a window picks up the neighbouring statement's
    `userId` and exempts a query that nobody guarded. Broken deliberately in both directions -
    dropping a flag and passing `$null` where a user belongs - and each break was caught by
    the check that names it.

- The flatten tab rolls a series' release folders into one row and states their SUM, but the
  diagnosis (Ctrl+D) named only the first folder. "18 episode folders instead of files" next to
  a release that holds ten is a plausible number about the wrong place. The diagnosis now lists
  every folder the number was added up from, as `Path`, `Path2`, `Path3`, each with its own
  `Windows` line. Both ranks are affected and both are fixed; the folder the row points at is
  now the ordinally first rather than whichever the grouping happened to yield, so it is the
  same on every run.
  - Both labels of a pair carry the index, or neither does: `Path` / `Windows`, then `Path2` /
    `Windows2`. The first shipped version numbered only the path and left every Windows line
    unnumbered, which reads as though the translation belonged to the block rather than to the
    path directly above it — the one thing the pairs exist to make obvious. The first pair
    stays bare, because most rows have a single folder and a lone `Path1` promises a `Path2`
    that never comes.

## [2.1.0] - 2026-09-18

The first numbered release since 1.6.0 on 2026-08-23. Everything below had piled up behind a
version the running app still reported as `1.6.0`: **72 commits**, and `<Version>` in the
`.csproj` never moved, so there was no way to tell from the window which build was running.
There are no git tags in this repository at all, which is the other half of the same gap.
Numbered 2.1.0 at the user's request, for the amount of optimisation work in it.

### Added
- **The rows of the two log tabs can be copied.** `Ctrl+C` already worked in every grid, the
  app log included — both inherit `ClipboardCopyMode=IncludeHeader` from `Grid_Base`, and
  `OnGridPreviewKeyDown` claims Ctrl+D, Home, End and Tab but never Ctrl+C. What was missing
  was any way to find that out: `BuildTab` attached the context menu inside the findings
  branch only, so the app log had **no menu at all**, and the server log had one whose two
  entries are both dead on a log row — `Copy diagnosis` hangs off `RowFacts.IsActionable` and
  `Remove` off a removable item.
  - **The entry runs `ApplicationCommands.Copy` against the grid instead of formatting
    anything itself**, so it *is* Ctrl+C — same rows, same columns, same clipboard mode — and
    cannot drift away from it. A second implementation would have been a second thing to keep
    in step.
  - That also means WPF decides for itself whether the entry is live, which is why
    `UpdateRowMenu` now skips any entry carrying a command: writing `IsEnabled` there would
    pin it to that moment and break the coupling permanently.
  - **`CommandTarget` is required, and it is the part that is easy to miss.** A context menu
    lives in its own popup window, so a routed command with no target goes to whatever holds
    keyboard focus — never the grid the menu was opened on.
  - **The log tabs get that one entry and nothing else**, through
    `RowMenuEntry.FindingsOnly`. Two permanently greyed lines would train the reader to
    ignore a menu that does mean something on every other tab.
  - The right-button handler moved up out of the findings branch with it. Without it the menu
    opens on the row under the cursor and copies the one that was selected before.

### Changed
- **The library is fetched once per sweep and shared.** Ten scans pulled it in bulk, each
  with its own `Fields`. Measured 2026-09-18 against the live server: those ten queries cost
  **346.2 s** together, and one query carrying the union of their fields costs **56.5 s** —
  which is roughly the whole cost of a sweep, since the sweep itself took 353.6 s.
  - **What makes sharing work is that the cost runs with the ROW COUNT, not with the fields.**
    Same 31,646 episodes: `Path` alone 33.2 s, nine fields 36.2 s. `Overview` adds 10.7 MB
    and **0.1 s**. Rows are about 1.1 ms each — 1,872 movies come back in 0.6 s. So the shared
    fetch may ask for every field anyone wants; what it may not do is grow its type list
    carelessly.
  - **`MediaStreams` is excluded, and that is measured rather than squeamish**: adding it took
    the episode query from 36.2 s to 154.2 s — four times the rest put together. One scan
    wants it, and that scan already has its own route.
  - **No user context, and the box-set trap that comes with it is closed.** On Jellyfin 12 a
    query with a user and one without are different SETS in both directions, for two unrelated
    reasons that both hang off `User is null`. Without a user, `Folder.CollapseBoxSetItems`
    (v12.1, line 1303) never reads `EnableGroupingMoviesIntoCollections` — which is off on this
    server — so 203 collections come back **in place of** their 676 member films. With a user,
    `EnableGroupByPresentationUniqueKey` merges 10,032 seasons down to 1,897 and 1,668 series
    to 533, and the per-release-folder rows every path check needs are gone.
  - **`collapseBoxSetItems=false` settles the first without touching the second**, so the fetch
    stays user-less and is still right about movies — which is what lets a movie scan read it
    at all. Compared as a HASH over id, type, path and name: the snapshot's 2,345 movies match
    the user's view exactly, the other 46,420 rows are unchanged, and it costs nothing (54.6 s
    against 56.0 s). `probe-collapse-boxsets.ps1` asserts it and issues the un-flagged query
    itself as the negative control — without that line the check would be green on a library
    with no collections too, and prove nothing.
  - **Lifetime is one sweep.** A single-tab refresh gets none and asks for itself: cheaper
    with nobody to share with (33 s against 56 s), and pressing Refresh has to mean "ask
    again" rather than "show me what was fetched a minute ago".
  - Break-even is at **two** consumers. `probe-shared-fetch.ps1` measures it: own query
    33.7 s, shared first consumer 55.6 s, shared **second consumer 0.2 s** — and it compares
    the rows as a SET rather than a count, because this is a change to where data comes from,
    which is exactly where a set can shift without a count moving.
  - First consumer is the title-shift tab; `check-titleshift.ps1` still reports the same 281
    rows. The remaining consumers follow one at a time.
- **Ten more queries were short 676 films and carried 203 collection folders instead.** The same
  Jellyfin 12 behaviour as above, in every other user-less query that includes movies:
  `badrelease`, `childless`, `episodemovie`, `filetitle`, `localimage`, `segments`, `mediatags`,
  `orphanextras`, `stale` and `yearmismatch`. Nothing downstream could have noticed — every row
  they got was a real row, there were simply a fifth fewer films and 203 folders no check
  expects.
  - **Six of those run over plain HTTP today; four normally answer from a plugin route**
    (`childless`, `episodemovie`, `filetitle`, `mediatags`), so for them the fix lands in a
    fallback that does not run here day to day. That is worth having rather than skipping: the
    fallback is what a server without the plugin uses, and an untested branch is how the
    duplicate tabs were dead for weeks.
  - **The 203 collection folders were a predicted false-positive risk, not a measured one, and
    the first tab checked disproves it for itself.** `StalePathScan.Translate` leaves a path no
    mapping covers null and never looks at it — *"Jellyfin's own data directory … calling them
    gone would be a false alarm"* — and the collection folders live exactly there. The missing
    676 films are measured and are reason enough on their own; what the extra rows would have
    done in the other nine is not established here.
  - **The tenth was found by a neighbouring session, not by this one.** The search here looked
    for `Movie` in the type list; `Folder.cs` line 1291 reads
    `IncludeItemTypes.Length == 0 || Contains(Movie)`, so an **untyped** query counts as a movie
    query too. That is `ChildlessFolderScan`, and measured it matters: `ParentId` with
    `Recursive=true` goes from 1,739 to 2,069 rows, while `ParentId` **without** `Recursive` is
    unaffected at 1,991 either way.
  - **`JellyfinClient.NoBoxSetCollapse` rather than eleven literals**, because the reason belongs
    in one place — and it is spelled out where it is redundant today. Whether a query is affected
    depends on what else it carries: `AllowBoxSetCollapsing` has 34 conditions, 27 of them
    reachable as query parameters, and `ItemsController` line 457 switches the collapse off by
    itself for `ids` and `searchTerm`. A query that happens to carry `years` or `isPlayed` is
    accidentally safe, and removing that filter later would lose 676 films for a reason nobody
    would connect to the edit.
  - **What was deliberately NOT done:** swapping the user for the flag in the four scans that
    already pass one. Three of those would be safe, but `IncompleteCollectionScan` would not —
    `ParentId=<collection>` without a user **and** without `Recursive` returns **0** members, so
    every collection would read as complete. Adding the flag can only make a query right or
    leave it alone; removing the user can make it wrong, and the two do not belong in one change.
    It also buys nothing: the user costs 0.6 s against 0.5 s on 2,345 movie rows.

### Added
- **`check-boxset-flag.ps1`** — a source check, because this defect is invisible in a result set.
  It asserts that no user-less `/Items` query which includes movies is missing the flag, and it
  first runs **nine invented queries** through the same classifier, of which four must come out
  at risk and five must not. Without that, "0 findings" would be a statement about the script.
  - **Its three exemptions are measured, and the third is verified rather than asserted.** `Ids=`
    and `ParentId`-without-`Recursive` are exempt because they were measured equal; a *dynamic*
    `IncludeItemTypes` cannot be judged at the query at all, so the check locates every file
    building one — the file list is derived, not maintained — and requires every call site
    passing `Movie` to also pass a user. A file with no locatable call site fails the check
    rather than passing it quietly.
- **`probe-boxset-spotcheck.ps1`** — exercises the branch that was actually changed. Four of the
  ten scans answer from a plugin route, so `ScanOptions.FirstStage = 3` forces the plain-HTTP
  path and the run is compared against the route **as a set of rows**. The plugin computes the
  same finding inside the server over `InternalItemsQuery`, which never passes through
  `Folder.QueryRecursive` and so was never subject to the collapse — agreement is therefore
  evidence both ways: the fallback is fixed and the route never needed fixing.
  - It issues the un-flagged query itself first and requires 203 collection folders back, since
    "no collection rows" is also what a probe that never looked reports. It does **not** assert
    that a tab found something: a check that bets on the library being broken goes red when the
    user tidies up, and `stale` reports 0 rows today.
- **A tab still counting is tinted amber.** Fifteen tabs come back at different speeds and
  the strip said nothing about which of them had answered yet — a tab reading "(0)" looked
  like a measurement when it was a tab that had not started. It now carries its own colour
  while its scan runs, and the number beside it is left alone: a stale count is true until
  the new one arrives, and the tint is what says not to trust it yet. Blanking it would
  replace a stale number with none, and "(0)" would be worse — that is a measurement, and
  nothing has been measured.
  - **Decided in the one place that already decides the strip's colour**, not where the scan
    starts. The tag is rewritten on every filter change, so a tag set elsewhere would be
    wiped the moment somebody typed in the search box mid-scan — the tint would vanish
    halfway through for no reason the reader could see.
  - **Cleared for every tab of the scan and before anything else**, because a failed scan is
    still a finished one. A tint that only came off on the success path would leave a dead
    server's tabs amber for the rest of the session, which reads as "still working".
  - Amber rather than another blue: it sits in the same strip as "holds findings" and has to
    be told apart at a glance, not on comparison.
  - `probe-tab-loading.ps1` proves all three parts — set (16 tabs at once), cleared (0 left),
    and **painted**. The last is what a typo breaks silently, so it is asked in both
    directions plus a control: an unstyled tag must fall back to idle, or a trigger firing on
    anything would pass.
- **A tab for files folded onto an episode they are not.** Jellyfin 12 stacks several files
  onto one episode by itself, and it does not only do that to two versions of one episode:
  where a release numbers its files in a form the parser cannot read — `…-201`, `…-202` — it
  can fold an entire season onto its first one. Those episodes then have **no entry at all**:
  no title, no position, no way to start them, and they are not duplicates either. On the
  reference library that is 9-1-1 seasons 1–3, **38 episodes out of reach**.
  - **Deliberately not a general "folded" tab.** Measured 2026-09-17 across all 22 stacked
    items: of the 80 files behind them, **42 are already in the duplicates tab** — checked as
    a set, path by path, not as an equal count. Listing them again would make the tab half
    redundant on the day it was born. What is left is the half no tab showed.
  - **The rule lives in one place** (`StackedSources`) because the two tabs need opposite
    halves of the same answer. A source belongs to the item when its own file name names the
    item's season and episode; the item's own file always belongs, whatever it is called.
    Two copies of that rule could drift, and then the tabs would disagree about one file
    while both looked right.
  - **No "checked & OK" list, and that is a decision.** The finding says these episodes
    cannot be played individually, which is broken rather than a judgement — unlike "no
    better release is coming". Today the tab holds one series, and one series is not a class;
    should a case turn up that is meant to stay, the list is one entry in the tab registry.
  - **It explains 26 rows in the missing-episode tab.** 9-1-1 is listed there with 28
    missing, and 26 of those are lying on the disk. Without this tab that reads as a download
    gap; the fix is a rename.
  - The acceptance check asserts the split **synthetically** and only reports the live count.
    This tab is meant to empty, and a floor on a number that is supposed to reach zero goes
    red for the one reason a check must never go red.

### Fixed
- **The duplicates fallback counts FILES again, not items.** Jellyfin 12 hides alternate
  versions from every object-model query, so two files stacked onto one episode arrived as
  one item and the second was invisible. Measured 2026-09-17: the route reported 42 rows
  stage 3 could not see, among them `Akte.X.S01E01…-FuN` beside its `…Repack-FuN`, and the
  Buck Rogers `alternate.cut` pairs. After the change the fallback misses **nothing** the
  route reports.
  - **Two queries, not one.** Asking for `MediaSources` on every episode costs 205 s against
    45 s. `MediaSourceCount` rides along in the bulk query for free (45.7 against 44.6 s) and
    only the handful carrying it need the second call — 22 items in one request here.
  - **The field is ABSENT when it is 1**, so it is `int?`. An `int` would read 0 and `> 1`
    would still be false: right answer, wrong reason, and it would stop being right the day
    the server starts sending the field.
  - **A source only counts when its own file name names the item's number**, and that
    condition is the whole point. Jellyfin also stacks files that are not the same episode:
    `9-1-1` S02E01 carries **18** sources, `…-201` through `…-218` — the entire season in one
    item. Without the condition the fallback invented 18 duplicates of an episode that has
    one file. The split is clean in both directions: of the 80 files behind the 22 stacked
    items, 42 name the item's number and the route reports **all** of them; 38 do not, and
    the route reports **none**.
  - The item's own file is always kept, confirmed or not — a release group that numbers its
    files `-201` must not lose a real episode to this rule.
  - Stage 3 now also carries file **size**, which it never had: it comes from the source.
- **The remaining gap is named rather than closed.** The fallback still reports 102 rows the
  route does not, all from grouping by series NAME — distinct series sharing a title, e.g.
  `Doctor.Who.2005` against `Doctor.Who.2023` and `Danger.Mouse.1981` against `…2015`. There
  is no HTTP fix: `SeriesPresentationUniqueKey` is not in the DTO. It grows with the library,
  which now holds 36 items named "Die Simpsons", 28 "One Piece" and 26 "Doctor Who".

### Changed
- **"One folder per episode" asks the plugin for its second half too.** The release side used
  to be computed here always — one `/Items` walk pulling every episode with its path, 29.8 MB
  over the wire to produce a few hundred rows. It now goes through
  `GET /JFLint/UnflattenedReleaseDB?minFolders=3` with the usual three-stage fallback, and the
  walk stays as stage 3.
  - **0.4 s against 44.4 s** for the whole tab, measured 2026-09-16 on the reference library
    (91 rows either way). The old figure of 33 s for the walk alone was taken before the
    server moved to a HDD; both numbers here come from the same run.
  - **The threshold is passed to the route rather than left to its default.** A knob the
    caller does not set is a knob the plugin may turn later, and then stage 1 and stage 3
    answer different questions while both look healthy.
  - **The library-root lock is in the fallback as well.** Without it the two stages differ by
    exactly one row: a resolution folder directly under a library location held three series
    that keep a single episode, which satisfies the criterion to the letter and was reported
    as one release covering 29 series. Measured the same day: 216 without the lock, 215 with
    it, and 215 from the route.
  - **One release still counts differently, and it is left that way.** `FolderCount` is
    counted on database rows, so a folder holding two files stacked into one episode counts
    as two there and as one over HTTP — Royal Pains S01, 11 against 12, the only such case in
    215. Both sides were asked directly: the episode carries two `MediaSources`
    (`teil-1`/`teil-2`), and `ItemsByPathDB` shows two `Episode` rows in that one folder. No
    release changes sides over it. Reported to the plugin rather than smoothed over here.
  - **A release with no series name no longer joins the others.** `Finish` grouped on
    `Series ?? ""`, which folds every nameless release into one row carrying the sum of their
    folders and pointing at whichever came first. It now groups on the release folder's name.
    Neither stage produces a nameless release today (0 of 215, route and walk agreeing), so
    this is a guard and not a fix.

### Added
- **Escape empties a search box** — the global one and every tab's own filter, wired in one
  place so there is no box that behaves differently from the rest. The text goes through the
  same `Clear()` as the cross inside the box, so both routes re-filter identically.
  - **Only while the caret is in the box**, and that is the shape of the wiring rather than a
    test inside it: the handler hangs on the `TextBox`, so a key pressed anywhere else never
    reaches it.
  - **An empty box lets Escape through.** Escape is the key a dialog closes on; a box with
    nothing to clear must not consume it, or the first modal window put in front of one of
    these inherits a dead key.
  - **Plain Escape only.** `Ctrl+Esc` opens the Start menu and `Shift+Esc` is the task manager
    in some shells — swallowing either to empty a text box would take a system shortcut away
    from the desktop. The decision sits in `SearchBox.ShouldClear` so it can be asserted
    without a window, the same reason `GridKeys.JumpTarget` has its own type.
  - `acceptance\probe-search-escape.ps1`, ten checks, seven of them controls. Verified sharp by
    deliberately dropping the modifier test: exactly the three shell-shortcut checks failed.

### Fixed
- **`Flatten-EpisodeFolders.ps1` wrote the episode title twice** when the file already carried
  it. The title was rescued from the folder name and inserted after the episode token, which is
  right for a group that names its files `ind-storagewars-s01e01` and wrong for one that repeats
  the whole release name in the file:
  `…S12E01.Ein.Lager.zum.Geburtstag.Ein.Lager.zum.Geburtstag.GERMAN.DOKU…`
  - **"Is there a title to add" is not a property of the folder** — it is the difference between
    the two names. The check now looks at what follows the episode token in the *file* and skips
    the insert when the title is already there; the "rename would change nothing" guard was
    widened to match, because for those files the move up one level really is the whole change.
  - **Found on 2026-09-14 in 3 of 14 seasons of one series.** The other eleven came from a group
    whose file names are bare, so the defect was invisible in every season but those three — and
    would have been invisible entirely in a release from a single group.
  - Verified in both directions before applying: a scan for a repeated word-run matches the old
    name and not the new one, and over all 284 planned names it found none.

### Added
- **New tab "Orphaned rows": every foreign key in Jellyfin's database, and how many of its rows
  point at an item that is gone.** One plugin route (`OrphanRowsDB`, new in JFLint 11.26.0.0 /
  12.26.0.0), and it has no `ILibraryManager` twin that *could* exist — these rows are defined
  by their parent being absent, so there is nothing for the library side to return. That is an
  exemption with a reason rather than a cost saving, unlike `MediaInfo`.
  - **Read the second number, not the first.** Measured on this server: 202,806 orphaned rows,
    and behind them **10,997 distinct missing items** beside the 165,075 that still exist — 6.2 %
    of what the database once held. The union of the ten per-table item sets came out 0.15 %
    above its largest member and at 24 % of their sum, so the sets are *nested*: every table lost
    the same items, and the row counts are merely how many children an item normally has.
  - **What was lost were leaves.** `AncestorIds` declares two foreign keys, both to `BaseItems`,
    and only one is violated — `ItemId` 23,313 times, `ParentItemId` **not once in 251,970 rows**.
    With `BaseItems.ParentId` and `.OwnerId` also clean, nothing that vanished had a surviving
    descendant or was itself an ancestor.
  - **A zero has three meanings and the groups keep them apart**: checked over a populated table;
    a foreign key over an *empty* table, where the check could not have failed; and no foreign
    key at all, where nothing was examined. The last renders a dash, because a guard that cannot
    fire must not look like a clean bill of health. `TableRows` (JFLint 11.27/12.27) is read as
    **nullable** on purpose — defaulting an absent field to 0 would mark all 28 relations hollow.
  - **Three relations came out hollow, and the third one is the argument for the group.**
    `BaseItemMetadataFields` and `BaseItemTrailerTypes` are predictable from the missing items;
    `AccessSchedules → Users` is not, because it has nothing to do with them. Hollowness is a
    property of the table rather than of the damage, so it has to be measured, not derived.
  - **Two tables hold orphans that `foreign_key_check` can never reach**, because they declare no
    foreign key at all: `TrickplayInfos` 1,616 of 29,802 and `MediaSegments` 505 of 16,458 — 2,121
    rows, bringing the total to 204,927 across twelve relations. The "nothing was checked" group
    did not report a fault on its first run; it reported that nobody was looking, and there was
    something to look at.
  - **Cross-checked three ways**: `pragma_foreign_key_check`, a `NOT EXISTS` query and the plugin
    route agree to the digit on all ten counts. The type control matters here and is not
    optional — a `blob`-typed `ItemId` would report a whole table as orphaned; all eleven came
    back `text`.
  - Marked slow until measured on this machine: the pragma walks every child row of every
    constrained table, and every stored runtime figure in this repo predates the move to a hard
    disk on 2026-09-10. First run: 2.9–4.1 s for 39 relations.
- **New tab "Image rows": what the database says about its own images, which is not what the
  API shows.** Three checks out of one plugin route (`ImageInfo` / `ImageInfoDB`, new in JFLint
  12.25.0.0): images described by several database rows, images without width or height, and
  images without a blurhash.
  - **The duplicate check is why the route exists.** `BaseItemDto.ImageTags` is a dictionary
    keyed by image type, so over HTTP a row that exists 65,536 times is indistinguishable from
    one that exists once. Nothing on the read path folds them either — `BaseItemMapper` does a
    plain `Select` over the entity's images and every row carries its own primary key — so they
    accumulate silently and are paid for on every save. In jellyfin/jellyfin#17192 one movie had
    262,144 rows for four real images, and clearing them made that library's scan fast again.
  - **A finding is one IMAGE, not one row**, and the `Rows` column says how many rows it covers.
    That distinction cost an afternoon: 70 findings beside a `COUNT(*)` of 75 looked like five
    missing rows and was nothing of the sort.
  - **Measured on this library: 1 duplicate, 1 without dimensions, 70 without a blurhash** — the
    last group being, without exception, SVG logos the encoder cannot read (jellyfin#12106, not
    #10375; no path contains a `|`). Each of those is decoded again on every library scan,
    because `ImageNeedsRefresh` gives up before it looks at the file.
  - **The blurhash count was wrong twice before it was right.** `Blurhash` is a `byte[]`, and in
    SQLite a blob never compares equal to a text literal, so `WHERE Blurhash = ''` matched
    nothing and reported a clean `0`. The control that settles it is the same condition against
    a TEXT column, which does match — that is what separates a type error from a typo. See the
    `sqlite-abfragen` skill.
  - Both halves of the route agree row for row on this library (1.4 s against 14.6 s), including
    `Path` in the comparison key.
  - **Documented limit:** an image row whose item no longer exists is invisible to both halves.
    `PRAGMA foreign_key_check` puts a number on it — 11,920 such rows in this table alone, and
    202,806 across ten tables, all of them pointing at `BaseItems`.

- **Media segments: colliding pairs are split by whether the two segments are the SAME kind.**
  That distinction is the whole point of the group, and the first cut missed it.
  - **Two entries both calling themselves `Intro` — 0–45 s against 0–55 s — are two SOURCES
    disagreeing** about where the intro is. Two different kinds touching is a classification
    or rounding question instead. Same fault arithmetic, different meaning, different fix.
  - **Zero rows in the new group today, and that is the expected reading**: SkipMe.db
    contributes nothing (see its own section), so only one source is supplying segments and
    there is nothing for it to disagree with. It is a guard for the day a second one starts.
  - **Which sources cannot be named.** `MediaSegmentDto` carries an id, a type and the two
    boundaries — no provider — and `/MediaSegments/{itemId}` is the only route there is. The
    tab can say that two sources disagree; it cannot say who they were.
  - The empty group was proven able to fire rather than assumed: inverting the comparison for
    one run put all 90 pairs into it, with the heading and the rank ordering correct.
- **Media segments: a fourth group for two segments covering the same seconds.** Free in
  request terms — the segments of an item are already in hand from the pass that checks them
  against the runtime, so this costs no extra call.
  - **90 colliding pairs**, and they fall into two unrelated shapes. **Intro / Recap: 31
    pairs**, up to **128 s**, concentrated in a few series — *The Night Agent* S02 has eight
    episodes with a 63–99 s collision, *Fallout* S02E03 has 128 s starting at 0.0. **Outro /
    Preview: 59 pairs**, median 6.9 s, the ordinary case of one side rounding a shared
    boundary differently.
  - **Segments already reported as covering the whole item are left out of this pass**, and
    that is the design decision worth recording. Such a segment overlaps every neighbour by
    construction, so including it would restate an existing finding once per neighbour.
    Measured by hand before the check existed: of 7 colliding pairs in a 527-item sample, 6
    had a whole-item Preview on one side and exactly one was independent. Reporting all seven
    would have been six parts noise.
  - A segment reaching past the end **does** take part — reaching past the end and colliding
    with a neighbour are two facts about it, not one.
  - Half a second of tolerance, and deliberately less than the two seconds used for the
    overshoot: an outro beginning exactly where a preview ends shares a boundary rather than a
    second, so that arithmetic lands on zero anyway. Seven pairs sit under 2 s, so the
    threshold is doing real work rather than sitting in empty space.
  - The old `Past end` column is now `Conflict (s)` — it carries whichever number is wrong for
    the group, seconds past the end or seconds of collision.
- **New tab "Media segments": segment markers weighed against the runtime of their own file.**
  Segment timings come from a community database and belong to whichever cut that contributor
  had. Where that is not the cut on this disk, they land outside the file — and one of the two
  shapes this takes actually costs the viewer the episode.
  - **The severe group is a `Preview` running from 0.0 s to the last second of the item.** A
    client offering "skip preview" would skip the whole episode. Measured on this library:
    **81 rows**, all `Preview`, all exactly `0.0 → runtime`, concentrated in four series
    (*Off Campus*, *Star Trek: Lower Decks*, *Star Trek: Strange New Worlds*, *The Rookie*) —
    every episode of them, which is what a systematic import fault looks like.
  - **The quiet group reaches past the end of the file**: 978 rows, from 2.0 s over to 1330.0 s
    over. 833 of them overshoot by more than 30 s, and they cluster hard (*Dragonball Z* 291,
    *One Piece* 177, *The Good Wife* 152) — the signature of segments matched to a different
    release rather than of individual mistakes.
  - **Two seconds of tolerance, and the threshold is deliberately generous.** An outro that runs
    to the very last frame is correct, and the two tick counts come from different measurements
    of the same thing. A false finding on a correct outro is the more expensive error: it teaches
    its reader to ignore the tab. Nothing at all was found between 0 and 2 s.
  - **Items with no runtime are counted and said out loud** (206 here, virtual entries) rather
    than silently skipped. A tab that is empty because nothing *could* be judged reads exactly
    like a tab that is empty because everything is fine, and only one of those is an all-clear.
  - Asks no segment provider and needs no plugin — it is arithmetic between two numbers the
    server already holds. Costs one request per episode and movie, because `/MediaSegments/{id}`
    is the only route there is and no query returns them in bulk; parallelised like the
    local-image check, measured at 113 s over 33,000 items, hence marked slow.
- **New check on the layout tab: series that Jellyfin 12 will silently merge by NAME.** Zero
  rows here today, which is the point — it is a guard for the day it happens, not a report on
  a defect that exists.
  - **New in v12.** `Series.CreatePresentationUniqueKey` used to fall back to the item's own
    id when a series had no cross-folder identity; it now falls back to the name (read at tag
    `v12.0`, `MediaBrowser.Controller/Entities/TV/Series.cs` lines 87–89 and 121–127:
    `"series-" + Name.ToLowerInvariant()`). Two different series sharing a name become one
    tile, with no error and no log line.
  - **TMDB does not protect against it.** Lines 187–200 insert only Imdb, Tvdb and Custom into
    the user-data keys. A series carrying only `tmdbid` has exactly one key, which is not
    "more than one", so it takes the name branch — while looking perfectly well identified.
  - **Measured on this library the same day: 1,621 series, 11 without any of the three,
    0 colliding names.** What keeps it safe is the standing rule to set all three ids — 1,610
    of 1,621 carry an Imdb id. Ten of the eleven carry no provider id at all and are already
    on the "no provider id" tab.
  - **The precondition is per library**, because the whole branch sits inside
    `if (…EnableAutomaticSeriesGrouping)` — on for Series, Anime Series and Collections, off
    for the other five. Checking globally would report rows that cannot happen.
  - **The comparer is measured, not chosen.** CA1305/CA1307/CA1308 are errors here, so
    `ToLowerInvariant` is out; of the three ways to compare without it, only
    `InvariantCultureIgnoreCase` reproduces the same equivalence. "Straße" against "STRAẞE" is
    the pair that separates them — lower-casing calls it equal, `ToUpperInvariant` and
    `OrdinalIgnoreCase` both call it different, and either would miss a real merge. The
    codebase already documents that trap from the other side in `MismatchScan`.
  - **The probe asserts the rule on 19 invented cases and only reports the library**, per the
    rule that a check betting on a defect goes red when the library is healthy — and here it
    *is* healthy, so an assertion on rows would have been red from birth. Both halves were
    broken deliberately: making Tmdb protect flips two id vectors, and swapping the comparer
    for `OrdinalIgnoreCase` flips the sharp-S pair *and* the agreement line.
  - It costs one extra request (`/Library/VirtualFolders`) and one series fetch of about 1,600
    rows; the layout scan still finishes in 2.4 s. Deliberately outside the `Kinds` table:
    there is no plugin route for it, and adding one would drag the 30,000-row episode fetch
    into every run.
- **New tab "Incomplete collections".** Two questions about a film series, answered from two
  different places — which is why it needed measuring before it could be built.
  - **Top group, and it is the severe one: a film that carries a collection id while sitting
    outside that very collection.** Purely local, instant, and it is Jellyfin contradicting
    itself. Four rows here, all of one collection — the sort of thing that stays invisible
    because the film and the collection each look perfectly fine on their own page.
  - **Bottom group: parts of the series you do not own.** 637 rows across 420 collections.
  - **Jellyfin cannot answer the second one at all**, and that was worth establishing before
    writing a line: `POST /Items/RemoteSearch/BoxSet` returns `Name`, `ProviderIds` and
    `ImageUrl` and no member list, and `api.themoviedb.org/3/collection/{id}` without a key
    answers 401. Jellyfin only ever files the films it HAS; the full cast of a collection is
    never loaded. So the parts list is read from the collection's public page — a deliberate
    outside dependency rather than an oversight.
  - **Hence the button and the cache.** First run 294.1 s for 420 collections, second run
    **5.4 s** with the same 641 rows — factor 54. Entries are re-fetched after 30 days, which
    is short enough that an announced sequel turns up within a month. The cache is written
    every 25 pages rather than at the end, because a cache saved once at the finish loses all
    of it to a closed window and makes the second attempt as expensive as the first.
  - **Not every collection without a box set is a defect.** The TMDb Box Sets plugin creates
    one only once two of its films are here, so a single owned film out of five has no box set
    at all — and that is the interesting row. The group is therefore keyed on the collection id
    the films carry, not on the box sets that exist.
  - **The acceptance check asserts the PARSER on invented pages and only reports the library**,
    per the rule that a check betting on a defect goes red when the user fixes it — every
    number here falls the moment a missing sequel is bought. Eight cases; the sharp one is two
    film cards with a real title between them, because with a single card a greedy and a lazy
    bound cannot be told apart. Broken deliberately to prove it fires: with a greedy bound the
    first card takes the second card's title *and* the second row disappears into the
    de-duplication, so the tab would name the wrong film while the count looked plausible.
  - Two of the 420 collections answer 404 — deleted at TMDB. They are skipped with a warning,
    and a stale cached list is kept over none, so one unreachable page cannot silently drop a
    series from the tab.
  - The biggest findings were cross-checked before shipping, because a finding that is too
    large is usually a measurement error: "James Bond 1/27" survived it — the library really
    holds one Bond film, and none of Goldfinger, Skyfall, Casino Royale, Spectre or six other
    titles searched by name.

### Fixed
- **Jellyfin 12: movies are fetched with a user context, series without one.** The unscoped
  query was answering short — 1691 of 2342 films, with Jellyfin's own `/Items/Counts` naming
  2342 as the truth. Three checks read that number: "Name vs folder" examined 651 films it
  never showed to anyone, the HTTP fallback of the duplicates tab found 45 identity groups
  instead of 101 (a duplicate needs BOTH copies to appear), and "without a provider id"
  happened to be unharmed because all 651 carry ids.
  - **Dropping the user context pulls the two item kinds in OPPOSITE directions**, measured
    per library on 2026-09-10, untyped, with `ParentId`: Movies 1738 against 2066 and Anime
    Movies 315 against 436 — both LOSE entries — while Series gains 33146 against 26186 and
    Anime Series 13003 against 10789, the unmerged view with one row per release folder. The
    mismatch check needs both halves at once, so a shared `Series,Movie` query cannot be
    right for either; it is now two queries.
  - **It is not the type filter**, which was the obvious explanation and is refuted: the same
    movie library queried UNTYPED without a user loses the same 486 entries, 1427 of 1913
    either way. The filter has a separate defect beside it — without a user, BoxSets come
    back for `IncludeItemTypes=Movie`, 158 in Movies and 201 server-wide, while `Folder` is
    filtered out correctly. Their path points into Jellyfin's own data directory, so each
    would have landed in "Name vs folder" as a folder disagreeing with its name.
  - **A server-wide untyped count hides all of it**: 153689 without a user against 39739 with
    one, because the series surplus outweighs the movie loss. That reading is what a
    neighbouring session arrived at, and it is why this is now measured per library and never
    globally.
  - No trade-off: the scoped query is *faster*, 1832–2119 ms against 2465–2551 ms, because
    fewer rows come back. Verified by a row that the tab could not previously reach — *Sailor
    Moon Super S: The Fabulous 9 Get Together!* — and by the absence of BoxSet rows.
  - `LayoutScan` fetches only Series, Season and Episode and is untouched; episode counts are
    identical with and without a user (30921 either way).

### Added
- **New tab "More episodes than the catalogue has".** Episodes that lie on the disk above
  everything the provider knows for their season. Where a release splits a season into more
  parts than the catalogue carries, the surplus files still find a slot — Jellyfin reads
  `SxxExx` off the name — but nothing has anything to attach to them.
  - **It exists because the judgement was the user's to make and had been made for him.** This
    finding was measured, dismissed here as "release and catalogue count differently, not worth
    a tab", and that was wrong: *"für mich ist das schon ein Fehler, ich muss mich ja nach
    Jellyfin richten, und wenn das Release es falsch aufgeteilt hat, dann will ich das prüfen
    und entscheiden."* A list of decisions is not the same thing as a list of defects.
  - **Two groups, ranked by EVIDENCE rather than by season.** 190 rows here, of which 71 have
    nothing attached at all and 119 carry a description. A described entry is one the catalogue
    almost certainly does cover — what it lost is its id, so the ceiling stayed too low.
    *Hoff the Record* S02 is the case that showed it: three of six episodes carry no id and
    every one has a real German title and ~380 characters of overview.
  - The first draft grouped by season 0 instead, on the assumption that S00 is where the
    deliberate arrangements live. It is — 83 Voyager bonus rows — but the evidence grouping put
    them in the weak group by itself and left the strong group with **zero** S00 rows without
    being told to. A grouping that falls out of the data beats one that encodes what the author
    expected.
  - **An OK list per EPISODE**, the third in the tool. Voyager's 83 rows are 83 separate
    judgements; rolling them into one series-level decision would hide an 84th arriving later.
  - Known limit, stated in the tab: a season where **no** episode carries an id is invisible
    here, because then there is no ceiling to stand above. That is a mis-identified series and
    the no-provider-id tab's finding.
  - Marked **slow**: 16.6 s here, still above `invisible` (15.7) and `titleshift` (14.2), both
    of which already carry the flag — but only just. The number sat in the session's own log
    while the tab was being written and went unread; the flag was forgotten rather than weighed.
  - **The query drops the `userId`, which is worth 22 seconds — more than half the scan.** It
    ran at 39.8 s until the user asked whether his machine had merely been slow at the time.
    It had not; splitting the measurement into transport and work is what found this. Measured
    three runs each over 30,858 episodes: 16.6 s without the user, 39.8 with,
    `EnableTotalRecordCount=false` no help at 39.7, and `EnableUserData=false` actively
    **worse** at 43.9. So it is the user scoping itself and no flag buys it back. The rows are
    identical either way — same 30,858, same 4,802 virtual, the same 190 findings, compared
    element by element rather than counted.
    - The price is named in the code rather than hidden: a query without a user is answered
      from the in-memory tree, so a deleted item can still appear in one — 22 deleted films did
      exactly that on this server the same day. It costs a false row, never a missed one, the
      OK list can hold it and "Clear cached folders" is the cure. `episodemovie` already
      queries this way for the same reason.
    - The first reading of the 39.8 s blamed the tool for "22 s of arithmetic" over 30,000
      rows. The arithmetic was never the cost, and no amount of staring at the loop would have
      shown that.

- **`Flatten-EpisodeFolders.ps1` learned `-SeasonMap`.** `@{ 14 = '2x1'; 15 = '2x2' }` sends
  single episodes to another season while the release is being flattened, for the case where a
  German release counts straight through (`S01E01`–`S01E21`) and the catalogue splits the same
  episodes into seasons.
  - **Because otherwise it is two operations, and the gap between them is where things rot.**
    Flatten first, renumber afterwards, and every affected file is touched twice — with a state
    in between in which any `episodedetails` NFO written by the first pass claims a number the
    second pass has taken away. That is not hypothetical: it is what happened to *Danger Mouse
    (1981)*, where 52 self-written NFOs had to be deleted afterwards.
  - Width is now computed **per target season**, not per release, which is what the rule
    "three digits only in the season that has more than 99 episodes" actually says.
  - A key that matches no episode folder **refuses the whole run**. A typo there produces no
    error otherwise — it produces one episode left behind, in a run that reports success.

### Fixed
- **Two videos could claim the same `SxxExx` and the run would report success.** The collision
  check compared target **paths**, and two files with the same episode number differ as paths
  because the episode title is part of the name. Jellyfin still stacks them onto one episode —
  the exact condition this script exists to undo. Now checked on the (season, episode) pair.
  - **Found by deliberately breaking the new guard**, not by review: mapping an episode onto an
    occupied slot in a synthetic fixture. Six of the seven cases behaved; the seventh walked
    straight through and planned two files onto `S01E01`. The hole predates `-SeasonMap` — two
    folders carrying the same `SxxExx` would always have done it — but the new switch makes it
    reachable by an ordinary typo.
- **A tab with an OK list could have written its decisions into another tab's file.** The window
  picked the list with `tab.Key == "MixedQuality" ? mixedQuality : mismatch`, and the `else`
  branch was a real list rather than a failure — so a third tab with `OkColumns` and no arm of
  its own would have filed into the mismatch list, silently and in the right format. It is now
  `OkListFactory` on the tab definition, which is what the comment beside that line had already
  promised when there were two of them.
- **The surplus rule shipped its first draft keyed on `SeasonId` and dropped rows in silence.**
  That field is absent on 299 of this library's 30,858 episodes, among them every episode of
  the four series the rule had been written for — so it missed its own control case while
  confidently reporting 191 others. `SeriesId` is absent on none. The key is now series id plus
  season number, the acceptance check asserts that keying directly, and the reason sits in the
  code so the "more precise" field does not come back by feel.
- **"Films that are really episodes": the tab's own help text named the wrong repair.** It said
  "the repair is a move, not a rename" and quoted a standing count of 22 findings. Both are
  now false, and the second kind of wrong is the worse one: a help text that states a repair
  sends the reader off to move tens of gigabytes.
  - The repair is a **`tvshow.nfo`**, and nothing moves. Read at the Jellyfin 10.11.11 source:
    in a mixed library `SeriesResolver.IsSeriesFolder` hands the **folder** path to
    `IsVideoFile` instead of the child file's, so a folder called `…x264-AWARDS` never looks
    like a video and the file-based branch cannot fire at all. That leaves a season sub-folder
    or a `tvshow.nfo` — and the latter is four files instead of four moves.
  - Carried out on this library on 2026-09-03: 22 films became 4 series, 4 seasons and 22
    episodes, with images, without moving a file. The tab now reports 0.
  - The remark about duplicate films was imprecise too. Whether the episodes inherit the
    series' IMDb id does not depend on the season; it depends on whether the scene `.nfo`
    beside the video **carries the same name as it** — on a Linux server that is
    case-sensitive, which is exactly why one of the four folders had no ids at all.

### Changed
- **"Title is a file name" now sees hyphen-separated release names**, not only dotted ones.
  `tvr-lots-s02e01` and `tmsf-highscore-s01e01` carry no dots at all and were invisible; on
  this library that is 66 entries, among them complete seasons of Lucifer, Divorce and Legend
  of the Seeker.
  - **Found from the outside.** The plugin session checked whether this tab already covered
    four documentary seasons that Jellyfin had filed as films, and it covered 16 of 22 — one
    whole folder short, because that folder's release group separates with hyphens.
  - **Hyphens alone would have been too coarse, and the measurement says so:** over 44,528
    titles they add 85 rows, 19 of which are real German episode titles
    (`Gute-Nacht-Geschichten`, `Kopf-An-Kopf-Rennen`, `Papier-Blüten-Träume`). What separates
    the two sets without a single exception is **case** — a German compound is capitalised, a
    scene release is not. With that condition it is 66 rows and every one is a release name.
  - **Case-sensitive on the hyphen half only.** A dotted release name is usually capitalised
    (`Mr.Robot.S03E02.German…`), so the same condition on the dotted half would empty the tab.
    There is a vector for exactly that.
  - The one accepted false alarm is a lower-case hyphenated *title* such as `ai-mai-mi`; it is
    in the vectors as an accepted cost rather than left for someone to rediscover.
  - **The three-way agreement is open until the plugin ports this.** Measured right after the
    change: the plugin route answers 175 rows, the local fallback 232. The rule text lives
    here and travels verbatim, the way `FileNameTitleRule.Evidence` already does.

### Added
- **A "Films that are really episodes" tab.** In a library with no content type set, Jellyfin
  decides *per folder* whether it found a film or a series — and where it decides "film" for a
  season folder, every episode becomes its own film: no series, no season, no numbering.
  Measured here: 22 of 2,368 films, all in the mixed `Doku` library, in four folders (8, 6, 5,
  3). Both other mixed libraries are clean.
  - **The check exists because the collision that revealed it is not the fault.** Three of the
    four folders were already visible under duplicate films, because every episode of a
    documentary season resolves to the IMDb id of the *series*, so a whole season lands in one
    group. The fourth does not — its three files share no id. A rule that only sees a fault
    where it happens to collide finds a subset and cannot say how large the subset is.
  - **Not an extension of "title is a file name", and the two must not be tidied into one.**
    That one asks whether the *title* is a file name; this asks whether the *type* is wrong.
    Sixteen of the 22 appear in both and want two different repairs — a name there, a library
    move here.
  - **The file name, never the folder, and that is measured.** A folder criterion would
    additionally match `Gintama.S00.The.Movie.1` and `.2` — real films, correctly filed, where
    `S00` is the release convention for a special. Two false against none right; both are in
    the vectors as accepted non-findings so the folder does not come back by feel.
  - **The pattern is owned by the plugin side and copied verbatim here**, the opposite
    direction from `FileTitleScan.Evidence`, for a stated reason: a rule text belongs where it
    is executed first, and a pattern no local code calls is dead code that the next tidy-up
    removes — breaking the coupling exactly where it should hold.
  - **All three stages wired and measured against each other**, once the user had installed
    plugin 11.18.0.0: the database route, the plugin's library route and the walk all return
    the same 22 rows in the same order. The plugin computed them from its own port of the
    pattern and the walk from the copy here, so the agreement is two implementations checking
    each other on every run — that is what makes the fast route trustworthy enough to
    *replace* the walk rather than merely precede it.
  - **The response shape was read off the running route, not taken from the message that
    described it** — and that mattered: the field is `ItemId`, and a comparison first written
    against `Id` threw on every row while still printing "identical", because two empty joins
    compare equal.
  - **Unusually, the middle stage is the slow one here**: stage 1 0.0 s, stage 2 **6.6 s**,
    stage 3 **0.1 s**. Every other paired check has an expensive walk (38.7 MB and 15 s for
    the file-name titles); this one is cheap either way, so a fallback to stage 2 is 60× worse
    than simply computing it locally. Left as it is — the chain is shared machinery and the
    tool says which route it used — but written down so nobody rediscovers it as a bug.
  - Fourteen vectors, both directions, both path separators; the library number is reported
    without a floor, because the four folders are a repair waiting to happen and a floor would
    turn the fix into a red run.
- **A "Series at mixed quality" tab**, listing series whose release folders do not all sit at
  the same quality level — one row per series, not per file.
  - **The gap was named in the code before it was filled.** `AddTierRow` begins
    `if (item.SeriesName is not null) { return; }` and the remark says why: letting episodes
    into the tier check produced 1,084 rows against 13 for movies, because a folder is chosen
    once for a whole run while its episodes vary. It ends "what WOULD work for series is a row
    per series rather than per episode. That is a different check and is not this one."
  - **A third tab from the same pass, and a third repair.** The tier check asks whether a file
    matches the folder it was filed in — a mistake, fixed by moving it. This asks whether a
    series is internally inconsistent, which is not a mistake at all: it is the normal state of
    a series bought season by season, and the answer is a better release or the decision that
    none exists.
  - **Grouped on the series' effective provider key**, `Custom ?? Tvdb ?? Imdb`, following
    `Series.GetUserDataKeys` — each is inserted at position 0, so the last one inserted wins.
    Grouping by item id instead would give *The Middle* nine findings of one level each and
    therefore none at all: nine release folders are nine `Series` items.
  - **The path points at the LOWEST level's folder**, the one being replaced. Sending the
    reader to the copy that is already fine would be worse than sending them nowhere.
  - **Seasons are named where the folders say so** (`S03-S09`), and counted where they do not.
    Printing a season range the folder names never claimed would invent the one fact the reader
    is about to act on.
  - **Costs 142 ms.** The dimensions come from the pass that already ran; the only addition is
    the series list, measured at 1,614 entries in 142 ms against 1.0 s for the media-info route
    itself. Deliberately without a user context — a user-scoped query answers with the merged
    view, one entry per series, and this needs one per folder.
  - **Episodes are matched to their series by walking UP the path**, not by taking the parent
    directory: 3,958 of 26,033 episodes sit one level deeper than their series folder, in a
    season subfolder or one folder per episode. Matching only the parent would silently drop
    15 % of the library and produce a smaller, cleaner-looking answer.
  - **A series can be filed under "no better release exists"**, which some of them are: One
    Piece holds 27 folders across three levels and its early episodes were never made in
    anything better. Without somewhere to put that, it is reported for ever and hides the ones
    that can still be improved.
    - **Filed under the grouping key, with the series NAME as a fallback**, because the key is
      the one thing a repair here changes: adding a `customid` to split two releases moves it,
      and a decision filed under the old key would be lost by the very edit it survived. The
      fallback is only taken when the name is unambiguous in the finding, and the entry is then
      rewritten to the current key, so the drift is repaired once rather than every run.
    - **The wording is its own, not the other list's.** "OK" would be wrong: nothing about a
      series in three resolutions is fine — the decision is about what exists to buy.
    - The lower list, its buttons and its persistence come from the tab definition, so the two
      tabs share one implementation. `MismatchOkList` gained an interface and two adapters and
      is otherwise untouched: its typed methods, its file and its format are the same, proved by
      loading the real 10-entry list with both builds and comparing.
- **`Flatten-EpisodeFolders.ps1` also handles releases whose FILES have no name of their own.**
  It built the new name by replacing the episode token in the file name, so the release tags
  survive — which needs the file to carry a token. Some groups ship a pure hash instead
  (`tvs-sttng-dd20-dl-18p-bd-x264-103.mkv`) and put season, number, title and tags in the
  FOLDER name. All seven Star Trek TNG seasons refused for that reason, 176 files.
  - The fallback takes the folder name **verbatim**, and that keeps the rule rather than bending
    it: nothing is composed, so nothing can be invented. It applies only when the folder carries
    a season marker of its own; a bare `E05` would need a season inserted into a name this
    branch has not otherwise examined, which is the guess the refusal exists to prevent.
  - Checked with three fabricated cases, one of which had to fail — the shape a real release
    cannot be relied on to produce. File-with-token unchanged (token replaced in place, title
    added, case following the file), file-without-token takes the folder name, folder without
    `Sxx` refused with exit 1. The scene `.nfo` still neutralises to `.txt` on both paths.
  - Both double episodes came through the real 10.11.11 parser as doubles afterwards
    (`S01E01E02` → S1 E1–E2, `S07E25E26` → S7 E25–E26), asked of the parser rather than assumed.
- **The window title carries the total.** After the tool and the server URL it now says how
  many findings are still open — `Jellyfin Lint v1.6.0 - https://… - 6668 findings`. Fifteen
  tab headers cannot answer "did this evening help": one falls while another rises, and nobody
  adds them up. One number that has to go down can.
  - Counted is what the **upper** grid of each tab shows: the scan's rows, minus the ones
    marked as OK, minus the placeholders that only keep an empty group's heading open. Not the
    number in the tab header — that one includes the acknowledged rows on purpose, because a
    search has to say what it searched through, and a total built from it would barely move as
    work got done.
  - When some checks have not run the title says so — `6668 findings from 22 of 24 checks`.
    Silently leaving them out would make skipping the two slow checks read as progress, which
    is the same trap `MarkUnloaded` exists to avoid; and a window title has no "not measured"
    beside it. Before the first scan nothing is appended at all: a confident `0 findings` on an
    empty window answers a question nobody has asked.
- **Two tabs that hold a folder name against the file inside it**, from one pass — the
  `MediaStreams` query over 2,374 movies is the expensive part at about 19 s, and both answers
  come out of the same look. They are two tabs and not one because the repair differs: a wrong
  HDR label is fixed by **renaming**, a misfiled film by **moving**.
  - **"Name disagrees with the file" (2 + 34 + 96).** Three groups, all repaired by editing
    the name. **Two** names promise HDR over an SDR stream. **34** carry a resolution the
    picture does not have — *Quincy* named `720p` at 640x480, *Der Prinz von Bel-Air* at
    576x432, *Die Simpsons* named `720p` while it is 1920x1080. **96** stay silent although
    the file is HDR; there the finding names the token **this library itself** writes for that
    stream type, read off the 233 folders that already label it correctly rather than taken
    from any scene convention: `HDR10` and `HDR10Plus` are written `HDR` (51 of 51), Dolby
    Vision is written `DV.HDR` (177 of 180), plain `DOVI` is `DV` (2 of 2). Nothing here
    proposes a new folder name, only an addition — the user does not rename release folders.
    `UHD` is deliberately not read as a resolution: it names the source disc, and 12 of the 13
    folders here saying both `1080p` and `UHD` are HDR 1080p downscales.
  - **"Wrong quality folder" (10 + 3), movies only.** Films that do not belong in the level
    they sit in, measured against the picture. Nine genuine 4K films sit under `1080p`, which
    is the copy you delete when weeding duplicates because everything on screen says it is the
    lesser one. Episodes are excluded after measuring what including them costs: **1,084 rows
    against 13**, 604 of them from `Anime Series/720p` where 1024x576 is what an anime group
    calls 720p. A film owns its folder; a series folder is chosen once for the whole run while
    its episodes vary, so every one of those rows was a non-finding. An acceptance guard now
    fails if an episode ever reaches that tab again.
  - The badge Jellyfin shows is right in every row of both tabs; it is read from the stream.
    What can be wrong is the name beside it.
  - The band is the 16:9-equivalent height with the FHD line at **1000**, which was 900 for an
    hour and changed no row either way — not one movie here has an effective height between the
    two. It was raised because 900 is wrong for 4:3 material: a 1280x960 picture is a 720p
    encode of a 4:3 source and is named 720p, and 960 would have read as FHD. Thirteen *Record
    of Lodoss War* episodes have exactly that shape, which is what exposed it. A number that is
    right by luck is worth correcting before the first film of that shape arrives.
- **The wheel now eases over its distance, and spinning it covers more ground.**
  `SmoothScroll`, an attached behaviour on `Grid_Base`, animates the offset with a **sine
  ease-out over 250 ms**. Traced on the real window, one notch:
  `0 → 19.8 → 24.3 → 28.5 → 32.3 → 35.9 → 41.7 → 44 → 45.7 → 47 → 47.8 → 48`, against
  `0 → 48` in one step with the behaviour switched off.

  **The first attempt used a cubic ease-out over 180 ms and was not visible at all** — the
  user reported no difference from the pixel-scrolling change alone, and the numbers agreed
  once the right thing was measured: cubic ease-out had covered **79 % of the distance after
  60 ms and 99 % after 125 ms**, a jump with a settle. Measured as the time from a tenth of
  the way to nine tenths, that is **33 ms of visible motion against 116 ms** for the curve
  that shipped. Ease-*in*-out was measured too and rejected: it moves 2 % in the first tenth
  of the time, and that dead moment after the wheel turns is felt as lag.

  **A single notch travels exactly what Windows says a notch travels** (`WheelScrollLines` ×
  16 px = 48 here). **Spinning the wheel travels further**: while notches keep arriving within
  200 ms of each other the distance is multiplied, by 0.6 per notch up to 4×, and the
  multiplier drops back to one as soon as they stop. Measured: five spun notches cover
  **528 px**, five deliberate ones **240 px** — exactly five plain notches. That second number
  is the control; without it "the fast run went further" would only be saying that five
  notches beat two.

  **Notches accumulate rather than restart** — two in quick succession land at exactly 96, not
  at 48-and-a-bit. That is the whole reason this is a class and not three lines of
  `BeginAnimation`: without it a fast scroll keeps restarting from wherever the last animation
  had got to, and the view crawls while the wheel spins. It is also the part that breaks
  silently, because a single notch looks perfect either way — hence its own check.

  A guard remembers the offset the behaviour last applied. Dragging the scrollbar, the keyboard
  and `ScrollIntoView` all move the viewer without going through it; when the offset is no
  longer where the behaviour put it, the next notch starts from where the user actually is
  instead of yanking the view back to a stale target.
- **The restart button marks the count with a warning sign: `Restart server (⚠1)`.** A bare
  `(1)` reads as a count; this one is a reason not to press the button, because somebody is
  watching. `U+26A0` rather than the emoji sequence with `U+FE0F` — rendered offscreen at three
  times scale, the two are the same monochrome triangle in this window's font, so the variation
  selector would only put an invisible character into the language files. The bracket moved into
  a language key on the way: it was the one piece of user-visible text still glued together in
  the code, which also meant a translation could not move the sign or drop the brackets.
- **Fixed: the "Load slow tabs" button had no tooltip.** `ToolbarLoadSlowTip` was asked for by
  the toolbar table and existed in neither language file. `check-lang.ps1` had been reporting it
  since the button was added; it is written now, in both.
- **Scrolling moves by pixels instead of jumping a whole row at a time.** WPF's `ScrollUnit`
  defaults to `Item`, which makes the scroll viewer's entire coordinate system count rows —
  measured on the real window, `ExtentHeight` was **350 for 350 rows** and one line of
  scrolling moved exactly `1`. There is no position between two rows to draw, so nothing can
  glide. With `Pixel` the same window reports an extent of **5581 px** and moves **16 px**.

  It is also cheaper, which was not the reason but is the better argument: **25.7 ms → 20.1 ms**
  per line, virtualization unchanged at 66 of 350 rows realized. One setter on `Grid_Base`, so
  all three grid styles inherit it.

  Measured by `acceptance\probe-scroll-real.ps1`, which opens **MainWindow** and scrolls a real
  grid rather than a hand-built one — a code-built `DataGrid` does not reproduce this window's
  layout behaviour, which is the same trap the grouping measurement hit. `probe-scroll-unit.ps1`
  covers the mechanism itself on a plain grid, including the guard that `Pixel` must not switch
  virtualization off while grouped.

  **What it does not do is animate.** Explorer and Firefox ease each notch over roughly 100 ms;
  WPF jumps straight to the new offset either way. This removes the row snapping, not the
  absence of easing.
- **The media-tag scan now asks the plugin first: 90 s down to 1.1 s.** `GET /JFLint/MediaInfoDB`
  answers the same 27,958 rows in 0.7 s and 12 MB, against about 76 s and 117 MB over
  `/Items?Fields=MediaStreams` — that field returns every track of every file, which was always
  the whole cost. Both tabs still come out of one pass.

  **Two stages here, not the usual three**, and the plugin measured why before deciding:
  `MediaStreamQuery.ItemId` is a non-nullable `Guid` filtered unconditionally, so an
  `ILibraryManager` half could only ask one item at a time — 28,000 calls, slower than the query
  it would insure. The second reason argues against ever adding it: both halves would end in the
  same `MediaStream.GetVideoColorRange()`, so a green comparison between them would say nothing
  about whether the values are right. The slow stage stays precisely because it is a *different*
  transport, and `acceptance\check-mediatags-stages.ps1` now runs the two against each other —
  identical on all 145 findings, with a planted difference proving the comparison can fail.
- **Fixed: the row order was not deterministic.** `SortKey` is the *series* for an episode, so
  every episode of one series shared a key and the tie fell to whatever order the source
  returned. Invisible while there was one source; with two it showed up at **51 of 145
  positions** across five series — the same findings, moving under the reader. The path breaks
  the tie now, and both stages come out byte-identical.
- `acceptance\check-mediatags.ps1`, and every guard in it was forced to fail before it was
  trusted. Searching the token as a substring instead of a delimited word trips the DVDRip and
  HDRip guards; measuring the quality band by WIDTH trips *Der Zauberer von Oz* and *Vom Winde
  verweht*; putting every row in one tab trips "rows reach both tabs" at 72/0. An unchanged
  control run stays green, without which "all mutations fail" would also fit a broken harness.

  The first attempt at that mutation harness reported **0 failures for all three** — it counted
  lines matching `FAILED`, and the check had aborted before running: `Assert-FreshBuild` refuses
  a config cache older than the build. Judging on the exit code and warming the cache after each
  build is what turned it into a measurement.
- **A "load slow tabs" button, beside the two refreshes.** A run started with
  `--skip-slow-tabs` opens with six checks unstarted — `flatten`, `localimage`, `titleshift`,
  `invisible`, `stale`, `childless`, measured at 72 % of a sweep's scan time. Until now the
  only way to fill those tabs afterwards was to visit each one and press "refresh tab". The
  new button runs whatever is outstanding and greys itself out when nothing is, which on a
  normal start is always — it asks the state rather than remembering it, so it cannot drift:
  a check that is running is in `_running`, one that finished has `HasRun`, and only a skipped
  or *failed* one is in neither. That a failed check re-enables it is deliberate; after a
  server comes back those six are the ones worth another try.
- **A refresh now puts the skipped checks back to "not measured"** instead of leaving their
  old rows in place. Only in `--skip-slow-tabs` mode: a normal run reloads everything as
  before. Two reasons, and the second is the one that is easy to miss — the rows would be
  from before the refresh, so the window would present two different moments as one; and
  `HasRun` left standing keeps the new button greyed out, so there would be no way back to
  the current numbers short of visiting each tab. The tabs say so rather than just emptying:
  a tab that quietly goes from nine findings to none reads as "fixed". One whose check is
  still running is left alone, because it already says "loading".
- `acceptance\probe-slow-tabs.ps1` drives the real window for both of the above. Every check
  was forced to fail before it was trusted: dropping the reset breaks five of them, dropping
  the still-running guard breaks one, making the reset silent breaks one, and resetting
  *every* tab instead of the slow ones breaks the control. That last one is the reason the
  probe takes the control tab's scan out of `_running` first — without that it passed a
  blanket wipe, because the control tab's own check happened to still be running and the
  guard covered it. A control that survives by luck is not a control.
- **A "series shows fewer than it holds" tab.** The episodes are in the database, they have a
  path, the files are on the disk — and the series lists none of them. Found on **NCIS:
  Origins**, whose 18 episodes were completely invisible; the scan also turned up **Redo of
  Healer** and **Special 7**, 42 episodes in three series.
  The cause is in the server's own log, minutes after it happened: `Creating Season 1` at
  14:06:49, then `will be refreshed` and `Removing virtual season 1` at 14:07:32, then
  `Creating Season 1` again. `will be refreshed` is the file refresher — what
  `POST /Library/Media/Updated` triggers — and the TheTVDB plugin's `DeleteVirtualItems` drops
  a season that is empty at that instant without checking whether it is virtual. A freshly
  made season is empty for exactly that instant. Reporting the same folder as new several
  times makes the race more likely to be lost, which is how the user found it.
  **Nothing else here saw it.** With 18 episodes invisible, `missing`, `noid`, `filetitle`,
  `layout` and `childless` each reported zero rows — every field of every episode is correct,
  and the series simply does not name them.
- **The cheap prefilter in front of it**, which was the user's suggestion and turns a 64-second
  check into a 22-second one. Five cheaper signals were measured first and every one is wrong:
  `SeasonId` and `SeriesId` are not valid `ItemFields` values at all (asked of the running
  OpenAPI — 49 values, neither among them), `ChildCount` **is** valid and still comes back
  empty for all 9,737 seasons, an empty `ParentId` marks 375 episodes of which a perfectly
  healthy series has 19, and comparing the user-scoped view against the plain one — the trick
  that finds deleted-item orphans — finds nothing, as all 30,180 episodes appear in both.
  What works is asking each series whether it lists its episodes, and the saving is to ask few
  rather than all. An empty or dangling `ParentId` is a **necessary** condition for an episode
  to be unreachable, so it cuts 1,584 series to 29 without losing a case — all three known
  broken series survive the filter. Verification fell from 46.1 s to 0.9 s.
- **`check-invisible`, built around the problem that its finding is a fault rather than a
  property.** Once the three series are repaired there is nothing left to find, and every
  "it reports X" guard would become unfireable — the trap `check-titleshift` fell into. So the
  scan states its own candidate count, and that is what the check judges: the number comes
  from the 375 parentless episodes that are normal here, so it stays well above zero either
  way, and it collapses if the field ever stops arriving. Forced to fire by removing
  `ParentId` from the query: 1,584 candidates instead of 29, runtime 38.6 s instead of 15.9,
  one guard red. The row count did not move — which is the design working, and exactly why the
  guard had to be on the cost rather than on the result.
- **A "title belongs elsewhere" tab**, for the mistake that looks complete from the inside.
  When a release splits a series differently from the catalogue — a double episode counted as
  two, a segment show packed two per file — the files still find slots, just the wrong ones,
  and then carry the title, overview, image and provider ids of a different episode. Because
  every field is filled, no other tab has anything to complain about. Measured on DuckTales:
  **11 files that found NO slot were reported by two tabs; the 14 that found the WRONG slot by
  none.** On this library it finds 265 rows across 18 series, in 16 s from one query.
  The signal is deliberately not "the titles differ" — that is 1,318 rows here, almost all of
  them spelling variants (*Albträume* against *Alpträume*), a dub title unlike the provider's,
  or an English file name against a German catalogue. It is that the file's title belongs to a
  **known other episode of the same series**, which no spelling variant can be. That cuts 1,318
  to 265, and they run in unbroken blocks: A-Team season 3 from E05 to E24, Knight Rider
  season 1 from E04 to E21.
  Two extraction faults were found by looking at the hits rather than by reasoning, and both
  had a 100 % hit rate on whole series — the shape of a measuring fault, not a finding.
  `E\d\d` against `Mila.Superstar.S01E001` matches `S01E00` and leaves a title of `1` (104 of
  104 rows); not splitting on the hyphen turns `ver-eureka-s01e03-hevc-1080` into a title of
  `hevc-1080` (77 of 77). And `char.IsLetterOrDigit` rather than an `[A-Za-z0-9]` class,
  because the class is ASCII and drops the accent — *Mord à la Carte* became *Mord la Carte*
  and was reported twice over.
- **`check-titleshift`, whose first version was worthless, and the reason is worth recording.**
  It asserted that three known false positives were absent. Breaking the scan in three places
  at once — two-digit marker, no hyphen split, no transliteration — still produced **PASSED**.
  All three guards were structurally unable to fire.
  The cause is a property of the design rather than an oversight: a broken extractor does not
  produce wrong titles that slip through, it produces rubbish ones, and rubbish then fails the
  "belongs to another episode" lookup and never becomes a row. The lookup is itself the filter,
  so a regression can only show up as **under**-reporting. Every guard is now a lower bound,
  and the same three breaks move them plainly: 265 rows → 203, A-Team 67 → 45, Knight Rider
  65 → 44, the severe group 210 → 162. Verified in both directions — healthy green, broken
  four red, restored green.
- **A "bad release" tab.** Films and episodes whose name carries a tag saying the source was a
  recording of a screening — CAM, TS/TELESYNC, TC, SCR, R5, WORKPRINT — in one group, and those
  where only the German audio was taped in a cinema (LD = line dubbed, MD = mic dubbed) in a
  second. On this library: nine rows, four and five, found in 2.5 s from a single query over all
  27,766 movies and episodes.
  **The tag is the only signal that works, and that is measured rather than assumed.** The four
  known bad releases sit at 3.6, 3.8, 8.5 and 9.6 Mbit against a 1080p median of 10.6 and a
  tenth percentile of 5.72 — two of them above that percentile and one near the median — so a
  bitrate rule would miss half of them, and the fifteen weakest 1080p files are all perfectly
  good films (*Contagion*, *Bright*, *Insidious*) that it would report instead. Resolution fares
  no better: after 2016 nothing in this library is under 1280 pixels wide, and below that the
  list is 24 Barbie DVD rips, which is the case where nothing better ever existed. The scan
  therefore reads no `MediaStreams` at all.
  There is deliberately **no age limit**. A DVD rip of an old film is fine because that is all
  there was; a cinema recording never is, at any age. The year is shown and sorts the list
  newest first, because those are the ones most likely to have a better release by now.
  Both halves of the name are searched — five of the nine carry the tag only in the FOLDER, and
  only about 940 of 2,352 films carry any release tag in the file name at all.
  Known limit, and the tab says so: a release whose tag was stripped or rewritten is invisible
  here, and by the figures above nothing in the file itself gives it away.
- **`check-badrelease` in the acceptance suite**, whose two useful guards were both real false
  positives during development, not hypotheticals. `Cherry.2000.1987…h264-msd.ts` and
  `Wing.Commander.1999…h264-msd.ts` are HDTV recordings that merely END in `.ts`, and the first
  version reported both; `LiNE` was nearly added beside `LD` and matches the TITLES *High Lane*
  and *Horizon Line*. Both guards were forced to fire on 2026-08-25 by breaking the scan on
  purpose — 16 rows instead of 9, with exactly those four names — so "did not fire" is
  distinguishable from "cannot fire".
  The `LiNE` case also settles what a delimiter boundary is worth: one of those files is
  `sow-high.line.1080p.mkv`, where the word sits between two dots and is a properly delimited
  token. A boundary stops a token matching inside a word; only leaving the token out stops it
  matching a word that is really there.

### Fixed
- **A mixed-quality row now carries the path of its folder and the id of its library entry.**
  It carried the folder's NAME and no id at all, which reads the same in a trimmed column and
  is not the same thing: opening the row in Explorer maps a path and a bare name maps to
  nothing, and "open in Jellyfin" is off entirely without an id.
  - Both were found by `check-mediatags`, not by looking: it asserts that every row of this
    pass links to its item, and it said `26 without id`. It also caught the second half of the
    same omission — `no row lands outside the two tabs - saw: MixedQuality` — because the pass
    now feeds three tabs. The check knows about three now, and asserts all three are reached.
  - The id is the `Series` entry of the folder the row points at. Nine folders are nine entries
    merged onto one page, so any of them opens the same page; taking the one the path names
    keeps the link and the path talking about the same copy. Measured: all 26 resolve, each to
    exactly the folder its row names, and a fabricated id returns nothing.
  - The per-band folders are now keyed by path rather than by name, so "the lowest one" is the
    same folder on every run — two release folders under different roots can share a name, and
    the count beside a band is over distinct names for the same reason.
- **Four checks no longer go red because the library got better.** A full sweep on 2026-09-02
  ended 43 green, 4 red, 2 skipped — and every one of the four was pinned to something that had
  since been repaired or deliberately changed.
  - **`check-filetitle`** held four families of real titles as its positive control. Measured
    that day, with 175 findings still coming back: `DuckTales` 0, `He-Man` 0, `Tenjo.Tenge` 0,
    `Starfire` 0, `Lost.S` 0, and the one survivor, `die.planeten` with 5, was carrying its
    family's floor of 5 on its own. The control moved onto the rule: **fifteen invented
    vectors** through `LooksLikeAFileName` and `Cleared`, the way `check-evidence.ps1` already
    does it for the sibling predicate. The three "must be ABSENT" families stay — they can only
    go red on a real false alarm — and the four live numbers are now printed with no floor.
  - **`check-flatten`**'s rank 0 reached zero when Star Trek TNG was flattened. The instruction
    for that day had been written down when its floor was last lowered — *"replaced by a made-up
    case rather than lowered again: a floor of 0 cannot fail"* — and that is what it got:
    `Finish()` is a pure function, so two invented seasons and two invented releases exercise
    both ranks and, more to the point, the de-duplication the file header calls "easy to break
    silently". Proved by removing that exclusion: the invented case reported the series in both
    groups while the live check beside it stayed green, because the library no longer holds a
    rank 0 series for it to notice with.
  - **`check-invisible`** wanted at least 100 episodes with a dangling parent and measured 65,
    down from 375, because orphaned entries were removed. The floor is 1 now: what the check is
    really asking is whether the prefilter still selects anything, which only zero answers.
  - **`probe-ask-dialog`** compared the restart button against `*(2)`. The count was given a
    warning sign on 2026-09-01, deliberately and with its reason in `ShowPlayingCount`, and the
    probe had been red for eleven commits. It now builds the expectation from the same language
    key — so rewording the button cannot turn it red — and asserts the count and the sign
    separately, since a check built from the file cannot notice the file losing something.
    Proved by removing the sign from `en.json`: the composed line stayed green and the separate
    one went red.
- **`Assert-FreshBuild` says why the cache could not be rebuilt.** A running instance holds the
  compiled config open, `ConfigLoader` swallows that write failure by design ("it just leaves no
  cache behind"), and the warm-up then exits 0 having written nothing. The message named neither
  the running tool nor the lock and suggested a manual run that would have failed the same
  silent way; it now names the process ids and says to close them. Found by the check above
  going red for a reason that had nothing to do with it.
- **Every acceptance script that loads the assembly now refuses a stale build.** Eleven of
  them did not: `check-lang`, `probe-explorer-argument`, `probe-grid-keys`,
  `probe-group-heading`, `probe-group-order`, `probe-head-trim`, `probe-history-store`,
  `probe-removal-collect`, `probe-run-summary`, `probe-series-search-term`, `probe-tab-header`.
  - They open no session, so the Roslyn clash never reached them — but they load `jf-lint.dll`
    into the PowerShell process, which means the tool's own "a source file is newer than this
    assembly" warning never runs for them either: that one fires when the EXE starts, and they
    never start it. Edit a rule, forget to build, run the check, and it passes while describing
    code nobody executes.
  - Proved by making the guard fire rather than by seeing green: a source file's timestamp set
    five minutes past the build made all three sampled probes exit 1 with "the build is older
    than the sources", and the timestamp was put back. That they could not have refused before
    is structural — the call appeared in none of the eleven.
- **A probe run on its own no longer dies on a Roslyn version clash.** `Assert-FreshBuild`
  rebuilds the stale config cache itself instead of telling the reader to run the tool by
  hand, and twelve session-opening probes that never called it now do.
  - **The condition is every build, not a rare one.** `CacheIsFresh` compares the cache
    against the tool as well as the `.csx`, so a rebuild makes it stale — and the acceptance
    suite is what one runs right after a build. Session.Open then compiles the config with
    Roslyn inside a PowerShell that already holds `Microsoft.CodeAnalysis` 5.0.0.0 against the
    5.6.0.0 the tool wants, and the runspace dies with a message naming neither the config nor
    the cache.
  - **The remedy already existed twice and neither copy was reachable from a single probe.**
    `run-all.ps1` warmed the cache before its run; `assert-fresh-build.ps1` detected the same
    thing and threw with "run jf-lint.exe once". So the harness fixed it silently, a probe
    that called the helper said what to do, and a probe that called neither — twelve of
    them — died with the raw 0x80131040. There is now one implementation, `Update-ConfigCache`,
    and `run-all` calls it too.
  - **It cannot be fixed on the PowerShell side, measured rather than assumed.** Three ways of
    getting 5.6.0.0 into the default load context all failed with the same 0x80131040:
    `Assembly.LoadFrom`, `AssemblyLoadContext.Default.LoadFromAssemblyPath` on that exact file,
    and a `Default.Resolving` handler, which never fired because the binder does not consider
    itself to have failed — `Microsoft.CodeAnalysis` is in pwsh's own assembly list and wins by
    simple name before the version is looked at. It loads into a *custom* context, but
    `jf-lint.dll` is in the default one and binding it there would turn every probe into
    reflection calls.
  - **The rebuild is reported, and so is its failure.** The exe's output is redirected to
    `tmp\config-cache-warmup.log` and the last lines go into the exception, because a WinExe
    writes nothing the caller can see and a config that does not compile would otherwise come
    back as a bare exit code.
  - Checked by deleting the cache — the state the failure needs — and running all twelve
    retrofitted probes plus `run-all`: twelve exit 0 with no version error, where the same
    probes had died on it minutes earlier.

### Changed
- **`check-lang.ps1` now also reads the lower list of a tab that has one** — its columns and
  its seven pane keys. The columns of the first such tab had never been checked, so a typo in
  one of its five headers would have shown as a blank column heading and nothing else.
  - It was found by breaking the guard on the way in. The pane keys were first built as
    `T(prefix + "BtnMarkOk")`, which is invisible to a check that finds keys by the literal
    inside a `T("…")` call: eight keys stopped being verified, four of them after weeks of
    being verified, and the only trace was the "not asked for (yet)" tally rising from 82 to
    100 — a number nobody reads as an alarm. The keys now live in the tab definition as whole
    strings, where the table probe reads them, and the count went 260 → 278.
  - Proved by making it fire: one key renamed in both language files gave
    `!! asked for but not in en.json: TabMixedQualityBtnUndoTip`, and both files came back
    byte-identical afterwards.
- **`titleshift` and `invisible` now count as slow tabs**, on the user's request, so
  `--skip-slow-tabs` leaves them unstarted. They are a different order of magnitude from the
  four that were already there — 14.2 s and 15.7 s against flatten's 336, localimage's 245,
  stale's 171 and childless's 159 — but also against 0.4 s for `noid`, `yearmatch` and
  `duplicates` and 2.5 s for `badrelease`, so they were the two most expensive of the fast
  ones. Both walk every episode in the library, about 25,000 rows, and neither answers a
  question one is usually asking at startup. The flag therefore no longer means "one of the
  four that dominate" but "not worth paying for on a run that just wants a window", and the
  remark on `Slow` says so.
  The tabs themselves are still built, as before: skipping the scan and dropping the tab are
  different things, and the acceptance probes address tabs by index.
### Fixed
- **`Flatten-EpisodeFolders.ps1`: the "keep your own name" rule now covers `.nfo` too, and a
  name that merely extends the video's keeps only the extra part.** Two `.nfo` in one episode
  folder is ordinary — the group's plus a `tvmaze.nfo`, or a duplicate download ending in
  `(1)` — and both neutralise to `.txt`, so both aimed at `<newStem>.txt`. Found on *Chicago
  Fire* S03, S06 and S07, which refused with 21 collisions between them while the other eight
  seasons passed. The suffix logic is now one helper shared by the `.nfo` and the companion-file
  branch: same name as the video → nothing added, `tvmaze.nfo` → `<newStem>.tvmaze.txt`,
  `…-intention(1).nfo` → `<newStem>.(1).txt` rather than the release name written twice.
- **`Flatten-EpisodeFolders.ps1`: a release without episode titles is the easiest case, not a
  refusal — and an empty plan no longer hides its own diagnosis.** Two faults, found together
  on *Chicago Fire* S01 (24 folders, 170 files):
  - The folders carry nothing but tags after the episode token
    (`Chicago.Fire.S01E01.German.DL.1080p…`), so there is no title to rescue and the file — which
    already holds `S01E01` — simply moves up a level. The script treated the missing title as an
    error and refused all 24, then refused the unchanged name on top of it. Both checks now fire
    only when there **was** something to add.
  - With every folder rejected the plan was empty, and the header line computed
    `($plan | Where-Object …).Count` on `$null`, which throws under StrictMode. The run died
    **before** printing why the plan was empty — a header that hides the diagnosis it introduces.
    Wrapped in `@()`.
- **`Flatten-EpisodeFolders.ps1`: a file that carries a name of its own keeps it, instead of
  colliding.** Inside one episode folder `media-info.txt` is unique; once twenty folders are
  flattened into one directory it is not, and the plan aimed every one of them at
  `<newStem>.txt` — the same target the neutralised scene `.nfo` already had. Found on
  *Detektei Layton* (20 folders, 140 files), where the run refused with twenty
  `target collision` lines and touched nothing, which is the behaviour the refusal is for.
  Now such a file becomes `<newStem>.media-info.txt`; a file already named after the video
  still drops its own name, so nothing else changes.
- **`jf-lint.cmd` now waits when it has to and detaches when it should, and the exit code
  survives.** Starting the exe with `start` keeps the console from sitting there for the life of
  the window, which is what it is for — but applied to every call it also detached the batch
  ones. Measured 2026-08-25:

  | call | before |
  |---|---|
  | `--scan … --out …` **with** a pipe | 2.52 s, output file written |
  | the same **without** a pipe | **0.05 s, output file missing** |
  | a failing scan | **exit code 0**, where the exe gives 1 |

  The first row is the trap: it waited by ACCIDENT. The detached child inherits the pipe, which
  stays open until it exits, so the shell was blocking on the pipe rather than on the process.
  All eight acceptance checks that call the launcher happen to pipe, so the suite went on
  passing — and would have begun reading half-written files the moment one of them stopped.
  The launcher now decides by the arguments: `--scan`, `--out` and `--screenshot` run in the
  foreground and return the program's code, everything else is started detached.
- **The launcher's exit code was already meaningless before that**, on both of its branches, and
  for a different reason: `exit /b %ERRORLEVEL%` sat inside a parenthesised `if` block, and cmd
  expands `%ERRORLEVEL%` when it PARSES the block rather than when it runs the line. Measured
  against a child that always exits 7: **inside a block 0, after a `goto` 7.** Both branches are
  now written the second way.
- **`probe-keyboard` stopped reporting the state of the desktop as a defect in the tool.** It
  needs a real foreground window, and when it loses one mid-run it said so — with `!!`, the
  marker the harness reads as a finding. Measured 2026-08-24 over three consecutive standalone
  runs: "stuck", "the window was not active - nothing measured", and clean, in that order,
  because whether it holds the foreground depends on what else the desktop is doing. Two of the
  three were reports about the desktop printed in the words used for findings, and one of those
  was the single red in an otherwise green suite.
  It now separates three outcomes rather than two, and the marker follows the meaning: `!!` on a
  measured failure and nowhere else, a plain `--` on a step that was never measured. The closing
  line then decides, and the order of its two tests is the whole point — a measured failure
  wins, and only when there is none may the "keys cannot be delivered here" phrase appear, since
  the harness treats that phrase as "skip this probe" and would otherwise file a real finding
  under an outage. That is the same mistake as the one two entries below, one level down.
  One message was also lying outright: `back on row 4 instead of 4`, printed when the row object
  had been rebuilt so the indices matched while the reference did not. It names which of the
  three conditions gave way now. A failure message that contradicts itself sends the reader
  hunting for a bug in the comparison instead of at the thing that failed.
- **Two checks stopped reporting a symptom and throwing the cause away.** Both were found the
  same way — by asking why, on a run with the server down, their logs never mentioned the
  network — and both were hiding the answer rather than lacking one.
  `check-childless` sent the scan's output straight to `Out-Null` and then said
  `the scan wrote no output at all`. The tool had in fact said exactly what was wrong, in six
  lines naming the server and the connect budget; the check discarded them and reported the
  consequence. It keeps the text now and prints it under the failure.
  `check-csharp-layout` was worse, because nothing was discarded: the legacy
  `$scanLayoutScript` has no idea what to do with an empty answer and dies under StrictMode on
  a property access deep inside its own pipeline. What came out was
  `The property 'Properties' cannot be found on this object` — after 274 s of waiting — which
  reads like a defect in the scan. It is caught here rather than in the shared scriptblock,
  which the shipped PowerShell tool also uses and which is not what that file is for, and one
  TCP connect answers the only question a reader actually has.
- **The acceptance harness stopped calling a probe broken for printing the word "failed".** Its
  failure marker was `-match '(?m)^\s*FAILED|CHECK\(S\) FAILED'`, and PowerShell's `-match`
  ignores case — so an ordinary lower-case `failed` at the start of a line was read as the
  shouted marker the probes use deliberately. Any probe that printed such a line was judged
  broken on that alone, at any time, for as long as the harness has existed; it surfaced when a
  new probe printed `  failed    (($code -ne 0) ...` while showing what it had lifted.
  `-cmatch` now, because `FAILED` is a shout and `failed` is a word. `\s*` also became `[ \t]*`:
  `\s` matches newlines, so under `(?m)` the old pattern could start at one line's beginning,
  eat the break, and find the word further down where nothing was at the start of anything.
  Sixteen files print the shouted form on purpose and all of them still match — checked against
  text with `FAILED` at a line start, with `CHECK(S) FAILED`, with the lower-case word, and with
  neither. The probe that exposed it still prints that line, on purpose: revert the marker and
  it goes red again.
- **A failed scan now finishes the sweep like any other.** `FinishScan` returned early when the
  task had faulted, which skipped the buttons, the status line and the "was that the last one?"
  test at the bottom — so the end of a sweep depended on *which* scan happened to finish last.
  If that one had failed, `_running` emptied with nobody noticing: no `AllScansFinished`, so
  anything waiting on it waits forever; no `WriteHistory`, so `_sweepStartedUtc` stayed set, so
  the next single-tab refresh saw a sweep still open and skipped `AllowRetry` — and that tab
  would go on refusing to ask even after the server came back.
  Not reproduced, and that is worth saying plainly rather than dressing up: with the server
  dead the two disk-backed scans (`layout`, `unassigned`) take 5.0 and 5.5 s while every
  failing one gives up on the 5 s connect budget or sooner, so a *successful* scan finishes
  last and the sweep ends correctly. Measured 2026-08-24 with every server scan failing:
  `AllScansFinished` fired after 11.9 s. The defect is in the control flow, not in today's
  timing — the reading of the source that found it also predicted a hang that did not happen,
  and the measurement is what separated the two.
  Checked before the return came out, because it would otherwise have broken a promise made
  three entries below: `WriteHistory` writes only pages whose `HasRun` is set, and that flag is
  set in `Bind` alone, which is on the success path. A tab whose scan failed is therefore still
  not recorded as a zero.
- **An unreachable server no longer keeps the tool busy for a quarter of an hour.** There was
  no connect timeout, so the only bound on reaching a host that never answers was
  `HttpClient.Timeout` — ten minutes, set deliberately for the 30 MB server log. Measured
  2026-08-24 with the server genuinely down: an instance **twelve minutes old still had five
  sockets in `SynSent`**, and the window looked hung with three checks still spinning.
  Two changes, and they fix different halves. `SocketsHttpHandler.ConnectTimeout` bounds the
  attempt — measured, the abort tracks the setting to a tenth of a second, 1 s giving 1.1 and
  4 s giving 4.0. And the client now remembers that the server did not answer, so the first
  check to find out spares the other fourteen from finding out one at a time. A refresh or a
  tab's own button clears that memory: one press is one attempt.
  Five seconds, because that number **is** the startup delay — the user lookup happens before
  the window is shown. Best of three runs each, server down: 8 s put the window up after 9.2,
  5 s after 6.2, and before any of this it was over twenty. Everything quiet after 19 s
  instead of never. The first run after a build came in at 8.2, which is why it is the best of
  three and not one.
  One trap on the way in, and it is the one this changelog described twelve entries ago from
  the other side: `ConnectTimeout` reports as a `TaskCanceledException`, while every caller
  here was written against `HttpRequestException` — `Session.Open` catches that to carry on
  without a user context. With the budget set and the translation missing, the window stopped
  opening at all. The contract is repaired in one place instead of by widening fifteen catch
  clauses, and the message now names the server and the budget rather than saying "the
  operation was canceled".
  The counter-measurement came once the server was back, and a budget is only safe with one:
  three TCP connects to it took **9, 7 and 3 ms**, so five seconds is some five hundred times
  the healthy cost. Until then that number rested on "a connect is milliseconds" — a belief,
  not a figure. `HttpClient` appears in exactly one file and there is no `WebClient`,
  `HttpWebRequest`, `WebRequest`, `TcpClient` or raw socket anywhere (all 0, against 129 hits
  for `class` across 55 files as the control), so the budget and the memory cover every
  outbound call rather than most of them.
- **Reading the window-state file now catches `UnauthorizedAccessException` as well.** `Save()`
  ten lines below already caught both; `Load()` caught only `IOException`, although
  `File.ReadAllText` documents both — a catch written from the exception one happened to SEE
  rather than from the API's contract.
  Prompted by the neighbouring session hitting the same shape from the other end: `File.Move`
  reports a held file as `UnauthorizedAccessException` and **not** as an `IOException`, and the
  two are not related by inheritance, so their narrow catch let a crash through that only a
  test found.
  The rest of the tool was checked rather than assumed. `File.Move`, `File.Replace`,
  `File.Delete` and `Directory.Move` do not appear at all — 0 hits, against 61 for `File.` as
  the control that the search works — and the four other unpaired catches are Console
  operations (`WriteLine`, `ForegroundColor`, `OutputEncoding`) which throw `IOException` when
  no console is attached and do not document the other one. A second catch there would be
  handling for a case that cannot happen.
- **The log comparison exempted the message but not the path read off it, and went red again
  the next day.** A row there is a GROUP of similar log lines shown through one occurrence, so
  when the two implementations pick a different one, everything read off that line differs with
  it. The first attempt classified only `Finding`; measured 2026-08-24, the very next run
  differed on `JellyfinFolder` instead — ps `/JFLint/FileNameTitleDB` against cs
  `/JFLint/DuplicateEpisodeDB`, all 45 other rows identical. The decision is made once per row
  now, before any field is judged, and covers both. `SortKey` and `Group` stay guarded on
  purpose: two occurrences only tie BECAUSE their stamps are equal, so a key that drifts is
  real news.
  Also a correction to what was claimed here yesterday: the `ThenBy` tie-break made the C#
  side deterministic, it did **not** make the two implementations agree. They agreed once, and
  that was luck.
  `acceptance/probe-log-exemption.ps1` is new and exists because the live run cannot prove any
  of this: on a day when both sides happen to pick the same representative, the exemption never
  fires and the check is green for an unrelated reason — measured, `same group, other
  occurrence shown : 0`. It lifts the comparison loop out of the shipping file by text and
  feeds it made-up rows, so there is no second copy to drift. Five cases, and three of them
  must FAIL: same message with a different path, a different pattern, and an exempt row whose
  SortKey moved.
- **`probe-tab-cycle` checked the foreground once and then kept measuring after losing it.**
  Same shape as the one below, different repair: it has no per-step table, so the check moved
  into `Tap`, the single place that sends a key. Measured 2026-08-24 during a full sweep — one
  tab stop instead of five, `right arrow does not move` as a false failure and `back in the
  search box OK after 1 tab(s)` as a false pass, both out of the same silence. It now refuses
  with the same wording as the start-up guard, so the harness reports it as skipped rather than
  red: losing focus to another window is a property of the moment, not a defect.
- **The global search's timing assertion measured the machine rather than the search.** One
  sample per needle, against a 700 ms budget, on a box running the rest of the suite: `*` came
  out at 1020 ms and the empty needle at 868, while the same probe on its own was inside the
  budget — 274 to 390 ms across all seven. Each needle now runs twice and the better time is
  kept, which is the rule for any micro-measurement and costs a few seconds.
- **`probe-keyboard` drew a verdict from steps where the window was no longer active.** The
  foreground check at the top runs ONCE, and activation can be lost while the probe is
  stepping — something else takes focus and from there the keys go elsewhere again. Measured
  2026-08-24: the last two `Ctrl+Shift+Tab` steps recorded `Active=False` and a focus of
  `(none)`, and the probe reported `!! stuck` off exactly those. The column was in its own
  table the whole time and nothing read it.
  A step without activation is now neither a pass nor a failure — it is not a measurement, and
  the number of them is printed so `OK` can never quietly mean "one step out of three". An
  active step that does not move still says `!! stuck`, which was checked in both directions
  against five made-up cases before it was believed.
- **The two probes that send real keystrokes were reporting results they had never measured.**
  `keybd_event` puts a key into the queue of the FOREGROUND window; both probes guarded with
  WPF's `IsActive`, which is only the window's own opinion. Measured 2026-08-24 from an
  automation session: `IsActive` True while `GetForegroundWindow()` returned **0** — no
  foreground window at all, so every key went nowhere. "Nothing moved" then came out as
  `plain Tab keeps the tab OK` and `back in the search box OK after 1 tabs` on one side and
  `Ctrl+Tab !! stuck` and `the arrow does not move` on the other: false passes and false
  failures from the same silence. Both now compare the window handle against the foreground
  one and refuse, because a probe that cannot deliver a key has nothing to say about what a
  key does.
  `run-all.ps1` reports that refusal as **skipped** rather than red. It is lost coverage and
  is named as such, but it is a property of the machine and not a defect, and a red that
  cannot be fixed teaches the reader to ignore red.
- **The app log's row for a repeated message no longer depends on which log file was read
  first.** A row is a group of similar lines and shows one of them, the newest — and when two
  occurrences carry the same timestamp, `First()` returned whichever the reader happened to
  reach first. Measured 2026-08-24: two `No series found for remote id` lines both stamped
  23:29:13.399, and the two implementations showed different ones. `ThenBy` on the message,
  ordinal, so the row shown is a function of the data and not of the enumeration order.
- **Three acceptance probes died instead of reporting, and all three for the same reason: a
  tab that used to have findings now has none.** StrictMode turns `@(…)[0]` on an empty result
  and `$null.Property` into terminating errors, so the probes crashed where they meant to
  measure — `probe-stale-cacheonly` on `.Count` after a `Where-Object` that matched nothing,
  `probe-rowmenu` on a guard that counted ALL rows and then indexed the FILTERED ones, and
  `probe-lost-messages` on reading `.Text` off every non-public TextBlock field including the
  unassigned ones. The stale tab reaching zero real rows is the goal, not a fault, and the
  suite should survive it.
  `probe-rowmenu` also stopped testing what it claims: with no row on the stale tab its
  "Remove is enabled here" case picked nothing, printed a line that read like a result, and
  passed. It now checks a second tab of the same kind (childless), judges the table it prints
  instead of only printing it, and says out loud when a case had no row to try.
  And the probe's own error reporting was the reason none of this was legible: `@($ps.Invoke())[0]`
  threw before the line that prints the runspace's error stream, so the real cause never
  reached the console.
- **The findings history no longer records runs that nobody is looking at.** Every acceptance
  probe that opens a window ran a full sweep and then wrote a row, and several of them run in
  a minute — in a graph over time those would have outnumbered the real starts, which is the
  one thing that file exists to show. Two gates now: a window that may not save its own state
  (the `--screenshot` run) and a run whose entry assembly is not this one. The second is
  structural on purpose. Five of the eleven window probes do not set `MaySaveState`, and
  `probe-tabstrip` deliberately does not because the state file is what it tests, so a flag
  would have had to be remembered by every probe written later. Measured 2026-08-24: the entry
  assembly is `pwsh` under a probe and `jf-lint` under the executable.
  The control that matters is the other direction — the executable still records: 2 runs before
  the change, 3 after. A gate that blocks everything looks exactly like one that works.
- **Home and End go to the top and bottom of the list, in every tab.** They were not handled
  at all, so WPF's default applied: first and last CELL of the current row, with the jump to
  the top and bottom of the table on Ctrl+Home and Ctrl+End. That split is right for a grid one
  edits and wrong for one that is a list — these are read-only, so there is nothing inside a
  row to move along and the keys landed back on the row they started from. The same argument
  the Tab handling next to it already makes.
  The controls in `acceptance/probe-grid-keys.ps1` matter more than the two cases that changed:
  Ctrl+Home, Ctrl+End, Shift+Home and Shift+End have to stay with WPF. A handler that simply
  matched on the key would have swallowed Shift+Home and broken extending a selection, and an
  empty grid would have made End an index of −1.
- **A build that is out of date now stops instead of warning and carrying on.** It said "source
  is newer than this build - run build.cmd" and then continued, and the next thing to happen was
  a `ReflectionTypeLoadException`: the config cache had been compiled against the version that
  was not running. To anyone starting the tool by double-click that read as "it does not start
  any more", with the one useful sentence scrolled off above the crash.
  Which half of the choice is right depends on the OBJECT being judged: where the answer is the
  assembly the checker itself is about to run on, it has to stop, because everything after it is
  a verdict about the wrong build. Warning stays right where only one section of a run is
  affected and the rest still measures something true.
  Forced to fire before it was believed: a source file made newer by hand gives exit code 2 and
  the sentence, and with the timestamp put back the window comes up. Not being ABLE to judge is
  still not the same as being stale — an unreadable source directory does not stop a tool that
  would otherwise run.

- **Two acceptance checks stopped failing because the library got better.** `check-filetitle`
  demanded at least 200 seasons with release names, 50 findings for one series and 10 for
  another; `check-flatten` demanded 10 series and 200 folders in the "Jellyfin read this
  wrong" group. Those were floors under what was measured when they were written, and the
  metadata sweeps of 2026-08-24 healed most of it — a check that goes red for that is a check
  that punishes the goal.
  Verified at the server before a single number was touched, rather than lowering them until
  the red went away: "Trio mit vier Faeusten" now reads Season 1..3 where it read release
  names, and Remington Steele has real episode titles where it had `S01E001`. Both families
  are gone from the must-be-present list instead of getting a threshold they cannot meet; four
  others still carry the control. Rank 0 of the flatten tab went from 14 series / 261 folders
  to 2 / 45 while rank 1 went from 90 / 4,002 to 100 / 4,172 — twelve series moved from the
  first group to the second, which is exactly what fixing the metadata does. Its floor is now
  1, with a note that reaching 0 means the control has to be replaced by a made-up case rather
  than lowered again, because a floor of 0 cannot fail.
- **The two implementation comparisons account for their deliberate differences instead of
  reporting them as defects.** `check-csharp-duplicates` had been red since 2026-08-21, when
  the "not the same cut" distinction went into the C# tool and not into the PowerShell one it
  is compared against — 44 fields of `copy` against `version`. Nobody noticed, because nothing
  read the exit code until there was a harness. Both are counted apart now, by matching the
  known pair rather than by rewriting the strings: a check that normalises its input can no
  longer find what it is looking for, and an accidental wording change would be normalised
  into agreement along with the deliberate one.

### Added
- **`acceptance/probe-keyboard-verdict.ps1`** — the closing verdict of `probe-keyboard`, fed the
  state sets it cannot produce on this machine. `GetForegroundWindow` returns 0 here, so that
  probe aborts at its first check and everything after it is dead code as far as any local run
  is concerned — which is exactly how a rule ships untested and is believed for weeks.
  Five cases, and the second is why the file exists: a failure and an unmeasured check in the
  same run must come out as a **failure**. The fifth is the control that keeps the other four
  honest — a judge hard-wired to print the skip phrase passes cases three and four, one that
  never prints it passes one, two and five, and neither survives the set. Swapping the two
  branches in the shipping file turns 4 of the 5 red, checked before the file was believed.
- **`acceptance/probe-verdict-rules.ps1`** — the three-way verdict below, fed cases that must
  come out red. It is the one change in this suite that can make a real finding disappear:
  widen the condition by one character and every red becomes a skip, on a machine where the
  server is usually reachable and nobody would notice for weeks. The direction that matters,
  "failed *while the server was up*", cannot be exercised by running the suite on the day the
  server is down — which is the day the rule was written — so the condition is made up instead.
  The rules are lifted out of `run-all.ps1` by text rather than copied, because a copy drifts
  and from then on the probe tests itself. Every guard was made to fire before being believed,
  and `run-all.ps1` was restored by checksum after each: dropping the server condition flips
  three cases and trips the "did all four verdicts actually occur?" control; dropping the
  network condition flips the two cases that exist because of the incident above; renaming an
  anchor makes the lift throw rather than quietly test nothing; and putting the failure marker
  back to `-match` turns the probe red through the harness.
  Two of its ten cases are there because the first version of this file was itself the bug it
  now guards. It spelled the two-bang marker out in two case names, was judged as failing on
  that alone, and was then filed as "not measured" by the very rule it tests — a probe must not
  print the word the judge is listening for.
- **`--skip-slow-tabs` opens the window without the four checks that dominate a run.** Measured
  over a full sweep on 2026-08-24: flatten 336 s, localimage 245, stale 171 and childless 159,
  against 347 for every other check together — 911 of 1,258 scan-seconds in four of them. The
  acceptance probes mostly want a window with tabs and rows in it, not those four answers.
  The tabs are still BUILT, and that distinction is the whole design: the probes address tabs
  by index and count them, so a tab that vanished would move every index behind it — which is
  the failure `probe-rowmenu` was repaired from earlier today. Only the checks do not start.
  **A skipped tab is left OUT of the history, not written as a zero.** That falls out of the
  rule already in `WriteHistory` — only tabs that RAN are recorded — but it was measured rather
  than assumed: a `--skip-slow-tabs` run wrote 13 tabs and none of the four, with `Missing` at
  4,217 in the same run as the control that the history was written at all. "Measured, nothing
  found" and "not measured" have to stay apart, or the graph lies.
  Which checks are slow is marked in `TabRegistry`, not in a list beside the switch. The
  PowerShell tool keeps four hand-written lists of tabs, and that is how its seventh ended up
  without an ellipsis, without a scaled context menu and without saved column widths.
- **`acceptance/run-all.ps1` runs every check and probe and says which ones are red.** The
  verdict is the exit code, not a word in the output, and that distinction is why the script
  exists: an ad-hoc collector looking for `PASSED` called twelve healthy probes broken, because
  several of them finish by listing their own `OK` lines and never print the word. A probe that
  prints `FAILED` and still exits 0 is reported separately — that is a fault in its own
  reporting and worth seeing rather than folded into one verdict.
  It also rebuilds the config cache first. A build makes the cache stale (`CacheIsFresh`
  compares against the tool as well as the `.csx`), and a stale cache sends `Session.Open`
  into Roslyn inside a pwsh that has already loaded `Microsoft.CodeAnalysis` 5.0.0.0 against
  the 5.6.0.0 the tool wants — measured, both are loaded before the first `Add-Type`, so no
  resolve handler could help and only another process can compile it. `assert-fresh-build.ps1`
  says the same and tells the reader to do it by hand, which is right for one probe and wrong
  for a harness meant to be run straight after a build.
  `Start-Process -Wait` rather than `& exe` for that step: jf-lint is a WinExe and PowerShell
  does not wait for a GUI-subsystem process. The call returns at once — its console output
  still arrives, which is what makes it look finished — and the freshness check then read the
  cache before it was written, and threw every time while the file appeared a moment later.
- **Every start writes down how many findings each tab held, into `jf-lint-history.db`.** One
  row per tab, plus one per group where a tab has several, so the numbers can be drawn over
  time. SQLite rather than a file of lines because the point is a graph, and a graph wants
  "this tab, this group, this server, ordered by time" without the reader parsing anything —
  any tool opens it and this one never has to grow a viewer.
  The run carries the server's URL **and** its own id, so one file can hold several servers.
  The id is the better key: a URL changes when a port or a hostname does, the id does not.
  Two decisions are load-bearing rather than incidental. **Only tabs that actually ran are
  written** — a tab behind a button nobody pressed has no number, and a 0 for it would be
  indistinguishable from a real zero; the difference between "measured, nothing found" and
  "not measured" survives as a missing row. And **an empty group is written as a zero**: the
  group list comes from all rows including the placeholders that exist to keep an empty
  group's header, so a series falling from 143 to 0 stays visible instead of vanishing.
  Grouped by RANK, not by heading — the rank is stable, the heading follows the interface
  language. That is also why the missing-episode tab gets a total and no sub-categories: it
  groups by series, and hundreds of series would be a different feature.
  A run is one SWEEP, not one window. The start and the Refresh button go through the same
  code, so both write a row — a refresh after fixing something is exactly the moment worth
  plotting. A single tab's own button writes one too, marked `is_full = 0`: it is a real
  measurement of that tab, but a chart drawing several tabs together wants `WHERE is_full = 1`
  so a one-tab run does not read as "everything else went quiet". Keeping both and letting the
  reader choose beats deciding for them.
  `started_utc` is TEXT because **SQLite has no date type** — measured: a column declared
  `DATETIME` reports `typeof() = text` for an ISO string and `integer` for a number, since the
  declared type is an affinity hint and converts nothing. ISO 8601 in UTC sorts chronologically
  as plain text, and `date()`, `strftime()`, `julianday()` and `datetime(x, '-7 days')` all read
  it directly.
  Failure is logged and swallowed — the history is a by-product, and a locked file must not
  stop the window from showing what it found.

- **A tab for entries whose folder year does not fit.** A wrong match usually keeps a plausible
  NAME — that is why it matched — so the name-vs-folder tab never sees it. The year does:
  `His.and.Hers.2026.S01…` matched to a series that ran 1970–1972 is 53 years out, and no amount
  of title similarity explains that. It found, besides that one, *Cowboy Bebop* (the 2021
  live-action folder on the 1998 anime), *Ghost in the Shell*, *Die Mumie*, *He-Man*, *Futurama*
  and *Wunder* sitting on *Hachiko*.
  Compared against the whole RUN of a series rather than its first year, and that is what makes
  it usable: a season folder normally carries the season's year, so `Babylon.S05.1998` against a
  run of 1993–1998 is not an error. Measured, the range check drops 71 raw hits to 55 and
  removes almost only false ones. The threshold is four years, also measured — at two the list
  fills with production-versus-release differences, which are not findings.
  One query and some arithmetic, 0.1 s, no per-item calls.
  The limit is stated in the tab rather than hidden: a German release later than the original
  run looks exactly like a wrong match, because both are "the folder is later than the show".

- **`Rename-LocalPosters.ps1`** — puts an underscore in FRONT of every local poster the new tab
  lists, so Jellyfin stops preferring it. The underscore goes in front rather than at the end
  because the library already uses `_c`, `_l` and `_r` for centre, left and right views of a
  cover; a suffix would collide with a scheme that means something.
  It works for a reason read out of `LocalImageProvider.cs` rather than tried out: there are
  exactly two ways a local image is found — a file named like the video, and one of `poster`,
  `folder`, `cover`, `default`, `movie`/`show` — and an arbitrary image in the folder is not
  picked up at all. A leading underscore defeats both.
  Same shape as `Flatten-EpisodeFolders.ps1`, deliberately: dry run by default, `-Apply` to act,
  a journal written **before** the first rename, `-Undo` to put everything back. Nothing is
  deleted, and the whole plan is validated first — a missing source or an existing target name
  aborts the run rather than leaving it half done, because a journal that describes a state
  never reached is worse than no journal. It never contacts the server; the refresh afterwards
  is a separate, deliberate step, and the journal carries the item ids for it.

- **A tab for where each poster comes from.** Jellyfin prefers a local image over one it
  fetched, and it finds a local image by NAME — `cover.jpg`, `poster.jpg`, `folder.jpg`, or a
  file called like the video. Scene releases ship exactly such a file: a thumbnail of about
  90×140 next to the video, named after the release. So the release's screenshot silently wins
  over the 2000×3000 poster the provider would have supplied. Nothing is logged, nothing is
  broken, and the only symptom is a library that looks bad. Measured here: 538 entries, 143 of
  them under 200 px wide.
  It does not guess at file names. It asks the server which file each image actually came from
  and compares that against the metadata folder — which is read from `/System/Info` rather than
  assumed, because hard-coding `/var/lib/jellyfin` would have made the answer wrong on any
  other installation. One request per entry, about 12 ms, so 3,932 movies and series take 5 s
  in parallel; the 30,000 episodes are deliberately not asked, since an episode thumbnail from
  the media folder is normal.
  Three groups, and the third is the one that was not in the plan: **no poster at all**. That is
  what renaming the local file leaves behind — Jellyfin does not fall back to the provider on
  its own, so the entry simply has none until something refreshes it. It went from 57 to 272
  within an hour of a batch rename, and a tab showing only the remaining local files would have
  hidden the larger half of its own subject.
  Cross-checked against an independent PowerShell measurement of the same question: 145 + 178 +
  272, the same numbers down the line.
  A fourth group came later and is now the biggest: **the poster is landscape**. 107 entries
  carry a primary image between 2.37:1 and 2.41:1 — cinema scope, so a film frame or a backdrop
  that ended up in the poster slot, and the tile is the wrong shape everywhere it appears. The
  threshold sits just over square only because there is nothing in between: 3,795 portrait, 107
  in scope, and **not one square-ish**. That gap is the finding; where exactly the line falls
  does not matter.
  These survive every gentle treatment, which is the same measured rule from the other side:
  they HAVE an image, so `replaceAllImages=false` will not touch them and only `true` reaches
  them. Of the 107 just nine had an id an active fetcher can use; four of those nine now have a
  real poster, and the other five failed for a reason already documented — an IMDb id alone,
  which none of this library's fetchers can look up.
  The check holds only because this scan asks about movies and series, and that is now written
  at the constant rather than left to be rediscovered: **every one of the 107 is a film, not one
  a series**, and an episode's image is a 16:9 still by design — so the same rule one level down
  would report thirty thousand of them as findings.

### Changed
- **The path columns are right-aligned, because the cut is on the left.** `Fit` keeps the
  longest *suffix* that fits, which is a whole number of characters and therefore almost never
  exactly the width of the cell. Left-aligned, that leftover lands on the **right** — against
  the end of the path, the one part the column exists to show — so dragging a column edge made
  the text crawl right and snap back each time another character earned its place.
  Measured on rendered pixels across 21 widths from 380 to 420, as the distance from the last
  inked column to the cell's right edge: left-aligned **0 to 6 px, a different value at almost
  every step**; right-aligned **0.0 px at every one of the 21**. The leftover does not go away,
  it moves to the far side of the ellipsis where there is nothing to read.
  A value short enough to fit whole now also sits against the right edge. That is the consistent
  choice rather than a side effect: every row then ends in the same place, which is the only
  place worth comparing them at, and at about 160 characters a path that fits entirely is the
  rare case rather than the one to design for.
  Reported by the user, who read the cause off the symptom and proposed exactly this: if the
  trimming happens on the left, the content belongs on the right.
- **The acceptance suite has three verdicts instead of two, because "red" was being used for
  two different things.** Measured 2026-08-24 with the machine hosting Jellyfin down: **16 of
  37 red, 0 skipped** — and every one of the 16 was a consequence of the dead server, reported
  in exactly the words the suite uses for sixteen real defects. A red that means "could not
  measure" is worse than no run at all, because it reads as coverage; it cost a full round of
  guessing before the cause was found.
  The suite now asks once, before anything runs, whether the server answers, and reports a
  failure as **not measured** when three things hold together: the probe failed, the server was
  down, and the probe's own output shows it *tried to reach the network*.
  The third condition is not belt-and-braces, it is the whole safety of the rule, and it was
  learned by watching the first version hide something on its very first full run. Without it
  the rule read "any failure is forgiven while the server is down" — and it duly swallowed
  `probe-verdict-rules`, which touches no network at all and had failed for a reason entirely
  of its own. A false red is visible and gets investigated; a false skip is neither. The
  argument that this could not happen, because only failures are reclassified and the condition
  is false for every probe with the server up, was true and beside the point.
  So the evidence list is allowed to be incomplete, and that is the argument for having it as
  the *second* condition rather than the only one: a missing wording produces a red that should
  have been a skip — wrong in the safe direction. It is also what turned the question from
  "which wording do I add?" into "why does this log never mention the network?", which is the
  sharper one and which found the two checks fixed above. Neither needed a symptom phrase in
  the list; both were throwing their own explanation away.
  Final run with the machine still down: **22 green, 0 red, 16 not measured, of 38**, in 12.6
  minutes — against 16 red and 0 skipped for the same suite on the same dead server before any
  of this. Nothing was forgiven that had not proved it went looking.
  The evidence-only version, with no up-front check at all, was tried first and does not carry:
  only **8 of those 16** logs held
  jf-lint's own marker, because the `check-csharp-*` scripts reach Jellyfin through
  `Invoke-RestMethod` and fail in the socket layer's wording instead. Matching that would be a
  list of foreign strings to maintain; one connect attempt is not. The address comes out of the
  config the tool itself compiles, and it was checked against the tool rather than trusted — the
  URL parsed there is the same one jf-lint printed in its own "could not reach" line.
  Exit codes follow the three: `0` all good, `1` something is red, `2` nothing is red but part
  of the suite did not run. Without the third, the change above would have turned a dead-server
  run into a clean `0`, which is the opposite of what happened.
- **Every probe is timed, and the three slowest are always printed.** The suite takes about six
  minutes with the server up and about thirteen with it down — the connect budget is paid again
  in each of the 37 processes, and `Session.Open` alone was 5.06 s of that. Without a number per
  probe the only way to find the slow one is to sit and watch it.
  The harness pins itself to the invariant culture while it is at it. Its numbers leave the
  process — they get read, pasted and compared against last week — and on this machine `{0:N1}`
  was writing `0,9`, which comes back in as nine hundred.
- **The scroll bars moved into `JfLint/Ui/ScrollBars.xaml`, and the thumb is 3 px in a 10 px
  lane against the stock 13.** The numbers in the first version of this entry — "6 px to 4 in
  a 10 px lane" — were wrong twice over: the lane's `Width` setter had never been changed, so
  it was 8 px in a 14 px lane, and the figure had been written down from intent rather than
  read out of the file. Measured since, in the real window: `ScrollBar 10.00`, `Rect 3.00`.
  A `Rectangle` rather than a `Border`, which is what fixed "rounded on top, square at the
  bottom" — same shape, different rendering path.
  The two bars are the same thickness — 3.00 both ways, measured on the one tab that shows both
  at once. What differs is length: 3.00 × 21.00 vertical against 3.00 × 1213.18 horizontal, and
  a 1:7 stub next to a 1:404 stripe reads as thinner than a ruler says it is. Two numbers that
  had been written into the file before this were wrong, and both for reasons worth keeping:
  the "thumb paints 11 px" came from an ink threshold that counts DARK pixels while the fill is
  a lighter `#A0A0A0`, so it could only ever have caught the fringe; and "MinHeight does
  nothing" came from a tree walk for "the first Thumb" on a tab that carries 117 of them,
  because every column header has resize grippers. It does something — with 965 rows the thumb
  sits exactly on its 28 px floor.
  The move is what makes the look checkable: while they sat in
  `MainWindow.xaml` the only way to see a change was to start the whole tool against Jellyfin,
  and on a day the server is unreachable that gives an empty grid, no scroll bar and a picture
  that says nothing — which is exactly what the first comparison produced, three renders of
  which the third showed nothing at all and looked like a result. A dictionary can be merged
  into a throwaway window with made-up rows, and it is the SAME dictionary rather than a copy
  that drifts. `tmp/render-scrollbar.ps1` does that in about a second.
  Spelled out as an explicit `ResourceDictionary` inside `Window.Resources`, which a merged
  dictionary requires: `Window.Resources` already IS a dictionary, so an explicit one beside
  other entries is an unkeyed item and the build says so.
- **The scroll bars are the thin modern kind: no stepper arrows, a rounded thumb, a track that
  only shows under the pointer.** Templated in `Window.Resources` rather than switching the
  window to `ThemeMode="System"`, and that was not a preference — both were built and rendered
  and the pictures decided it. The Fluent theme gives the same bars for one attribute and
  restyles everything else with them: the toolbar came out white on white and the grid rows
  were unreadable, because Fluent's foreground colours meet the backgrounds this file sets.
  That is a repair job on 859 lines of styling, not a scroll bar.
  The thumb carries a `MinHeight` of 28. Without it the missing-episodes tab, at 4,217 rows,
  drew a thumb a few pixels tall — honest about the proportion and impossible to grab. The
  stock template has such a minimum and `OverridesDefaultStyle` drops it; the first render is
  what showed it.
  The page buttons are still in the template, invisible. They are what makes a click on the
  empty track page up and down, and leaving them out breaks that with nothing looking wrong.
- **The whole acceptance suite speaks English now — output, comments and identifiers.**
  Fourteen more scripts after the first two, and the identifiers went with the prose:
  `$laut`/`$leise`, `Summe`, `GruppenVorher`/`ZeilenNachher`, `$mitOpfern`, `$nurCache`,
  `$platzhalter`, `$vorher`/`$nachher`, `$zelle`/`$rahmen`/`$stapel`, `Breite`, `Zaehler`.
  What stays German is what IS German: the media paths and titles the probes assert against
  (`Die.Koenigin.der.tausend.Jahre`, `Parker.Lewis.Der.coole.von.der.Schule`), the quoted
  episode title in a comment, and the stop-word list in `MismatchScan.cs` — that one is the
  scan's working material, not prose.
  The claim in the previous entry that those two were "the last" was wrong and had not been
  measured: 172 German lines across 21 versioned files. Three separate scans were needed to
  see it, and each of the first two missed something the next one caught — a word list misses
  `Rueckfaelle` and `Konsolenzeile` if they are not in it, and **no** word-boundary list can
  see `GruppenVorher`, because `\bGruppen\b` does not match inside CamelCase. The identifiers
  had to be extracted and matched as substrings, which is exactly what the rule says to do and
  what got skipped the first time.
  Every replacement was applied by pair with a hit count, so a pattern that matched nothing was
  loud rather than silent — which is how two multi-line patterns were caught using CRLF against
  files that are pure LF, and how a single-pair array turned out to have been unrolled into two
  strings (`$pair[0]` was then the first *character*, and the replacement was a no-op).
- **`check-ghosts.ps1` and `check-flatten.ps1` speak English, like everything else here.** They
  were the first two to be done, and the identifiers went with it — `Sekunden`,
  `Zeilen`, `Summe`, `$laut`/`$leise`, `Serien`/`Ordner`, `$serienJeRang`. A translation is
  worth nothing if the numbers move, so both were run before and after and compared: flatten
  102/102 rows, 0 and 0 exclusive, 2 series / 45 folders against 100 / 4,172; ghosts 47,820
  walked, 47,820 live, 0 ghosts, control at 100 %. Only the labels changed.
  Checked the way that rule says to, because the obvious ways do not work: a substring search
  finds `der` inside *folder*, and an umlaut search misses `Zeilen` and `Ordner` entirely. So a
  word-boundary list of umlaut-free German words, a separate scan for `[äöüßÄÖÜ]`, and the
  identifiers listed on their own — with a German test string as the positive control, since a
  scan that matches nothing looks exactly like a clean file.
  `git diff --ignore-all-space` reports the same 44 lines as `git diff`, so no line ending was
  rewritten on the way. And nothing imports either file (0 references, against 5 for
  `assert-fresh-build` as the control), so running the two of them is the whole verification.
  Number formatting is untouched: `24,3 s` still follows the machine's locale. That is display
  rather than data, and the rule about invariant formats is about what gets stored or passed on.
- **A path column too narrow for its value now loses its START, not its end.** Every row of one
  library begins with the same hundred characters — mount point, share, disk — and what tells the
  rows apart sits behind all of it, so trimming the end cut away the only part worth reading.
  WPF offers no other direction, so the cells are a `HeadTrimText` that shortens the text itself
  against the width it was given, and follows a dragged column edge.
  `FlowDirection="RightToLeft"` is the usual answer and was rendered and rejected first: it moves
  the ellipsis to the left but still shows the BEGINNING, and it drags the leading slash to the
  far end, so the cell read `_jellyfin.example/library-mnt/nas-e…/`. A path is mostly
  punctuation, which is exactly what bidirectional reordering rearranges.
  Two details are load-bearing rather than decorative. `TextTrimming` stays switched ON: a
  TextBlock without it asks for the width of its whole text and is arranged at the size it wants
  rather than the size it got, so the width fed back in would have been the width of the TEXT —
  the fitting would have measured against its own output. And it is a subclass of
  `DataGridTextColumn` rather than a template column, because the saved column widths are
  restored by walking `OfType<DataGridTextColumn>()` and reading each column's `Binding`; a
  template column has neither, and the path columns, and only those, would have quietly stopped
  remembering their width.
  The controls in `acceptance/probe-head-trim.ps1` are the point: a value that FITS has to come
  through untouched (a cell that trims unconditionally passes every "is there an ellipsis in
  front" check there is), the result has to be a genuine suffix of the whole, and it is measured
  a second time, independently, to show it really fits. Then the same element is made wider,
  narrower again, and given a new value at an unchanged width — that last one is what a recycled
  row container does, and it is the case a one-shot implementation gets wrong.
- **"Remove from Jellyfin (files are kept)" works on every tab that has entries behind it,
  not on two.** Only two scans fill the list of entries a row stands for, and the button asked
  for nothing else — so on "one folder per episode", "name ≠ folder", "no provider id" and the
  rest it was permanently grey. A row without a list of its own now hands over a SEED instead:
  no id, just its path, resolved against the database when the button is pressed into whatever
  actually sits under it. For Queen Millennia that was 85 entries — one series, 42 seasons, 42
  episodes — which is the set a rescan rebuilds cleanly. The confirmation still lists every
  resolved entry before anything happens, and the route still cannot touch a file.
  Two tabs stay out. A missing episode has no path because it has no file, so there is nothing
  to remove; that falls out of the rule rather than being listed. The unassigned-folders tab is
  named explicitly, being the one whose path is a library ROOT rather than an entry's — asking
  a path route about it could hand back the library itself.
  The gate was nearly "a path AND an item id", which reads tidier and was measured to be wrong:
  the flatten scan fills an id on the fourteen series Jellyfin mis-resolved and on none of the
  ninety it merely made a mess of, so the button would have stayed off for ninety of a hundred
  and four rows — the same blind spot one layer down.
  The seed deliberately carries no Windows path. `BackOnDisk` refuses a removal whose path is
  back on disk, which is right for the tab whose finding IS "the path is gone" and would have
  blocked every removal everywhere else, where the path being there is the normal case.
  This overrides a rule the code states in `ChildlessFolderScan`: "a row that cannot be fixed by
  deleting must not offer to delete". That reasoning holds — deleting an entry does not flatten
  a folder, and the next scan brings the same structure back — but after the disk is fixed,
  removing the stale entries and letting them rebuild is the repair, and the tool refused to do
  it. Asked for and confirmed by the user.

## [1.6.0] - 2026-08-23

### Added
- **`CA1305` is an error now — a number or date formatted without an `IFormatProvider` fails
  the build.** Raised by the plugin side, which measured it: a bare `:` in a .NET format
  string is not a colon, it is the current culture's time separator, and 21 installed cultures
  put a `.` there. On this machine the culture is `de-DE`, which happens to use `:` as well —
  so the fault would never show locally and no test would catch it. The number half is the
  same trap from the other end: written with a decimal comma, read back invariant, and the
  value is off by a factor of ten with no error anywhere.
  The audit found **nothing to fix**. The state files were checked as artefacts rather than by
  reading code — `"Zoom": 1.4`, `359.9961904761906`, `"Added": "2026-07-24"`, zero decimal
  commas, zero dotted times — and the one hand-formatted persisted number, the column widths,
  already passes `InvariantCulture` on both the write and the read. All three date and time
  format strings already carry it too. A run under `da-DK` reproduced the failure
  (`14.05.07`) and showed the shapes the tool uses are immune.
  Then the analyzer was asked the same question rather than trusted to agree: a rebuild with
  the globalization category on reports 20 diagnostics and **zero `CA1305`**, which is the
  positive control for the instrument as much as the answer. Enabling the rule therefore costs
  nothing today and guards from here on. It was verified to fire before it was believed — a
  deliberate `value.ToString("F1")` failed the build with `CA1305`.
- **`CA1307` and `CA1308` are errors too, and the ten places are fixed.** They were left off
  at first — string comparison rather than numbers, and eight of them sit in the matching
  logic that took longest to get right. On the user's decision they went on anyway, and the
  work was done as a behaviour-preserving refactor measured rather than argued.
  **The measurement earned its keep immediately.** `Tokenize` and `Squish` in `MismatchScan`
  strip everything outside a character class — and the class was `[^a-z0-9]`. Flipping the
  normalisation to upper case while leaving those two regexes alone would have deleted every
  letter: empty tokens, an empty tab, and a build that says nothing is wrong. Two more
  counterparts had to move with it, the umlaut replacements and the `StopWords` comparer.
  **The sharp s needed two lines, not one**, and the reason is that it does not fold at all:
  `ß` upper-cases to `ß` and capital `ẞ` upper-cases to `ẞ`, so one replacement catches one
  spelling and the other survives to be stripped as a non-letter. The old lower-casing hid
  that, because `ToLowerInvariant` *does* map `ẞ` to `ß`. Measured before the second line went
  in: `Straße` gave `STRASSE` while `STRAẞE` gave `STRAE` — two spellings of one word that no
  longer matched. Nothing in the library uses `ẞ` today, so no comparison of results would
  have caught it; it was found by feeding both spellings through the chain on purpose.
  The same exercise found the rule paying for itself in the code it was resisted for: the
  Turkish dotted `İ` was **lost** under the old lower-casing — `ToLowerInvariant` does not map
  it to `i`, so it fell out as a non-letter and `İstanbul` normalised to `stanbul`. Upper-cased
  it survives, and `İstanbul` now matches `Istanbul`. That is exactly what CA1308 exists for.
  In `SubtitleScan` the five calls were **removed** rather than flipped: the containers behind
  them are already `OrdinalIgnoreCase`, so the normalisation was redundant. Measured: all 285
  neutral cultures return their two- and three-letter codes lower-case already, so neither the
  keys nor the values change. The one visible consequence is that a language mismatch now
  quotes the file's own spelling instead of a lower-cased one.
  Proof rather than assertion: `duplicates`, `mismatch` and `filetitle` were written out
  before and after and are **byte-identical** — 967, 72 and 806 rows at the same file size —
  and `check-csharp-duplicates.ps1`, which compares the C# result against the untouched
  PowerShell implementation, still reports 967 against 967.
- **The acceptance checks assert that data reached them, not just that their verdict works.**
  Also from the plugin side, and it is the sharper half of the same lesson: a control on the
  *predicate* proves the judgement functions; it says nothing about whether anything was put
  in front of it. Their suite passed a check that saw one row instead of 99,029 because an
  `@(…)` had wrapped the result twice, and "none of these rows contains a `%`" was trivially
  true. `check-flatten.ps1` compares two stages and would have called two empty stages equal;
  it now refuses before judging. `probe-series-search-term.ps1` would have walked through an
  empty case list and printed PASSED; it now counts the cases first.
- **`assert-fresh-build.ps1` also refuses a stale config cache.** It already guarded the one
  build artefact that fails silently; this is the other one, which fails loudly but in the
  wrong place. `Session.Open` compiles the config into `jf-lint-config.cache.dll`, and if that
  cache is older than the dll it recompiles with Roslyn — inside a PowerShell process that has
  already loaded a different `Microsoft.CodeAnalysis`. The runspace then dies with "the
  located assembly's manifest definition does not match the assembly reference", naming
  neither the config nor the cache.
  Measured: after a rebuild the cache was 12:22 against a 12:36 dll and every session-opening
  probe broke; running the exe once, which compiles in its own process, fixed all of them.
  That also corrects what was written here before — the probes do not fail *because* they open
  a session, they fail with a cache older than the build. The guard was made to fire and then
  to stay quiet, both measured.
- **A tab for folders the library shows with nothing playable below them.** A release folder
  whose video was deleted does not disappear: whatever is still lying in it keeps it a folder
  on disk, so Jellyfin keeps an entry that holds nothing. Measured against the disk before the
  check existed: 96 of them, 95 holding only a `checksum.blake2s` of a few hundred bytes and
  one a 9.7 GB release that was never extracted. Both are worth seeing and one question finds
  both, which is why it asks about content rather than about files.
  The condition is **nothing below it but folders**, and that is not the same as "no
  children" - `Transformers.2007…` still holds a `Tonspur` subfolder, so counting children
  clears it while the folder shows nothing all the same. Counting children says 95, counting
  what is playable says 96, and 96 is what the disk said. It also needs no list of media
  types: if everything underneath is a folder, there is nothing to play.
  Only folders directly under a library are listed, which is a correctness decision rather
  than a performance one - there are 4,543 folder items server-wide and the deeper ones are
  resolution folders, per-episode releases and `Subs` directories, none of which hold library
  items by design. `Fields=ChildCount` cannot be used: the server returns it for 0 of those
  4,543, so a filter on it passes everything, the same trap the season check already carries.
  No plugin route in front of it yet, and deliberately not a `PluginRoute.Fetch` on a route
  that does not exist - that records a stage-3 fallback and would raise the warning banner on
  every run, claiming the plugin was broken. No row offers to delete anything either: the fix
  is on the disk, and removing the library entry only brings it back on the next scan.
  Its check drives `jf-lint.exe --scan/--out` instead of loading the assembly into a runspace
  the way its neighbours do. `[JfLint.Session]::Open` compiles the config with Roslyn and
  PowerShell 7.6 has already loaded a `Microsoft.CodeAnalysis` of its own, so the load dies
  with "the located assembly's manifest definition does not match the assembly reference".
  That is not specific to this check - the same three lines fail for every acceptance script
  that opens a session - but a check that cannot run is worth nothing.
  Writing the rows out is what turned up the `--out` fault fixed below.
- **A findings row can carry the item it is about**, so "open in Jellyfin" and "copy the URL"
  work on the title tab, which had no id at all. Deliberately its own field rather than the
  `Victims` list the other tabs use for this: that list is what the removal acts on, so
  borrowing it would have put a naming finding one click from being deleted.
- **A regex switch inside the search box.** The `.*` chip left of the cross turns the whole
  box into one pattern - no splitting on spaces, no wildcard translation - and the input
  turns monospaced, because `^Star.*(2019|2020)` in a proportional face is a row of shapes
  rather than brackets one can count. The choice is remembered in
  `Jellyfin-Lint-WpfState.json` beside the zoom and the tab strip. Two things were measured
  rather than assumed: `RegexOptions.NonBacktracking` refuses lookaround and backreferences
  **when the Regex is built**, so those fall back to the ordinary engine with a 250 ms limit;
  and a half-typed `(Star|Trek` gets a red border and the reason in the status line instead
  of being run, because with the 200 ms debounce every header would otherwise read
  `(0/9683)` a fifth of a second after the opening bracket - which looks like an answer.
- **`EverythingPrefix` in the config.** Text put in front of every Everything search;
  Everything reads it as part of the query, so a named filter or a macro goes there. The
  PowerShell tool always sent `frfo:`, which is one machine's filter under one machine's
  name - so it is a setting here and the default is to send the term alone.
- **A "Restart server" button, and it shows who is on first.** A removal takes the entries out
  of the database but Jellyfin keeps serving them from memory - measured: the plugin's
  database route answered empty for all three folders while the list query still returned 58
  entries, and the very same ids, asked one at a time, came back empty. No endpoint clears
  that: 363 routes on 10.11.11 and not one touches a cache. A restart does. The dialog lists
  every session with what it is playing, because restarting a server somebody is watching is
  the one mistake this button can make - and a session is not a person: measured, five
  sessions of which one was playing and three had last been heard from days earlier.
- **A removal now checks the database afterwards and says so.** "The database no longer holds
  them - the list may still show them until the server restarts" is the difference between a
  removal that worked and one that failed, and the rebuilt tab cannot tell them apart.
- **The restart button carries the number of people watching**, as `Restart server (1)`,
  refreshed every 30 seconds and left off entirely at zero - a "(0)" would be a number to
  read on every glance and the only state worth noticing is the other one. Quiet when the
  server cannot be reached, which it is for a while after this very button has been pressed.
- **A session line says how far it has got**, as `00:41:10 / 00:42:58`, with `(paused)` where
  that applies. An episode is named the way a person names it - `SEAL Team S07E08: Mission:
  Rache` - because its own title alone places nothing. Both times can be missing on a session
  that has only just started, and then the line carries none rather than an invented zero.
- **A tab for entries whose title is their file name.** 874 of 44,288 here - the release
  name, shown to everyone who opens the library. Grouped by whether Jellyfin identified the
  entry at all, because the two want different repairs: without a provider id the MATCH
  failed, with one only the name is wrong (83 of them). The 261 **Season** rows are a
  structural finding rather than a cosmetic one - a season named after an episode's release
  folder means one season per episode folder.
  - **Counting dots does not work**, which is why the rule counts dot-separated pieces of
    two characters or more. An acronym title has single letters between its dots: measured,
    "more than three dots" catches 37 real titles - `S.W.A.T.` three times over,
    `C.R.E.A.M.`, `Codename U.N.C.L.E.` - and misses 66 file-name titles with fewer dots.
  - **It is not the "no provider id" check with more item types**, and that was measured
    before it was rejected: extending that one to seasons and episodes adds 2,083 rows of
    which 1,464 are perfectly fine (`Season 1`, `Ein mörderisches Spiel`). An episode
    without an id of its own is the normal case, not a finding.
  - Behind a button like the other two expensive checks: it has to fetch every episode in
    the library, 38.7 MB and 15 s with `EnableImages=false` (68.8 MB and 26 s without).
    A server-side pre-filter was tried - `searchTerm="."` cuts that to 1.7 MB and 1.4 s but
    misses 64 findings, every one of them a title with no dot in it, so it was not taken.
- **"Clear cached folders", offered after a library scan.** A scan removes rows through
  Jellyfin's own path, which leaves them in its in-memory folder tree - so the tool can go on
  listing entries the database no longer has, and until now the only cure was the restart
  button. `POST /JFLint/ForgetCachedChildren` (plugin 11.9.0.0) is the small instrument for
  it; measured on the other side against a real scan, 70 stranded rows cleared and the live
  count unmoved. The offer appears on the edge from "scanning" to "idle", never while one
  runs, and **never by itself**: it changes the server, and it stays until it is used rather
  than vanishing with the next poll five seconds later.
- **A gone-from-disk row says when the database has already forgotten it.** The label reads
  "ALREADY REMOVED: the database no longer holds this, the server is answering from memory.
  A restart clears it." Measured: after a removal the plugin's database route answers `[]`
  for the folder while `/Items` without a user context still lists the entry - a query with
  no user is answered from Jellyfin's in-memory folder tree
  (`Folder.QueryRecursive` takes the `GetRecursiveChildren` branch when `query.User is
  null`), and that tree keeps the entry until a restart. **The row stays**: filtering it
  would take a false alarm away and the fault with it, leaving the tool knowing the server
  contradicts itself and saying nothing. One call per row, and nothing is claimed at all
  without the plugin - not knowing looks the same as knowing it is fine otherwise.
- **One search over every findings tab, above the tab strip.** Type once and all of them
  filter; each header then reads `Subtitles (3/2936)` — matches out of the total, because a
  bare `(3)` cannot be told apart from a tab that simply has three findings. The two log tabs
  are deliberately out of it and keep boxes of their own: a needle meant for a series name
  has no business hiding log lines. The per-tab boxes are otherwise gone, so there is one
  place to type and one answer.
  **Built around a measurement.** Filtering every tab eagerly cost **677 ms** across the
  thirteen, which is three seconds for a five-letter word — and the cost turned out not to
  scale with rows (60 rows took 59 ms, 261 rows took 87, empty tabs 0.3) but to sit in
  rebuilding the grouped view. So counting and rebuilding are separated: every tab is
  counted, only the tab in front is rebuilt, the rest catch up when selected, and the whole
  thing is debounced by 200 ms. Measured after: 379–482 ms per pass including the debounce,
  and each header's count equals what its grid shows.
  The filter also stopped doing reflection per cell. A `PropertyInfo` is resolved once per
  grid and kept, with the row type remembered beside it so a different shape resolves its own
  rather than silently matching nothing.
- **The search takes several terms and wildcards.** The box is split on whitespace and **every
  term has to be found** — `star trek` finds the rows mentioning both, in whichever column
  each of them sits — and a term holding `*` or `?` becomes a pattern, so `ger*an` finds
  "German" and `S0?E01` finds `S01E01` as well as `S09E01`. A term without a wildcard stays a
  plain substring, so the ordinary case pays nothing for the feature.
  **It came out faster, not slower**: 244–360 ms per pass against 379–482 before. The
  wildcards cost something and the comparison moving from `CurrentCultureIgnoreCase` to
  `OrdinalIgnoreCase` more than paid for them — culture-aware matching was the expensive part
  all along.
  Two details that are not decoration: the pattern is built by escaping the whole term and
  putting only `*` and `?` back, because a release folder is full of dots and treating those
  as "any character" would quietly widen every search; and it runs `NonBacktracking`, so
  something like `*a*a*a*` cannot take exponential time on a long name and look like a freeze.
- **A crash report, because the tool once died without leaving one.** The window vanished
  during a Ctrl+MouseWheel zoom and there was nothing to look at afterwards: no .NET Runtime
  event, no Application Error event, and the tool's own log lives in memory and in a tab that
  goes with it. All Windows had for it was a `RADAR_PRE_LEAK_64` record — a memory notice, not
  a fault — so the cause could not be established at all.
  `jf-lint-crash.log` now gets the exception, its stack, the memory at that moment and the
  last forty log lines. Neither handler swallows anything: a tool that carries on after an
  unhandled exception is a tool whose next answer cannot be trusted.
  `--crashtest` throws on purpose so the report can be verified rather than hoped for — and
  it earned its keep immediately. The first version of that test used
  `Dispatcher.InvokeAsync`, which captures the exception into the operation it returns exactly
  as a `Task` does; nothing became unhandled, no report was written, and the process sat there
  for five minutes proving nothing. A `DispatcherTimer` tick is a plain dispatcher callback
  with nobody holding the result, which is what a mouse-wheel handler is.
- **The C# tool has a version number, and it is `1.5.0`** — the PowerShell tool's, continued
  rather than restarted, because it is the same tool in the same repository with the same
  changelog. Written once, in `JfLint.csproj`; `AppInfo` reads it back off the assembly, so
  the title bar (`Jellyfin Lint v1.5.0 - <server>`) and the startup log line cannot drift
  from it. That is the rule the PowerShell version states in its own header for
  `$script:Version`.
- **The single-file publish works.** It could not before: Roslyn compiles the config at
  startup and needs reference assemblies as files, which a bundled app has none of — and the
  single-file analyzer would not even let it build, raising IL3000 on the `Assembly.Location`
  the config cache compares against. `IncludeAllContentForSelfExtract` settles both, and it
  is conditional on `PublishSingleFile` so the ordinary build is untouched. Measured: 2.40 s
  on the first run while it unpacks and compiles the config, 0.44 s on every run after —
  against 0.45 s for the framework-dependent build.
  `Basic.Reference.Assemblies` was the plan and turned out to be both unnecessary and
  insufficient: it ships the base class library, while the config says `using JfLint;` and
  implements `IUserConfig`, which are types out of the tool's own assembly.
- **`RELEASING.md`** — what a GitHub release has to decide, with the sizes measured and the
  three files that must never end up in the zip. The workflow itself is not written yet.
- **The tab strip can be moved down the left-hand side, and stays where it is put.** Fifteen
  tabs do not fit across the top at any useful zoom, so they wrap and the strip takes a second
  row of height. Down the side they cannot wrap: measured at 140 % with the real headers, the
  fifteen take 419 px of the 1,149 available and cost 236 px of width.
  The choice lives in `Jellyfin-Lint-WpfState.json` beside the zoom, not in
  `jf-lint-config.csx`. The config is input, written by hand; a placement chosen by clicking
  is output — and writing to the config on close would invalidate its compile cache every
  time, taking every start from 0.47 s to 2.45 s.
- **The C# name-vs-folder tab has its "checked, this is fine" list.** A second grid under the
  first, reading and writing the same `Jellyfin-Lint-MismatchOk.json` the PowerShell tool
  uses, so a decision made in one is a decision in the other. A low overlap is a signal, not
  a verdict — a correct German distributor title over an English release folder scores near
  zero — and without somewhere to put those the list can never be worked down.
  A broken file is a hard failure rather than an empty list, because an empty list looks
  exactly like "nothing marked yet" and the next click would write it over a hand-curated
  file. Entries are matched by folder path with the bare folder name as a fallback, so a
  release moved to another disk keeps its decision; entries the scan no longer returns stay
  listed, greyed out, rather than disappearing into the file unseen.
- **The two log tabs are set in a fixed-width font.** Log text is written to be read in a
  fixed pitch: timestamps line up between rows, and the repeat counts, paths and ids inside a
  message are compared down a column rather than read as prose. It is a flag on the tab table
  rather than a style applied to two grids by hand, so a third log-like tab asks for it in
  one word. The family is a fallback chain — Cascadia Mono, Consolas, Courier New — because a
  single missing family falls back to the proportional default, which is the state this is
  meant to leave.
- **The C# window has the row menu and "copy diagnosis" (Ctrl+D).** It copies what the tool
  knows about a row: the name the server has now, the provider ids, which library it is in
  and that library's fetcher order, and the `.nfo` files beside it with any `tt…` in them.
  The last line is the point of the mismatch tab - Jellyfin reads every `.nfo` next to a
  video, including the release group's text file, and an IMDb id in one of those is the
  usual reason a film is identified as something else. The tab's hint text had promised this
  since before the port started.
  Built from one table for **every** findings tab, including the three the PowerShell
  version never gave a menu - missing episodes, orphaned extras, unassigned folders - because
  which diagnosis a row gets is decided by its type, not by which tab it sits on. Each menu
  gets the window's own zoom transform, the same instance rather than a copy: a menu is its
  own popup window and cannot be reached by the implicit style that covers tooltips. And a
  right-click now selects the row under it, which WPF does not do by itself - without it
  every entry acts on whatever was selected before.
  Found while looking at the output for the first time: a production year printed as
  `(2,017)`. A year is a label, not a quantity.
- **The C# rewrite has its first ported check.** The server-log tab now exists twice: as
  `$scanLogScript` in `jf-lint.ps1` and as `JfLint/Scans/ServerLogScan.cs`, and
  `acceptance/check-csharp-log.ps1` runs both against the same server and compares all seven
  fields of all 49 rows. They are identical, and so are the exe and the no-SDK Add-Type
  build - two different compilers on the same source. 1.6 s becomes 0.3 s.
  With it the foundation every other check needs: the language table with per-key English
  fallback, a read-only Jellyfin client, and the row and progress types.
- **The config is `jf-lint-config.csx`, compiled when the tool starts.** Not built into it:
  the tool reads the file's text and hands it to Roslyn, so an edit takes effect on the next
  start with no rebuild - the same deal `jf-lint-config.ps1` gives today. That matters
  because the config is not values, it is code: `GetPathMappings` enumerates the shares of
  the NAS and reads a marker file off each one, which no data format can hold. The compiled
  result is cached beside it, the way `jf-lint-types.ps1` has always done, which takes the
  start from 2.3 s back down to 0.3 s; the cache is compared against the config **and** the
  tool, because adding a property to the settings class makes it stale without the config
  changing by a byte.
  This is what made the PowerShell fallback go. `Add-Type` cannot restore NuGet packages, so
  keeping a no-SDK route meant banning every dependency - including the compiler this needs.
  The fallback was the constraint, not a workaround for one. A machine without an SDK gets a
  published copy instead; single-file is the one form that does not work, because Roslyn
  needs reference assemblies as files and a single-file build has none.
- **Two tabs for content held more than once - "Duplicate episodes" and "Duplicate
  movies".** Every other check looks at one folder against itself, so a series present
  twice is invisible: both folders are internally perfect. *Death Note* sat on two disks,
  37 files as STARS and 37 as Fuuko, and in the library season 1 simply had 74 episodes.
  Not one existing tab said a word.
  The trigger is a **number covered twice**, not "the series lives in several folders" - a
  season legitimately split by episode range never collides and stays silent. Rows carry
  size and resolution because that is what decides which copy goes, the copies of one
  episode share a background so what belongs together is visible without reading the
  numbers, and the finding counts (`copy 2 of 3`) rather than saying "twice".
  For movies a second copy is usually *wanted* - 1080p beside 2160p, cut beside uncut - so
  the tab reports rather than accuses. It turned up 119 shared identities over 250 files,
  and among them a class of fault nobody was looking for: four different *Ghost in the
  Shell: Arise* films matched onto a single TMDB id. That is a metadata bug, not a storage
  decision, and only a duplicate check surfaces it.
  Both tabs use the usual three-stage fallback, so they work today against a server without
  the plugin - 22 s for the pair. The plugin route is not a speed-up here but a
  correctness one: the only sound grouping key, `SeriesPresentationUniqueKey`, is a column
  on `BaseItemEntity` and absent from `BaseItemDto`, so no HTTP query can reach it.
  Grouping by `SeriesId` instead loses precisely the multi-folder case - 67 findings
  against ~750, with Death Note missing from the first - because each folder of a series is
  its own `Series` item, and an episode keeps its folder's `SeriesId` even in a merged,
  user-scoped view.
- **`Flatten-EpisodeFolders.ps1` - dissolving a "one folder per episode" release, done once
  instead of once per series.** Three times in four days (9-1-1 Lone Star, 9-1-1, Date a
  Live) the same throwaway script got written again, and each rewrite was a fresh chance to
  drop the episode title or the subtitles. Jellyfin reads those per-episode folders as
  *seasons*, so everything piles onto season 1 - Date a Live had 34 episodes from three
  release folders stacked on twelve slots.
  It renames in place rather than by a house style: release tags stay untouched, the
  episode token is replaced by `SxxExx` plus the title taken from the folder name, three
  digits only when that one season has more than 99 episodes, and the case follows the file
  (`s01e01` for an all-lowercase name). A redundant season marker in the release name is
  dropped once `sXX` carries it. Subtitles travel next to the video with their language
  **read** from the VobSub index or an existing tag - never guessed; if it cannot be
  determined the run is refused. The group's scene `.nfo` becomes `.txt` (Jellyfin reads
  every `.nfo` and mis-identifies items from the IMDb link inside), while an
  `episodedetails` NFO we wrote ourselves stays `.nfo` - the two are told apart by content,
  not by extension.
  Nothing is written before the whole plan validates, every move is size-verified, and a
  journal of all `from -> to` pairs goes into `tmp\` **before** the first file is touched,
  so `-Undo <journal>` can put everything back. Empty folders are reported, not deleted:
  that is the user's call and it has to happen before Jellyfin is notified, otherwise the
  refresh leaves dead entries behind.
- **The removal prefers a route that cannot delete files.** `DELETE /Items/{itemId}` passes
  `DeleteFileLocation = true` and there is no way round it from outside - checked against
  the running server's own `openapi.json`, where the route takes exactly one parameter and
  nothing anywhere exposes the flag. A JFLint plugin route can pass `false` instead
  (`DeleteOptions.DeleteFileLocation` defaults to `false`; the database removal, the cache
  eviction and the event all happen regardless of it). So the click now tries
  `DELETE /JFLint/ItemsKeepFile/{itemId}` first and only falls back to Jellyfin's own route
  when the plugin does not answer - **structurally safe instead of safe-by-checking**.
  - `410` means "no such item" and `404` means "no such route", which is what lets the tool
    tell "already gone" apart from "plugin absent". With both as `404` a missing plugin
    would have read as a clean removal. Learned once per run, not per item.
  - The window says which route will be tried; the status line afterwards says which one
    did the work, split by count. What the fallback would do to a file that is unexpectedly
    back depends on the share: it deletes it on a writable one, and on a read-only one
    `DeleteItemPath` throws for the first path (always `isRequiredForDelete`), so the call
    aborts and the entry stays. The hint says both rather than only the alarming half.
  - The disk check stays either way - now as a second line of defence, and because it still
    catches a row that is stale for a different reason.
  - The route name lives in one place (`$script:remove_route`); `tmp/check-remove-route.ps1`
    asks the server whether it matches. It is `DeleteItemKeepFile`, and the plugin requires
    elevation for it — stricter than the stock delete, and satisfied by the API key the
    tool already uses for the other JFLint routes.
  - **The plugin answers `409` for a folder that still has descendants, and that found a
    real bug here before the first run.** The scan lists items whose *path* is gone, but a
    virtual item has no path at all, so a stale series kept its virtual seasons and would
    have been refused: Royal Pains had 14 descendants against 13 in the list, Psych The
    Movie 2 against 1 — two of four folder rows. The removal now asks Jellyfin what really
    hangs below each folder, at the moment of the click rather than during the scan, and
    sorts the result child-before-parent by item type (a virtual season has no path to sort
    by). Measured after the fix: 19 entries became 21, nothing would be refused, and every
    child precedes its parent.
  - A `409` is **not** retried on the stock route. That route would accept it and delete
    the whole subtree as one batch — the #16120 case the refusal exists to prevent.
  - **The removal runs in passes, because deleting children creates new ones.** Found on the
    first live run: the 13 Royal Pains episodes went, the season was then wholly without
    files, and Jellyfin's Missing Episode Fetcher materialised **12 virtual episodes** for
    the TVDB entries. The season could no longer be deleted, and the series could not be
    deleted for still having the season — both refusals correct, and no list computed up
    front could have survived it, because the subtree grows while it is taken apart.
    So a `409` now sends the item into another pass, which asks what it has below it *now*.
    It stops when nothing is refused, when a pass turns up nothing new (a real failure
    rather than the race), or after three passes. Nothing outside the approved subtree can
    be pulled in: every added item is a descendant of something already refused.
  - **The child walk uses flat queries, never `Recursive=true`.** Measured on the stale
    series right after its season had been recreated by the fetcher:
    `ParentId=<series>&Recursive=true` returned **0** children while the plain
    `ParentId=<series>` returned **1**, the virtual "Season 1" — and
    `/Shows/<series>/Episodes?IsMissing=true` returned 12 below it. The recursive form does
    not show a virtual season, so the retry pass was told "nothing new" and treated a race
    it could have won as a real failure. It now walks level by level with a queue.
    Verified: 19 victims become 33, and nothing would be refused.
  - **The scan now asks for `Folder` items too, and that was the root cause all along.**
    A release that puts every episode in its own sub-folder gives Jellyfin a generic
    `Folder` item per episode. The scan asked for `Series,Season,Episode,Movie`, so it
    reported the dead series but not the twelve dead folders beneath it — and the plugin
    rightly refused to delete a parent that still had children. Measured on one stale
    series: **1 item found without `Folder` in the list, 13 with it.**
  - **The child walk also goes by path, not only by parent.** Measured on those blockers:
    `ParentId=<series>` returns 0 in every variant — flat, recursive, even with an explicit
    `IncludeItemTypes=Folder` — while `Items?Ids=<blocker>` returns the item and
    `JFLint/ItemsByPathDB?path=<folder>` returns all 13. The items exist and their parent
    link is intact; no `ParentId`-based query reaches them. So both routes run: the path
    route finds what has a path, the `ParentId` walk finds what has none (virtual seasons).
    Ordering falls back to the Jellyfin path length when there is no Windows path, so an
    episode cannot sort after the folder holding it.
  - **Items found by the parent walk are dropped when their path lies outside what was
    approved.** A series split across several release folders is merged by provider id, and
    `ParentId` on one of those Series items answers for the *whole* show: measured on a
    four-folder series, `ParentId` on the S02 item returned **106** items — all 90 episodes
    of all four folders — while that folder holds 24. Walking from a dead folder would drag
    in items from folders that are perfectly healthy, and the disk gate would then block the
    removal correctly but incomprehensibly. Path-less items are kept: they are the virtual
    entries the walk exists for and have nothing on disk.
  - **The console says what the removal was about.** Both lines now lead with the entry —
    `Psych The Movie: 3 entry/entries removed (…)` instead of a bare count. A removal cannot
    be undone, so a log pasted afterwards has to name which entry it was; the numbers alone
    do not. Several rows at once read as `<first> +N`.
  - **"Remove from Jellyfin" is now on the Dead-ends tab too — but only for the orphan rows.**
    An entry whose parent no longer exists is a database leftover with nothing on disk
    behind it, which is exactly what the action is for; it never showed up on "Gone from
    disk" because it has no path at all. The tab's other two groups are the opposite —
    healthy folders that were read badly — and removing one of those would throw away a
    working series, so the scan marks a row `Removable` rather than the handler guessing.
    The whole removal (expand, disk gate, confirmation window, passes, reporting) was
    factored into one scriptblock both tabs call, instead of a second copy.
  - **A right-click selects the row under the cursor** on every findings tab, and gives the
    grid focus. WPF does neither by itself: the context menu opened on a row that was never
    left-clicked, `SelectedItems` stayed empty, and every entry acted on nothing — it looked
    like a broken menu rather than a missing selection. Focus matters too, because without
    it the row is drawn in the near-invisible "inactive selection" grey and the menu acts on
    a row nobody can see is chosen. A multi-row selection survives a click inside it.
  - The confirmation window inherits the main window's icon, and remembers its size across
    runs. It is a second `Window`, so it has no state of its own: the size is measured from
    `RestoreBounds` (maximised or snapped, `Width`/`Height` report the screen instead) and
    stored in the state file the main window writes on close. Read defensively — a state
    file from an older version has neither key, which under StrictMode would throw.
- **"Remove from Jellyfin" on the Gone-from-disk tab** - right-click, and a separate window
  lists every entry that would go, with type, name and path, before anything happens.
  The one destructive thing this tool can do, so it is built to be hard to regret:
  - **`DELETE /Items/{id}` passes `DeleteOptions { DeleteFileLocation = true }`** (read in
    `LibraryController.cs` of `release-10.11.z`) - it deletes the **file** as well. On this
    tab that is meant to be harmless because the path is gone by definition, but the rows
    are only as fresh as the last scan. So every path is held against the disk again the
    moment the menu is clicked, and one that has come back **blocks the whole removal**
    instead of being skipped quietly - it is named in red in the window and the button
    stays disabled.
  - **Deepest first, one call each.** Handing Jellyfin a series and letting it delete the
    children as one batch is the exact case that trips #16120 on 10.11.x. Children go
    individually, the parent last; a 404 on the way counts as "already gone", not as a
    failure, because emptying a parent can make Jellyfin drop it by itself.
  - Selecting a parent and something below it queues each id once, not twice.

### Changed
- **A group heading counts what the filter left it: `(1/14)`, not `(14)`.** The count was
  formatted when the scan ran, so with a search running "To be flattened ⚠ … (14)" sat above
  a single row, and the tab header saying `1/14` disagreed with the heading right under it.
  The number is settled when the heading is drawn now, in ten scans — the two flatten groups,
  the two in "title is the file name", the server log's errors and warnings, "gone from disk",
  the unassigned folders, the three dead-end kinds, both subtitle kinds, and the per-series
  groups of phantom seasons, duplicate season numbers, duplicate episodes, duplicate movies,
  orphaned extras and episodes without a season.
  Nothing goes looking for the digits in a finished sentence, because the number is not at
  the end of one: half the headings read `Errors ({0})` and the other half `{0} — {1} folders`,
  and a translation may put it anywhere. Rewriting a formatted string would have been guessing
  at it, and would eventually have met a series called Numb3rs or one ending in a year in
  brackets. Instead the scan asks for its heading twice — once finished, which stays the
  grouping key, and once with `GroupHeading.CountSlot` where the number goes. That works for
  both shapes and every language, because the slot IS the argument the language file declares.
  A placeholder row keeps an empty group visible without counting towards it, which is the one
  thing a plain `ItemCount` binding cannot do and the reason the count was baked in to begin
  with.
  On the missing-episode tab it is the SEASON heading only — `Season 2   2/39 missing`. The
  series heading above it reads `39 / 91 missing`, where the pair already means missing out of
  the episodes the series has; a second ratio in the same shape would look like the first one
  and mean something else, so that one is left alone. The two are easy to tell apart in
  practice, the tight `2/39` being the filter and the spaced `39 / 91` the library.
  `acceptance/probe-group-heading.ps1` drives a real grouped view with a real filter through
  the real converter, and its controls are the cases that must NOT change — a scan that hands
  over no format, and a heading carrying digits and brackets of its own.
- **A tab with two kinds of finding counts them separately: `(14 + 90)`, not `(104)`.** The
  sum was the one number the tab is not about — fourteen series Jellyfin turned into seasons
  added to ninety merely untidy ones, and nothing in the header said which was which. The
  first number is red where the first group is the one that needs doing, and while something
  is being searched each group shows its own share: `(1/14 + 0/90)` rather than a promising
  `(1/104)`.
  Which tabs split is not a list of keys but a property of the rows: a scan that ranks its
  rows has said its groups are few and ordered, one that leaves every row at 0 has said the
  opposite. So "one folder per episode", "title is the file name", the server log, "gone from
  disk" and the unassigned folders all split, and the tabs grouped by series or episode keep
  their single total — a header of three hundred numbers being the failure mode to avoid.
  Red is a **separate** question from the order and is stated per tab. Rank is an ordering,
  and an ordering does not claim its front is bad: errors before warnings deserves red,
  folders before files in "gone from disk" does not, and colouring it would assert a severity
  the tab never measured.
  Two details the counting gets wrong if written quickly. The groups come from the ROWS and
  not from the ranks — the unassigned scan puts ranks 0 and 1 under one heading and rank 2
  under the other, so per-rank counting prints three numbers over two visible groups. And a
  placeholder row keeps an empty group in the header but out of its count, so a position
  never silently disappears.
  `TabHeader.Split` is its own type for the same reason `GridSort` is: the decision is small,
  entirely wrong-able, and now checked by `acceptance/probe-tab-header.ps1` against synthetic
  rows with no server behind it. Its control is the tab that must NOT split.
- **Files of one episode that are not the same cut get their own group.** The duplicates tab
  called every collision a copy, so Buck Rogers read "S01E01 — copy 2 of 2" for a file that is
  an *alternate cut spanning two episodes*: `s01e01e02.alternate.cut` next to `s01e01`.
  Jellyfin files the double episode under its first number, gives both entries the same title
  and groups neither as versions - measured, both carry `MediaSources=1` and no
  `PrimaryVersionId` - so the file name is the only place the distinction survives.
  Classified per GROUP rather than per row: if one file of a number is another cut, the other
  is not a "copy 1 of 2" either, it is the ordinary one.
  And on **difference**, not on presence, which took a second measurement. Asking "does any
  file carry an edition marker" flagged Knight Rider, where both files are `S02E21E22` and
  differ only in the encode - two copies of one double episode, exactly what the tab is for.
  Two files that agree about what they are are copies, whatever they agree on.
  `Remastered` was in the marker list at first and is not any more: a remaster is a different
  transfer of the same cut, so it is the case where one file should go. It alone accounted for
  eighty of the ninety-seven rows the first version moved - Captain Future, a 1642 MB remaster
  beside an 818 MB older encode, forty times over.
  A third signal is the user's own notation: **a letter after the episode number**, `S02E20a`,
  meaning "an extra episode belongs at this position" - a crossover filed between E20 and E21.
  Jellyfin drops the letter and files it under the plain number, so it reads as a copy of an
  episode it has nothing to do with.
  Whether the letters count is decided per NUMBER, not per file, and only when they run from
  **a**: `E00a`/`E00b`/`E00c` is an enumeration of parts, a lone letter further along is a
  typo. That distinction is not theory - Supergirl season 1 is a complete duplicate set of
  nineteen episodes, and exactly one file is called `s01e14e` where every sibling is
  `s01eXX`. Counting any letter excused that real duplicate; counting only enumerations from
  `a` keeps it where it belongs.
  Result: 27 rows of 1494 in the new group - Remington Steele 12 (`E00a`–`E00c` per season),
  Buck Rogers 8, Lost 3, Chicago P.D. 2, Scorpion 2 (`s02e06a`/`b`) - with Supergirl, Captain
  Future and Knight Rider back among the duplicates. The heading says the files are not all
  the same cut rather than that they are not duplicates: Lost S06E17 holds one single episode
  and *two* `E17E18` encodes, so within that group two of the three still are.
- **The regex switch belongs to its search box, not to the tool.** Turning it on in the
  global search turned it on in every tab filter as well, and the other way round - one field
  quietly changing another is what a fault looks like, whatever the intent was. The old
  argument was that two boxes reading the same text differently is a question nobody should
  have to ask; the answer is that the boxes do different jobs. The global box hunts across
  every tab and is where a pattern earns its keep, a tab filter is usually three letters to
  narrow a list.
  Each box now keeps and remembers its own mode, under `RegexSearch.Global` and
  `RegexSearch.<tab>`. The old single `RegexSearch` key is left behind rather than migrated:
  a state file is cheap to rewrite once and translation code for it would outlive its reason.
  Flipping a switch now re-filters only what that box drives.
  **Not verified in the window**: every acceptance probe that opens a session dies on a
  `Microsoft.CodeAnalysis` version mismatch, see below. It compiles, and the wiring was read
  through, which is less than this normally gets.
- **`4k` counts as release evidence.** Spotted by the plugin side while porting the predicate:
  a name whose only marker is `4k` would have been exonerated. They measured it as **zero
  rows** on this library and deliberately did **not** add it on their side, because a
  unilateral change would break the three-way agreement that makes the shared number mean
  anything. Added here first; the count stays 837.
- **Both title checks mean the same thing by "identified".** The new tab counted any provider
  id, the older one counts only the eight that establish identity - `TvdbSlug` and
  `TmdbCollection` arrive with a real id and say nothing on their own. Measured before
  changing it: 837 findings either way, difference 0 rows, because not one of the 44,288
  entries here carries only the soft kind. So it is a no-op on this library, which is the
  point - the two would have disagreed the first time one met an entry that did.
- **The selected tab keeps its colour.** It went white before, which threw away the one thing
  the tint says - whether the tab holds anything - at the moment one is looking at it. The
  gradient bar above the tab says "selected" on its own, and says it in a way the tint cannot
  be confused with.
- **A tab that holds something is tinted in Jellyfin's blue.** Blue rather than the purple,
  which already means "selected" through the accent bar - two meanings for one colour would
  be worse than none - and pale, because fifteen saturated tabs would be a wall. It follows
  the number the header SHOWS, so with a search running the tabs with hits light up and the
  rest go plain. The two log tabs never do: they are not findings, and `Server log (26)` is
  not a thing to go and look at.
- **The focused button is now visible.** It was not: a focused toolbar button drew a faint
  blue tint indistinguishable from hover, so following the keyboard out of a grid looked like
  the focus had got stuck when it had merely moved up to the toolbar. Both kinds of button
  carry marching ants - a dashed outline whose dashes travel - white inside a coloured
  button, Jellyfin's purple on the pale toolbar. Through `FocusVisualStyle`, so it appears
  after keyboard navigation and not after a mouse click, which is the behaviour Windows
  intends.
- **Taking a decision back asks first, and names what it would undo.** "Back to the top"
  throws away a reason somebody typed and the date it was marked with - small, but not
  regenerable - and the two buttons sit next to each other, so a slip is one click. **Cancel
  is preselected**, so a stray Return undoes nothing. The question is a delegate rather than
  a `MessageBox` in place: a modal box stops the dispatcher, so a probe clicking the button
  would hang instead of measuring. Both answers are now measured.
- **The two buttons under the split carry Jellyfin's colours** - purple for filing a decision
  away, blue for taking it back, rounded, with the tab order they are used in: mark, then the
  reason, then back. The DockPanel has to add the docked buttons before the box that fills
  what is left, so the order comes from `TabIndex` rather than from the child order.
- **The two group levels are told apart by colour.** A bar of Jellyfin's purple down the
  series heading and its blue down the season heading, plus a hairline under each series
  block. They had the same weight and nothing between them, so on the missing-episode tab a
  season heading read as another series.
- **The two expensive checks wait to be asked.** "Subtitles" walks every library root on the
  disks and "Server log" downloads about 30 MB; both ran with everything else at every start,
  so every start paid for two answers nobody had asked for. Each tab now has its own start
  button, as in the PowerShell tool, and says what it will cost while it runs. Refresh-all
  leaves them alone - somebody pressing it after fixing one folder is not asking for a disk
  walk. Measured: the automatic round now finishes in about 9 s.
- **The dialog buttons wear the window's own livery, and the colour follows the keyboard.**
  Rounded chips, matched in width; the one with the focus is filled in Jellyfin's purple with
  the turning ring on it, the other is quiet and outlined. So the colour says what Return
  would press rather than which button somebody decided was the important one - and the focus
  starts on Cancel in both dialogs, which is the one to reach for by accident.
- **The removal dialog's Return no longer deletes.** Cancel is the default there now, as in
  the other dialog. It was a poor arrangement for a dialog whose OK removes entries, and it
  became a wrong one the moment the colour started following the focus: the coloured button
  would have been Cancel while Return deleted.
- **The questions are proper windows now, not `MessageBox`.** A system dialog does not take
  the window's zoom, cannot be styled, and turns a list of sessions into one wrapped
  paragraph. This one scales with everything else, shows what it would affect in a
  fixed-pitch list, and has Cancel as the default with the focus - both callers throw
  something away, one a typed reason and the other whoever is watching. Measured, because a
  transform is easy to hang in the wrong place: on the **window** it does nothing at all
  (712 x 122 on screen at 100 % and the same 712 x 122 at 140 %); on the content it scales.
- **The C# tool moved into the root and the PowerShell one into `powershell/`.** `csharp/`
  was scaffolding for the port and is gone: `jf-lint.cmd`, `build.cmd`, `JfLint.slnx` and
  `JfLint/` are the tool now.
  The PowerShell version was **not** deleted, and the reason is not sentiment: the six
  acceptance scripts pull their PowerShell scan out of `jf-lint.ps1` by name, so removing it
  does not retire those checks, it guts them while they still appear to run. It goes when the
  C# has had a while in daily use.
  Five paths inside it had to follow. Its own files came along — the config and the types are
  still beside it — but `lang/`, `logo/` and the two state files did not and must not: both
  tools read and write those, so a decision made in one has to be the decision in the other.
  And the `pre-commit` hook matched `^jf-lint\.ps1$`, anchored, so after the move it would
  have matched nothing at all — a guard retiring in silence. It now covers both tools.
- **The toolbar's view controls sit at the right-hand edge**, with the zoom to their left and
  the actions still at the left. Two trays rather than one, because a `ToolBar` lays its
  items out left to right and has no way to push the last of them over.
  One measured consequence: at 200 % zoom the left tray no longer has room for the last
  button and moves *Remove from Jellyfin* into its overflow popup. Still reachable, one click
  further away. At 100 % and 140 % nothing is hidden.
- **The acceptance harness is versioned.** The six `check-csharp-*.ps1` scripts that compare
  each ported check against its PowerShell original moved from the gitignored `tmp/` into
  `acceptance/`. They are the only thing that says a check is ported - they found three
  defects, one of them live since the day the plugin was installed - and they sat one
  `Remove-Item` away from being gone. Their JSON output still goes to `tmp/`, because that
  is scratch and this is not.
  Corrected on the way: `PORTING.md` claimed `check-xaml.ps1`, `check-scans.ps1` and
  `check-lang.ps1` "run against the C# build unchanged". They do not. All three read
  `jf-lint.ps1` - its XAML here-string, its scriptblocks, its `{{Key}}` placeholders - and
  test the PowerShell tool, which has none of those in common with a build whose XAML is
  compiled.
- **The search box and the tab strip look like they belong to Jellyfin.** The label moved
  inside the box as grey cue text, the clear cross moved inside it too and only appears when
  there is something to clear, and both the box and the tab headers got rounded corners and a
  faint gradient.
  **The colours were read, not remembered**: `logo\jellyfin.ico` is a gradient, and its most
  purple and bluest pixels are `#AA5CC3` and `#03A3DC` — which are Jellyfin's brand colours
  exactly. Unselected tabs carry them at a strength that reads as a tint; the selected one is
  plain white with the full gradient as a bar along its top, because fifteen headers in full
  colour would be a wall rather than a strip.
  Worth saying plainly: none of this was a switch that existed. `-ms-clear` is an Internet
  Explorer feature for HTML inputs and cue text is WinForms' `CueBanner` or WinUI's
  `PlaceholderText` — WPF's `TextBox` has neither, so both are a control template.
- **Row shading only on the episode duplicates, not on the movie ones.** An episode group is
  a whole series and holds many numbers, so the alternating background is what pairs the
  copies of one episode. A movie group *is* one identity - every row in it already belongs
  together, and the stripe only added noise.
- **Every console line carries a level: `[jf-lint info]`, `[jf-lint warn]`, `[jf-lint err ]`.**
  Padded to a fixed width so the tags line up and a search for `jf-lint warn` finds all of
  them and nothing else. Reviewing what belonged where moved one thing: a fallback to a
  slower route used to print red. It is a **warning** - the finding is correct, only the
  road there was longer. Red is now reserved for something the user asked for that did not
  happen: a refused removal, an entry still blocked after three passes. Colour is
  deliberately not forced on `info`, so those lines look exactly as they did.
- **"Twice" is gone from the tab names.** It is wrong the moment a third copy shows up, and
  the library has plenty. "Season number twice" → "Duplicate season numbers", and the two
  new tabs were named that way from the start. Group headers and findings count instead of
  claiming a number.
- **The Everything buttons work on the findings tabs.** They used to answer "this action
  does not exist on this tab" for all of them, not just the new ones - Phantom seasons,
  Dead ends and Gone from disk included. One branch covers the lot rather than a case per
  tab, since they share a row shape: "series" searches the series or movie name, "season"
  the release folder the file sits in. A tab added later is covered without being listed
  anywhere.

### Fixed
- **A double-click opens the folder that was clicked, not the one above it.** Every row was
  handed to Explorer with `/select,`, which opens the CONTAINING folder and highlights the item
  in it. For a file that is the only thing that works — given a file as a plain argument
  Explorer tries to open it as a folder and fails — but every row on the findings tabs points
  at a folder, so every double-click landed one level too high.
  Both branches are kept and both are asserted in `acceptance/probe-explorer-argument.ps1`. A
  version that simply dropped `/select,` would pass a check that only looked at folders and
  would silently break every row that points at a file.
- **Sorting a grouped table no longer swaps the groups.** Clicking a column header in "one
  folder per episode" lifted the merely untidy folders above the ones Jellyfin got wrong: a
  grouped view orders its groups by whatever sort is applied to it, so the click that sorts the
  rows re-sorts the headings with them. Those two are not interchangeable — the first group is
  the one that needs doing.
  `IScanRow.Rank` goes in as the first sort key now and the clicked column as the second, so a
  click sorts WITHIN each group and leaves their order where the scan put it. A tab whose
  groups have no order of their own leaves every row at rank 0; the first key is then a no-op
  and the groups follow the column, which is what one wants where the grouping is by series.
  The work is in `JfLint.Ui.GridSort` rather than in the window, so `acceptance/probe-group-
  order.ps1` can drive it against a real `DataGrid` with real rows — no session, no server, no
  scan. The probe runs WPF's own sorting first as its control, and that control paid for itself
  on the first attempt: it did **not** fire. A grouped view orders its groups by the first row
  of each that the sort puts forward, and the alphabetically first series happened to sit in
  the first group already, so the groups stayed put on their own and the fix "passed" against a
  table that never moved. The wanted-first group holds the late names now and the complaint
  reproduces, which is the only thing that makes the second run mean anything.
- **"One folder per episode" measured the symptom and missed 90 of 104 series.** It asked for
  seasons whose *name* looks like a file name — which only happens when Jellyfin failed to
  place the episodes. Where the per-episode folder is called `…S01E01.…`, Jellyfin reads the
  numbers off it and resolves everything correctly, so the folders are there and nothing looks
  wrong. Measured against the library: the symptom shows on **14** series, the structure on
  **104**. Chicago Fire with 252 folders, The X-Files with 217 and Star Trek TNG with 176 were
  all invisible, and so was the series that prompted the question.
  Both are reported now, in two groups: the ones Jellyfin got wrong first (⚠, 14 series / 261
  folders), the merely untidy ones below (90 / 4,002). Same tab, because it is the same job on
  disk, and ranked apart because only the first kind makes the library look broken.
  The structural half needs no plugin and no second question: a folder holding exactly one
  episode is a candidate, a folder holding several of those is a release, and both fall out of
  the episode paths that one query already returns. The second half of that rule is what keeps
  an ordinary season that happens to have one episode out of the list — it has no siblings of
  its own kind. The threshold of three folders per release is a knob and says so in the code.
  Releases of the first kind have the structure too, so they are excluded from the second
  group by hand; `acceptance\check-flatten.ps1` now asserts that no series appears in both,
  because that is the half that would break without anything noticing. Both new assertions
  were made to fail once before being believed.
- **"Everything: season" searched a file name instead of the season folder.** It handed over
  the last part of the path, and on every tab whose rows point at a *file* - duplicates, gone
  from disk, title is the file name, subtitles - that is the file. So the button searched one
  exact file name and found the one file already on screen, which is the same defect the
  series button had and the same one `ARCHITECTURE.md` describes away: "season" is meant to be
  the whole season folder name.
  Both buttons now pick the same folder and differ only in the trim, so a library with one
  folder per episode gets the season above rather than the episode's own
  (`Star.Trek.The.Next.Generation.TNG.Remastered.S01.German.…`, not
  `Star.Trek.TNG.S01E01E02.…`), and a bare `S01` folder climbs to the folder that has a name.
  A row already pointing at a folder is unchanged, which is what the other tabs relied on.
- **"Everything: series" searched the name on screen instead of the one on disk.** The row
  carries the title Jellyfin displays, which on most tabs is translated: `Dark Matter - Der
  Zeitenläufer` exists nowhere on a disk whose folders are called `Dark.Matter.2015.Sxx`, so
  the search came back empty. It now reads the path, which is what `ARCHITECTURE.md` says the
  PowerShell tool did - the port had swapped the source as well as dropping the trim that was
  restored earlier.
  Three things had to be measured rather than assumed, and all 25,468 episode paths in the
  library were run through each candidate rule. **Trimming at a year or `Sxx` alone leaves 289
  of 774 distinct terms carrying release tags:** a folder named
  `Es.war.einmal.der.Mensch.E01.…` has no season number and a double episode `S01E01E02` did
  not match either. Taking `Exx` and repeated episode numbers as well leaves 21 of 519, and
  those name no episode at all. **A bare `S01` folder names nothing** - 74 episodes sit in
  one - so it is skipped. And **the deepest folder is not always the release folder:** a
  library with one folder per episode stacks two, and the inner one gives `Star.Trek.TNG`
  while all seven season folders on disk are `Star.Trek.The.Next.Generation.TNG.Remastered.Sxx`
  - the term that finds none of them versus the term that finds all seven. So it climbs while
  the folder above still looks like a release, which stops on its own at `1080p` and `Series`
  because those carry no token.
  The button's enabled state asks the same function now: a row with a path and no name works,
  and one with neither is what switches it off.
  `acceptance\probe-series-search-term.ps1` pins all of it against real paths, and it was made
  to fail once before being believed.
- **Clicking a cell no longer drags the table sideways.** Scrolled hard left in the duplicate
  episodes tab, a click on the wide path column jumped to the right. Not that tab's fault and
  not the tool's: a clicked cell takes the keyboard focus, focus raises
  `RequestBringIntoView`, and the `ScrollViewer` scrolls until the cell shows **whole**. The
  click was about picking the row; being taken to the far end was never asked for. It applied
  to every findings tab, as suspected.
  The handler sits on the **cell**, not on the grid, and that is not a preference: the event
  bubbles from the cell up *through* the ScrollViewer, which handles it and scrolls on the
  way, so a handler on the `DataGrid` runs afterwards with nothing left to prevent.
  Suppressed only while a mouse button is down, so the keyboard keeps its behaviour —
  arrowing onto a cell past the right edge still scrolls to it, which is the one case where
  being taken there is the point.
  Measured in `acceptance/probe-cell-scroll.ps1`, which needs no session and therefore runs
  while the other probes are blocked: without the handler the offset jumps 0 → 571 px, with
  it the offset stays at 0, and the control confirms there were 571 px to scroll — otherwise
  "it did not move" would also describe a table that cannot move. The button-state part is
  not machine-checked: a focus set from code has no button down, so the probe suppresses
  unconditionally.
- **Written down that `ClearedFolder` is a name of ours, not the route's.** The companion
  project was told the `ForgetCachedChildren` response is a list of `ClearedFolder` and went
  looking for a type that does not exist on the wire. The plugin answers with its ordinary
  `PathItemDto` — `Id`, `ItemType`, `Name`, `Path` — and this record reads three of the four,
  dropping the type because a cleared folder is always a folder. They measured the real shape
  and sent it back; the remark is there so the next reader is not sent after the same ghost.
- **The cure for ghost rows was offered after a library scan, which is not when they appear.**
  Entries the database no longer holds but the server still answers from memory are made by
  **deleting** things - through this tool, through a context menu, through Explorer - and none
  of that runs a library scan. The "Clear cached folders" button hung on `_scanWasRunning`, so
  it appeared for the one case that rarely produces ghosts and never for the cases that do.
  It now follows the **finding**: a row that the plugin reports as absent from the database
  raises the banner, whatever produced it.
  Three things came with it. The row carries a `CacheOnly` flag rather than the window
  matching on a substring of the translated finding text - a trap set for the first person to
  run the tool in the other language. The remove button skips those rows, so it greys out
  instead of offering to delete something that is already gone, which is what "deleting does
  not work" meant. And the row now says what does help: *"Deleting cannot work here - there is
  nothing left to delete. Clear cached folders above clears it, and so does a restart."*
  Measured on four live ghosts (Supergirl, ALDNOAH.ZERO and two episodes): all four flagged,
  and `Removal.Collect` returns 1 of 2 rows with the ghost skipped, 0 for the ghost alone.
- **Two scans downloaded image metadata they never look at.** The window log showed `noid` at
  24 s, `mismatch` at 25 s and `stale` at 35 s, which reads as three slow checks. None of them
  is slow - run on their own they take 0.1 s, 1.0 s and 6.2 s. They **wait**: the checks run
  concurrently over one link, and six of the queries pull 145 MB between them, so a run is
  bound by what it drags across rather than by any single check.
  Two queries were missing `EnableImages=false` and so carried `ImageTags` and `BlurHashes`
  for every row into code that reads neither. Measured on the exact queries, with and without:
  `stale` **72.2 MB → 38.8 MB**, `missing` **5.6 MB → 3.0 MB**. Thirty-six megabytes off a run
  for one parameter in two places, row counts unchanged at 2 and 4332, and `stale` alone goes
  from 6.2 s to 3.8 s.
  Found by grepping *every* `/Items` query for the parameter rather than by reading the two
  that looked suspicious - 14 of 16 already had it, which is exactly why the two that did not
  were invisible.
- **Known and unfixed: no acceptance probe that opens a session can run.**
  `[JfLint.Session]::Open` compiles the config with Roslyn, and PowerShell 7.6 has already
  loaded a `Microsoft.CodeAnalysis` of its own by then, so the load dies with *"the located
  assembly's manifest definition does not match the assembly reference"*. It is not specific
  to any one check - the same three lines fail for all of them. Loading the tool's own Roslyn
  from `bin` first does not help: PowerShell's copy is in memory before the probe gets a turn,
  and the explicit load then fails outright. A real fix needs the probe to run the assembly in
  its own `AssemblyLoadContext`. Until then `--scan`/`--out` is the way in, which is what
  `check-childless.ps1` does.
- **`--out` wrote stub rows for any scan whose list is typed as the interface.** It passed the
  list as `object` so the runtime type would be used, and that settled the LIST only: its
  elements are still declared `IScanRow`, and `System.Text.Json` writes the declared type. So
  every row came out as `Group`, `Group2`, `IsPlaceholder` - no finding, no path, no id -
  which reads as a scan that ran and found nothing worth saying rather than as a fault. It hit
  `filetitle`, `flatten` and the new folders check, the three whose acceptance reads rows
  in-process and so never opened the file; `layout`, `stale`, `log` and the rest were fine
  because they happen to hand back `List<Row>`.
  Fixed in the writer, by casting each row rather than the list, so it no longer depends on
  what type a scan chose for its list. The first attempt fixed the three scans instead, which
  worked and was three places to remember; the control that settled it was pointing `flatten`
  deliberately back at `List<IScanRow>` and watching all twelve properties come out anyway.
  Measured after: `filetitle` 837 rows, `flatten` 14, `childless` 97, twelve properties each.
- **The checks refuse to run against a stale build.** They load `jf-lint.dll` straight into a
  runspace, so the tool's own "a source file is newer than this assembly" warning never
  reaches them - it runs when the exe starts, and they never start it. Edit a rule, forget to
  build, run the check: it passes, describing code nobody executes. The idea is the plugin
  side's, which holds its local assembly's version against the server's for the same reason.
  Its own control earned its keep twice: the first version took a "deployed copy" exit because
  the path arithmetic landed one directory off, and the second died on
  `Split-Path -LiteralPath x -Parent`, which is an invalid parameter-set combination whose
  error names neither parameter. Both times the check still said OK.
- **A fifteenth vector, from the plugin side: a group tag in the MIDDLE of a name.** The
  eleventh carries `x265` as well, so it fires through two branches and shows that something
  matched rather than that the anchor held.
- **Fourteen invented names as a permanent check of the release-evidence pattern.** The
  whole-library diff cannot test a token that occurs in no title: `4k` is in 134 paths and in
  **zero** of the 44,288 names, so a run would look identical whether it had been ported or
  forgotten - and it was being ported between two implementations at the time. The vectors
  run without a server and pin the near misses rather than the easy cases: `4kids` is not
  `4k`, `Teil` is not evidence, `DVD` alone is not `DVDRip`, and a hyphen inside a title is
  not a group tag. The plugin side runs the same set, so a divergence names the token instead
  of hiding in a list of 837 - they returned 14 of 14 and added the fifteenth: a group tag in
  the MIDDLE of a name. The original eleventh carried `x265` as well and so fired through two
  branches at once, confirming that something matched rather than that the anchor held.
- **The title check compares the two stages by id, not by count.** Stage 1 is the plugin's
  implementation of the rule and stage 3 is this one, ported by hand from the same predicate -
  so running both and subtracting is a diff between two independent implementations, which is
  the comparison the plugin side offered to do by exchanging files. It runs on every check
  now: **837 against 837, no row on either side alone**. It matters because 837 against 837
  with different members passes a count and fails a library, and a token is being ported
  between the two as this is written.
- **A tab for releases that put every episode in its own folder.** Jellyfin resolves each of
  those folders as a SEASON, so the series shows one season per episode and the season names
  are release strings - no refresh helps, the folders have to be flattened on disk. One row
  per series, because flattening is done per release and 261 rows would be a wall rather than
  a list of work; the path points at the series folder. Here: **14 series, 261 folders**.
- **Both title checks now ask the plugin first**, with the walk as stage 3 as everywhere else.
  Measured on the same library: `filetitle` 837 rows in **0.4 s** against 16.5 s computed here,
  `flatten` 14 rows in **0.2 s** against 8.9 s - and both stages return the same rows, which
  is the only reason the fast one is allowed to replace the slow one rather than just precede
  it. `acceptance/check-flatten.ps1` runs both and compares them rather than believing either.
  The two tabs lost their start buttons with that.
- **The "title is the file name" tab reported two families of real titles.** Both were found
  by the plugin side reviewing the rule, not by the library complaining, which is the awkward
  way to learn that a check is too eager. *Mr. Robot*'s official episode titles are file names
  on purpose - `eps3.1_undo.gz`, full provider ids, sitting in a file called
  `Mr.Robot.S03E02.German…mkv` - and 28 of the 30 were reported. And "the title IS the file
  name" is also what a **well** kept library looks like: it flagged *The Sarah Jane Adventures*
  in a folder of that name, and films like `eXistenZ`.
  Now a dotted name is dropped only when all three exonerating facts hold at once - the item
  has ids, the name carries no release evidence, and neither its file nor its folder begins
  with it - and the second half only applies to entries nothing identified. Each condition
  alone was tried and measured first: requiring release evidence loses 114 real findings
  (`DuckTales.Neues.aus.Entenhausen`), requiring the file to carry the name loses 128, mostly
  films whose *folder* is the release. Together they remove 37, and all 37 are the two
  families. 874 → 837, with nine controls in `acceptance/check-filetitle.ps1`.
- **A check that had to take a slower route says so in the tab.** The three-stage fallback
  was only in the app log, and in a hardcoded English sentence rather than through the
  language file - so a run that had lost the plugin's fast route looked merely slow. The
  warning now stands above the rows it applies to (they are real, they were just found the
  slow way), and the console line comes from the same file, in English. The four keys for
  this had been sitting in both language files unused since the port.
- **A folder that is no longer there leads to a message.** Explorer given a path that does
  not exist opens the user's Documents, which reads as the tool sending you somewhere at
  random - and on the gone-from-disk tab the path is missing by definition. It now walks up
  to the first folder that does exist and says which one it opened, or says the path is
  unreachable when nothing on the way is left.
- **A program that cannot be started no longer takes the window with it.** `Process.Start`
  was unguarded in two places; a URL with no browser association or a configured exe that has
  moved threw straight out of a click handler. The message for it was in the language files
  from the start and had never been sent.
- **The library-scan warning is back.** The PowerShell tool showed a banner while Jellyfin
  was scanning, because the counts are unreliable then - items are briefly out of the index,
  so a tab can read as though a finding fixed itself. The port never wired it up, and it
  stayed unnoticed because nothing was broken: the three language keys `WarnScan`,
  `WarnScanPercent` and `WarnScanTip` sat in both files, asked for by nobody. Polled every
  5 s from `/ScheduledTasks`, and without a figure when the server sends none - a "0 %" on a
  scan that is halfway through would be worse than no number. Verified against a scan that
  was actually running: the banner came up reading 91 %.
- **A dialog opened with the focus on a button and no ring around it.** WPF draws a
  `FocusVisualStyle` only after the keyboard has really been navigated with - a `Focus()` from
  code sets the focus and leaves the adorner invisible - so the ring appeared on the first Tab
  and not before, which in a dialog is exactly the wrong moment to say nothing. The ring is
  part of the button template now and follows `IsKeyboardFocused`, nothing else. It is also
  testable that way, an adorner being absent from an element render: measured with no Tab
  pressed at all, opacity 1 on Cancel and the dash offset moving 0.568 to 2.234 across two
  ticks.
- **The removal dialog never scaled with the zoom.** It had carried the window's transform
  since the day it was written, and a comment saying so - on the `Window`, where it does
  nothing whatsoever, because a window is the root of its own visual tree and takes its size
  from the operating system. Nobody noticed because the thing it was compared against, the
  main window, was the one scaling correctly. Measured now: 852 x 384 at 100 % and
  1212 x 537 at 140 %.
- **A removal reported 58 failures and changed nothing**, and it was two faults at once.
  `410 Gone` was counted as a failure when it means the entry is not there - the wanted end
  state, exactly like the `404` the code already accepted. And a series entry cannot be
  removed while anything hangs under it: the scan's victim list holds the episodes it saw,
  but by the time the button is pressed Jellyfin's own scan has removed those, and what is
  left are the SEASONS plus the virtual episodes the missing-episode fetcher keeps making.
  Measured on one stale series: 4 seasons, 34 episodes, **not one of them with a path**. On a
  the selection is expanded against the **server** before the confirmation is shown, so the
  dialog lists what will really go. Two routes, both needed: the plugin's path route finds
  what has a path - including generic `Folder` items that no `ParentId` query returns - and a
  flat `ParentId` walk finds what has none, `Recursive=true` being unusable because it hides
  virtual children. The walk is filtered by path, and that filter is the part that would do
  damage without it: a series split across release folders is merged by provider id, so
  `ParentId` on one of its Series items answers for the **whole** show - a walk from a dead
  folder would otherwise drag in entries from folders that are perfectly healthy. All of that
  is the PowerShell tool's design, measured there in August and re-read rather than
  reinvented.
- **"Everything: series" searched for the whole release name.** On the tabs without a
  provider id the series name IS the folder, so the search went out as
  `Star.Trek.The.Next.Generation.TNG.Remastered.S01.German.DD20.DL.FS.1080p.BluRay.x264-TVS`
  and found the one folder already on screen. It is cut at the first year or `Sxx` token now,
  the same rule the PowerShell tool's `Get-SeriesSearchTerm` applied - the port had dropped
  it. The dots stay: Everything matches them literally and the library is named with dots.
- **The app log tab always said `(0)`.** Its header is written in three parts - lines,
  warnings, errors - but the generic tab header ran on every filter change and put a plain
  count over it, and that count was zero because the app log has no scan behind it. The
  generic one now leaves a tab alone when the rows do not come from a scan.
- **The filter on the app log tab did nothing.** Two causes, one root: the tab was built by
  a path of its own. Its grid was handed the collection directly, so the page had no view to
  filter; and its columns were built in code instead of being named in `TabRegistry`, so the
  search - which looks at the columns the table names - had nothing to look at. Both go
  through the common path now.
- **Tab was trapped inside every grid.** A DataGrid claims the key for cell navigation, so
  it walked down the rows instead of moving to the next control. These grids are read-only
  lists; Tab now leaves them, Shift+Tab backwards.
- **Tab that reached a toolbar never came back.** A WPF `ToolBar` navigates `Cycle` by
  default - measured - so the keyboard went round its buttons for ever and never returned to
  the search box; the right-hand tray with its single "Tabs" button trapped it just as
  completely and looked like a dead key. Each bar is one tab stop now, with the arrow keys
  walking along it, which is what a toolbar is for. Setting that on the `ToolBar` was only
  half the cure: the buttons live in the template's own panel, which holds `Continue` as a
  local value, and a local value beats an implicit style - so the panel is told directly. One
  trip round the window is five stops and comes home.
- **Tab went nowhere from a grid** - most visibly on the "Name ≠ folder" tab, where the
  buttons, the reason box and the second list were unreachable. "Move the focus on" from a
  DataGrid walks into the grid's own cells: measured, `MoveFocus` reported success and landed
  on another cell of the same table. All three navigation settings were tried on the running
  window, and only `TabNavigation="None"` with `IsTabStop="True"` gets out - the grid is one
  stop and its cells are none. Arrow keys are unaffected.
- **The "reason" box was the last square box on the window**, which read as a second search
  field. It has the same rounded shell now but none of a search box's parts - no clear cross,
  no regex switch, because it is written into rather than searched with - and its label moved
  inside as cue text, the way the search boxes carry theirs.
- **Tabbing into a grid put a focus rectangle on the first row without selecting anything**,
  and tabbing back in after picking a row landed on the first one again. A DataGrid focuses
  its current cell, which starts at row one and stays there. The keyboard now arrives on the
  selected row - or picks the first real one when nothing is selected, because a focused list
  with no selection is a list whose toolbar can do nothing. An existing selection is left
  alone, several rows included.
- **Ctrl+Tab did not switch tabs while a grid had the focus** - a DataGrid claims Tab with
  any modifier, and the handler that freed plain Tab took Ctrl+Tab with it. The tab strip is
  now walked at the window, which sees the key first, so the two cannot fight over it.
  Measured with the keys really pressed: raising the event is not enough, because
  `Keyboard.Modifiers` comes from the device rather than from the event - see
  `acceptance\probe-keyboard.ps1`.
- **"Everything: season" was disabled on the missing-episode tab** - the one tab where
  searching the disk matters most, because the file may be there and simply not in the
  library. A missing episode has no folder, so the season's own path is fetched (the round
  trip "Open folder" already makes) and its release folder searched; when the season exists
  only at the provider, the search is `Series Sxx`, which is what the PowerShell tool falls
  back to as well.
- **The column headings sat at the top of their row** rather than in the middle of it. Both
  alignments are now said out loud rather than left to the theme.
- **An Everything path that no longer exists took the window down.** `Process.Start` throws
  on a path that has moved, and nothing caught it - a config file outliving an installation
  is ordinary. Both messages for it were already in `lang\*.json`, promised and never sent.
- **The caret started 6 px behind the first letter of the cue text.** Measured with
  `GetRectFromCharacterIndex`: caret at 15, cue at 9. The padding was being applied twice -
  once as the content host's margin in the template, once by the TextBox itself - so the
  margin is gone and the indent comes from the padding alone. Both sit at 9 now, in either
  font and with a broken pattern showing.
- **The red border for a broken pattern grows outwards.** At 2 px it is far easier to catch
  out of the corner of an eye than at 1, but a border takes part in the layout, so simply
  thickening it cost the contents a pixel on each side: the text shifted and the chip and the
  cross slid left, while a pattern was being typed. A `Margin` of -1 on the shell puts that
  pixel back, so the border grows into the margin around the box rather than into its
  contents. Measured across valid, broken, and both fonts: caret and cue at 9.00, the cross
  at 734.29, the box 29.96 px tall - the same numbers in every one.
- **The search box changed height when the regex switch changed the font**, and everything
  under it moved: measured 29.96 px with the system font against 28.05 with Consolas. The
  template now holds the row open with a hidden spacer in the proportional font, so the
  height is the same in both. Its padding is applied twice on purpose - `PART_ContentHost`
  wants 27.96 px for a 15.96 px line with `Padding="6,3,0,3"`, so the TextBox lays its
  padding on internally as well, and a spacer with one lot of it is 6 px short and never
  wins the row.
- **The clear cross is always shown now.** It used to appear with the first keystroke and
  vanish with the last, which slid the regex chip beside it sideways twice per search. A
  control that moves while it is being aimed at is worse than one that is briefly pointless.
- **The search boxes on the two log tabs were plain text boxes.** They had no clear button,
  no cue text and no rounded corners, while the global box above the tabs had all three -
  the global one was styled in the XAML and wired by hand, the log ones were built in code.
  There is now one method that gives *any* search box its cue text, its cross and its regex
  switch, and both kinds go through it. Same fault as the four hand-written lists of grids
  in the PowerShell tool, and the same cure: one place, so they cannot come apart.
- **Two more tabs whose row order was undefined.** The "Name ≠ folder" tab had the same tie
  as the no-provider-id one - two folders of a series share the overlap and the name - and the
  Subtitles tab had no sort at all, so its 2,936 rows came out in whatever order the
  filesystem enumerated, which differs between runs. Both are now sorted totally, the
  subtitles one by group and full path. Checked as **sets** first, before touching the order:
  a sort applied to a real difference would have hidden it.
- **The subtitle scan walks its roots at once instead of one after another** - 57.9 s becomes
  6.1 s. Every second of it is waiting on SMB, and it was only safe to do once the output had
  a defined order.
- **Rows on the "no provider id" tab swapped places between runs.** Two folders of one series
  carry the same kind and the same Jellyfin name, so sorting by those two leaves them tied -
  15 of 149 rows here - and `Sort-Object` is not a stable sort. The path is now the third key,
  which is unique, so the order is defined. Found by the ported C#, whose `OrderBy` *is*
  stable: the two disagreed on exactly the tied rows and on nothing else.
- **Every air date on the missing-episode tab was a day early.** `ConvertFrom-Json` turns the
  ISO string into a `[DateTime]` with `Kind=Utc`, so reading the date off it gives the UTC
  day - and Jellyfin stores a premiere as **midnight local** of the air date. Measured across
  the whole payload: 2,281 values at 22:00Z and 2,229 at 23:00Z, which is midnight in
  Europe/Berlin in summer and in winter, and **not one** at 00:00Z. So the UTC day was always
  the day before the episode aired.
  It was not only cosmetic: the same expression decides whether an episode counts as
  obtainable, so an episode airing *tomorrow* read as having aired today. Both now convert to
  local time. Found by porting the scan to C#, where the same value parsed to a
  `DateTimeOffset` and came out one day later - 4,395 rows differing in exactly one field is
  not a rounding error, it is a systematic one.
- **Without the plugin, the first orphaned entry would have killed the whole layout scan.**
  The removal victim is built from `ItemId` and `ItemType`; the plugin sends both, and the
  objects the local fallback builds for itself had neither - so `$f.ItemId` was *"The property
  'ItemId' cannot be found on this object"*, not a null. The driver's catch would have turned
  that into a silent "0 findings", which is the worst possible way for a check to fail.
  Dormant so far, and only by luck: the plugin answers, and there are no orphans on this
  library today. **Third time the same defect** - the three stages return different fields and
  the row code assumed they matched, exactly as with `GroupSize` and `PrimaryVersionId`. Found
  by reading the scan while porting it, then proved rather than assumed: the local shape has
  nine properties and neither of those two, and reading one throws under StrictMode. The
  positive control is that all 261 plugin rows do carry it.
- **The duplicate-episode and duplicate-movie tabs died the moment the plugin was
  installed.** Every run ended with *"The property 'GroupSize' cannot be found on this
  object"*. The three stages do not return the same fields: stage 3 builds its own objects
  and sets `GroupSize`, the plugin does not send it at all - and neither does it send
  `PrimaryVersionId`. The row code read both. So the tabs worked perfectly right up to the
  point where the fast route started answering, because that route had never been run end to
  end against a real plugin response.
  The count is now **derived** from the result set rather than taken on trust from whichever
  stage answered, which is also simply the right place for it: it is a property of the
  result, and one place computing it cannot disagree with another. Fields the plugin does
  not send are filled in, the same way every other scan already handles Jellyfin's habit of
  omitting rather than nulling. Measured after the fix: 0.9 s, 1,598 episode rows and 273
  movie rows, no fallback.
  One consequence to note: `PrimaryVersionId` is what marks a copy already linked as an
  alternate version, and the plugin does not return it, so that marking is currently
  inactive. Nothing is wrong in the library today - there are no linked versions - but the
  feature is not doing anything either.
- **A duplicate-episode group header could come out with no number in it** - literally
  *"Angeloid —  episode(s) with copies"*. A group can carry two different series names: one
  series to Jellyfin, two names on the two folder items, which is the case for 12 of 701
  groups here. The count attributed each group to a single name, so the rows carrying the
  other one looked up a name that was not in the table. Now counted per name **and** group,
  so both names get the count they deserve. Found by holding the PowerShell rows against the
  ported C# ones - both were wrong, in the same place, in different ways.
- **The exe lost its icon in the move, silently.** Splitting the property group to add the
  single-file switch put the cut above `ApplicationIcon`, so that line ended up inside the
  group conditioned on `PublishSingleFile` — set when publishing one file, never in an
  ordinary build. Nothing warned; the evidence was arithmetic, the exe going from 1,244,160
  to 162,304 bytes with the icon file measuring 1,081,406.
  It now uses `logo\jellyfin-32.ico` where that exists, which is 4,286 bytes rather than a
  megabyte. Measured on a 100 % display: Windows asks for 16 px in the title bar and 32 px on
  the taskbar, so a 32 px icon covers both. The large file turned out not to be the 256 px its
  directory claims but 512×512 uncompressed — that is the entire megabyte, spent on sizes
  nothing here asks for.
- **Nested group headings were indistinguishable from their parents.** On the missing-episode
  tab, "Season 9" was drawn exactly like "9-1-1 Notruf L.A." above it: same weight, same
  indent. WPF takes `GroupStyle[N]` for level N and falls back to the *last* entry, and there
  was only one. The second level now has its own — indented, unbolded, a shade lighter.
- **Zooming with Ctrl+MouseWheel crashed the window, in both tools.** The shared
  `ScaleTransform` was handed to an implicit `ToolTip` style — and a `Style` **freezes** its
  setter values when it is sealed, which happens the first time it is applied. So the first
  tooltip shown turned the transform read-only and the next zoom died with *"Cannot set a
  property on object 'System.Windows.Media.ScaleTransform' because it is in a read-only
  state"*.
  That is why it looked intermittent: until a tooltip appears nothing is sealed, so zooming
  works. Reported as "in and out was fine, it crashed the third time".
  Both versions now use a class handler on `ToolTip.OpenedEvent`, which assigns the property
  directly and freezes nothing, while still catching every tooltip including ones on controls
  added later. Measured: 193×26 px at zoom 1.0, 271×36 at 1.4, and the transform still
  writable afterwards. The context menus were never affected — they get the transform by
  direct assignment, which is also why none of the checks that cover the menus found this.
- **A fourth tab whose row order was undefined: the server log.** Two *different* messages can
  share a repeat count and a timestamp to the millisecond — two database errors logged in the
  same instant do — and those two were the whole sort key, so the rows were tied.
  `Sort-Object` is not stable, so the pair swapped places between runs; the ported `OrderBy`
  is, so the two implementations disagreed on exactly those rows and on nothing else. The
  message is now the third key on both sides. Found because the comparison started reporting
  it on every run, which is how a check earns being ignored.
- **The offscreen render was overwriting the saved window position.** `--screenshot` puts the
  window at -10000,-10000 so it has a layout to render, and closing it wrote those
  coordinates into `Jellyfin-Lint-WpfState.json` over the position the user had arranged. The
  bounds check on the way back in rejects them, so the window still opened — somewhere else,
  with the arrangement gone and nothing said. That path no longer saves state at all.
  The same applied to the acceptance probes, which close an offscreen window of their own;
  they now back the file up and restore it.
- **The C# build was destroying every character Windows has no code page for.** .NET encodes
  console output in the machine's code page and silently replaces what it cannot represent
  with a question mark - in the encoder, before anything reaches the terminal. Measured on a
  Telugu original title: **not one byte above 0x7F** in the redirected stream, in a terminal
  that renders the same string perfectly when PowerShell prints it. Every log line with a
  non-Latin path or name was affected, and this library is full of them. Nothing caught it
  because the *written* outputs never were: the row JSON asks for UTF-8 explicitly, so every
  acceptance comparison ran on clean data. `Console.OutputEncoding` is now UTF-8.

## [1.5.0] - 2026-07-31

### Added
- **"Gone from disk" - the check that would have caught every corpse of this week.** The
  exact reverse of "Unassigned": that tab finds folders on the disk the library does not
  know, this one finds paths the library still believes in that are no longer there. Left
  behind by a renamed release folder, a series moved to another disk, a file lifted out of
  its season. It found eight, and every single one was a real leftover from this week's
  clean-up: Royal Pains (with 13 entries hanging below it), both Farscape 720p folders,
  Psych The Movie, the ER retrospective, and three movie files.
  This is not cosmetic. On Jellyfin 10.11.x such an entry can abort a whole library scan
  ([#16120](https://github.com/jellyfin/jellyfin/issues/16120), a `UserData` UNIQUE
  constraint, fixed in v12 only) - which is exactly how seven Royal Pains season folders
  stayed out of the library. Nothing in the tool showed that, and the scan aborting is
  silent. Only the topmost entry is listed; anything below went the same way.
- **"Server log" - Jellyfin's own errors and warnings of the last 7 days.** jf-lint asks
  the API what the library *looks like*; this asks the server what went *wrong* building
  it, which is a different question and the only one that catches a scan that died halfway.
  Identical messages collapse into one row with a count, newest occurrence shown, most
  frequent first - 833 rows out of ~30 MB of log, and the top entry named the Royal Pains
  folder 103 times. Behind a button, like the subtitle checks: it is 30 MB over HTTP.

## [1.4.3] - 2026-07-31

### Fixed
- **A single row was drawn indented, now and then.** `VirtualizingPanel.VirtualizationMode`
  defaults to `Recycling`: WPF reuses `DataGridRow` containers as rows scroll in and out, and
  a recycled container can carry visual state onto the next row it is handed. The eight
  grouped grids are now on `Standard`, which still virtualizes but builds a fresh container
  per row. Measured, it costs nothing: **9.0 ms** per column drag against 9.9 ms, and 52 of
  332 rows realized either way.
  **The evidence is behavioural, not a reproduction** - worth being honest about. It could
  not be triggered offscreen in three attempts (an inactive window takes no keyboard focus),
  so the cause was narrowed by what the owner could observe: the indent stuck to its row
  when another was clicked (so not selection or focus), sat on a *different* row after a
  rebind (so not the data - checked anyway, the row was byte-identical to its neighbours),
  and appeared only sometimes. That is the signature of a stale recycled container. After
  the change the owner could no longer reproduce it; for something intermittent that is
  weaker evidence than a repro, which is why this note says so.
  My own reading of the screenshots claimed "exactly one per group" from three samples. It
  was wrong - Death Note showed it on the second-to-last of 37 - and inferring a rule from
  three pictures was the mistake.

## [1.4.2] - 2026-07-31

_Released as `1.4.2`; the entry it shipped was later folded into another one. Commit `b76738d` — "Every grid scrolls sideways, empty or not - the headers decide, not the rows"._

## [1.4.1] - 2026-07-31

### Fixed
- **No horizontal scrollbar whenever a grid had no realized rows - all eleven grids.**
  A `DataGrid` measures its scroll extent from its ROWS, not from its header row. With no
  rows it reports **0** (or 72 px when collapsed group headers are all there is) against a
  900-1,200 px column set, so the scrollbar stays hidden and the right-hand column headers
  cannot be reached at all, let alone dragged.
  **It is the header widths that decide what is scrollable, not the content**, and every
  grid was wrong about that in some state:
  | state | before | after |
  |---|---|---|
  | grouped, all collapsed | extent 72, no bar | bar |
  | empty (before a scan, or nothing found) | extent 0, no bar | bar |
  | rows on screen | correct already | unchanged |
  All eleven grids now sit in a `ScrollViewer` that does the horizontal scrolling. Each
  DataGrid keeps its own vertical scrolling and its virtualization - measured **0 of 2,000
  rows realized** while collapsed, before and after - and `Grid.Row` moved to the wrapper on
  the one grid that had it, checked by rendering that tab.
  Reported as "still a star column somewhere"; there was none. My first pass fixed only the
  three collapsed-group tabs and explained the rest away with "an empty grid has nothing to
  scroll", which is wrong, and the owner said so. The measurement that settled it binds
  **no rows at all** - the earlier probes always bound two, so the case never came up.
  Two of those probes had also lied by reporting a clean result: the wrapper is a *parent*
  of the DataGrid, so a walk starting at the grid never sees it, and a `TabItem` carries
  only its header in the visual tree, not its content. The one that counts walks the
  `TabControl`.

## [1.4.0] - 2026-07-31

### Changed
- **No more `Width="*"` columns - all 17 are fixed pixel widths, and the grid scrolls
  sideways instead.** Started as a bug report ("the Unassigned tab forgets its column
  widths") and ended somewhere better.
  The bug was real, and the diagnosis is worth keeping: **a star column stays star when it
  is dragged.** Measured by raising `DragDelta` on the real gripper Thumb, not by assuming -
  WPF adjusts the column's *factor* (`1` → `1.192` for a +40 px drag) and leaves the unit
  alone, so the pixel size exists only in `ActualWidth`. The save path stored `0` for any
  star column, deliberately, so it would keep stretching with the window - and threw the
  drag away with it. It showed up on "Unassigned" first because **both** of its wide columns
  were star; its other four had been restoring correctly all along, which is what made the
  tab look singled out.
  A second measurement settled the design: with two star columns, dragging one changes the
  *other* one's factor (`JellyfinFolder` went 1 → 0.865 when `Folder` was dragged). A column
  that cannot be dragged predictably is not worth persisting cleverly, so the star columns
  are gone. Widths are stored as plain pixel counts, and a `"*"` left in an older state file
  is rejected so the XAML width stands until the next close overwrites it.
  Verified end to end: a round trip against the real XAML (drag through the real gripper,
  save, parse back into a fresh window, compare) and a real window closed with `WM_CLOSE`,
  reading back `{"Level":"130","Drive":"291","Folder":"360",…}` - previously dragged columns
  intact, no star anywhere.

### Fixed
- **Dates were formatted in the machine's own calendar.** `ToString('yyyy-MM-dd')` without a
  culture is not a fixed format: measured under `ar-SA` it writes **`1448-02-16`** for the
  same instant, in the Hijri calendar and with Arabic-Indic digits. Four places, one of them
  the `Added` date persisted in the "checked & OK" list, which would then sort and compare
  as nonsense on any other machine. All four take `InvariantCulture` now.
  Checked at the same time, and these were already safe: `ConvertTo-Json` /
  `ConvertFrom-Json` write and read numbers invariantly in every culture tested, and a
  `[double]` cast on a string parses invariantly - `[double]'1.192'` is 1.192 under de-DE,
  it is the *writing* side that turns 1.192 into `1,192`.

## [1.3.2] - 2026-07-31

### Changed
- **`ARCHITECTURE.md` is English, and current.** It was the last German document in the repo
  and carried its own carve-out saying so. Besides the translation it had gone stale in
  places worth correcting: "five tabs" (there are ten), the pre-rename variable names
  (`$startScans`, `$view2`, `$applySort2`), and a tab-2 fallback description that now
  applies to every plugin-backed check. Real paths replaced by placeholders throughout.
- **`HISTORY.md` added.** The changelog says what changed; this says why the project exists
  and why it is built this way - including the paths that were tried and dropped, which is
  the part nobody can reconstruct from the code afterwards.

## [1.3.1] - 2026-07-30

### Fixed
- **The "Finding" column sorted its numbers as text.** `150` came between `13` and `190`,
  which is correct for a dictionary and useless for a count. The rows now carry a numeric
  `SortKey` and the column sorts on that (`SortMemberPath`, the same mechanism the overlap
  column on "Name ≠ folder" has always used). Per tab: subtitle files **plus** videos for
  Subtitles - the size of the job in that folder - the season number for "Season number
  twice", and the episode-row count for "Dead ends". "Phantom seasons" keeps text sorting,
  because its finding is a folder name and there alphabetical is the right answer.
  Measured over the real 3,010 subtitle findings: `SortKey` comes out `Int32`, 0 to 370,
  and the top of the list is now 310+60, 208+52, 190+34, 150+26. Sorted as text the same
  eight rows were all `header says "en"…`, which never reached a number at all.

## [1.3.0] - 2026-07-30

### Added
- **The three-stage fallback now says so, on the console, in colour.** The stages were
  always there - `XDB`, then `X`, then compute it here - but a run that had silently
  dropped to stage 3 looked merely slow. Each check that drops a stage now prints one line:
  **yellow** for stage 2 (right answer, slow route) and **red** for stage 3 (the plugin did
  not answer at all). Silence means all five came off the database route. The same line is
  printed for "Episodes without a season", which until now only had the grey banner in the
  window. `Write-Host` is no use for this - the scans and the window run in runspaces with
  no host attached, so it would go to the information stream and nowhere a person can see
  it; `[Console]::ForegroundColor` writes to the process's own stdout.
  Verified by pointing the plugin calls at routes that cannot exist: all five recorded
  `stage 3, HTTP 404`, and the locally computed result was **the same 350 rows, split
  332 / 6 / 12** - which is the cross-check the paired routes exist for.
- **The state a scan records is cleared when it restarts.** Otherwise a refresh that goes
  well still prints the previous run's warnings and the plugin looks broken when it is not.

### Fixed
- **A series has no `SeriesName`, so seven rows showed a blank name.** The plugin is right
  to omit the field - a Series *is* the series - and the caller has to know that the name
  is then in `Name`. Fell out of running against the finished plugin rather than against
  the local fallback, which had been filling both fields from the same value.

## [1.2.1] - 2026-07-30

### Fixed
- **The dead-end check never looked at `ParentId`, and never at virtual rows.** Both were
  gaps that found nothing today and would have found nothing on the day it mattered either.
  Raised by the instance building the plugin, which spotted that `DanglingLink` is a single
  value while a vanished series makes **two** links dangle at once. Measured, and it does:
  the Young Sheldon row has `SeriesId` **and** `ParentId` pointing at the same missing
  series, so counting per link gives 2 where the answer is 1. It is now one finding per
  **item**, naming the first dangling link in the order `SeriesId` → `SeasonId` →
  `ParentId`. Nothing is lost - no item in the library dangles on `ParentId` or `SeasonId`
  alone, and one that did would still report, carrying that name.
  The scan also asked the server for `IsMissing=false`, which put the 4,648 virtual rows
  outside the orphan check although a virtual row can dangle just as well. It now fetches
  all 30,088 and decides "real" locally on `Path != null` - measured to be exactly the same
  25,440 rows, so the server-side filter bought nothing and cost completeness. Costs 3.9 s.
- **A season has no `SeasonId`, and reading it killed the whole scan silently.** Introduced
  by the fix above and caught the same evening: the link loop read each name off every item,
  which under StrictMode is an *error* rather than `$null`, and the driver's `catch` around
  `EndInvoke` turned that into three tabs reporting **0 findings** with no message anywhere.
  Now via `PSObject.Properties[...]`. Worth remembering that the symptom of a scan that
  throws is identical to one that finds nothing.

## [1.2.0] - 2026-07-30

### Added
- **Three tabs out of the old "Setup" tab, and a new check that had been finding nothing.**
  Setup mixed a layout fault, a duplicate-detection and a copy of tab 2 under a name that
  promised a configuration check. It is now four honest tabs:
  - **Phantom seasons (332)** - release folders Jellyfin took for a season.
  - **Season number twice (6)** - measured to be the *same* illness (one folder per episode,
    KontaktLos), only with a season number Jellyfin could read, so it gets a numbered season
    instead of a nameless one. Same cure: flatten.
  - **Dead ends (12)** - new. Three findings: a folder in the library out of which Jellyfin
    read **no file at all** (7), a season folder holding no video (4), and a row whose parent
    no longer exists (1). The seven are the ones that cost episodes: 9-1-1 S01-S04 and Lone
    Star S01-S03 sit on the disk with every episode in its own sub-folder and no `SxxExx` in
    the video file, so **142 episode rows carry only 64 files** and four whole seasons are
    reported missing while they are right there. Nothing in the tool showed that before.
  - **Subtitles** - what was left of Setup, under the name it always deserved.
  The old "Episodes without a season" group is gone: five of its six rows duplicated tab 2,
  and the sixth was a database leftover, now covered by Dead ends.
- **All three new tabs come out of ONE scan.** The same Series/Season/Episode lists answer
  all of them, so the rows carry the key of the tab they belong to and the bind splits them.
  22 s of HTTP once instead of three times - and per finding it tries the JFLint plugin
  first (`XDB`, then `X`). The endpoint now exists, and that is what it is worth: the whole
  scan takes **1.6 s** where the plain-HTTP route takes 22 s, which makes these the fastest
  of the ten tabs rather than the slowest.
  Deliberately **not** user-scoped: with a `userId` Jellyfin merges the per-folder series
  entries (measured 1,585 → 522) and six of the seven blind folders vanish, the seventh
  then reporting `ChildCount=10` and looking healthy.

### Changed
- **Language keys are named after their tab, not its position.** `Tab1Header` … `Tab7Hint`
  were the last thing in the tool still numbered by where it happens to sit; they are
  `TabMissingHeader`, `TabSubsScanTip`, `TabDeadEndGroupOrphan` and so on - **37 keys**
  renamed in both language files and every reference, verified by a growth count against
  the substitutions. Both files hold 155 keys, no gaps in either direction, and the format
  placeholders match key for key.
- **Six hand-written lists are gone.** The tab headers, the search-box lookup, the
  double-click / Ctrl+D / type-to-filter handlers and the auto-scan list all derive from
  `$script:tab_ui` now. Every one of them had already skipped a tab at least once. Two new
  guards make the next omission loud instead of silent: an unknown language key throws at
  start-up, and so does a tab that no scan fills.

### Fixed
- **Toolbar icons sat 2.6 px higher than their labels.** A horizontal `StackPanel` stretches
  its children, and a stretched `TextBlock` draws its text at the TOP of the space it got;
  the glyph box was 16 px for a 12 px glyph. `VerticalAlignment="Center"` makes it size to
  content instead, which drops the glyph by 2 px. Applied through two keyed styles, which
  also replaced the `FontFamily` and `Margin` repeated on 16 elements. The three ComboBox
  item templates keep their own - they were already centred and use a wider gap.
  Measured by rendering the real XAML offscreen at 6x and comparing the **ink**, not the
  boxes: glyph centre against text centre went from **-2.58 px** to **-0.58 px**. The box
  measurement says 0.0 both times and is worthless here - `PointToScreen` sees the line box,
  and the whole fault lives inside it. Two renders and a pixel scan were what settled it.

## [1.1.0] - 2026-07-30

### Added
- **The window title carries the version:** `Jellyfin Lint v1.2.0 - Missing episodes, …`.
  It comes from `$script:Version`, which is the only place the number is written down -
  the comment-based help used to carry a second copy that was already a release behind.
- **New tab 7 "Setup"** - faults in how the library is laid out rather than in single files.
  Three checks out of **one** query over every Season (9,906 of them, 8.6 s): release folders
  Jellyfin took for a season (**348** across 20 series), the same season number used more than
  once (6 rows, one series), and seasons with neither number nor path (6). The last group
  overlaps tab 2 deliberately, but per **series** instead of per file - and that is the point:
  for The Promised Neverland tab 2 showed 1 of 12 broken episodes, because the other 11 had
  been pulled into season 1 by the provider while still hanging off their phantom season. One
  row here says the whole series is off.
- **Two folder checks in tab 7, behind a "check folders" button.** They need the disk, not the
  API, so they are not part of the automatic refresh: **100 s** over 12,929 directories on 37
  library roots. First check - subtitles in a `Subs`/`Subtitles` subfolder, which Jellyfin
  **does not read at all** (`MediaInfoResolver` searches only the video's own folder, verified
  in the source): **2,568** found. Second - a VobSub `.idx` whose `id:` header names a
  different language than the file name, or none: **442**. ffmpeg reads the header, Jellyfin
  reads the name, so a contradiction shows a different language depending on the player.
  Both numbers are findings, not guesses; Avatar for instance has four `.idx` next to the
  video, two German and two English, none with a language tag, so Jellyfin lists four
  "Undefined" tracks.
  The first version took **450 s** and produced 8,709 rows: it walked every root twice, and
  it read `.idx` headers inside `Subs` folders too - where a missing language tag is normal,
  so 6,141 of those rows said nothing. One traversal per root and skipping the `Subs` folders
  for the language check brought it to 100 s and 3,010 rows.
- **Text that does not fit a cell now ends in an ellipsis and carries the full value as a
  tooltip.** Before, a long disk name or path was cut off mid-character with no hint that
  anything was missing. Applied from code to every `DataGridTextColumn` of every grid
  (**28 columns across 7 grids**) rather than as 28 identical XAML attributes, so a column
  added later is covered too. Verified by rendering the grid offscreen and looking at it:
  `Disk 1 - 18 TB - …` and `/_jellyfin.example/library-mnt/nas-example/S…`.
  Two nearby ideas are **not** possible here, measured rather than assumed: a *faded* edge
  instead of the ellipsis would need an `OpacityMask`, which replaces the ellipsis rather
  than complementing it and would blur short text as well; and a tooltip *only* where the
  text is really trimmed would need `TextBlock.IsTextTrimmed`, which does not exist in this
  WPF (.NET 10 exposes only `TextTrimming` - a style using it fails to load). Hence:
  ellipsis everywhere, tooltip everywhere.
- **Scan timing on the console, always on.** Two lines per tab and refresh: when its scan
  started, and when it ended with `scan x.x s  bind x.x s  n row(s)`. Scan and binding are
  timed apart because they have different causes - the scan runs in its own runspace, the
  binding cannot (WPF only touches its controls from the UI thread), so a long binding
  freezes every other tab's *display* even though their scans finished long ago. The tab
  name is printed in **English** regardless of the UI language, like every other console
  message, so a pasted log reads the same for everyone.
- WPF view: **sixth tab "Nicht zugeordnet"** - media folders that exist on the disks but no
  library covers. The blind spot it closes is the opposite of every other tab: those look at
  what Jellyfin *has*, this one at what Jellyfin never sees. A folder outside all libraries
  produces no entry, no mismatch and no missing episode - it is simply absent, and nothing
  says so.
  **Two groups in one grid**, both expanded and **both always shown, empty or not**, because
  it is the same fault seen from both ends. A group WPF simply drops when it has no rows
  looks exactly like a check that was never made, so an empty category carries one
  "— nichts gefunden —" row to keep its header on screen. The count therefore travels in the
  group name rather than an `ItemCount` binding, which would read (1) where the truth is (0);
  placeholder rows are flagged and excluded from the tab's own count, from double-click and
  from the toolbar. The two groups:
  - *Auf der Platte, in keiner Bibliothek* - with two levels: **Basis** = the whole folder
    is in no library (`…\J$\Docus`), **Auflösung** = the base folder is partly covered but
    this quality sub-folder is not (`…\Anime Movies\720p`).
  - *In Jellyfin hinterlegt, aber nicht mehr vorhanden* - paths a library still points at
    that are gone from the disk. Jellyfin walks into them on **every** scan and logs a
    `DirectoryNotFoundException` each time; measured on the live server: 3 such paths
    (`Docus/1080p`, `Docus/720p`, `Series/YouTube`). Locations outside the mapped shares -
    Jellyfin's own `collections` directory, mount points - are deliberately **not** checked;
    they are unreachable from here and reporting them would be a false alarm.

  Columns: level or library name, disk, **both paths**, sub-folder count and a video count one
  level deep - enough to tell "there is media in here" from "empty shell" without walking a
  whole disk over SMB. Both paths, because neither replaces the other: the Windows one is
  what Explorer opens, the Jellyfin one (`/_jellyfin.example/library-mnt/…`) is the string
  that stands in the library settings and the only one findable there - a share path is of no
  use when the entry has to be removed from a library. For a row in the lower group it is the
  location verbatim (verified against `/Library/VirtualFolders`); for a folder on disk it is
  what would have to be typed in to add it, derived through the same mapping the other way
  round. The search matches drive, Windows path and Jellyfin path alike. Double-click opens the folder; for a row in the lower group it says the
  folder is gone, which is the finding itself. Type to filter, Tab to jump to the search box.
  "Ordner öffnen" and "Ordner kopieren" work on this tab too and take the short way - the
  rows carry a finished Windows path, so no mapping is involved.
  Started **second**, not last (`0, 5, 1, 2, 3, 4`): the scan walks the file system and makes
  exactly one small API call, so its count is there almost immediately while the others are
  still querying Jellyfin. It survives their load: measured 0.66 s idle against 1.13 s with
  four bulk queries hammering the server in parallel.
  The scans are started in parallel and each has its own runspace, but that is a client-side
  statement only - the server serves them with limited concurrency. Four identical bulk
  queries took 1.21 s together where one alone takes 0.53 s: a speed-up of 1.78 against a
  theoretical 4, with every single query slowing to 1.15 s. A heavy tab therefore does slow
  the others down; it does not block them.
  (Nothing user-visible: the new scan first went in with German identifiers, which broke the
  file's convention of English code throughout; renamed, and two stale comments that still
  counted "four"/"five tabs" corrected.)
  Which names to look for comes from the **new `MediaFolders` setting in the config**, not
  from listing every top-level folder: the disks also carry `WindowsImageBackup`,
  `bitcoin-0.19.0.1` and `ebooks`, none of which belong in Jellyfin. A name absent from a
  share is skipped, so one list covers disks with different contents.
  Measured against the live library: 8 shares × 8 names = 64 checks in **0.7 s**, **0 findings**
  - everything configured is assigned. Verified against folders deliberately outside the
  libraries (`Pictures`, `Games`, `Music`, `ebooks`, `Audiobooks`): 7 rows with correct paths
  and counts; the quality level was verified against a simulated share, since the live library
  currently has no such case.
- WPF view: **fifth tab "Ohne Provider-ID"** - series and movies Jellyfin could not identify
  at all, i.e. carrying none of `Tmdb/Tvdb/Imdb/AniList/AniDb/AniSearch/TvRage/Zap2It`
  (`TvdbCollection`/`TvdbSlug`/`TmdbCollection` do not count - they only ever come along with
  a real id). Such an entry has no description, no images and no episode titles, and **no
  other tab notices it**: nothing is "missing" because without a provider there is no episode
  list to compare against, the files sit in proper seasons, and the folder name usually
  *matches* the derived name - which is precisely why the lookup failed. Found by the
  reported case `Batman.S01.1966…`, from which Jellyfin derives the series name "Batman S01"
  and finds nothing under it; the mismatch tab scores that at exactly 50 % overlap and its
  threshold excludes it. Measured against the live library: **190 entries** (147 movies,
  43 series). Flat list, sorted by the grid's own column headers, search over name and
  folder, double-click opens the folder, **Ctrl+D / context menu copies the diagnosis** (the
  same item diagnosis tab 4 uses - name, folder, Windows and Jellyfin path, ids, the
  library's active fetcher order and the NFOs found, which is exactly what an entry without
  any id needs). Queried without `userId`, like the mismatch scan, so merged and orphaned
  entries stay visible.
- **UI language files, `lang/en.json` and `lang/de.json`.** The window takes its texts from a
  table instead of hard-coded literals. English is the base *and* the fallback; on top of it
  goes the file for the system UI language, so a translation only has to carry the keys it
  actually translates. Precedence: `-Language` beats the config setting (`Language = 'de'`),
  the config beats the system language.
  - The XAML carries `{{Key}}` placeholders, filled at load time and XML-escaped on the way
    in - an `&` in a translation cannot break the markup. A missing key leaves its own name
    visible, so the gap shows itself instead of hiding.
  - **105 keys**, every one of them used and present in both files (checked mechanically:
    references in the XAML, in `$Lang.*` and in `Set-Status '<key>'` against the two JSON
    files, plus the `{0}`-placeholder sets per key). Labels used in several places share one
    key.
  - Verified offscreen against the live library in both languages: `Missing Episodes
    (lädt… 10 %)` / `Missing episodes (loading… 10 %)`, `Episode | Titel | Ausgestrahlt` /
    `Episode | Title | Aired`, `Geprüft & OK (0)` / `Checked & OK (0)`.
  - Two things this exposed: the system UI language here is **en-US**, so "default = system
    language" would have produced an English window - hence the config setting. And three
    labels in tab 1 were English inside an otherwise German window (the hint, "Title",
    "Aired"); they are German now.
- WPF view, "Name ≠ Ordner" tab: a second grid below the first for mismatches that were
  checked and are actually correct, so the upper list can be worked down to zero. Some
  rows are unavoidable false positives - e.g. the folder `Earthkiller.2011...` whose German
  distributor title really is "Die Entscheidung - Blade Runner 2" - and came back on every
  scan. Selected rows move down via "▼ Als OK markieren" together with a free-text reason,
  and "▲ Zurück nach oben" undoes it. The decision is stored in
  `Get-JellyfinMissing-MismatchOk.json` next to the script (gitignored), keyed by the item's
  own folder path (new `FolderPath` field on the scan rows) so it survives a reload: the
  scan result is split on bind into "still to check" (upper grid, drives the tab header
  count) and "marked OK" (lower grid, showing reason and date). Entries the scan no longer
  returns stay in the file but are not displayed, so a row that reappears stays suppressed.
  A `GridSplitter` between the grids sets how they share the height; the ratio is saved in
  the existing WPF state file and restored on open. Both grids share the tab's search box
  and the toolbar actions. Matching falls back to the bare folder NAME when the path does
  not match, so a release folder moved to another disk keeps its mark (its stored path is
  rewritten and saved); and stored entries the scan no longer returns are still listed -
  greyed out with "(fehlt)" in the type column - so they are visible and can be removed via
  "▲ Zurück nach oben" instead of piling up unseen in the file. Nothing is pruned
  automatically: an incomplete scan or an unreachable disk must never silently drop
  decisions.
- WPF view, "Name ≠ Ordner" tab: "Diagnose kopieren" (Ctrl+D or right-click, on either
  grid) copies everything needed to judge a mis-identification into the clipboard as one
  block: the FRESH item record (a direct `Items?Ids=` lookup - the bulk enumeration can
  serve stale names), original title/year, folder name, Windows and Jellyfin path, all
  provider ids, the owning library with its ENABLED metadata fetcher order (whichever
  provider is first won the match, so it shows whether an AniList/AniDB sentinel is needed)
  and the `.nfo` files in the folder with size, XML-vs-scene-text and any IMDb id found in
  them (a scene `.nfo` carrying a wrong IMDb link poisons the identification). The block is
  also written to the console. Several selected rows are copied at once, separated by a
  blank line and a rule; `/Library/VirtualFolders` is then fetched once for the whole
  selection instead of per row.
- WPF view, "Episoden ohne Staffel" tab: the same "Diagnose kopieren" (Ctrl+D / right-click).
  Jellyfin derives season and episode from the FILE NAME, so this variant of the block
  centres on naming: the file, the parsed numbers (both empty is the whole problem), how
  many files of that series are affected, the video count with a few sibling names to show
  the pattern, plus series provider ids, library fetcher order, `.nfo` files and paths. The
  library lookup and the `.nfo` summary are shared with the mismatch tab's diagnosis.
- WPF view: a warning banner "⚠ Library-Scan läuft… NN %" appears top-right, next to the
  tabs, while a Jellyfin library scan is running, and shows the scan's live progress
  percentage. During a scan the item counts can be incomplete (Video/Episode items are
  briefly de-indexed), so a count of e.g. 0 orphaned extras mid-scan is misleading. The
  scheduled task (`RefreshLibrary`) is polled every 5s in its own runspace so the call
  never blocks the UI (progress comes from the same response, `CurrentProgressPercentage`);
  a `DispatcherTimer` updates the banner text/visibility. Both are cleaned up when the
  window closes.
- WPF view: a third tab "Verwaiste Extras" listing extra/special-feature videos that
  Jellyfin scanned but never attached to a series (`Video` items with no `SeriesId`,
  e.g. an `extras` folder whose files hang unowned). It loads from its own background
  scan (`IncludeItemTypes=Video`), independent of the "Episoden ohne Staffel" scan
  (`IncludeItemTypes=Episode`), so each tab shows its own load percentage and binds as
  soon as its own scan returns - the extras scan is tiny and finishes almost at once
  while the episode scan of the whole library takes longer. Both run in their own
  runspace and are polled by one `DispatcherTimer`. Orphans are de-duplicated by path
  (the library returns each twice), theme videos are excluded, and rows are grouped by
  the release folder derived from the path. The tab has its own sort dropdown and search
  box (same design as the other tabs), shares the toolbar (open/copy folder and Everything
  act on the file's path; there is no series URL for an orphan), and its search term is
  preserved across a refresh (`-InitialFilter3`). This is why such files showed up under
  neither "Missing Episodes" nor "Episoden ohne Staffel": both only query `Episode`
  items, and extras are `Video` items.
- WPF view: the "Episoden ohne Staffel" tab now has its own series filter box (same
  whitespace-split AND search as the missing tab), plus type-to-filter and Tab-to-filter
  on its grid. The filter is attached to the tab's view once the background scan builds
  it, and the tab's filter box takes focus when the window opens on that tab.
- WPF view: the "Episoden ohne Staffel" tab header shows load progress as a percentage
  while the background scan runs ("… (lädt… 42 %)"), then the final count. Progress is
  reported from the scan through a thread-safe shared counter read by the poll timer.
- WPF view: the "Episoden ohne Staffel" tab now loads in the background. The window
  opens immediately (no longer blocked by the full-library scan); the tab header shows
  "(lädt…)" and fills in once the scan - run in a separate runspace and polled by a
  `DispatcherTimer` - completes. Cleaned up if the window is closed early.
- WPF view: the "Episoden ohne Staffel" tab has its own sort dropdown - by series name
  (A-Z) or by number of unassigned files (most / fewest first, the default being most
  first). Sorting reorders the series groups while keeping each series' files together.
- WPF view: a second tab "Episoden ohne Staffel" listing present episode files Jellyfin
  could not assign a season to (`ParentIndexNumber` is null) - the fixable cases where
  a release's numbering does not match the chosen episode order. Grouped by series with
  the file name; double-click opens the containing folder. The window is now a
  `TabControl` (tab 1 "Missing Episodes", tab 2 "Episoden ohne Staffel"), each header
  showing its count. There is no server-side filter for "null season", so all present
  episodes are scanned once (paged) - this adds a few seconds to opening/refresh. The
  active tab is preserved across a refresh (via the runspace return value); a fresh
  start always opens on tab 1.
- WPF view: an "Aktualisieren" toolbar button reloads the data from Jellyfin
  without restarting the script. It closes and reopens the window (position, size
  and zoom are restored from the state file) and re-applies the search term that
  was entered. Implemented by extracting the query/counts/row-building into a
  reusable `Get-MissingData` function and looping the window launch: the button
  signals a refresh via the runspace's return value (carrying the current filter
  text) and the caller re-queries and reopens until the window is simply closed.
- WPF view: the two "Everything" searches now prepend the `frfo:` filter to the
  search term (`-search "frfo:<term>"`), applied centrally in
  `Start-EverythingSearch` so both the series and season buttons use it.
- WPF view: the filter box gets keyboard focus when the window opens, so you can
  start typing to search immediately (set once in `ContentRendered`).
- WPF view: the sort dropdown now shows an icon per entry (Segoe MDL2 Assets: updown
  for A-Z, up/down chevron for ascending/descending). Items are bound from a small CLR
  type via an `ItemTemplate` (WPF data-binding to `PSCustomObject` is unreliable, and
  a `UIElement` as `ComboBoxItem` content renders blank in the selection box).
- WPF view: the window icon is set from the first existing icon file among
  `logo\jellyfin.ico|png` / `jellyfin.ico|png` next to the script (optional; skipped
  if none is present).
- WPF view: pressing `Tab` in the grid moves focus to the filter box (the read-only
  DataGrid otherwise consumes Tab for cell navigation).
- WPF view: type-to-filter. Typing while the grid has focus no longer triggers the
  DataGrid's built-in row type-ahead; the character is redirected into the filter box
  and focus moves there, so you can click a row and just start typing to search.
- WPF view: the series filter now splits the query on whitespace and matches only
  series that contain **all** terms (case-insensitive AND), e.g. `office us` matches
  `The Office (US)`.
- WPF view: the toolbar is now a real `ToolBar` with an icon per button (Segoe MDL2
  Assets glyphs) and separators grouping folder / URL / Everything actions.
- WPF view: the current zoom level is shown as a percentage in the top-right corner
  and updates live with every zoom change.
- WPF view: the window position, size and zoom level are remembered - saved to
  `Get-JellyfinMissing-WpfState.json` (next to the script, gitignored) on close and
  restored on next start. Position uses `RestoreBounds` and is discarded if it would
  land off-screen; a maximized window stores the maximized flag; a bad/missing file
  just falls back to the defaults.
- WPF view: `Ctrl` + mouse wheel zooms as well (layout-independent, unlike the
  "+" key), same 0.5x-3.0x range.
- WPF view: keyboard zoom - `Ctrl` + `+` / `Ctrl` + `-` scale the whole window
  (a `ScaleTransform` on the root layout), `Ctrl` + `0` resets to 100%. Both the
  main-row and numpad `+`/`-` keys work (the "+" key reports as `OemPlus` on some
  layouts). Range clamped to 0.5x-3.0x.
- WPF view: two "Everything" toolbar buttons that open Everything
  (`Everything.exe -newwindow -search "..."`) for the selected episode - by series
  name (derived from the release folder name: everything before the first year or
  `Sxx`) or by the full season folder name. Path via a new optional config value
  `EverythingPath`.
- WPF view: a toolbar with four buttons acting on the selected episode - "Ordner
  öffnen" (Explorer), "Ordner kopieren" (folder path to clipboard), "URL öffnen"
  (Jellyfin season link in the browser) and "URL kopieren". The folder/URL logic is
  factored into reusable STA-scope helpers shared with the double-click.
- WPF view: double-clicking an episode also prints the Jellyfin web link to that
  season (`<ServerUrl>/web/#/details?id=<SeasonId>&serverId=<ServerId>`) to the
  status line and console. It is emitted even when the season has no local folder
  yet, so it always works. `SeasonId` is now fetched with the missing episodes and
  the server id comes from the startup `/System/Info` call.
- WPF view: a status line at the bottom of the window plus console output
  (`[open-folder] ...`) for every double-click, tracing what happens - the Jellyfin
  path, the mapped Windows folder being opened, or the reason nothing opens (not on
  a row, no present episode in that season, no matching path mapping, folder
  unreachable, or the actual error). The double-click handler no longer swallows
  errors silently.
- WPF view: double-click an episode row to open that season's folder in Explorer.
  The missing episode is virtual, and seasons often have no folder of their own, so
  a present episode of the same series+season is looked up (`IsMissing=false`,
  `Fields=Path`) and the folder of its file is opened. Nothing happens if the season
  has no present episode (no folder). Jellyfin's Linux paths are mapped back to a
  Windows path via a new optional `GetPathMappings()` in the config (same NAS-share
  mechanism as the Notify-Jellyfin project); built only in WPF mode.
- WPF view: a sort bar (top, next to the filter) that reorders the series by
  missing episodes or total episode count - "Serie (A-Z)" (default), "Fehlend
  wenige/viele zuerst", "Episoden gesamt wenige/viele zuerst". Only the series
  groups are reordered; seasons and episodes keep their natural order within each
  series and the collapsible tree stays intact. Implemented by making the primary
  `SortDescription` a series-level value (same on every row of a series), so each
  series stays contiguous under its group.
- Series headers now show `<missing> / <total>` (e.g. `42 / 72 missing`). The total
  (present + missing episodes) comes from one bulk query over the Series items
  (`RecursiveItemCount`), which is fast and reliable. Per-season totals are not
  shown: there is no cheap bulk source for them and one request per series takes
  minutes on a large library, so season headers keep the missing count alone.
- A progress bar while reading from Jellyfin: the missing-episode query is now read
  in pages (500 at a time) using `TotalRecordCount`, so `Write-Progress` shows how
  far the read has got instead of a silent multi-second wait.
- `-OutView WPF`: a window with two collapsible levels - expand a series to see
  its seasons, expand a season to see its episodes (DataGrid grouped by series then
  season via nested WPF `Expander`s, shown in a dedicated STA runspace), plus a
  type-in filter on the series name.

### Changed
- **One naming convention, `Area_Role`, for all 46 `x:Name`s and the variables behind them.**
  `Grid_Unknown`, `Grid_Mismatch_Ok`, `Filter_Extras`, `Sort_Unknown`, `Warn_Unknown`,
  `Row_Mismatch_Top`, `Tab_Setup`, `Btn_Scan_Folders`, `Zoom_Label`, `Ok_Reason` - all verified
  unique - plus **217** variables: `$btn_mismatch_ok` instead of `$btnMmOk`, `$copy_diag_setup`,
  `$start_one_scan`, `$apply_stored_widths`, `$tab_order`.
  `Split4Top` and `Split4Bottom` named nothing but the tab's old number; they are
  `Split_Mismatch_Top` and `Split_Mismatch_Bottom`, and the existing state file was rewritten
  by hand - keys and values - so the script carries no compatibility code for either those or
  the column keys.
- **Code and comments are English throughout.** This session's own code had broken that rule:
  **98** German identifiers renamed (`$wurzeln`, `$dateien`, `$kopfZwei`, `$befund`) and every
  German comment translated. Checked three ways - identifier list, word boundaries over
  umlaut-free German words, and a scan for umlauts. The only umlauts left are the two
  transliteration tables, where they are the data.
- **A folder that no longer exists opens its nearest existing parent.** "Folder does not exist
  / not reachable" was all six open-folder paths had to say, which leaves you nowhere. Such a
  path is usually wrong only in its last part or two - a release folder renamed, a season
  folder never created, a quality subfolder removed - so the tool climbs to the nearest
  ancestor that does exist and opens that, naming both in the status line. Measured:
  `I$\Docus\720p` → opens `I$`; `I$\Series\720p\Gibt.Es.Nicht.S01\Season 3` → opens
  `I$\Series\720p`; an existing folder opens directly; an unreachable host still reports. It
  stops at the share root (`Split-Path` on `\\host\I$` returns nothing). All six call sites go
  through one `Open-FolderOrParent`.
- **The NFO line of the diagnosis is collapsed.** A season folder holds one scene `.nfo` per
  episode, all identical in size, kind and embedded id; spelling out twelve of them produced a
  **1,700-character** line that buried every other field. Grouped by (size, kind, IMDb id) it is
  **122** characters: `12x (6.880 B, Text, contains tt11418344), e.g. Queen.Zaza…S01E01…nfo`.
  A single file prints exactly as before, and genuinely different files still get their own
  entry - only the repetition is gone.
- **Nothing is named after its position any more.** The `x:Name`s were `Grid4` and `Grid4Ok`,
  which said nothing about what they hold; they are now `GridMissing`, `GridUnknown`,
  `GridExtras`, `GridMismatch`, `GridMismatchOk`, `GridNoId`, `GridOrphan`, `GridSetup`, and the
  same for `Filter*`, `Sort*`, `WarnUnknown`, `RowMismatchTop`/`Bottom` and `TabOrphan`. Checked
  first that no `ElementName` binding depends on them and that all 46 names stay unique.
  **306 variable references** went from camelCase to snake_case: `$grid_setup`,
  `$filter_unknown`, `$sort_extras`, `$view_mismatch`, `$tab_noid`, `$apply_sort_missing`.
- **The tab order lives in one line.** `$script:tabOrder` is applied at startup by reordering
  `TabControl.Items`; a tab missing from that list is a hard error rather than a silently
  dropped tab. **Correction to what the previous entry claimed:** the order is *not* stuck in
  the XAML. `TabIndex` does not reorder headers - that much was measured correctly - but
  `TabControl.Items` can be reordered at runtime, verified: A, B, C become C, A, B with
  `FindName` still resolving and content and selection intact.
- **The state files are `Jellyfin-Lint-WpfState.json` and `Jellyfin-Lint-MismatchOk.json`.**
  The existing files were renamed once and rewritten under the new column keys, so there is no
  compatibility code in the script; the old positional-list fallback in the width restore is
  gone as well. `Get-JellyfinMissing-WpfState.json` in the project folder is a leftover from an
  even earlier name that was never read - safe to delete.
  A **fifth** hand-written grid list turned up while doing this: the one that *saves* the column
  widths. `Grid7` was missing from it, so the Setup tab's widths were never written at all. It
  derives from the tab table now, like the other four.
- **Every tab element has a speaking name, and one table drives the generic loops.** `$grid5`
  said nothing about which tab it belonged to; `$gridNoId` does. **309 references** renamed -
  grid, filter, sort, view, applySort and the sort-state variables now carry the tab's name
  (`Missing`, `Unknown`, `Extras`, `Mismatch`, `NoId`, `Orphan`, `Setup`), the same names the
  scan table uses. The `x:Name` values keep their historic form (`Grid2`, `Filter2`, …): they
  are the XAML side **and** the keys under which column widths sit in the state file, so
  renaming them would drop every saved width. Verified the new table still yields exactly
  `Grid`, `Grid2`, `Grid3`, `Grid4`, `Grid4Ok`, `Grid5`, `Grid6`, `Grid7`.
  The seventeen-line `FindName` block is now one table, `$script:tabUi`, with the names
  resolved in a loop that **throws on a typo** instead of leaving a `$null` to surface later as
  a dead button. The three generic loops - ellipsis style, context-menu zoom, `LoadingRow`
  column widths - iterate that table instead of a hand-written list of grids, which is what
  silently skipped the Setup tab three separate times.
  Tab order is deliberately **not** in the table: WPF lays the headers out in the order the
  `TabItem`s appear in the XAML, and **`TabIndex` does not change that** - measured, headers
  with `TabIndex` 3, 2, 1 still come out in XAML order and setting it at runtime moves nothing,
  it only steers the Tab key. Reordering means moving one `<TabItem>` block, and that is now
  the whole job.
- **Tabs are addressed by NAME, not by position.** `$script:scans` is an ordered table keyed
  `Missing`, `Unknown`, `Extras`, `Mismatch`, `NoId`, `Orphan`, `Setup`, `SetupFolders`; the
  scan driver, `$bindScan`, the toolbar and the load lists all look up by key. Moving a tab
  is now a change to the XAML alone. Before, the order was encoded in **20 places** as a
  number, and `$btnRefreshTab` relied on tab position equalling scan position.
  This was not cosmetic - adding tab 7 had already broken three things that the rename
  exposed and fixed: "Aktualisieren" left the new tab out of its list, `$tabs.SelectedIndex
  -ge 1` ("any tab but the first") pulled the Setup tab into the file-based branch so
  *Ordner öffnen* acted on **tab 2's** selection, and the focus chain in `ContentRendered`
  fell through to tab 2's filter box for the Orphan and Setup tabs. The toolbar now says
  plainly when an action does not apply to the tab in front.
- **Tab 4 ("Name ≠ folder") got noticeably faster: 5.3 s -> 3.1 s**, with byte-identical
  output (72 rows compared row by row over every column, 0 differences).
  Two changes, both measured before being made:
  - **Diacritics are stripped with one regex over the whole string** instead of walking the
    characters in PowerShell. `FormD` splits an accented letter into letter + combining
    mark and `\p{Mn}+` removes exactly those marks. Over 4,000 titles: **582 ms character
    by character against 56 ms this way - 10.3x** - and the same output. Worth recording
    what did *not* help: a `StringBuilder` loop is only 1.2x (485 ms), so the cost is the
    per-character PowerShell loop itself, not the pipeline around it; and an ASCII fast
    path that skips normalisation entirely is no faster than just doing it (58 vs 56 ms).
    The same fix applies to `$squish`. This is the scan's biggest single item: three
    tokenize calls per item, ~11,600 strings per run.
  - **`$jaccard` uses a `HashSet`** instead of two `Select-Object -Unique` pipelines. Only
    1.35x on its own, but after the fix above it is the largest remaining item.
  The user-scoped "Name (user)" column was briefly dropped along the way and is **kept**:
  it costs 1.17 s of the 3.1 s, five times the unscoped query, and across the resting
  library it never differs (2,911 identical, 0 different, 1,063 blank) - but that measures
  the wrong moment. It earns its keep in the minutes after a fix, when the flat list is
  still stale and this column is what says the item is already done, which is exactly when
  this tab is open. And a blank is not nothing: it marks a merged non-survivor, true of 15
  of the 72 rows.
- **Tab 2 ("Episodes without a season") now asks the JFLint plugin, and got 200x faster:
  47 s -> 0.2 s.** What the tab looks for - episodes with no `ParentIndexNumber` - is not
  expressible through `/Items` (the parameter is `int?`, so `null` means "do not filter"),
  which is why every episode in the library used to be fetched and filtered here. The
  [plugin](https://github.com/MarcFauser/jellyfin-plugin-jflint) answers it on the server.
  Three stages, fastest first: `/JFLint/EpisodesWithoutSeasonDB` (straight from the
  database), `/JFLint/EpisodesWithoutSeason` (via `ILibraryManager`), and only then the old
  client-side scan. Stage 2 is not redundant - the database route is no promised plugin
  contract and a future schema change can take it away; stage 3 carries a server where the
  plugin is absent or disabled. All three were measured against 30,077 episodes and
  compared **row by row over all nine displayed columns, not merely counted**: 0.2 s / 2.9 s
  / 18.6 s, 0 differences.
  Two failure modes are handled explicitly, both of which would otherwise be silent: `200`
  with `[]` means the library is clean and is the answer we want, not a reason to fall
  through; and `401`/`403` **abort** instead of dropping to the slowest path, so a stale
  API key looks broken rather than merely slow. Only `HttpResponseException` carries a
  status code at all - a network-level failure is an `HttpRequestException` with no
  `.Response`, and reading it blind is a StrictMode error (measured, both shapes).
  Two things had to change beyond the fetch itself, both measured rather than assumed:
  Jellyfin's serializer **omits null fields**, so five of the six hits carry no
  `IndexNumber` at all and the property fill-up is now mandatory on the plugin path too;
  and `@(Invoke-RestMethod ...)` returns the whole array as **one** `Object[]`, so the
  count came out 1 instead of 6 - the call goes through `Invoke-WebRequest` and an explicit
  `ConvertFrom-Json`.
- **A fallback warns instead of staying quiet.** When the plugin does not answer, tab 2
  shows an orange line above the grid naming the reason (`HTTP 404`, `HttpRequestException`,
  …) and what it cost - falling back to `ILibraryManager`, or all the way to the old scan.
  The rows are identical either way, so nothing looks wrong; only the clock would have
  told, and nobody times a tab they are not waiting for.
- **The config settings are declared as C# types in `jf-lint-types.ps1`**, compiled on
  demand by the loader in that same file. Every setting is declared, including the optional ones
  nobody fills in. A hashtable with commented-out lines does not *have* those properties,
  and under StrictMode reading an absent property is an **error**, not an empty value -
  which is how a missing `MediaFolders` could take the whole tool down instead of just the
  tab that uses it. A declared type also fails loudly on a **typo** in a setting name (a
  misspelled hashtable key is silently ignored) and its types actually **bind**:
  `string[] MediaFolders` stays a string array, whereas `[int]$x = 5` on a plain PSObject
  happily becomes a string on the next assignment.
  **C# rather than a PowerShell class**, because a type from `Add-Type` is a real .NET
  type in the AppDomain and every runspace can resolve it by name - a PowerShell class
  lives in the session state of the file that declares it, and a fresh runspace cannot
  find it (*"Unable to find type"*). That is what lets `GetPathMappings` return a declared
  `JFLintPathMapping` even though it builds them inside `ForEach-Object -Parallel`; with a
  PowerShell class it had to fall back to `[PSCustomObject]`.
  Where a setting has a fixed set of values, C# offers an **enum**, which is strictly
  better than `[ValidateSet]`: PowerShell converts a string on assignment
  (case-insensitively), rejects anything else, `[enum]::GetNames()` can list the choices,
  and a nullable `enum?` still distinguishes "not set". No setting here needs one yet -
  `Language` deliberately stays a plain string, since its valid values are whatever
  `lang/*.json` exists.
- **`jf-lint-types.dll` is a build cache, not a source file** - git-ignored, and rebuilt
  automatically whenever the `.cs` is newer. Loading it costs ~16 ms; compiling costs
  ~400 ms and only happens after an edit. `-OutputAssembly` refuses to overwrite an
  existing file, so the stale one is removed first; if that fails because another jf-lint
  instance still holds it, the types are compiled into memory instead. A fresh clone has
  no DLL and simply compiles it once.
- **The config is checked at startup, against the settings the script actually uses.**
  A config file on disk can be older than the script, so the two cases are separated:
  a missing or empty **required** setting (`ServerUrl`, `ApiKey`) aborts with the name of
  the setting and the file; a missing **optional** one prints one line saying what will be
  skipped and is then filled in as `$null`, so the rest of the script reads every setting
  plainly instead of guarding each one. Verified with a pre-class config: five notes, then
  a normal run, exit 0.
  Deliberately **not** a version number in the config - that only works if it is
  remembered on every change, and nothing enforces that. The list of settings sits next to
  the code that uses them, so it cannot drift. A version would be the right tool only if
  the *meaning* of a setting changed rather than its presence.
- **Tab 2 ("Episodes without a season") pages in 5000s instead of 1000s** - 46.9 s down to
  37.5 s against the live library, same result. What it looks for, episodes with NO
  `ParentIndexNumber`, cannot be asked for server-side, so all 25,440 episodes have to come
  across; that is why it is the slowest of the six by a wide margin. Measured: 26 requests
  at 1000 took 46.9 s, 6 at 5000 took 38.0 s, 2 at 20000 took 35.0 s - so about 12 s of it
  is round trips and about 35 s is the server building the items, and only the first part is
  ours to save. 20000 would buy 3 s more and leave the tab at 0 % for half a minute; at 5000
  the percentage still moves five times.
- **`-SequentialScans`** (WPF only): load the tabs one after another instead of all at once,
  so each scan has the server to itself and the printed times say what it costs on its own.
  Slower in total; meant for measuring.
  What it measured on the live server - and it corrects two things said in this file before:
  | tab | alone | in parallel |
  |---|---:|---:|
  | 3 orphaned extras | 0.2 s | 0.6 s |
  | 6 unassigned | 0.7 s | 1.5 s |
  | 5 no provider id | 1.1 s | 2.1 s |
  | 1 missing episodes | 3.1 s | 5.3 s |
  | 4 name vs folder | 4.9 s | 9.3 s |
  | **2 episodes without a season** | **47.0 s** | **49.7 s** |
  | total | 57.0 s | **49.7 s** |
  They really do run side by side and finish staggered; each is 1.7-3x slower under the
  others' load, and the whole run is still faster in parallel. Tab 2 dominates with 47 of
  the 57 seconds - it is not waiting for tab 1 (which is done after 5.3 s), it is simply the
  expensive one.
- **The window title is `Jellyfin Lint` plus all five tab headers**, e.g. `Jellyfin Lint -
  Missing episodes (5107), Episodes without a season (12), Orphaned extras (0), Name ≠ folder
  (82), No provider id (164)`. It used to show the missing count alone, so the taskbar entry
  said nothing about the other four lists. Built from the tab headers themselves, so it
  follows them automatically - loading states included - and is refreshed when the content
  changes (a scan starting or binding, a row moved to the "checked & OK" list), deliberately
  **not** on every timer tick: the headers' percentage churns five times a second, and a
  taskbar entry flickering along with it is worse than a slightly stale number.
- **Everything meant for passing on is English now, whatever the window language is.**
  The console output, the Ctrl+D diagnosis block and the `Console`/`GridView` output no
  longer follow the UI language: a pasted log or diagnosis reads the same for everyone.
  - `Set-Status` takes a **key** plus format arguments instead of a finished string, looks
    the localised text up for the status line and the English one for the console mirror,
    and prints the latter as `[jf-lint] …` (the prefix was still `[jelly-tool]` from before
    the rename). For that, the plain English table is passed into the STA runspace next to
    the translated one - `Get-UiLanguage <dir> 'en'` returns exactly `en.json`.
  - 37 status messages moved into the language files; the 12 German ones among them
    (`Aktualisiere Tab…`, `Diagnose kopiert: …`, `Erst eine Zeile auswählen.` …) had never
    been translated. The diagnosis block's own labels stay hard-coded in English on purpose -
    they are not UI text, they are a report format.
  - The type column now carries two values: `Kind` is the translated label ("Film"/"Serie"),
    `Type` the language-independent `Movie`/`Series` the diagnosis and the library-fetcher
    lookup work with. Before, the diagnosis matched on `Kind -like 'Film*'`, so an English
    window would have looked up the wrong item type.
  - Verified against the live library: both diagnosis blocks (tab 4/5 item, tab 2 episode)
    come out fully English while the window runs in German, with the fetcher line resolved
    for both types (`Movies - Movie-Fetcher: TheMovieDb`, `Anime Series - Series-Fetcher:
    AniList > AniSearch > AniDB > …`), and `Set-Status` shows German in the window while the
    console says `[jf-lint] Refresh finished (12:34:56).`
- **Renamed to `jf-lint` (Jellyfin Lint).** The tool checks a library against what the
  metadata providers say and reports what does not line up - it never changes anything by
  itself, which is exactly what a linter does. "Missing" only ever described the first of
  five tabs. Renamed with `git mv` so the history follows:
  `Get-JellyfinMissing.ps1` → `jf-lint.ps1`, `-Config.ps1` → `jf-lint-config.ps1`,
  `-Config.template.ps1` → `jf-lint-config.template.ps1`,
  `-WpfState.json` → `jf-lint-state.json`, `-MismatchOk.json` → `jf-lint-mismatch-ok.json`,
  `list-missing.cmd` → `jf-lint.cmd`. All internal references, the launcher, the pre-commit
  hook and the docs follow.
  - `.gitignore` was updated **before** the rename and still lists the old names as well, so
    an older working copy cannot leak its API key.
- Console lines are prefixed **`[jelly-tool]`** instead of `[missing]`. The tag marks the
  tool's own output; it dates from when the script did nothing but list missing episodes.
  With five tabs it was simply wrong - "[missing] Verwaiste Extras" reads like a
  contradiction. Not `[jellyfin]` either: that would read like output from the server
  rather than from this tool. Three hard-coded spots.
- WPF view: the item diagnosis (Ctrl+D) no longer prints **"Name (User)"** for rows that
  cannot have one. The field only carries meaning where merging can happen: on a tab-4 row a
  blank value means "merged non-survivor". An item without any provider id is never merged,
  so the value could only ever be empty - those rows omit the property and the diagnosis
  leaves the field out. Absence now means "not applicable", blank keeps meaning "no
  user-scoped entry". Verified both ways: tab 5 prints `[Serie] Name: …`, tab 4 still prints
  `[Film] Name (o. User): … | Name (User): …`.
  - Dropped the "Inhalt" column from the new tab in the same pass. It was meant to show a
    series' season count from `ChildCount`, but that field comes back empty on this query -
    checked across all 43 unidentified series, **0 populated** - so the column was blank in
    all 190 rows. Deriving the counts works but costs **62 s** for 10358 seasons and 30817
    episodes, which would stall a tab that otherwise binds in seconds.
- WPF view: **every** tab now loads in the background, including "Missing Episodes". The
  window opens immediately and each tab header shows its own progress until its scan
  returns. All four tabs are driven by one table (`$script:scans`) plus `$startScans` /
  `$bindScan` / one polling `DispatcherTimer`, so the initial load, "Aktualisieren" (all
  tabs) and "Tab aktualisieren" (the active one) are the SAME code path and the window
  never closes to reload. Filter text, sort order, column widths, splitter position and
  the selected tab therefore survive a refresh by simply staying put, which also removes
  the machinery that used to shuttle them across the reload: the `-Rows`, `-InitialFilter`,
  `-InitialTab`, `-InitialFilter2/3/4`, `-InitialSort4Path` and `-InitialSort4Dir`
  parameters, the `Refresh`/`Filter`/`TabIndex`/… return object and the caller's
  reopen loop are gone. Net effect is less code than before.
  - Fixes a latent bug this deletes on the way: `Show-MissingWpf` is a *simple* function,
    so the undeclared `-InitialFilter4`, `-InitialSort4Path` and `-InitialSort4Dir`
    arguments the caller passed silently landed in `$args` instead of binding. Tab 4's
    search text and sort order were never actually restored across "Aktualisieren".
  - `-OutView Console` and `-OutView GridView` are unchanged and still use
    `Get-MissingData`; only the WPF path skips it. The background scan reports progress
    solely through its synchronized state hashtable - a background runspace has no console,
    so no `Write-Progress`/`Write-Host`, and no `exit` (which would kill the runspace and
    leave the tab stuck on "lädt…").
  - Verified against the live server: the new background scan returns byte-identical rows
    to the previous `Get-MissingData` (4912 rows, all labels and counters equal), and an
    offscreen end-to-end run of the real window confirms all four tabs bind, then a tab-1
    refresh keeps the grouping (2 levels), the sort (4 descriptions) and a working sort
    dropdown.
- WPF view: column widths are remembered per grid (all four tabs) in the existing WPF state
  file and restored when the window opens. Only columns whose `Width` is absolute are
  stored - dragging a column header makes that column absolute, so hand-adjusted columns
  come back while untouched star columns keep stretching with the window. The state file is
  written with `-Depth 4` for the nested `Columns` object; unknown or missing entries fall
  back to the XAML defaults, so a changed column set in a newer version is harmless.
- WPF view: the "Everything" buttons now always search, even when the selected
  season has no local folder (a fully virtual/missing season). Series search derives
  the on-disk series name from any present season of the series (falling back to the
  Jellyfin series name); season search uses the season folder name when it exists
  locally, otherwise "<series> Sxx".
- WPF view: the default sort is now "Fehlend (wenige zuerst)" (series with the
  fewest missing episodes on top) instead of "Serie (A-Z)".
- Continuous status feedback so the seconds after the read no longer look like a
  hang: a persistent "Missing episodes (aired): N" line, "Reading series totals..."
  (replacing the static 50% progress bar), and "Opening grid/window..." right before
  the multi-second, otherwise-silent window build. (The season folder path is, and
  stays, read lazily only on double-click - it is not part of this wait.)
- Replaced the `-GridView` switch with `-OutView Console|GridView|WPF`
  (`Console` is the default). `-OutView GridView` is the former `-GridView`.
- `list-missing.cmd` now opens the WPF view (`-OutView WPF`).

### Fixed
- **Ctrl+D on tab 2 took the window down with it.** `$copy_diag` serves tabs 2, 4 and 5 and
  ended with `Set-Status 'StDiagCopied' $sel[0].Folder`. Tab 4 and 5 rows carry `Folder`; tab 2
  rows carry `File` and `Series` instead. Until `$ErrorActionPreference = 'Stop'` reached this
  runspace that was a silent `$null` and the status line just showed nothing - with `Stop` it
  throws, and an exception in a key handler ends the **process**: the diagnosis was copied and
  printed, then the window was gone. The label now takes whichever of `Folder`, `File` or
  `Series` the row actually has, checked against all five row shapes the shared paths can see
  (tab 2, tab 4, the tab 4 OK list, tab 5, tab 7) - the old expression threw on two of them.
  This needed a `Get-Prop` **inside** the STA scriptblock: the file-scope one is invisible
  there, because functions do not travel into a runspace.
- **"Refreshing all tabs" was reported after the scans it announces.** The seven "scan started"
  lines are printed from their runspaces as they launch, so a `Set-Status` placed after
  `$start_scans` appeared below them. Status first, then start, for all three refresh buttons.
- **`$ErrorActionPreference = 'Stop'` in the WPF runspace - and the two bugs it found.** That
  scope had `Set-StrictMode` but not the preference; only the six scan blocks had both. A
  runspace inherits neither, so where most of the code lives a StrictMode violation was a
  **non-terminating** error: statement skipped, execution carried on, result quietly wrong.
  It surfaced one immediately - the tool died after two scans with *"The property 'Handle'
  cannot be found on this object"*. Scan entries get `Handle`, `Ps` and `Rs` only when a scan
  is **started**, and `SetupFolders` never starts by itself, so the timer's
  `if (-not $s.Handle -or $s.Bound)` had been reading a property that does not exist and
  leaning on the silent `$null`. Every entry now gets its full shape up front - same principle
  as the config class: declare everything, including what is not set yet.
  And a risk rather than a symptom: **`Start-Process` was unguarded in eight places** inside
  click handlers. Under `Stop` a failure throws, and an exception in a WPF event handler ends
  the **process** - a URL with no registered handler, or a folder that vanished between
  `Test-Path` and the call, would have taken the window down. All eight go through one
  `Start-Detached` helper that reports to the status line instead.
  Tested: seven scans bind, the window survives with both timers running, closing writes the
  state, and splitter plus column widths round-trip (400/200 and `Grid_Setup.Series` 271 both
  came back). **Not** tested, because it needs a mouse: toolbar buttons, context menus, Ctrl+D.
- **An unreadable companion file now stops the tool instead of being overwritten.** The state
  file and tab 4's "checked & OK" list were each read inside a `try { … } catch { }` that
  swallowed everything. Carrying on with the defaults is the dangerous half: closing the window
  then writes those defaults **straight over the file**, so a damaged but repairable one is gone
  - and the OK list is hand-curated, which makes it the worse loss. Both now stop with a message
  naming the file, the reason and what to do; nothing is written and the file is left exactly as
  it was. Verified: exit code 1, a clean message without a stack trace, the file byte-identical
  afterwards, and a normal start unaffected.
  Two things had to be fixed to get there. **Neither the file scope nor the STA runspace sets
  `$ErrorActionPreference = 'Stop'`** - only the six scan blocks do - so `ConvertFrom-Json` on a
  broken file left a *non-terminating* error behind, `$st` as `$null`, and every read below
  quietly returning nothing: the `catch` never fired. Both reads pass `-ErrorAction Stop`
  explicitly now; the missing preference in the STA runspace is a wider gap left for its own
  change. And a terminating error inside the runspace reaches the caller wrapped in a
  `MethodInvocationException`, which printed a stack trace and still **exited 0**; the caller
  unwraps the inner message and exits 1.
- **One missing key in the state file used to discard the entire restore.** Under `StrictMode`
  reading an absent property throws, and the restore block's single `catch` then threw away
  window size, zoom, splitter position **and** every column width - silently, over one key.
  Found while chasing a splitter position that reset itself: it happened in the moment between
  renaming a key in the code and rewriting the file. Every read now goes through a helper that
  returns `$null` for a missing key. Verified both directions: known values round-trip
  (splitter 333/111, `Grid_Setup.Series` 288), and with `Split_Mismatch_Top` deleted from the
  file the column widths still survive.
- **Dragging a column on the Setup tab was sluggish: 148 ms per drag step, now 12 ms.** WPF
  turns UI virtualization **off** for a grouped `ItemsControl`, so every step re-measured every
  realized row. `Grid`, `Grid2` and `Grid3` carry
  `VirtualizingPanel.IsVirtualizingWhenGrouping` - with a comment saying "same on the other
  grouped grids" - but `Grid6` and `Grid7` never got it. Measured at 348 rows, best of ten:

  | virtualization | ellipsis | zoom | per step |
  |---|---|---|---:|
  | off (before) | on | on | **148.4 ms** |
  | **on** | on | on | **9.2 ms** |
  | off | off | on | 79.0 ms |
  | off | on | off | 112.3 ms |

  So it is the virtualization, a factor of 16. The ellipsis/tooltip style roughly doubles what
  remains and the zoom transform adds about a third; both stay, they earn their cost.
  Two wrong turns worth recording: a first test that built the `DataGrid` **in code** showed no
  difference at all (7.8 vs 7.4 ms), because without the XAML's `Expander` `GroupStyle` WPF
  virtualizes anyway and the bug cannot reproduce; and this was never a tab-7 problem - with
  the same 348 rows `Grid6` was just as slow (273 ms). It only shows on tab 7 because tab 6
  normally holds four rows.
  `Grid6` and `Grid7` were also missing from `$applyStoredWidths`, so their stored column
  widths were restored from the state file and then lost again on the first realized row.
- **The Setup tab had none of the grid conveniences**, because it was added after the code
  that hands them out. It now has the **ellipsis + tooltip** on truncated cells, the
  **context menu**, **Ctrl+D** and **double-click to open the folder**, like every other tab.
  Three of the four were per-grid lists that simply did not mention `$grid7`; the pattern is
  the same one that bit the tab-order numbers, and the same lesson: a list of grids written
  out by hand silently skips the next one added.
  Column widths were **sluggish to drag** because all three columns were star-width - every
  pixel taken from one gets redistributed over the others, so the grip feels like rubber. The
  first two are fixed now (300 / 330) and only the path column is star, matching the other
  tabs. Ctrl+D copies the row itself instead of querying the server (tab 7's rows already say
  everything), and adds the Windows path where the row carries a Jellyfin one. Double-click
  needs its own handler here: the path is a Jellyfin one or already a Windows one depending on
  which scan produced the row, and the language-mismatch rows point at a file, not a folder.
- **Tooltips ignored the zoom level.** Like a `ContextMenu`, a tooltip is hosted in its own
  popup window and is therefore not a visual child of the `DockPanel` that carries the zoom
  transform - so at 140 % it still rendered at 100 %. Measured on screen: **282x26 px at
  both 100 % and 140 %**, against **394x36 px** once the transform reaches it. One implicit
  `ToolTip` style now applies the window's own `ScaleTransform`, covering every tooltip
  there is (cells and toolbar buttons alike). It reuses that same transform rather than a
  separate one - a `Transform` may have several parents, the tooltip is not a child of the
  zoomed panel so nothing scales twice, and `Set-Zoom` needs no extra bookkeeping.
  The context menus already had their own fix for exactly this; the tooltips were simply
  added later and missed it. Those menus now share the window's transform too, instead of
  carrying a `ScaleTransform` each that `Set-Zoom` had to keep in step - measured: a menu
  goes 235x33 px -> 329x46 px at 140 % and back to 235x33 when the zoom is reset, with no
  bookkeeping at all. `Set-Zoom` is down to setting one object.
- **Tab 6 could work with a phantom folder when `MediaFolders` is not configured.** The
  startup check fills an absent optional setting with `$null`, and `@($null)` is a
  **one-element** array holding `$null` - so the `Count -eq 0` guard did not fire and the
  scan went on to use `$null` as a folder name. Both `Mappings` and `BaseFolders` are now
  filtered rather than merely wrapped. Verified with a config that has no `MediaFolders`:
  the tab reports 0 rows and the other five are unaffected.
- **The scan timing never actually printed.** Both lines were formatted *inside* the
  `[Console]::WriteLine(...)` call, and inside a method call PowerShell splits the argument
  list on commas **before** the operator runs: `WriteLine("… {0} {1} {2}" -f $a, $b, $c)`
  parses as three arguments, so `-f` only ever saw `$a` while the format string still
  referenced `{1}` and `{2}`. That threw a FormatException on every single line, and the
  `catch { }` meant to tolerate a missing console swallowed all of them - the feature was
  dead from the day it was added and looked fine in the source. The string is now built
  outside the `try`, so a broken format is loud and only the one case worth ignoring (no
  console attached) stays quiet.
  Measured after the fix, and it settles the open question about tab 2: all six scans start
  within **74 ms** of each other, and tab 1's binding costs **1.6 s** of UI thread, not 40.
  Tab 2 shows no percentage for its first ~8 s simply because its first page of 5000 has
  not returned yet - and tab 1 happens to finish just before that. Nothing is waiting for
  anything.
- **`Set-StrictMode -Version Latest` everywhere, and the six latent bugs it found.** Set once
  per RUNSPACE, not once per file: the window and each of the six scans run in their own
  runspace and a runspace starts without it, so the line stands at the top of those
  scriptblocks too.
  Jellyfin **omits** a property instead of sending it as null, so under StrictMode a plain
  `$item.Foo` is an error for every item that happens not to carry `Foo` - and inside a
  `Where-Object` that error **silently drops the row**. Measured before the fix: tab 2
  returned **0 rows instead of 6**, tab 5 **103 instead of 154**, tab 4 **66 instead of 72**.
  Nothing looked broken; the lists were just short. Each scan now fills the fields it reads,
  once, right after paging, so the rest of the code can keep reading them plainly. An item
  with no provider id at all needed its own fix: its `ProviderIds` object is *empty*, and
  `.Properties.Name` on an empty collection is itself a violation - on exactly the items tab
  5 exists to find.
  The scan blocks also set `$ErrorActionPreference = 'Stop'`, so a future violation kills the
  scan instead of quietly shortening its list. Verified after: all six scans 0 errors and
  back to their old counts (4484 / 6 / 0 / 72 / 154 / 4), console mode 5036 lines and 0
  errors.
  Two config accesses were the same class of bug outside the scans: `$config.UserId` and
  `$config.UserName` are absent unless someone writes them.
- WPF view: **the context menu ignored the zoom** and stayed at 100 % however far the window
  was zoomed. Not a Windows quirk: the zoom is a `ScaleTransform` on the root `DockPanel`,
  and a `ContextMenu` is hosted in its own popup window, so it is not a visual child of that
  panel and the transform never reaches it. Each menu now carries its own `ScaleTransform`,
  and one `Set-Zoom` function keeps window, menus and the percentage label in step (the three
  call sites - Ctrl +/-/0, Ctrl+wheel, and the restore from the state file - go through it).
  Measured offscreen: at 100 % the menu asks for 213.9 × 33.0, at 140 % for 299.4 × 46.2 -
  a factor of 1.40 in both directions - and returns to 213.9 × 33.0 on reset.
- WPF view: **tab 5's folder column could not be resized any more**, and the cause was a
  regression from dropping the dead "Inhalt" column. Column widths were stored as a
  positional list, so removing the third of four columns handed its 90 px to "Ordner" -
  whose `MinWidth` is 200. The column therefore displayed at 200, wrote the 90 straight back
  on every close and could never recover. Two changes, because one alone would only paper
  over it:
  - Widths are now keyed by the column's **binding path** (`Kind`, `JellyfinName`, `Folder`
    …) instead of its position, so adding, removing or reordering a column can no longer
    shift the values onto their neighbours. Files still in the old positional form are read
    by index and rewritten by name on close - nothing has to be thrown away.
  - A stored width **below the column's own `MinWidth` is discarded**. WPF cannot produce one
    by dragging, so it can only be stale or bogus, and applying it is exactly what made the
    column stick.
  - Verified as a full round trip against the live library: the old file restores Grid2's
    dragged 700 px unchanged while tab 5's stale 90 is dropped (the column stretches again,
    444 px), the state is rewritten by name, a drag to 700 px is saved and comes back at 700.
- WPF view: the diagnosis printed a **blank `IDs`/`SeriesIds` line instead of `(none)`** for
  exactly the items that tab 5 is about. An item without a single provider id still carries a
  `ProviderIds` object - an empty one - which is truthy but joins to an empty string, and the
  fallback hung off the property rather than the joined text. Reported from the live library
  (seven Deep Space Nine season folders).
- WPF view: **restored column widths never reached the screen.** Saving was correct (the
  state file held the dragged width), but a `DataGridColumn` only accepts a new `Width`
  once the grid has laid out real cells - before that it keeps showing its `MinWidth` and
  the assignment is silently lost. The grouped tabs start with every group collapsed, so
  no cell exists at startup and the width was gone by the time one did. The stored widths
  are now re-applied from `LoadingRow`, which fires exactly when the first row and its
  cells are created; once per grid, so a column dragged since is never reset. Measured
  offscreen with the real state file (`Grid2` = 90 / \* / 700): before the fix the column
  sat at its `MinWidth` of 200 through binding, tab switch and expanding; after the fix it
  is 700 as soon as the first group is expanded.
  - Same root cause as the "horizontal scrollbar in tab 2" report: with the columns stuck
    at their minimums nothing overflowed, so the scrollbar disappeared - which looked like
    the scrollbar was fixed when in fact the widths were being lost.
- WPF view: the status line kept saying "Aktualisiere Tab…" after the run had long
  finished - the scan timer stopped without ever reporting the end. It now writes
  "Aktualisierung fertig (HH:mm:ss)" when the last scan binds.
- WPF view: column widths were saved from `ActualWidth`, which is only computed once a grid
  has actually been laid out. A tab not opened during the session therefore reported its
  `MinWidth`, and closing the window **overwrote the stored widths with the minimums** -
  most visible on tabs 2 and 3, which are easy to never visit. The widths now come from
  `Width.Value`, which is what dragging a column header sets and is correct whether or not
  the tab was ever shown. Verified by round-trip against the real window: widths set to
  111/222 (tab 2) and 133/244 (tab 3) are saved and restored exactly, while untouched star
  columns stay star.
- WPF view, "Missing Episodes" tab: grouping was applied from a
  `Dispatcher.BeginInvoke(..., ContextIdle)` callback, i.e. at the *lowest* dispatcher
  priority, so whether the tab ended up grouped at all depended on when the dispatcher
  happened to go idle. It is now applied synchronously right after a forced
  `$grid.UpdateLayout()`, which realizes the rows and measures the columns just as well
  but at a deterministic point. (The reported "no longer grouped" case could not be
  reproduced here - the offscreen render was correctly grouped both ways - but a
  mechanism whose outcome depends on dispatcher scheduling is not worth keeping.)
- WPF view: "Tab aktualisieren" on the "Episoden ohne Staffel" and "Verwaiste Extras" tabs
  showed wrong content, lost the sort order, and left the sort dropdown and the search box
  dead until the window was reloaded. Two independent causes:
  1. The tick handler was created with `GetNewClosure()`. A closure gets its own private
     module scope, so *even* `$script:view2 = ...` inside it never reached the real script
     scope - `applySort2` and the `Filter2` text handler, which live out there and read
     `$view2`, kept acting on the previous view forever. (Verified: assigning `$script:x`
     inside a `GetNewClosure()` block leaves the outer `$x` untouched, while the same
     assignment from a plain scriptblock updates it.) The handler is now a plain
     scriptblock and its per-refresh state (`tabIdx`/`tabRs`/`tabPs`/`tabHandle`/`tabTimer`)
     is script-scoped instead of captured.
  2. Sorting happened *before* `ItemsSource` was assigned. Replacing an already-bound
     `ItemsSource` makes the DataGrid drop the incoming view's `SortDescriptions`; the very
     first bind keeps them, which is why the order was right at startup and wrong after
     every refresh. Both tabs now bind first and sort afterwards.
  The same bind-then-sort mistake in the lower "Geprüft & OK" grid of tab 4 is fixed too -
  it lost its folder sort on each refresh of that tab. Tab 4's upper grid was already
  correct, which is why only tabs 2 and 3 were visibly affected.
- WPF view: the "Episoden ohne Staffel" tab sorted episodes lexicographically by the
  `EpisodeLabel` string, so e.g. "E146" came before "E40" within a series. Rows now also
  carry a numeric `EpisodeNo` field, and both the initial sort and the sort dropdown's
  secondary key use it, so episodes within a series are ordered numerically. Rows with no
  episode number sort last.
- WPF view: the "Verwaiste Extras" tab no longer lists extras that are actually attached
  special features. When a series is spread across multiple folders, Jellyfin's broken
  merge (10.11) de-attaches such extras so they surface in the flat `Video` query with an
  empty `SeriesId` even though they are still owned by a folder item and listed in its
  `/SpecialFeatures`. The scan now cross-references each candidate against its owning
  series/movie (found by longest path prefix, queried WITHOUT a userId so non-survivor
  folder items are included) and drops any that are that owner's special feature. The
  cross-reference only runs when candidates exist, so healthy libraries pay nothing;
  genuinely loose extras (no owning folder) stay listed.
- WPF view: the "Episoden ohne Staffel" tab's filter text was lost on refresh. The
  refresh return value only carried tab 1's search term; it now also carries tab 2's
  (`Filter2`), which is restored into the tab's filter box on reopen (threaded through
  `Show-MissingWpf` as `-InitialFilter2`, same as `-InitialFilter` for tab 1). The
  caret is placed at the end of the restored text when the window opens on tab 2.
- Unaired episodes are no longer listed. Despite `IsMissing=true`, Jellyfin still
  returned episodes with a future air date and ones with no date at all (TBA);
  these are now filtered out by `PremiereDate` (kept only if it is a real date,
  today or earlier). The filter runs before the counts, so a series that only had
  future/TBA gaps disappears and the `<missing> / <total>` totals cover aired
  episodes only.
- WPF view: column widths (Episode 100, Aired 100, Title fills) collapsing to the
  ~20px minimum. With groups collapsed at load the DataGrid realizes no rows, so it
  could not size the columns. The data is now bound FLAT first (rows realize, columns
  size), then grouped once the grid has rendered (`ContentRendered`); the widths
  persist and virtualization stays on, so it is fast on large libraries. `MinWidth`
  per column is kept as a safety net.
- WPF view: the toolbar buttons now act on the currently active tab. On the "Episoden
  ohne Staffel" tab they previously operated on the (hidden) missing-episodes selection
  and appeared to do nothing. They now use the selected file's own data: open/copy its
  folder (via the real path), open/copy its **series** page URL (these files have no
  season), and Everything-search its release folder / series name. `SeriesId` was added
  to the tab's rows so the URL buttons work.

### Performance
- WPF view: **`VirtualizingPanel.IsVirtualizingWhenGrouping="True"` on the three grouped
  grids.** WPF disables UI virtualization for a grouped `ItemsControl` by default, so
  grouping the ~4900 rows realized everything. Measured with a realistic window
  (1795x1188 at 140 % zoom): grouping alone took **9.150 ms**, and the whole stretch from
  "100 %" to visible data **11.227 ms**. With the attribute set: grouping **1.199 ms**,
  total **2.729 ms**. This was the actual cause of the 8-10 s wait, not the scan.
  - Note for future measurements: an earlier probe put grouping at ~530 ms because it ran
    in a small window at 100 % zoom. The cost scales with how many rows fit on screen -
    measure at the size the tool is actually used at.
- WPF view: the pause between "100 %" and the count appearing on the "Missing Episodes"
  tab is roughly halved - measured on the live library (4912 rows), from **5.669 ms down
  to 2.872 ms**. Three changes:
  - All four `applySort*` blocks now wrap their `SortDescriptions` rewrite in
    `DeferRefresh()`. Each individual `.Add()` on a bound view re-sorts and re-renders
    every row, so the four keys meant four full sorts; measured 1364 ms versus 416 ms
    deferred (3 runs each). This also makes every use of the sort dropdown ~3x faster.
    Sorting itself dropped from 3.318 ms to 1.341 ms in the first-load path.
  - The series-totals query (`RecursiveItemCount` over all 530 series, ~740 ms) does not
    depend on the episode query, so it now runs in its own runspace CONCURRENTLY with the
    paging loop instead of after it. By the time it is collected it is usually already
    done. Scan tail after 100 %: 2.045 ms down to 1.107 ms.
  - The progress percentage only ever tracked the paging loop and then sat at 100 % while
    filtering, totals and row building continued. Scans can now report a named phase via
    `$State.Phase`, which the tab header shows instead: `(filtern…)`,
    `(Serien-Gesamtzahlen…)`, `(Zeilen aufbauen…)`.
  - Verified end-to-end afterwards: 4912 rows, 2 grouping levels, 4 sort keys, sort order
    correct (`SeriesMissing` monotonic, season/episode ascending within each series), and
    the sort dropdown still acts on the bound view after a refresh.

## [1.0.0] - 2026-07-14

### Added
- `Get-JellyfinMissing.ps1`: lists the episodes Jellyfin knows are missing from
  the collection via the Jellyfin API
  (`GET /Items?IncludeItemTypes=Episode&IsMissing=true`). These are the virtual
  placeholder items (`LocationType = Virtual`) Jellyfin greys out when "Display
  missing episodes within seasons" is enabled on the TV library.
- User-scoped query: resolves a Jellyfin user (config `UserId`/`UserName`, else the
  first administrator) because a user-less `/Items` query can silently omit items.
- Specials (season 0) are excluded by default; `-IncludeSpecials` includes them.
- `-GridView`: shows the result in an interactive, sortable/filterable
  `Out-GridView` window instead of the grouped console output.
- Configuration via `Get-JellyfinMissing-Config.ps1` (`GetConfig()`) with
  `ServerUrl`, `ApiKey` and an optional `UserId`/`UserName`; `ServerUrl`/`ApiKey`
  can be overridden per parameter.
- Connection test against `GET /System/Info` on startup.
- `install-git-hooks.ps1` and the `_git_hooks/pre-commit` guard that aborts a
  commit changing `Get-JellyfinMissing.ps1` without a `CHANGELOG.md` entry.

### Notes
- Missing **movies** (sequels / "part 2") are intentionally out of scope: Jellyfin
  does not create virtual missing-movie items and its collections only list movies
  you own, so the data does not exist server-side. Finding missing sequels needs an
  external source (TMDB collections, i.e. what Radarr does).

[Unreleased]: https://example.com/compare/v1.0.0...HEAD
[1.0.0]: https://example.com/releases/tag/v1.0.0
