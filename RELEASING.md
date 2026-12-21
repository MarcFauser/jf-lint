# Releasing

Releases are built by GitHub Actions from a clean checkout and published with both zips
attached (decided 2026-12-20):

* **`.github/workflows/release.yml`** runs for a pushed tag `vX.Y.Z`. It checks that the tag is
  the `<Version>` in `JfLint.csproj`, runs `.github/scripts/Invoke-ReleaseBuild.ps1` - publish
  once with the release layout below, pack both zips (`New-ReleaseZips.ps1`, which refuses
  anything listed under "What must never go in it"), unpack and start each one
  (`Test-ReleaseZip.ps1`) - and takes the release notes from the version's section in
  `CHANGELOG.md` (`Get-ReleaseNotes.ps1`).
* **Updates are automatic, behind the same test** (decided 2026-12-21; until then merging a
  Dependabot pull request by hand was the approval). Dependabot (`.github/dependabot.yml`) opens
  ONE pull request a week for a newer .NET SDK in `global.json`, NuGet packages and GitHub
  Actions together - a multi-ecosystem group, because separate pull requests tested side by side
  would move main under each other. `.github/workflows/dependency-update.yml` then:
  1. merges the pull request into the current main and runs `Invoke-ReleaseBuild.ps1` on it,
     read-only;
  2. squash-merges, only if main and the pull request are still what was tested;
  3. calls `dependency-release.yml`, which raises the patch version, writes the CHANGELOG entry
     (`Step-PatchVersion.ps1`) and, for the SDK and the packages, tags and releases. It is
     called, not triggered: a merge made with GITHUB_TOKEN starts no push workflow.

  A red test leaves the pull request open, and that is the only case that needs a person: fix it
  on the pull request, or merge by hand - `dependency-release.yml` also runs for a push to main.
  An update of the workflows alone changes nothing that ships, so it gets a version and no
  release. The small zip does not need a rebuild for runtime fixes - it runs on the installed
  .NET 11 Desktop Runtime and picks up its newest patch by itself; the standalone zip carries its
  runtime and does. Major updates of the SDK and the packages are ignored: a new .NET major is a
  new target framework, which is a change made by hand. Major updates of the Actions are not:
  they are how the workflows move to a newer Node.
* To release by hand: raise the version as for every commit, push, then
  `git tag vX.Y.Z` and `git push origin vX.Y.Z`.

## The release layout

Both zips come from ONE publish, `dotnet publish JfLint/JfLint.csproj -c Release -r win-x64
-p:JfLintReleaseLayout=true`, and unpack to the same folder structure:

```
jf-lint.exe  jf-lint-cli.exe  jf-lint.dll  jf-lint.deps.json  jf-lint.runtimeconfig.json
jf-lint-config.template.csx  README.md  CHANGELOG.md  LICENSE  THIRD-PARTY-NOTICES.txt
lang\        en.json, de.json
bin\         Roslyn, SQLite with its e_sqlite3.dll
bin\dotnet\  the .NET runtime - the standalone zip only
```

Measured for 7.4.0 with the .NET 11.0.1 runtime:

| | zip | files | unpacked | needs |
|---|---:|---:|---:|---|
| `jf-lint-vX.Y.Z-win-x64.zip` | 5.3 MB | 19 | 13.3 MB | the .NET 11 **Desktop** Runtime |
| `jf-lint-vX.Y.Z-win-x64-standalone.zip` | 75.4 MB | 303 | 175.3 MB | nothing |

*Desktop* Runtime, not the plain one: this is WPF. A user who has the wrong one gets a message from
the host, not from the tool.

**How each part gets where it is** - all of it through the .NET host's own mechanisms, none of it
through code in the tool:

* **`jf-lint.dll` and the two `.json` files sit next to `jf-lint.exe`** because the host looks for
  them there.
* **`jf-lint-cli.exe` is the same app host as a console program.** `jf-lint.exe` is a window
  program, and Windows does not attach a window program to the console it was started from:
  measured in real console windows on 2026-12-21, its log did not appear and the shell did not
  wait, from cmd and from pwsh alike - and the `jf-lint.cmd` the zips carried until 7.2.2 only
  added the wait and the exit code, not the output. A console program gets all three. The target
  `JfLintCreateCliAppHost` in `JfLint.csproj` makes it with the SDK's own `CreateAppHost` task,
  `WindowsGraphicalUserInterface` off and everything else as for `jf-lint.exe`, so it runs the same
  `jf-lint.dll` with the same version, icon and .NET search options.
* **The packages are in `bin\`** because the target `JfLintPackagesToBin` in `JfLint.csproj` puts
  `bin\` in front of each package file's `DestinationSubDirectory`. The SDK copies the file there
  and writes the path into `jf-lint.deps.json` as `localPath`, and the host loads it from there
  and puts the folder of every native file on the native search path. That needs the .NET 11
  SDK and host: `release/10.0.1xx` of the SDK writes no `localPath`.
* **The runtime is in `bin\dotnet`** because `AppHostDotNetSearch` is `AppRelative;Global` and
  `AppHostRelativeDotNet` is `bin\dotnet`. The standalone zip finds its own runtime there; the
  small zip has none and falls through to the installed one. `New-ReleaseZips.ps1` copies the
  runtime the SDK bundles, as a .NET root with its license files, and keeps WPF's and WinForms'
  messages in English and German only (the other twelve languages were 204 files): German
  reaches the window, a text box's menu says Kopieren and Einfügen.
* **Roslyn's translations are not shipped at all** (`SatelliteResourceLanguages` is `en`). Its
  messages only appear in the "does not compile" error, which goes into the log, and the log is
  always English; `ConfigLoader` formats it with the invariant culture. `lang\` is not their
  place either: it holds the tool's own translations, JSON files the tool reads itself.
* **The tool finds its own folder** by walking up from `jf-lint.dll` to the folder holding both
  `jf-lint-config.template.csx` and `lang\en.json` (`Paths.cs`). In a release that is the folder the dll is in;
  in a development build it is four levels up; in a probe that loads the dll into pwsh it is the
  tree being tested. Config, cache, lists and history live there.

`Test-ReleaseZip.ps1` checks exactly these points for each zip, from the host's traces and from a
run against a server that does not exist: `jf-lint.exe` is a window and `jf-lint-cli.exe` a
console program, the config compiles (Roslyn from `bin\`), the cache is written beside the exes,
the scan run by `jf-lint-cli.exe` ends at the missing server with exit code 1, and for both exes
hostfxr and the Desktop runtime come from `bin\dotnet` or from an installed .NET, as the zip says. Broken on purpose before
it was trusted: without `bin\dotnet` the standalone zip fails the two runtime checks, without
Roslyn's C# assembly the small one fails the three that need the config to compile.

SQLite is only written by the window after a scan, which no headless start reaches, so the zip is
started a second time with **`--selftest`** (since 7.2.0): it writes one run into a throwaway
history database beside `jf-lint.exe` with the same `HistoryStore.Record` the window uses, reads
it back and deletes the file. Without `bin\e_sqlite3.dll` exactly that check fails, and the
message names the cause: `DllNotFoundException: Unable to load DLL 'e_sqlite3'`.

**And it starts the zip the way a new user does** (since 7.4.0): `jf-lint.exe` without a config,
then with a typo in it. Both have to come up as a message box, whose text the script reads before
it closes it - a window program has no console, and until 7.3.4 both starts ended without a word.
The third start, `jf-lint-cli.exe --scan` without a config, must end without one: a dialog there
would hang every script. No start is waited for longer than 30 s. The control is the 7.3.0 zip,
which fails exactly the two message-box cases.

### Licenses of what the zips carry

`THIRD-PARTY-NOTICES.txt` names every package that puts a file into the zips, with its license, and
holds the license texts (MIT, Apache-2.0 with SQLitePCLRaw's NOTICE, SQLite's). `New-ReleaseZips.ps1`
reads the packages from `jf-lint.deps.json` and the license from each package's nuspec, and refuses
to pack when a row is missing or says something else. Dependabot updates are released without a
person looking, so that is what stops a new transitive package or a changed license: the pull
request stays open, and the notices are extended there. Broken on purpose before it was trusted -
a missing row, a wrong license and a missing text each stopped it.

### Why not a single file any more

Until 7.1.2 the standalone zip held one self-contained single-file exe built with
`IncludeAllContentForSelfExtract`. Roslyn needs its reference assemblies as files, so the bundle
could not run in place: on the first start it unpacked all 426 files, 146.5 MB, into
`%TEMP%\.net\jf-lint\<hash>\` and ran from there. That put the tool's own dll somewhere other than
the zip, which `Paths.cs` then had to cover with an extra start at the exe's folder, and the .NET 11
SDK already called the switch a legacy mode (NETSDK1244). The layout above gives every assembly
a real path without unpacking anything, and both zips are the same program.

> **`Basic.Reference.Assemblies` was never an alternative.** It ships the base class library;
> `jf-lint-config.csx` says `using JfLint;` and implements `IUserConfig`, which are types out of
> *this* assembly.

## What goes in the zip

| in | out |
|---|---|
| the published output | `acceptance/` — it needs a live server |
| `lang\en.json`, `lang\de.json` | |
| `jf-lint-config.template.csx` | `tmp/` |
| `README.md`, `CHANGELOG.md`, `LICENSE`, `THIRD-PARTY-NOTICES.txt` | `PORTING.md`, this file |
| | `jf-lint.cmd`, `build.cmd` — the starters of a working copy |

`New-ReleaseZips.ps1` refuses anything else at the top level.

## What must never go in it

Everything the tool writes beside itself, and all of it is gitignored — so a workflow that packs
from a clean checkout cannot pick it up. That is a reason to pack from the checkout, not a reason
to skip the check; the full list is `$never` in `New-ReleaseZips.ps1`. The ones that matter:

* `jf-lint-config.csx` — **holds the API key**
* `Jellyfin-Lint-WpfState.json` — window geometry, harmless but personal
* `Jellyfin-Lint-MismatchOk.json` and the other `…Ok.json` lists — name folders on the author's disk
* `jf-lint-history.db` — the findings of every run

**And the history.** It was rewritten on 2026-07-30 to take local paths out of it. Before the
first push to a public remote, that wants checking rather than trusting — the project memory
holds the list of which placeholder stands for which real name.

## The rest of the workflow

* **`windows-latest`.** WPF builds nowhere else.
* **The version comes from `JfLint.csproj`** (`<Version>`), and `AppInfo` reads it back off
  the assembly, so the tag, the title bar and the log line cannot disagree. A release tag
  should match it rather than be typed a second time.
* **Nothing here builds without a Jellyfin server**, so the acceptance harness cannot run in
  CI. A workflow can compile and it can pack; it cannot prove a check still returns the right
  rows. That stays a local step, and the release notes should say which run it was verified
  against.
