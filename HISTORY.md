# History

A narrative log of how this project came to be. The structured, versioned list of changes
lives in `CHANGELOG.md`; this file records the reasoning - in particular the paths that were
tried and abandoned, which is the part nobody can reconstruct from the code afterwards.

Paths here are placeholders (`nas-example`, `_jellyfin.example`). The real ones live in
`jf-lint-config.ps1`, which is not in the repo.

## 2026-07-14 - one question, one script

It started as a single question: *which episodes does Jellyfin itself think are missing?*
Jellyfin already knows - with "Display missing episodes within seasons" enabled it creates a
virtual item for every episode the provider lists but the disk does not have. Those greyed-
out entries are visible in the web UI one series at a time, which is useless for deciding
what to go and find. `GET /Items?IsMissing=true` returns all of them at once.

Two things were decided on the first day and have held since.

**Movies are out of scope, and that is not laziness.** A series has a numbered episode list
at the provider, so Jellyfin can fill the gaps with virtual items. A movie has no such
container - Jellyfin does not treat TMDB collection membership as a target set. Checked
rather than assumed: `IsMissing` for `Movie` returns 0, and the children of every BoxSet are
exclusively present files. Finding missing sequels needs an external source (what Radarr
does) and would be a different tool.

**Future and TBA episodes are filtered out client-side.** `IsMissing=true` is documented to
mean aired episodes, and does not: it also returns episodes dated in the future and ones
with no date at all. Left in, the counts are meaningless - whole series show up as
"missing" that simply have not been broadcast yet.

## 2026-07 - from one list to a window with tabs

The console output answered the original question and immediately raised others. Every time
a number looked wrong the cause turned out to be a *different* fault in the library, and each
one wanted its own list. That is where the tabs come from; they were not designed as a set,
they accumulated one investigation at a time:

- *Episodes without a season* - files that are present but that Jellyfin could not place.
- *Orphaned extras* - extra videos attached to no series, visible nowhere in the UI.
- *Name ≠ folder* - a detected name that barely matches the folder, i.e. a probable
  mis-identification.
- *No provider id* - found at no provider at all, usually because of the folder name. These
  fall through every other check: with no provider there is no target list, so nothing is
  ever "missing"; the files sit in tidy seasons; and the folder name matches the derived
  name, which is precisely why the lookup failed.
- *Unassigned* - folders on the disks that no library covers, and library paths that are
  gone from the disks. Two directions of the same fault.

## 2026-07-29 - the tab that could not be asked for

"Episodes without a season" looks for episodes with **no** `ParentIndexNumber`, and `/Items`
cannot express that. The parameter is `int?`, where `null` means "do not filter", so there
is no value that means "is null". A sentinel like `-1` does not help either: the comparison
is a plain equality test, and `NULL = -1` is never true in SQL. `ParentIndexNumberNotEquals`
does handle NULL explicitly but is not reachable over HTTP - checked against the running
server's OpenAPI, `/Items` has 86 parameters and none of them is it.

So the tab had to fetch the entire library and filter locally: ~47 s for 30,000 episodes,
by far the most expensive thing the tool did, to find five rows.

That is what the [JFLint plugin](https://github.com/MarcFauser/jellyfin-plugin-jflint) was
built for, in a separate repository: answer the question on the server, where it is a
database query. 47 s became 0.2 s.

**The three-stage fallback was designed at the same time, and it is not belt-and-braces.**
Stage 1 reads the database directly; stage 2 goes through `ILibraryManager`; stage 3 is the
old local computation. Stage 2 exists because `JellyfinDbContext` is not a promised plugin
contract - a schema change between major versions can take stage 1 away, and stage 2 keeps
working. Stage 3 carries a server that has no plugin at all. The pairing has a second use
that turned out to matter more: the implementations must return the same set for the same
library, so each is a check on the other.

**And a stage that is skipped has to say so.** The rows are identical whichever stage
answered - only the clock differs, and nobody times a tab they are not waiting for. Without
a message a degraded run just looks inexplicably slow, and the reason (an expired key, a
plugin that failed to load) stays invisible. Hence the coloured console line, and the rule
that `401`/`403` **abort** rather than fall through: an expired key should look broken, not
slow.

## 2026-07-30 - the tab that promised the wrong thing

A tab called "Setup" had grown three unrelated checks under a name that suggested a
configuration review. Pulling it apart produced the more interesting question: *what does
each of these findings actually mean?*

- Two of them turned out to be **the same illness**. "Release folders Jellyfin took for a
  season" and "the same season number twice" both come from one folder per episode; the
  difference is only whether the folder name happened to contain a readable season number.
  They kept separate tabs, but the fix is the same for both: flatten.
- One of them was **a duplicate**. "Episodes that were given no season" repeated an existing
  tab, one row per series instead of per file. That aggregation had been worth something
  when a single series had twelve broken files; once every affected series had exactly one,
  it was noise. Deleted.
- And one **new** check paid for the whole exercise. "A folder in the library out of which
  Jellyfin read no file at all" found seven: two series where every episode sits in its own
  sub-folder and the video file itself carries no `SxxExx`. 142 episode rows, 64 files -
  four whole seasons on the disk, reported as missing, and nothing in the tool had shown it.

**The checks that look for this must not be user-scoped, and that is the subtle part.** With
a user context Jellyfin merges the per-folder series entries: 1,585 series without a user
against 522 with one. Six of the seven findings disappear in that merge, and the seventh
then reports a healthy-looking child count. The cheap shortcut - asking the server for
`ChildCount` - is only available *with* a user id, which is exactly why it cannot be used.

## 2026-09-23 - one tool again

The C# rewrite took the root on 2026-08-04 (its story is in `PORTING.md`), and the PowerShell
tool moved into `powershell\` instead of being deleted, because it was half of the acceptance
harness: six scripts ran each check in both tools against the same server and compared every
field of every row. That comparison is what found the port's defects, and it was the right
reason to keep the old tool.

Seven weeks later it had become the opposite. The comparisons had proved their point, and
what was left was keeping two implementations in step by hand. On 2026-09-20 five of the
PowerShell queries turned out to be stale - and only one of the five had produced a difference
a comparison could see; the other four agreed by accident of the library's contents. On the
day it went, a fix to the "Name ≠ folder" tab (German umlauts in three spellings: Ragnarök,
Ragnaroek, Ragnarok) had to be written twice. And every tab added since the port had no twin
at all and was checked a better way: invented names through the shipped code, which cannot go
red just because the library was tidied up.

So the user decided it could go - it is in git if it is ever needed, and the double work
stops. `powershell\` and the six comparison scripts were removed; the two checks that also read
the PowerShell source kept their C# half, and the two probes that borrowed its config read the
tool's own now.

## 2026-09-28 - a check that may decline to measure

The question was whether any tab lists films and episodes without a German audio track. None
did, and the answer turned out to cost two very different amounts: over HTTP it is
`Fields=MediaStreams` over every movie and episode, measured at 136 MB and well over two
minutes, while the plugin's `MediaInfoDB` could send the few fields needed in a second. So the
user settled it this way: the tab starts with the others and asks only the plugin; the HTTP route
is taken only from the tab's button, never at start. Until the plugin sends the tracks, a
refresh therefore cannot answer - and the tab has to say so rather than show an empty grid.

That needed something the tool did not have: a check that finishes without measuring. Bound
empty, the tab would read "(0)", the window title would count it, and the history would record
a zero - three places saying "nothing found" about a question nobody had asked. A scan can now
return a reason instead of rows, and the window leaves the tab unrun and shows it. The same
applies with no language picked, which is the default: the language is a setting and a picker
in the tab, not a hard-coded German.

Building it found that the distinction was already broken for every tab: a tab that had never
been filled showed "(0)" while its first scan ran, and after a first scan that failed.

## 2026-12-21 - a release that runs where it was unzipped

The first GitHub release, 7.1.1, carried a standalone zip built as a self-contained single
file with `IncludeAllContentForSelfExtract`. That shape had been chosen months earlier and was
carried over without being questioned. It works, but not in place: Roslyn compiles the config
and needs every reference assembly as a file, so on its first start the exe unpacked all 426
files into `%TEMP%\.net\jf-lint\<hash>\` and ran from there. The symptom showed up first, in
`Paths.cs`: the tool's own dll was no longer in the folder the user had unzipped, so a start at
the exe's folder was added to the search, next to the assembly's, the base directory's and the
working directory's. Four starts for one question is a sign the layout is wrong, not the search.

So the layout was fixed instead. Both zips now come from one framework-dependent publish:
`jf-lint.exe`, `jf-lint.dll` and the host's two json files at the top, the packages in `bin\`,
and for the standalone zip the .NET runtime in `bin\dotnet\`. None of it needs code in the
tool. The .NET 11 SDK writes where each package file was copied into `jf-lint.deps.json` as
`localPath` (the 10.0 SDK did not), the copy follows the file's `DestinationSubDirectory`
(setting `DestinationSubPath`, the obvious name, changes nothing), the host loads from that
path, and the app host looks for its runtime in `bin\dotnet` first
and in the installed location second (`AppHostDotNetSearch`, `AppHostRelativeDotNet`, there
since .NET 9). `Paths.cs` is back to one start, the dll's folder - in a release that is the
folder of the exe, in a probe it is the tree under test.

Two alternatives were on the table and dropped. A flat folder, every package and runtime file
next to the exe, would have run in place too, but it is the same pile the single file was
hiding, just unpacked. And the suggestion to take the exe's folder when it is at most one
level above the dll, otherwise the dll's: in every layout that ships, the dll sits next to the
exe, so the rule always comes out as "the dll's folder", and the only process where the two
differ is pwsh running a probe, where the dll is the right answer.

The same release had its workflows written with `actions/checkout` and `actions/setup-dotnet`
v4 from memory, while v7 and v6 were current - the versions were never looked up. They are
current now, and Dependabot watches them. The workflow also starts each zip before it publishes
it, against a server that does not exist, and reads the host's trace to see where the runtime
and the packages came from; each check was broken once on purpose before it was trusted.

7.1.3 still shipped Roslyn's German translations in `bin\de\`, and the question "why not in
`lang\`?" led to looking at what they held: compiler messages, nothing else, and the only place
those appear is the "does not compile" error in the log - which is meant to be English and was
not: `Diagnostic.ToString()` follows Windows' display language. So 7.1.4 formats that error with
the invariant culture and ships none of Roslyn's translations. WPF's German texts stay in the
standalone runtime, because those do reach the window.

The same evening the update path went from semi-automatic to automatic. Semi-automatic had been
chosen the day before for a reason that no longer held: nothing tested a zip before it was
published, so a Dependabot merge had to be a person's decision. Now that every zip is started
before release, a Dependabot pull request goes through exactly that test and is merged when it
passes (7.2.0). Two details decide whether that works without a person. A merge made with
GITHUB_TOKEN starts no other workflow, so the update workflow calls the version bump and the
release itself. And Dependabot opens one pull request per ecosystem by default; three tested side
by side against the same main would refuse each other's merge every week, so a multi-ecosystem
group makes it one. The one gap the test had - SQLite is only written by the window - is closed by
`--selftest`, which runs the window's history code on a throwaway file.

Then the question why the zips carried `jf-lint.cmd` at all, next to an exe. Its one job there
was the command line, and looking at that in real console windows - reading the screen buffer,
not a redirected stream - showed that the command line had never shown anything in a console:
`jf-lint.exe` is a window program, Windows does not attach it to the console it was started
from, and the `.cmd` only added the wait and the exit code. Every test redirected, so every test
saw the output. 7.3.0 adds `jf-lint-cli.exe`, the same app host for the same dll built as a
console program by the SDK's own task, and the zips drop the `.cmd`; in the working copy it stays
as the starter and passes the command line to the console exe.

The same day two acceptance checks turned out to have been red since September, both for the
reason a check must never go red: the user had fixed what they counted. 7.3.1 re-measured them
against the library as it now was - and with that bet on today's findings again, the very mistake
check-filetitle and check-flatten had been rebuilt for on 2026-09-02. The re-measurement also showed
why that is more than an inconvenience: the tidied library no longer held a folder with only a
subfolder left, nor a file name that two of the three deliberate extractor breaks would touch, so
the live numbers could not see those faults at all. 7.3.2 judges both rules on invented libraries -
the childless rule moved into a function of its own for it, and the title-shift scan takes a
made-up library as its shared fetch - and every case was broken once on purpose before it was
trusted. The live rows are reported beside them.

Asked whether the tool could be handed to other people now, the answer from the repository was yes
and the answer from an unzipped release was not quite: without a config, a double-click on
`jf-lint.exe` did nothing at all. Every test so far had looked at the exit code or at redirected
output, and there the reason stood in plain words; a person sees neither. It is the finding behind
`jf-lint-cli.exe` once more, one step further - a window program cannot say anything on a console,
so a failure has to be a window. 7.4.0 uses a plain system message box rather than the tool's own
dialog, because that needs a window to belong to and the language files to be there, and either may
be what is missing. The release test now does what the question did: it starts the zip as somebody
who has just unzipped it.

Running the acceptance suite for that release turned up something worse. Several window probes were
red with "could not reach the server within 5 s", they were just as red on 7.3.4, and the server
took 80 connections in 32 ms. Counted in the real window, 23 of 29 checks failed. The line that
starts them is the same in all six releases published since the move to .NET 11 the day before, so
they all have it. The cause was older: about thirty checks started with `Task.Run`, each blocking on
synchronous requests, held every thread of the pool, and `HttpClient` needs one of those to finish
connecting. .NET 10 on 16 cores got away with it, .NET 10 on four cores did not (11 of 29). Raising
the pool's minimum would have hidden it as well, but that is a number to guess; a check that blocks
for its whole life simply does not belong on the pool, so each gets a thread of its own. The suite
had been run after the move and had shown these reds, and they were not followed up: some of the
others only mean that the library no longer holds what they look for, and a suite that is always
partly red hides the red that counts. Hence a check of its own for this one, on four cores.

And the seven that were red for the library's sake were rebuilt the next day (7.4.1). 7.3.2 had
given two checks an invented library by cutting a rule out of its scan or handing it a made-up
fetch, and the note about check-invisible said that one could not get any: its rule sits between two
requests. That was true of the cut and not of the thing. Every scan talks to the server through one
`HttpClient`, so a made-up server behind that one runs all of them end to end, unchanged - and it
tests what a cut never could, whether the query asks for what the rule reads. The two window probes
had been rewriting the user's own list of decisions and restoring it afterwards; run from a folder
of their own, they do not open it.

## Things that were tried and dropped

**Per-season totals.** Season headers showing `<missing> / <total>` would be nice. One query
per series averages 136 ms, which is ~71 s for 522 series. Asking for all seasons at once
completes in 56.6 s and returns `RecursiveItemCount = 0` - it does not answer the question
at any speed. Season headers therefore show the missing count only, and this stays a
candidate for a plugin endpoint rather than an HTTP one.

**A version number in the config.** Proposed as a way to notice when a config file predates
the script. It only works if someone remembers to raise it, and nothing enforces that. What
replaced it is a start-up check listing the settings the script actually uses, standing next
to the code that uses them, where it cannot drift. A version *would* be right for one case -
if the **meaning** of a setting changed rather than its existence - which has not happened
yet.

**Sorting a column that holds a sentence.** Findings read like "150 subtitle file(s) next to
26 video(s)", and sorting that text puts 150 between 13 and 190. The first instinct - parse
the number back out of the string for sorting - is the wrong direction. The number is known
when the row is built; it is kept as a separate numeric key and the column sorts on that.

**Hand-written lists of controls.** Several loops over "all the grids" were written out by
hand, and every one of them silently skipped the next tab that was added - one tab ended up
with no ellipsis, no zoomed context menu and no stored column widths, three separate times.
They all derive from one table per tab now, and two guards throw at start-up rather than
fail quietly: an unknown language key, and a tab that no scan fills.

**Naming anything after its position.** `Grid4`, `Tab7Header`, `Split4Top` - all gone. A
position-based name is wrong the moment something moves, and it stops the compiler, the
reader and the state file from noticing. Everything is named after what it *is*.

## Rules the hard way

Three that cost enough to be worth writing down.

**A measurement without a repeat is not a measurement.** A single sample said one tab took
17.4 s; five said 5.3-8.9 s. A conclusion was drawn from the first number and had to be
withdrawn.

**Measure the thing, not a proxy for it.** Toolbar glyphs sat visibly too high. `PointToScreen`
reported the two boxes perfectly centred - both before and after the fix - because it
measures the line box and the fault was inside it. Rendering at 6× and counting dark pixels
showed -2.58 px before and -0.58 px after. The box measurement had briefly "proved" that a
working fix did nothing.

**A scan that throws looks exactly like a scan that finds nothing.** The driver wraps
`EndInvoke` in a `try/catch`, so a StrictMode violation inside a scan turned into three tabs
calmly reporting 0 findings, with nothing on stderr. Finding it meant extracting the scan
block and running it on its own. Any silent zero is now checked against an expected number
before it is believed.
