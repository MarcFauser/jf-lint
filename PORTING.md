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
jf-lint.cmd          launcher: the exe, else build it once
build.cmd            rebuild while editing
JfLint.slnx          solution, the XML format
jf-lint-config.csx   the user's own, compiled at startup (gitignored)
lang/                en.json and de.json, read by BOTH tools
acceptance/          the harness - see its own README
powershell/          the tool this replaced, kept because it is half the harness
JfLint/
  JfLint.csproj
  Program.cs         entry point, apartment handling, staleness check, --scan
  Log.cs             levels, counters, console + sink for the tab
  Paths.cs           finds the project root from wherever the exe was started
  PathMap.cs         Jellyfin's paths translated for this machine
  Config.cs          WHICH settings exist, and IUserConfig's other half
  ConfigLoader.cs    compiles jf-lint-config.csx at startup, with a DLL cache
  Lang.cs            en.json with the chosen language laid over it, per key
  JellyfinClient.cs  synchronous reads off the API, one HttpClient per run
  Row.cs             the finding row every tab binds to
  ScanState.cs       progress, readable while a scan runs
  Scans/             one file per check, plus ScanRegistry
  Ui/                the window, its tables, the diagnosis and the removal
```

### The launcher, measured

| stage | precondition | time |
|---|---|---|
| 1. `jf-lint.exe` | a build exists | **~260-320 ms** |
| 2. `dotnet build` | the SDK | 6.2 s first, ~1.7 s incremental |

`dotnet run file.cs` is deliberately not a stage: it needs the SDK exactly like
`dotnet build`, so it could never be reached in a case stage 2 did not already cover.

Stage 1 does not build first, because an incremental build that finds nothing to do still
costs seconds against ~300 ms for the start. The exe compares its own timestamp against the
sources instead and says `run build.cmd`. **A version number would not work here** - it
lives in the csproj and does not change when a source file is edited, so it would only
detect anything if something bumped it on every change, and nothing enforces that.

### There was a third stage, and dropping it is what unblocked everything

`jf-lint.ps1` used to compile these same sources with `Add-Type`, so the tool would run on
a machine with PowerShell 7 and no SDK. It worked - and it cost more than it bought.

**`Add-Type` cannot restore NuGet packages.** So for as long as that route existed, *every*
dependency was banned, including Roslyn - and Roslyn is exactly what lets the tool compile
the user's config at startup rather than at build time. The fallback was not a safety net
around a constraint, it *was* the constraint. It also imposed, on every source file:
`ImplicitUsings` off, `#nullable enable` in each file, a hand-built reference set (four
attempts: short names resolve to 4.0 assemblies and die with `CS1705`, and
`-ReferencedAssemblies` *replaces* rather than extends PowerShell's defaults, which loses
`System.Threading` and breaks a plain `lock`), and a `-Path` file list because concatenating
file-scoped namespaces does not compile.

All of that is gone with it. Two of its findings are worth keeping anyway, because they are
about PowerShell rather than about this tool, and both are now in the global rules:

* **A script with a `param()` block cannot take `--out`.** PowerShell binds named parameters
  *before* anything reaches `ValueFromRemainingArguments`, so `--out` is read as `-out` and
  dies with *"the parameter name 'out' is ambiguous, possible matches -OutVariable
  -OutBuffer"*. Dropping `[CmdletBinding()]` does not help. Only a script with no `param()`
  at all passes every token through verbatim in `$args`.
* **`InvariantGlobalization` must stay off.** The UI language is picked from
  `CurrentUICulture`, so turning it invariant brings the tool up in English on a German
  machine. Numbers are formatted with `InvariantCulture` at each call site instead, which is
  the part that actually had to be guaranteed.

What the machine without an SDK gets instead: a published copy. See the sizes below - and
the one thing that does not survive a single-file publish.

## Ported so far

| check | PowerShell | C# | rows |
|---|---:|---:|---|
| **Server log** (`--scan log`) | 1.6 s | **0.3 s** | 49, every field of every row identical |
| **Duplicates** (`--scan duplicates`) | 0.9 s | **0.3 s** | 1,871, every field of every row identical |
| **Gone from disk** (`--scan stale`) | 41.7 s | **7.7 s** | 2, every field and every victim identical |
| **Layout** (`--scan layout`) | 0.5 s | **0.3 s** | 265 across three tabs, every field identical |
| **Missing episodes** (`--scan missing`) | 3.7 s | **1.9 s** | 4,395 in 133 series, every field identical |
| **Episodes without a season** (`--scan unknown`) | 0.0 s | 0.0 s | 0 - see below |
| **Orphaned extras** (`--scan extras`) | 0.1 s | 0.0 s | 0 - see below |
| **Name != folder** (`--scan mismatch`) | 4.6 s | **1.0 s** | 72, every field identical |
| **No provider id** (`--scan noid`) | 1.0 s | **0.1 s** | 149, every field identical |
| **Unassigned** (`--scan unassigned`) | 0.5 s | **0.1 s** | 2 placeholders - see below |
| **Subtitles** (`--scan subtitles`) | 57.9 s | **6.1 s** | 2,936, every field identical |

**All eleven are ported.** Nine of them are compared against real rows; three return nothing
on this library, and that is worth stating rather than counting as a pass - **0 == 0 proves a
scan started and stopped, not that it builds the right row.** What could be checked was:
forcing the no-season scan onto stage 3 made it fetch and filter all ~25,000 episodes in
33.7 s, so its query and filter genuinely run. The row building of those three is unexercised
until the library grows a case.

**The missing-episode port needed a second row type**, and that decision is `IScanRow`. Its
rows are an episode code, a title and an air date under **two** levels of grouping - series,
then season - where every other tab is a finding under one. Forcing both into one class means
a class that is the union of every tab's columns, and by the eleventh tab that is twenty
properties of which each tab uses four. So each shape is its own small type, they agree on
which groups a row belongs under and whether it is real, and WPF binds the columns by name.

It also brought the first **user-scoped** query, and the first serialisation trap:
`JsonSerializer.Serialize` writes the DECLARED type, so through `IReadOnlyList<IScanRow>`
every row would have come out as three properties. Passed as `object` it uses the runtime
type.

Verified on 2026-08-02 by `..\acceptance\check-csharp-log.ps1` and `check-csharp-duplicates.ps1`:
both run against the same server minutes apart, then every field of every row is compared
with `-cne`, which is case-sensitive - `-ne` on strings is not, and would have hidden
exactly the kind of difference this is looking for.

**The duplicates comparison found two defects, and one of them was live.** The tabs had been
dead since the day the plugin was installed - every run ended with *"The property 'GroupSize'
cannot be found on this object"* - because the three stages do not return the same fields and
the row code assumed they did. Only the endpoint had ever been checked, never the rows behind
it. The second was subtler: a group can carry two series names (one series to Jellyfin, two
names on the two folder items), and both implementations attributed each group to a single
one, so PowerShell printed a blank where the count belongs and C# would have printed a
plausible zero. Neither would have been noticed alone.

**The stale-path comparison checks the victims, not only the rows.** Each row carries the
list a removal would delete - deepest first, the row itself last, because deleting a parent
in one go takes its children in a single batch and that is the case that trips
jellyfin/jellyfin#16120 on 10.11.x. Nine ids across two rows here, and both the set and the
order are compared: a difference there is not cosmetic.

It is also the first check where the port is faster for a reason other than the language.
The disk phase is one directory listing per distinct parent, all of it waiting on SMB, so it
runs at once instead of one after another - **18.6 s to 6.6 s**, output identical. The gone
flags are collected per item and the list is built afterwards in index order, so which share
answered first cannot leak into the row order.

**The layout port turned up the same defect a third time.** Its five kinds share one shape,
and the orphan rows are read for `ItemId`/`ItemType` when the removal victim is built - which
the plugin sends and the local fallback did not. Dormant only because the plugin answers and
there are no orphans today; the first one on a server without the plugin would have killed
the scan, and the driver's catch would have turned that into a silent "0 findings".

Three times now, always the same shape: **the stages return different fields and the row code
assumes they match.** What each time had in common is that only one stage had ever been run.
That is what `--stage` is for, and it is why the next scan to be ported gets all three stages
exercised before it is called done rather than after.

`--stage 1|2|3` exists because of the first of those. There was no way to reach the slower
branches on a server where the plugin works, short of uninstalling it - and a branch nobody
can run is a branch nobody has tested. With it: stage 1 and stage 2 come out element for
element identical, and stage 3 answers 1,699 episode rows instead of 1,598, which is correct
rather than a defect - without the plugin the grouping key has to be the series name, because
`SeriesPresentationUniqueKey` is a column on `BaseItemEntity` and not in `BaseItemDto`.

**Details that look arbitrary are load-bearing** and were kept deliberately: the two spaces
before the repeat count, the timestamp cut to the minute, the count sorted as
`999999 - n`. Each one is a field the comparison checks, and each one would have shown up
as a difference. Two places needed a decision rather than a translation, both noted in the
source: PowerShell's `Group-Object` is case-insensitive (matched with
`StringComparer.OrdinalIgnoreCase`) and its `Sort-Object` is not stable, where LINQ's
`OrderBy` is - so ties come out in a defined order now instead of an arbitrary one.

### One table of checks, not two front-ends that each know the list

The question that produced this: *should the command line just open the window and press
"refresh all", so there is only one way to load anything?*

The worry behind it is right, and this codebase has paid for it. The PowerShell tool kept
four hand-written lists of grids; a seventh tab was added to one of them, so it silently had
no ellipsis, no scaled context menu and no saved column widths, and nothing threw.

But the cure is a **table**, and the PowerShell version already says so - `$script:scans` is
keyed by name, and it throws at startup if any tab is fed by no scan:

```powershell
$tabsWithout = @($script:tab_ui.Keys | Where-Object { $_ -notin $tabsWithScan })
if ($tabsWithout.Count) { throw "no scan fills these tabs: $($tabsWithout -join ', ')" }
```

Driving the window headlessly would be worse in three ways: it runs eleven scans to verify
one (including the 30 MB log fetch), it puts a dispatcher and a binding between the harness
and the rows it is comparing - so a difference could come from the UI rather than the check
- and it **adds** a path rather than removing one, because something still has to say "run
this and dump the rows".

So `ScanRegistry` holds every check by key and `Session` builds the config, the language
table and the client once. The command line is four lines on top of it; the window will be
four different ones. An unknown name is answered out of the table
(*"no scan 'quatsch' - known: log"*) rather than out of a `switch` someone has to remember
to extend. When the tabs arrive, each entry grows its `TabKeys` and the assertion above
comes with them.

### Three sorts were not total, and one traversal was not ordered at all

Four of the ports differed from the PowerShell only in the ORDER of otherwise identical rows,
and each time the PowerShell was the one with no defined answer: `Sort-Object` is not a stable
sort, `OrderBy` is, so a tie came out differently. Ties were real - two folders of one series
share a kind and a name (15 of 149 on the no-id tab, and again on the mismatch tab).

The subtitle scan had no sort at all, so its order was whatever the filesystem enumerated.
The row SETS were identical - checked as sets before touching anything, because otherwise a
sort would have hidden a real difference - so both sides now sort by group and full path.

Which then made the walk safe to parallelise: **57.9 s to 6.1 s**, every second of it waiting
on SMB. Same trick as the stale-path scan, and it was only safe because the order stopped
depending on who answered first.

## Still to port

Nothing. The checks are done; what is missing is around them - see "Still missing from the
window".

**The harness is the reason this is feasible**, and it lives in `..\acceptance\`. Six
scripts, one per check or group of checks, each running the PowerShell scan and its port
against the same server and comparing every field of every row with `-cne`. They found
three defects that reading the sources had not, one of them live since the day the plugin
was installed. `..\acceptance\README.md` says what each covers and what "passed" means.

They used to sit in the gitignored `tmp\`, which put the only evidence that a check is
ported one `Remove-Item` from being gone. Their **output** still goes to `tmp\` - that part
is scratch.

> **A correction that moving them turned up.** This file used to name `check-xaml.ps1`,
> `check-scans.ps1` and `check-lang.ps1` as the harness and claim they "run against the C#
> build unchanged". They do not, and cannot: all three read `jf-lint.ps1` - its XAML
> here-string, its scriptblocks, its `{{Key}}` placeholders - and this build has compiled
> XAML and no placeholders at all. They are the PowerShell tool's own tests and they go
> with it. They stayed in `tmp\`.

## The window

Built, and built **from `TabRegistry`** - nothing in `MainWindow` knows the name or the
position of a tab. One entry per tab gives its columns, its heading, its hint and which scan
fills it; `TabRegistry.Verify()` throws at startup if a tab names a scan that does not exist,
or a scan fills no tab. Same assertion the PowerShell version makes, and there for the same
reason: the alternative is several hand-written lists that quietly disagree.

The XAML holds **no user-visible text at all**. Everything comes from `lang\*.json` through
`Lang.T` while the tabs are built, so a missing translation has one place to be missing
rather than two. The `{{Key}}` substitution the PowerShell version does on its XAML string
has no equivalent - compiled XAML cannot be string-replaced - and is not needed.

Six keys were added for it: `TabAppLogHeader`, `TabAppLogHint`, `ColLogLevel`, `StLoading`,
`StReady`, `StNoMapping`. Both files checked afterwards: 208 keys each, same set, LF, no BOM.

### Why each setting in the XAML is there

* `IsVirtualizingWhenGrouping="True"` - WPF turns UI virtualization **off** as soon as an
  items control is grouped, so every layout pass measures every row. Measured at 348 grouped
  rows: 148 ms per column drag without it, 9 ms with.
* `VirtualizationMode="Recycling"` **with** `RowHeaderWidth="0"`. From 1.4.3 to 6.1.0 it was
  `Standard`, for one row drawn indented now and then; on 2026-09-29 that row was reproduced:
  in a two-level grouping a recycled row sometimes keeps its row header visible at 6 px (the
  binding that hides it had not resolved), which pushes its cells right. Pinning the header's
  width to 0 cures it, and `Standard` was not free: dragging the thumb through 2,314 rows cost
  33-41 ms a step against 16-23 ms. `acceptance\probe-row-alignment.ps1` guards it.
* `SelectionMode="Extended"` **and** `ClipboardCopyMode="IncludeHeader"` - without the
  latter Ctrl+C copies nothing at all, not a truncated row.
* `VerticalAlignment="Center"` on the cell text - a stretched `TextBlock` draws its text at
  the **top** of its space, and a box measurement reports "centred" while the glyphs sit
  2 px high.
* The `GroupStyle` with its `Expander` lives in the XAML rather than being assembled in
  code: a grouped grid without one behaves differently, so measuring a code-built grid would
  be measuring a different control.
* Bind `ItemsSource` **first**, lay out, then add the `GroupDescription`. A DataGrid sizes
  its columns on realized rows, and with the grouping already in place at bind time there
  are none.

### App log tab

Header reads `App log (10/0/0)` - lines, warnings, errors, all three always shown including
zeros so the position always means the same thing. Each number is its own `Run`, because a
`TabItem.Header` takes any element and one string can only have one colour. Rows are tinted
by level with the same `DataTrigger` technique as the duplicate shading.

`Log.Written` is raised **outside** the lock on purpose: the window marshals onto the
dispatcher, and a subscriber holding the log's lock while the dispatcher waits would
deadlock against the next line written. The window also takes `Log.Snapshot()` first, or the
config and connection lines - the ones worth seeing when startup went wrong - would already
be gone by the time it subscribed.

### Seeing it without a person in front of it

`--screenshot <prefix>` shows the window at `Left = -10000`, waits for every scan, renders
one PNG per tab and quits. Not a convenience: reasoning about WPF layout blind gives wrong
answers here reliably, and so does reading `ActualWidth` after a plain Measure/Arrange - star
widths need a pumped dispatcher and realized rows. A grouped grid whose columns all collapsed
to 20 px looks perfectly fine in the source.

`Screenshot.Save` takes a scale: 1 for layout, 6 or so when the question is where glyphs sit
inside their line, because a 2 px shift is not resolvable at 1.

### Toolbar, zoom, search and remembered state

The toolbar is a table too - `Toolbar.Buttons`, a null entry being a separator - and it is
built and enabled from that one list. A button added to the XAML but forgotten in the
enable-and-disable loop is a button that looks usable and does nothing.

**Its glyphs are written as `\uE72C` escapes, not as the characters.** They live in Unicode's
private use area, so what is drawn depends entirely on the font: pasted into a source file
they are invisible, unsearchable, and easy to get wrong with nothing saying so. That is not
theoretical - the first attempt at this file looked like eight empty strings in every tool
that read it, while the characters were in fact there.

**The zoom is one `ScaleTransform` handed to several parents**, not copied. A tooltip lives
in its own popup window and is therefore not a visual child of the zoomed content, so it
stays at 100 % unless it is given the same transform - measured, 282x26 px at 100 % and at
140 % alike until it was.

**Through a class handler on `ToolTip.OpenedEvent`, never through an implicit style.** The
style was the first answer here and it crashed the tool: a `Style` **freezes** its setter
values when it is sealed, and it is sealed the first time it is applied, so the first tooltip
shown turned the shared transform read-only and the next Ctrl+MouseWheel died with *"Cannot
set a property ... because it is in a read-only state"*. Intermittent-looking for exactly
that reason - zooming works until a tooltip has appeared. A class handler assigns the
property directly, freezes nothing, and still covers every tooltip including ones on controls
added later. `..\acceptance\probe-zoom-freeze.ps1` measures both halves: the tooltip grows
193x26 -> 271x36 and the transform is still writable afterwards.

The context menus were never affected, because they get the transform by direct assignment -
which is also why `probe-rowmenu.ps1`, which checks precisely that they share it, could not
have found this.

**The remembered state is the PowerShell tool's own file**, `Jellyfin-Lint-WpfState.json`,
because the grid names already match. So a zoom set in one is the zoom in the other. It is
**patched rather than rewritten**: that file also holds the removal dialog's size and the
mismatch tab's splitter, which this build knows nothing about, and serialising a C# type over
the top would delete them. Verified - after a run, `Remove_Width` and `Split_Mismatch_Top`
are still there and the zoom came back as 1.4.

**The search box filters over the columns the tab SHOWS**, plus its group headings, and not
over every property of the row. Finding a row for a reason the reader cannot see reads as the
filter being broken. Placeholders always pass, or an empty group would lose its heading the
moment anything was typed.

#### The regex switch, and the one method that wires every box

The `.*` chip inside the box turns the whole text into a single pattern. Three decisions in
it were measured rather than reasoned about:

* **`NonBacktracking` is not enough on its own.** It cannot do lookaround or backreferences,
  and it says so **when the Regex is constructed**, not while matching - `(?<=Star)Trek` and
  `(\w+)\s+\1` both throw `NotSupportedException` at `new Regex(...)`. Those are ordinary
  things to type once a box takes real patterns, so the second attempt is the ordinary engine
  with a 250 ms limit. The guarantee weakens from "cannot hang" to "gives up in a quarter of
  a second", which is still not a freeze, and a timeout while matching counts as "no match"
  for that one cell rather than taking the filter down.
* **A half-typed pattern must look half-typed.** `(Star|Trek` is invalid until the closing
  bracket, and with the 200 ms debounce it would otherwise filter every tab to nothing a fifth
  of a second after the bracket - `(0/9683)` in every header, which reads as an answer. It
  gets a red border and the compiler's own message in the status line, and the rows stay put.
  The red border needs an attached property (`SearchBox.IsInvalid`): a trigger can only watch
  a dependency property, `Tag` already carries the cue text, and `BorderBrush` is the thing
  being changed. Its trigger is declared **last** so it beats the focus colour - the caret is
  in the box exactly when the pattern is broken.
* **Whitespace stops splitting.** A space is an ordinary character in a regular expression, so
  `Star ?Trek` has to stay one pattern. Measured with `trek star`: two rows as words, none as
  a pattern. (`star trek` was the first check and it was worthless - both modes found the same
  two rows, and a check that passes on a coincidence of the data is not a check.)

**Four things about the box itself had to be measured before they could be fixed**, all of
them reported as restlessness rather than as bugs — and three of the four are the same fault
wearing different clothes: *something that takes part in the layout changed while it was
being looked at.*

* **A font swap is a height swap.** Consolas has a shorter line than the system font - 29.96
  px against 28.05 for the whole box - so turning the switch on moved everything below it. A
  hidden spacer in the proportional font holds the row open. The first attempt at it did
  nothing, and the reason is worth keeping: `PART_ContentHost` wants **27.96** px for a 15.96
  px line while the spacer wanted 21.96, because the TextBox applies its `Padding` internally
  *as well as* through the margin in this template. The spacer carries the padding twice now,
  as margin plus padding rather than as a literal 12, so it still holds if the padding
  changes.
* **The cross is always shown.** "Only when there is something to clear" is the better rule
  in the abstract and the worse one here: it made the regex chip beside it slide sideways on
  the first and the last keystroke. `probe-global-search.ps1` asserted the old rule and had
  to be changed with it - a check that outlives the decision it encodes will fail for the
  wrong reason.
* **The caret sat 6 px behind the cue text's first letter**, and it is the same doubled
  padding again: `GetRectFromCharacterIndex` put the caret at 15 and the cue at 9. Rather
  than move the cue to 15, the content host's margin is gone - the indent is the TextBox's
  own padding now, once. That also explains why the spacer above must carry it twice: the
  host no longer does.
* **The invalid border is 2 px and grows OUTWARDS.** Thick is worth having - a 2 px red edge
  is caught out of the corner of an eye where a 1 px one is not - but a border takes part in
  the layout, so thickening it alone costs the contents a pixel on each side and the text,
  the chip and the cross all move *while a pattern is being typed*. `Margin="-1"` on the
  shell puts the pixel back: the border expands into the margin around the box instead of
  into it. Same trick as the spacer, in the other direction, and the same test - every
  measured position identical with the border on and off.

**And it turned up that the two log tabs never had a search box at all** - they built a plain
`TextBox` in `BuildTab` while the global one was styled in the XAML and wired by hand. No
cross, no cue text, no rounded corners, and nothing said so. `WireSearchBox` now gives *any*
box its cue text, its cross and its switch, and both kinds go through it; the list of boxes
exists but nothing adds to it except that method, so a box that exists and a box that is
wired cannot come apart. That is the four-hand-written-lists fault from the PowerShell tool,
one size down.

The mode is one value for the whole tool, not one per box: two boxes reading the same text
differently is a question nobody should have to ask, and it is one key in the state file.
`..\acceptance\probe-search-regex.ps1` measures all of it, including that the mode survives a
restart in **both** directions - a flag that is only ever written when true looks fine until
somebody switches it off.

### Remove from Jellyfin, and why the label is a guarantee

Called **"Remove from Jellyfin (files are kept)"**, and that parenthesis is the design rather
than a description of it.

The PowerShell version tries the plugin first and falls back to Jellyfin's own delete route,
whose own help text has to admit it "is asked to delete the file as well". With that fallback
in place the label would be a lie in exactly the case where it matters. So there is **no
fallback here**: only `DeleteItemKeepFile`, and without the plugin the button stays off.
Jellyfin's route hard-codes `DeleteFileLocation = true` in the controller and the switch is
not reachable over HTTP - checked against the running OpenAPI, not assumed.

That is the difference between a check and a structure. The disk gate is a check and it can
be wrong; a route that has no way to touch a file cannot.

Everything else follows the PowerShell version, because the reasons behind it were paid for:

* **The disk is held against the paths at the moment of the click**, not at scan time.
  Minutes pass, and a folder can come back.
* **If any path is back, the whole thing is refused** rather than those rows skipped. A
  selection that stale cannot be trusted anywhere else in it either.
* **One call per entry, deepest first, the parent last.** `DeleteItem` hands an item and all
  its recursive children to the repository in a single batch, and that batch is what trips
  the UserData unique-constraint bug on 10.11.x.
* **A 404 is not a failure.** The entry being gone is the wanted end state.
* Afterwards the tab is **re-scanned from the server** rather than having its rows struck
  out here: removing a parent can make Jellyfin invent children.

Verified without deleting anything. `--screenshot` also renders the confirmation dialog -
built, shown far off the desktop, rendered, closed, never confirmed - because the thing
standing between a click and a deletion has to be looked at, and looking must not cost one.
It came out right: 9 entries from the stale tab, 8 episodes then the series, 0 back on disk.

### Why the window state is not in the config

Asked, and the answer is a measurement. `jf-lint-config.csx` is compiled at startup and
cached against its timestamp, so a program that wrote the window size into it would
invalidate that cache every time the window closed:

| | |
|---|---:|
| start with the cache valid | **0.47 s** |
| start after the config was touched | **2.45 s** |

Five times slower, on every single run, for the sake of one file fewer.

And the deeper reason: the config is **input**, written by hand, with comments and
formatting that are the author's. The window state is **output**, written by the program.
Merging them means a program that rewrites its user's source code every time a window
closes - which would have to regenerate C# and could not preserve what was there. Two files
that are two different kinds of thing.

### The row menu and the diagnosis

Right-click or Ctrl+D on any findings row copies **what the tool knows about it**: the name
the server has now, the provider ids, which library it is in and that library's fetcher
order, and the `.nfo` files beside it with any `tt…` they contain. That last line is the
point of the mismatch tab - Jellyfin reads every `.nfo` next to a video, including the
release group's text file, and an IMDb id in one of those is the usual reason a film is
identified as something else.

The tab's own hint text has promised this since before the port started. It was a promise
the build did not keep.

Built from `RowMenu.Entries` in `BuildTab`, so **every** findings tab gets it - including
the three the PowerShell version never gave one: missing episodes, orphaned extras,
unassigned folders. Which diagnosis a row gets is decided by its type in `Diagnosis`, not by
which tab it sits on, so those three cost nothing and cannot be forgotten. That is the same
rule as the tabs and the toolbar, and it exists because the PowerShell version kept four
hand-written lists of grids and a seventh tab quietly missed all four.

Three things needed saying in code and are worth repeating here:

* **Each menu gets the window's own `ScaleTransform`, the same instance.** A menu lives in
  its own popup window, so it is not a visual child of the zoomed content. Unlike tooltips
  it cannot be caught by an implicit style, so it has to be assigned per menu - and a *copy*
  would look right today and stop following the moment the zoom changed.
* **A right-click has to select the row under it.** A WPF DataGrid does not, so the menu
  would act on whatever was selected before. An existing multi-row selection is left alone,
  and the grid takes focus, or the row is drawn in the near-invisible inactive-selection
  grey.
* **The removal entry names the toolbar's language key**, not the PowerShell tool's shorter
  "Remove from Jellyfin…". That label carries the guarantee, and one string for both places
  means the promise cannot drift between them.

`--scan <check> --diag` prints the diagnosis for the first rows instead of the rows. Not a
feature of the finished tool: a formatting job that is never looked at is a formatting job
that is wrong, and running it is what turned up both defects below.

#### Two defects the first run turned up, one of them older than this feature

**A production year came out as `(2,017)`.** A year is a label, not a quantity, and so is a
four-digit file count. Grouping now applies only where it was asked for - the byte size of
an NFO.

**And the console was destroying every character Windows has no code page for.** .NET on
Windows encodes console output in the machine's code page, and what it cannot represent it
silently replaces with `?` - in the encoder, before anything reaches the terminal. Measured
on a Telugu original title: **not one byte above 0x7F** in the redirected stream, in a
terminal that renders the same string perfectly when PowerShell prints it.

That is data leaving the program wrong, not a display quirk, and this library is full of
titles no Windows code page covers. It predates the diagnosis - every log line with a
non-Latin path or name was affected. Nothing caught it because the *written* outputs were
never affected: the row JSON asks for UTF-8 explicitly, so every acceptance comparison ran
on clean data. `Console.OutputEncoding` is now UTF-8.

### The "checked, this is fine" list

The name-vs-folder tab now has its second grid, and it reads and writes the PowerShell
tool's own `Jellyfin-Lint-MismatchOk.json`. A low overlap is a signal, not a verdict - a
correct German distributor title over an English release folder scores near zero - so
without somewhere to put those, the list can never be worked down and the real hits hide
among the known-good ones.

Expressed as `OkColumns` on the tab table rather than as a special case in the window, so
the split layout, the second set of column widths, the filter and the divider ratio all
follow from one entry. Three things that had to be got right rather than merely built:

* **A broken file is a hard failure, not an empty list.** An empty list looks exactly like
  "nothing has been marked yet", and the next "mark as OK" would write it straight over a
  hand-curated file that cannot be regenerated.
* **Matched by folder path, with the bare folder NAME as a fallback.** A release folder
  moved to another disk keeps its decision and its stored path is rewritten - and that
  rewrite is saved, or the next start would find the old path and show the row as unchecked.
* **Stored entries the scan no longer returns are still listed**, greyed and italic, rather
  than dropped. Dropping them hides decisions that no longer apply; listing them means the
  file can be worked down too.

Verified end to end by `..\acceptance\probe-mismatch-ok.ps1`, which drives the real window:
60 pending and 12 marked to start, mark one and it is 59/13 with the entry on disk, take it
back and it is 60/12 with the entry gone. The user's real file is backed up first and
restored byte-for-byte afterwards, which the probe also checks.

The 12 come from 10 stored entries, which is right rather than a bug: one folder can hold
several items - *Children of Dune* is three films in one folder, and one series entry covers
four season folders.

### The tab strip, and where that setting lives

Fifteen tabs do not fit across the top. The **☰ Tabs** button moves the strip down the
left-hand side, where it cannot wrap at all, and the choice is remembered.

Measured at 140 %, with the real headers - the counts are what make a tab wide, so measuring
before the scans finish measures a window nobody sees:

| | |
|---|---|
| across the top | wraps; the strip takes a second row of height |
| down the side | 15 items, 419 px of the 1,149 available, 236 px wide |

So the trade is height for width, and there is room down the side for a good many more tabs
before it becomes a question again.

**Safe to flip while running**, which was measured rather than assumed: the rows are bound,
the columns carry restored widths, and one tab has a second grid under a splitter. After a
flip and a flip back the rows, the widths and the context menus are unchanged - and the
menus still hold the window's *own* zoom transform rather than a fresh copy.

**It goes in the state file, not the config**, and that is the same rule as the window size:

* The config is **input**, written by hand. The tab strip is chosen by clicking, so it is
  **output**. Merging them means a program that rewrites its user's source code.
* And it would cost something measurable. `jf-lint-config.csx` is compiled at startup and
  cached against its timestamp, so writing to it on close invalidates that cache every time:
  **0.47 s becomes 2.45 s**, on every run, for one file fewer.

The state file is shared with the PowerShell tool, which knows nothing about
`TabsOnTheSide` - safe, because that file is patched rather than rewritten, so its keys
survive this build and this one survives it.

#### The offscreen render must not save the window state

Found while testing the above, and older than it: `--screenshot` puts the window at
-10000,-10000, and closing it wrote **that** over the position the user had arranged. The
bounds check on the way back in rejects the nonsense coordinates, so the window still opens -
it just opens somewhere else, and the arrangement is gone without a word.

`MaySaveState` is off for that path now. The probes in `..\acceptance\` back the file up and
restore it for the same reason: they close an offscreen window at the default size that
nobody arranged.

### The app log tab was built by a path of its own, and paid for it three times

It had its own column builder and its grid was handed the collection directly. Three faults
came out of that one shortcut, and none of them was visible in the source:

* **Its header always read `(0)`.** The three-part header - lines, warnings, errors, each in
  its colour - was written once, and then the generic `UpdateHeader` put a plain count over
  it on every filter change. The count was zero because this tab has no scan and therefore no
  rows of its own.
* **Its filter did nothing.** The page had no `ICollectionView`, because only `Bind` creates
  one and this tab never called it.
* **Its filter would have found nothing anyway**, because the search looks at the columns
  `TabRegistry` names and this tab's entry named none.

All three are gone by putting it back on the common path: columns from the table, rows through
the page, header left alone where the window writes its own. The lesson is the one this
codebase keeps relearning - *the second path is where the faults live* - and it is the same
shape as the four hand-written grid lists and as the log tabs' plain search boxes.

Tab was trapped in every grid for a related reason: the key handler was wired in the findings
branch only, and a `DataGrid` claims Tab for cell navigation. These grids are read-only lists,
so it now leaves them.

### Still missing from the window

Nothing known. Every tab the PowerShell tool has, the C# has, plus the row menu, the
diagnosis, the "checked, this is fine" list and the tab-strip toggle.

What is **written but unexercised** is a different statement and belongs kept apart from
"done": the diagnosis shapes for **episodes without a season** and **orphaned extras** have
never run on a real row, because both checks answer zero on this library. That is the same
caveat their scans carry, and it lifts the day the library grows a case - not before.

### Config: `jf-lint-config.csx`, compiled when the tool STARTS

Two wrong answers came before this one, and both were wrong for the same reason - I kept
treating the config as *data* that the build has to know about.

1. *"The config stays PowerShell and the launcher dot-sources it."* Dot-sourcing needs
   pwsh, so the exe would start PowerShell just to learn a server URL.
2. *"Then JSON."* Which cannot hold `GetPathMappings()` - and that is not a shortcoming of
   JSON. **That function is not configuration.** It runs `net view` against the NAS, reads a
   marker file off every admin share, in parallel. No data format can express it, so I
   proposed splitting it: three values into the config, the procedure into the program.
3. And then, having been told twice, I still built it as a `<Compile Include>` - the config
   as a source file of the project, needing a rebuild after every edit.

**The answer is none of those.** The tool reads the file's text and hands it to Roslyn at
startup:

```
start -> File.ReadAllText("jf-lint-config.csx")  -> a string
      -> Roslyn compiles the string
      -> load the assembly, find the class implementing IUserConfig, instantiate
```

Which gives, all at once:

* **Editing the config needs no rebuild.** Save, start, done - the deal the `.ps1` gives.
* **The config may contain code**, so `GetPathMappings` moves over as-is. No split needed.
* **The extension is free.** Not because `csc` accepts `.csx` (it does - measured, it
  accepts `.jflc` too) but because **no build tool is ever handed the file**. That is the
  point I kept missing while testing whether the compiler would swallow the extension.
* **A mistake in the config is a C# compiler error with a line number**, formatted the way
  `csc` reports it. Better diagnostics than either earlier answer would have given.

`IUserConfig` rather than two statics found by name: the type has to be discovered
dynamically because it is compiled separately, but everything after that goes through an
interface, so a typo is a compile error naming the line instead of a null from a reflection
call.

#### The DLL cache, which is not optional

Compiling on every start costs **~1.7 s**, and almost none of it is the compile - it is
loading and jitting Roslyn's 26 MB. So the result is cached beside the config, exactly the
pattern `jf-lint-types.ps1` has always used. Measured 2026-08-02:

| | |
|---|---:|
| cold - compiles, writes `jf-lint-config.cache.dll` (6 KB) | 2.26 s |
| **warm - cache hit, Roslyn never loads** | **0.26-0.32 s** |
| after editing the config - recompiles | 1.91 s |

The freshness test compares the cache against **both** the `.csx` **and the tool**, and the
second half is the one that is easy to miss: the compiled config holds references into the
JfLint assembly, so adding a property to `Config` makes the cache stale without the `.csx`
changing by a byte.

> **It is a TIMESTAMP test, and that has a way of biting.** Swapping the config file for
> another one and putting the original back leaves the cache compiled from the *other* file,
> because a restore usually carries the original's older timestamp with it - `Copy-Item`
> does - and older than the cache means fresh. Measured while checking that the template
> compiles: the tool afterwards happily announced the template's example server. Deleting
> `jf-lint-config.cache.dll` is the obvious cure and it fails when another instance holds it
> open; touching the `.csx` works either way. Anything that swaps configs has to do one of
> the two.

#### What this cost, until it did not: the single-file publish

Roslyn needs reference assemblies **as files on disk**, and a bundled single-file build has
none - they are inside the exe:

```
[jf-lint err ] InvalidOperationException: no trusted platform assemblies -
               the config cannot be compiled in a single-file build
```

**Settled by one switch**, `IncludeAllContentForSelfExtract`, conditional on
`PublishSingleFile` so the ordinary build is untouched. The bundle unpacks to a per-version
temp directory on first run, every assembly has a path again, and the config compiles as it
does anywhere else. Measured: 2.40 s on the first run, 0.44 s on every one after - against
0.45 s for the framework-dependent build.

Worth recording that the obvious answer was the wrong one. `Basic.Reference.Assemblies` was
the plan, and it would not have been enough: it ships the base class library, while
`jf-lint-config.csx` says `using JfLint;` and implements `IUserConfig` - types out of this
assembly, which no reference-assembly package can provide. That route ends in embedding a
reference assembly of the tool itself as a resource.

And without the switch the single-file publish does not merely misbehave, it does not build:
the single-file analyzer raises IL3000 on the `Assembly.Location` the config cache compares
against, and warnings are errors here.

See `..\RELEASING.md` for the rest of what a release needs.

`..\jf-lint-types.ps1` disappears with the PowerShell tool: it exists only because
PowerShell has no types, and here `Config.cs` is an ordinary class.

### Publish sizes, measured 2026-08-02

| | files | size |
|---|---:|---:|
| Debug build, what runs today | 7 | 11.9 MB (exe 1.2 MB) |
| Release, framework-dependent - **needs .NET 10 Desktop Runtime** | 33 | 18.4 MB |
| Release, self-contained single file - **needs nothing, but no config** | 2 | **151.4 MB** |

Most of the 18.4 MB is Roslyn. The exe carries `logo\jellyfin.ico` as its application icon,
conditionally: that folder is gitignored, so a fresh clone still builds and simply gets the
default icon.

## Where this ended up: the root, and the PowerShell tool one level down

`csharp/` was scaffolding, and it is gone. The C# is the tool now - `jf-lint.cmd`,
`build.cmd`, `JfLint.slnx` and `JfLint\` all sit in the root - and the PowerShell tool moved
into `powershell\` rather than being deleted.

**It was not deleted because it is half of the acceptance harness.** The six comparison
scripts pull their PowerShell scan out of `jf-lint.ps1` by name, so removing that file does
not retire the checks, it silently guts them. That is worth doing eventually; it is not
worth doing on the same day the C# takes over.

What the move actually cost, beyond the file names:

* **Five paths inside `jf-lint.ps1`.** Its own files came with it - the config and the types
  are still found next to it - but `lang\`, `logo\` and the two state files did not, and must
  not: both tools read and write those, and a decision made in one has to be the decision in
  the other. They go through `$RootDir = Split-Path $PSScriptRoot -Parent` now.
* **The pre-commit hook.** It matched `^jf-lint\.ps1$`, anchored, so after the move it would
  have matched nothing at all - a guard retiring in silence. It now covers both tools.
* `Paths.cs` needed no change beyond its comment. It looks for `jf-lint.cmd` **and**
  `lang\en.json` together, and the pair still disambiguates: `powershell\` has a cmd of its
  own and no `lang\` beside it.
* The `ApplicationIcon` lost one level, and the check scripts were repointed.

**It was checked in from the first commit** because that is the rollback. A rewrite that
lives only in the working directory has no way back to the last state that ran, and this one
was wrong several times before it was right.

### And then it went (2026-09-23)

Seven weeks after the C# took the root, with the C# the tool in daily use, `powershell\` was
removed together with the six comparison scripts - the "eventually" of the paragraph above,
decided by the user. The comparisons had done their job: every check had been shown to match
the tool it replaced. What remained was the cost of keeping two implementations in step. On
2026-09-20 five of the PowerShell queries were found stale and only one of them had shown up
as a difference; on 2026-09-23 the vowel fold for the "Name ≠ folder" tab had to be written
twice. Tabs added since the port never had a twin; they are checked with invented inputs
through the shipped code instead, which cannot go red because the library was tidied.

What went with it: the PowerShell half of `check-lang.ps1` and of `check-boxset-flag.ps1`,
the PowerShell pattern in the pre-commit hook, and the config the two box-set probes used to
read - they take server and key from the tool's own config now. The files are in the history.

## Cross-platform: no

Avalonia XPF is commercial, from EUR 9,500 per application. Avalonia UI is free but a UI
rewrite rather than a port - different XAML dialect, different namespaces. And the
question does not arise anyway until the rest of the tool stops being Windows-bound:
counted in the PowerShell version, 44 call sites for Everything.exe, 31 UNC shares, plus
Explorer calls and the path mapping that translates the server's Linux paths to Windows.
