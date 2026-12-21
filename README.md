# jf-lint (Jellyfin Lint)

A friend asked me whether I could help him with his Jellyfin library, and that is how this
project came about.

A Windows tool that looks at a Jellyfin library the way a linter looks at code: one tab per
check, each listing what is wrong and where. Missing episodes were the first check; today there
are more than thirty - titles that are really file names, folders whose name and match disagree,
duplicates, entries gone from disk, one folder per episode, bad releases, incomplete collections,
files without an audio track in a chosen language, files Jellyfin never read, the server log and
more. Each tab explains itself in its hint.

It reads Jellyfin over its API and, where the JFLint plugin is installed, over the plugin's
routes, which answer the heavier checks in a fraction of the time. Without the plugin the tool
computes the same finding itself and says so in the tab.

## Download

Every [release](https://github.com/MarcFauser/jf-lint/releases) carries two zips:

- `jf-lint-vX.Y.Z-win-x64.zip` - small; needs the
  [.NET 11 Desktop Runtime](https://dotnet.microsoft.com/download/dotnet/11.0) on the machine
- `jf-lint-vX.Y.Z-win-x64-standalone.zip` - the same plus the .NET runtime, so it needs nothing
  installed

Both unpack to the same layout: `jf-lint.exe`, `jf-lint-cli.exe` and `jf-lint.dll` at the top
next to `lang\` and the config template, everything else in `bin\` (the standalone zip keeps its
runtime in `bin\dotnet\`). Unzip, set up the config as below, and start `jf-lint.exe` for the
window; `jf-lint-cli.exe` is the same program for the command line (see Usage). The tool runs
from where it was unpacked and writes its config cache, lists and history there - so unpack it to
a folder you may write to, not to `C:\Program Files`. Without a config, or with a mistake in it,
`jf-lint.exe` says so in a message box instead of opening the window.

The programs are not code-signed, so Windows may stop the first start with "Windows protected
your PC": *More info*, then *Run anyway*. To check a download first, compare
`Get-FileHash <zip>` with the SHA-256 that the release page shows next to each file.

## Requirements

- Windows, and the .NET SDK to build it (the tool targets `net11.0-windows`) - or a release zip
- A Jellyfin API key (Dashboard -> API Keys)
- Optional: the JFLint plugin on the server, for the fast routes and the removal actions

## Setup

1. Copy the config template and fill in your values:

   ```powershell
   Copy-Item jf-lint-config.template.csx jf-lint-config.csx
   ```

   `ServerUrl` and `ApiKey` are required; everything else may stay null. The config is C#,
   compiled when the tool starts, so an edit takes effect on the next start without a build.
   `GetPathMappings()` maps Jellyfin's server paths to Windows paths, so a double-click can
   open a folder in Explorer - see the template. The real config is git-ignored.

2. (Optional) Install the git hook that guards the changelog:

   ```powershell
   ./install-git-hooks.ps1
   ```

## Usage

From a release zip, `jf-lint.exe` opens the window. In a working copy of this repository,
`jf-lint.cmd` does the same and builds once if there is no exe yet:

```bat
jf-lint.cmd                                  rem the window; builds once if there is no exe
build.cmd                                    rem build after a source change
```

On the command line, for scripts and checks, use `jf-lint-cli.exe`. It is the same program
built as a console program, so its log appears in the console, the shell waits for it, and the
exit code is 0 or 1. `jf-lint.exe` is a window program: Windows does not attach it to the
console it was started from, so from a console it shows nothing and the shell does not wait.
In a working copy, `jf-lint.cmd` hands the command line to `jf-lint-cli.exe` by itself.

```bat
jf-lint-cli.exe --scan mismatch                  rem one check; the log says how many rows
jf-lint-cli.exe --scan mismatch --out rows.json  rem ... and the rows themselves, as JSON
jf-lint-cli.exe --scan mismatch --diag           rem the copyable diagnosis of the first rows
jf-lint-cli.exe --scan filetitle --stage 3       rem skip the plugin route, compute it here
jf-lint-cli.exe --scan audiolang --audio-language de   rem files without a German audio track
jf-lint-cli.exe --selftest                       rem writes and reads a throwaway history database
```

`--lang en|de` picks the language, `--days N` how much server log the log check reads,
`--audio-language` which language the audio check looks for (else `AudioLanguage` from the
config). From the command line that check may take the slow HTTP route, like its button in the
window. The scan keys are the ones in `JfLint/Scans/ScanRegistry.cs`.

## More

- [CHANGELOG.md](CHANGELOG.md) - what changed, per version
- [HISTORY.md](HISTORY.md) - why the tool is built the way it is
- [PORTING.md](PORTING.md) - the C# rewrite: the decisions and their measurements
- [acceptance/README.md](acceptance/README.md) - the checks run against a live server
- [ARCHITECTURE.md](ARCHITECTURE.md) - the PowerShell tool this replaced, removed on
  2026-09-23; kept for the Jellyfin behaviour it records

## License

[GNU Affero General Public License v3.0](LICENSE), like the
[JFLint plugin](https://github.com/MarcFauser/jellyfin-plugin-jflint). The release zips also carry
Roslyn, Microsoft.Data.Sqlite, SQLitePCLRaw and SQLite under their own licenses, see
[THIRD-PARTY-NOTICES.txt](THIRD-PARTY-NOTICES.txt).
