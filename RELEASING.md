# Releasing

Releases are built by GitHub Actions from a clean checkout and published with both zips
attached (decided 2026-12-20):

* **`.github/workflows/release.yml`** runs for a pushed tag `vX.Y.Z`. It checks that the tag is
  the `<Version>` in `JfLint.csproj`, publishes both shapes below, packs each with `lang\`,
  `jf-lint.cmd`, the config template, `README.md`, `CHANGELOG.md` and `LICENSE`, refuses to pack
  any of the files listed under "What must never go in it", and takes the release notes from the
  version's section in `CHANGELOG.md` (`.github/scripts/Get-ReleaseNotes.ps1`).
* **Updates are semi-automatic.** Dependabot (`.github/dependabot.yml`) opens a pull request for a
  newer .NET SDK in `global.json` or a newer NuGet package. **Merging it is the approval**:
  `.github/workflows/dependency-release.yml` raises the patch version, writes the CHANGELOG entry
  (`.github/scripts/Step-PatchVersion.ps1`), tags and calls the release workflow. The
  framework-dependent zip does not need this for runtime fixes - it runs on the installed
  .NET 11 Desktop Runtime and picks up its newest patch by itself; the standalone zip carries
  its runtime and needs the rebuild. Major updates are ignored: a new .NET major is a new target
  framework, which is a change made by hand.
* To release by hand: raise the version as for every commit, push, then
  `git tag vX.Y.Z` and `git push origin vX.Y.Z`.

What follows is what was measured before the workflow was written.

## Which build

Three shapes, all measured against this repository - on .NET 10, before the move to .NET 11 in
7.1.0; the workflow prints the size of each zip it builds:

| | files | size | needs |
|---|---:|---:|---|
| Debug, what runs while developing | 7 | 12.2 MB | the .NET 11 SDK to produce |
| **Release, framework-dependent** | 33 | **18.4 MB** | .NET 11 **Desktop** Runtime on the machine |
| Release, self-contained single file | 2 | **151.6 MB** | nothing |

Both of the release shapes work. They are a real choice, not a formality:

**Framework-dependent** is eight times smaller, and the runtime it needs is a normal Windows
install that many machines already have. But *Desktop* Runtime, not the plain one — this is
WPF, and the plain runtime is not enough. A user who has the wrong one gets a message from
the host, not from the tool.

**Self-contained single file** is one file that runs anywhere and needs nothing installed.
Its 151.6 MB is the entire runtime plus WPF plus Roslyn.

### The single-file build needs one switch, and without it it is not merely worse

`IncludeAllContentForSelfExtract` is set in `JfLint.csproj`, conditional on
`PublishSingleFile`, so the ordinary build is untouched. It is not a tuning knob:

* **Without it the tool cannot work.** Roslyn compiles `jf-lint-config.csx` at startup and
  needs reference assemblies as *files*; a bundled app has none. Measured before the switch
  existed: `no trusted platform assemblies - the config cannot be compiled`.
* **And it cannot even be built.** The single-file analyzer raises IL3000 on the
  `Assembly.Location` that the config cache compares against, and this project treats
  warnings as errors, so the publish fails outright.

With it, the bundle unpacks to a per-version temp directory on first run, every assembly has
a path again, and the config compiles exactly as in a normal build:

| | |
|---|---:|
| first run — unpacking, plus compiling the config | 2.40 s |
| every run after that | 0.44 s |
| the framework-dependent build, for comparison | 0.45 s |

So the cost is paid once and the tool is then as fast as any other build.

The .NET 11 SDK warns about the switch (NETSDK1244: a "legacy compatibility mode", prefer the
in-memory default). The warning does not fail the publish, and the reason above still holds: the
in-memory default leaves Roslyn without reference assemblies as files.

> **`Basic.Reference.Assemblies` is not needed**, and would not have been sufficient on its
> own. It ships the base class library; `jf-lint-config.csx` says `using JfLint;` and
> implements `IUserConfig`, which are types out of *this* assembly. Providing those would
> have meant embedding a reference assembly of the tool itself as a resource. The
> self-extraction switch makes the whole question go away.

## What goes in the zip

| in | out |
|---|---|
| the published output | `acceptance/` — it needs a live server |
| `lang\en.json`, `lang\de.json` | |
| `jf-lint-config.template.csx` | `tmp/` |
| `jf-lint.cmd` | `PORTING.md`, this file |
| `README.md`, `CHANGELOG.md` | |

The layout is flattened: the published files sit next to `jf-lint.cmd` and `lang\`, and
`jf-lint.cmd` starts a `jf-lint.exe` beside it before it looks for `JfLint\bin\Debug\...`. The
tool finds its root as the directory holding both `jf-lint.cmd` and `lang\en.json`, walking up
from the assembly's folder first and the exe's folder second (`Paths.cs`). The standalone build
needs the second: it loads its assemblies from the directory it unpacks itself into, measured as
`%TEMP%\.net\jf-lint\<hash>\jf-lint.dll`, which is not where the zip was put. Measured on
2026-12-20 for both shapes, packed as the workflow packs them and started from `C:\Windows`
through `jf-lint.cmd`: each compiled the config beside it and wrote the cache there.

## What must never go in it

Three files, and all three are already gitignored — so a workflow that packs from a clean
checkout cannot pick them up. That is a reason to pack from the checkout, not a reason to
skip the check:

* `jf-lint-config.csx` — **holds the API key**
* `Jellyfin-Lint-WpfState.json` — window geometry, harmless but personal
* `Jellyfin-Lint-MismatchOk.json` — names folders on the author's disk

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
