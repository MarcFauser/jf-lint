# Porting jf-lint from PowerShell to C#

Working document for the rewrite. The PowerShell tool in the parent directory stays the
working one until this can replace it; git carries the rollback.

## Why

Not speed, and not taste. Of eight real bugs in one evening of work on the PowerShell
tool, five were dynamic-typing traps a compiler refuses to compile:

| | cost |
|---|---|
| `@(@('a','b'))` flattens when it holds ONE element, so `$m[0]` was a *character* | both language files destroyed, restored from HEAD |
| `$OFS` joins member enumeration into a string | an HTTP 400 on a `userId` parameter |
| the comma binds tighter than `/` | one hour, and a new entry in the traps file |
| `-f` split by the comma inside an argument list | a formatting error that read as "too few arguments" |
| a here-string `''` is not an escape | two broken changelog entries |

The other three - a silently ignored `Fields` value, a refresh fired before empty folders
were deleted, an XAML block removed by index instead of by anchor - were reasoning and
ordering faults. **C# removes a category, not the class.** The experience itself is not
lost: it lives in the global rules, where it also serves the other PowerShell projects.

## What exists

```
csharp/
  jf-lint.cmd        three-stage launcher
  build.cmd          rebuild while editing
  jf-lint.ps1        stage 3 - compiles the same sources with Add-Type, no SDK needed
  JfLint/
    JfLint.csproj
    Program.cs       entry point, apartment handling, staleness check, --scan
    Log.cs           levels, counters, console + sink for the tab
    Paths.cs         finds the project root from all three launch directories
    Config.cs        the settings, read from ../jf-lint-config.json
    Lang.cs          en.json with the chosen language laid over it, per key
    JellyfinClient.cs  synchronous reads off the API, one HttpClient per run
    Row.cs           the finding row every tab binds to
    ScanState.cs     progress, readable while a scan runs
    Scans/
      ServerLogScan.cs   ported check 1 of 11
```

### The launcher, measured

| stage | precondition | time |
|---|---|---|
| 1. `jf-lint.exe` | a build exists | **~190 ms** |
| 2. `dotnet build` | the SDK | 6.2 s first, 2.4 s incremental |
| 3. `pwsh` + `Add-Type` | nothing | 2.0 s first, **~640 ms** cached |

`dotnet run file.cs` is deliberately not a stage: it needs the SDK exactly like
`dotnet build`, so it could never be reached in a case stage 2 did not already cover.

Stage 1 does not build first, because an incremental build that finds nothing to do still
costs 2.4 s against 190 ms for the start. The exe compares its own timestamp against the
sources instead and says `run build.cmd`. **A version number would not work here** - it
lives in the csproj and does not change when a source file is edited, so it would only
detect anything if something bumped it on every change, and nothing enforces that.

## Constraints the sources must respect

`Add-Type` does not read the csproj, so anything the csproj would supply has to be in the
source or stage 3 breaks on exactly the machines it exists for. Each of these failed a
build before it was found:

1. **`ImplicitUsings` is off** and every `using` is written out. With it on, a missing
   using builds fine as an exe and fails only where there is no SDK.
2. **`#nullable enable` at the top of every file**, else `CS8632` on the Add-Type route.
3. **File-scoped namespaces** mean the launcher must pass `-Path` with the file *list*.
   Concatenating the files puts the second file's `using` directives after a namespace
   declaration, which does not compile.
4. **`bin\` and `obj\` excluded** everywhere they are enumerated: the SDK generates `.cs`
   files there that would be compiled twice and always look newer than the cache.
5. **No `InvariantGlobalization`.** It was set, and it was the same mistake in reverse: the
   exe would have been the only build with an invariant `CurrentUICulture`, so it would
   have come up English on a German machine while stage 3 came up German. Numbers are
   formatted with `InvariantCulture` explicitly where it matters, which is the part that
   actually had to be guaranteed.
6. **`jf-lint.ps1` has no `param()` block.** Measured 2026-08-02: PowerShell binds named
   parameters *before* anything reaches `ValueFromRemainingArguments`, so `--out` is read
   as `-out` and dies with *"the parameter name 'out' is ambiguous, possible matches
   -OutVariable -OutBuffer"*. Dropping `[CmdletBinding()]` does not help - the binder tries
   the same thing. Only a script with no `param()` at all passes every token through
   verbatim in `$args`. This broke stage 3 for `--out` and would equally have broken
   `--verbose`, `--warning`, `--error` and anything else prefix-matching a common
   parameter; stage 1 was unaffected, which is exactly why it had to be measured on both.

### The reference set, which took four attempts

* `-ReferencedAssemblies` **replaces** PowerShell's default set rather than extending it.
  Passing only the WPF assemblies loses `System.Threading`, and a plain `lock` then fails
  with *Missing compiler required member 'System.Threading.Monitor.Exit'*.
* Omitting it keeps the defaults but WPF stays invisible (`CS0234` on
  `System.Windows.Controls`) even after `Add-Type -AssemblyName`.
* The four WPF assemblies must go in **by path**: their short names resolve to 4.0
  reference assemblies and the build dies with `CS1705`. Everything else takes **short
  names**, which cannot go stale the way a hard-coded path list would.

### No NuGet, ever

`Add-Type` cannot restore packages, so one `PackageReference` would break stage 3.
`System.Text.Json`, `HttpClient` and `System.Text.RegularExpressions` are in the runtime
and cover what the tool needs. This is why `Log.cs` is hand-rolled rather than Serilog.

## Ported so far

| check | PowerShell | C# | rows |
|---|---:|---:|---|
| **Server log** (`--scan log`) | 1.6 s | **0.3 s** | 49, every field of every row identical |

Verified on 2026-08-02 by `..\tmp\check-csharp-log.ps1`: both run against the same server
minutes apart, then all seven fields of all 49 rows are compared with `-cne`, which is
case-sensitive - `-ne` on strings is not, and would have hidden exactly the kind of
difference this is looking for. Stage 1 and stage 3 were compared against each other as
well, because they are two different compilers reading the same source.

Timings, same scan: exe 0.3 s, Add-Type 0.4 s; wall clock 0.5 s / 0.8 s cached / 1.8 s
compiling all eight sources cold.

**Details that look arbitrary are load-bearing** and were kept deliberately: the two spaces
before the repeat count, the timestamp cut to the minute, the count sorted as
`999999 - n`. Each one is a field the comparison checks, and each one would have shown up
as a difference. Two places needed a decision rather than a translation, both noted in the
source: PowerShell's `Group-Object` is case-insensitive (matched with
`StringComparer.OrdinalIgnoreCase`) and its `Sort-Object` is not stable, where LINQ's
`OrderBy` is - so ties come out in a defined order now instead of an arbitrary one.

## Still to port

The other ten checks. One at a time, each measured against the harness before the next is
started.

**The harness is the reason this is feasible.** `..\tmp\check-xaml.ps1`,
`check-scans.ps1` and `check-lang.ps1` test the *output* - row shape, group counts,
resolved names, language symmetry - not the implementation. They run against the C#
build unchanged and are the acceptance test for every ported check.

> **They are not in git.** `tmp/` is gitignored, so the acceptance harness lives one
> `Remove-Item` away from being gone. Worth moving somewhere versioned before the port
> leans on it much harder than it already does.

### Agreed UI details not yet built

The window does not exist yet, so these are decisions rather than code:

* **App log tab**, header `App log (412/3/1)` - lines, warnings, errors. All three numbers
  always shown including zeros, so the position always means the same thing.
* **Each number in its own colour**: the count neutral, warnings yellow, errors red. A
  `TabItem.Header` takes any element, so this is a `TextBlock` with three `Run`s rather
  than one coloured string.
* **Rows coloured by level**, the same `DataTrigger` technique as the duplicate-episode
  shading, on `Level` instead of `Shade`.
* **Selectable and copyable**: needs `SelectionMode="Extended"` and
  `ClipboardCopyMode="IncludeHeader"` - without the latter Ctrl+C copies nothing.
* The tab is named **App log** because a **Server log** tab already exists; two tabs with
  "log" in the name say nothing about whose log each one is.

`Log.cs` already carries the counters, the snapshot and the `Written` event for this. The
event is raised **outside** the lock on purpose: a subscriber marshalling onto the UI
thread would otherwise hold it while the dispatcher waits, and the next line would
deadlock against it.

### Config - the earlier plan here was wrong

This file used to say *"`..\jf-lint-config.ps1` stays PowerShell; the launcher dot-sources
it and hands the values over."* That cannot work, for two separate reasons, and both were
found by opening the file rather than by thinking about it:

1. **Stage 1 is a plain exe.** Dot-sourcing needs pwsh, so the exe would have to start
   PowerShell just to learn a server URL - half a second, and a dependency on precisely the
   thing the exe exists to avoid.
2. **`GetPathMappings()` is not values, it is code.** It runs `net view` against the NAS,
   reads a `drive-info.txt` off every admin share, and does it inside
   `ForEach-Object -Parallel`. Nothing can parse that out of a file; it has to be
   reimplemented in C# whatever the config format is. "The config stays PowerShell" was
   never an option, only a sentence.

**So: `..\jf-lint-config.json`**, read with `System.Text.Json` (in the runtime, no package),
comments and trailing commas allowed. `jf-lint-config.template.json` is versioned, the real
file is gitignored beside `jf-lint-config.ps1`. Required settings are checked at start
rather than where they are first used - the PowerShell version once ran a complete pass and
only then died on a setting it needed at the end.

`..\jf-lint-types.ps1` disappears entirely: it exists only because PowerShell has no types,
and in C# the config is an ordinary class. That also removes its DLL cache and its
gitignore entry.

**Open, and the user's call:** for as long as both tools exist there are two config files
holding the same four values. Nothing changes them from one month to the next, so the
duplication is cheap - but if it is not wanted, `jf-lint-config.ps1` can become a shim that
reads the JSON and fills `[JFLintConfig]` from it, leaving one source of truth. That would
touch the working PowerShell tool, which is why it has not been done.

#### Where the path mappings go, since JSON cannot hold them

Right: `GetPathMappings()` does not fit in the JSON, and it would not fit in any config
format, because it is not configuration. Splitting it says so plainly - three values and
one procedure:

| today, in `GetPathMappings()` | goes to |
|---|---|
| the NAS host name | **config** |
| the mount prefix Jellyfin sees the shares under | **config** |
| the name of the marker file at each share root, today `drive-info.txt` | **config** |
| enumerate the admin shares, read that file off each, pair the two paths, sort | **C# code** |

So the procedure moves into the class that needs it and the three constants become three
more properties on `Config`. They are **not** in `Config.cs` or the template yet, on
purpose: nothing reads them until the tabs that resolve paths are ported, and a setting
that exists before its reader does is a setting nobody can check is right.

The `-Parallel` block does not survive either, and does not need to: the whole thing is
~0.3 s of waiting on SMB, which is what `Parallel.ForEach` is for.

## Where this ends up: the root, not a subdirectory

`csharp/` is scaffolding for the port, not the shape of the finished thing. When the C#
replaces the PowerShell it moves up and takes the names with it.

The subdirectory exists for one concrete reason: **the names collide.** The root already
has a `jf-lint.cmd` and a `jf-lint.ps1`, and they are the tool the user runs today. Two
files cannot have one name, so until the C# can actually replace them, it lives one level
down.

What goes away at that point: `jf-lint.ps1` (368 KB), `jf-lint.cmd`, `jf-lint-types.ps1`
and its DLL cache, `jf-lint-config.ps1`, and their two gitignore entries.

Two things need touching in the same move, both cheap and both easy to forget:

* `Paths.cs` finds the root by looking for `jf-lint.cmd` **and** `lang\en.json` together.
  That test works today precisely because `csharp\` has the first and not the second - once
  everything is in one directory it wants a different marker.
* The paths in this file and in the check scripts are written relative to `csharp\`.

**It is checked in from the first commit** because that is the rollback. A rewrite that
lives only in the working directory has no way back to the last state that ran, and this
one is going to be wrong several times before it is right.

## Cross-platform: no

Avalonia XPF is commercial, from EUR 9,500 per application. Avalonia UI is free but a UI
rewrite rather than a port - different XAML dialect, different namespaces. And the
question does not arise anyway until the rest of the tool stops being Windows-bound:
counted in the PowerShell version, 44 call sites for Everything.exe, 31 UNC shares, plus
Explorer calls and the path mapping that translates the server's Linux paths to Windows.
