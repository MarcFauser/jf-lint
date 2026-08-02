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
    Program.cs       entry point, apartment handling, staleness check
    Log.cs           levels, counters, console + sink for the tab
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

## Still to port

Everything. The order is one check at a time, each measured against the existing harness
before the next is started.

**The harness is the reason this is feasible.** `..\tmp\check-xaml.ps1`,
`check-scans.ps1` and `check-lang.ps1` test the *output* - row shape, group counts,
resolved names, language symmetry - not the implementation. They run against the C#
build unchanged and are the acceptance test for every ported check.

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

### Config

`..\jf-lint-config.ps1` stays PowerShell and keeps its values; the launcher dot-sources it
and hands them over. `..\jf-lint-types.ps1` disappears entirely - it exists only because
PowerShell has no types, and in C# the config is an ordinary class. That also removes its
DLL cache and gitignore entry.

## Cross-platform: no

Avalonia XPF is commercial, from EUR 9,500 per application. Avalonia UI is free but a UI
rewrite rather than a port - different XAML dialect, different namespaces. And the
question does not arise anyway until the rest of the tool stops being Windows-bound:
counted in the PowerShell version, 44 call sites for Everything.exe, 31 UNC shares, plus
Explorer calls and the path mapping that translates the server's Linux paths to Windows.
