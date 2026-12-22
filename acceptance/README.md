# Acceptance harness

These scripts judge the C# tool against a live server. Until 2026-09-23 the centre of it was a
comparison: the PowerShell check and its C# port ran against the same server minutes apart and
every field of every row was compared. That is what said a check was ported — three defects
were found that way, one of them live since the day the plugin was installed. The PowerShell
tool was removed on 2026-09-23 and the six comparison scripts with it; the history keeps both.

What is left judges on invented inputs where it can — names and paths fed to the shipped
code, which no repaired library can turn red — and reports the live library beside that.

They are not unit tests. They need a reachable Jellyfin, a filled-in `jf-lint-config.csx`, and a
built `JfLint\bin\Debug\net11.0-windows\jf-lint.exe`.

## Running them

```powershell
pwsh -File acceptance\run-all.ps1                         # everything, with a verdict
pwsh -File acceptance\run-all.ps1 -Like check             # or a subset
tmp\pwsh-7.7.1\pwsh.exe -File acceptance\check-seasonyear.ps1   # or one script, see below
```

### Which PowerShell

The probes load `jf-lint.dll` into the PowerShell process, so that process has to run on the
.NET the build targets — **.NET 11** since 7.1.0. PowerShell 7.6 runs on .NET 10 and loads the
dll without complaint, then fails on the first type with `Unable to find type [JfLint.Session]`.
PowerShell 7.7 is the first release on .NET 11, and it ships only as a zip and a per-user MSIX.

So the harness runs in a **portable** 7.7: unpack `PowerShell-<version>-win-x64.zip` from
the [PowerShell releases](https://github.com/PowerShell/PowerShell/releases) into
`tmp\pwsh-<version>\`. `run-all.ps1` picks the newest one there by itself (`-PowerShell` overrides
it) and refuses to start when the one it would use is too old; a single script started with an
older pwsh refuses the same way and names the portable one it found.

`run-all.ps1` warms the config cache first (see the next section, it does the rebuild for
you) and then judges on **the exit code and on `!!`**. Both are needed: measured, only 6 of
the scripts here can exit non-zero for a finding — the rest report a real difference as text,
which is why they were green for days while saying `!!` out loud. What it does NOT judge on
is the word `PASSED`; several scripts finish by listing their own `ok` lines and never print
it, and a collector that looked for it called twelve healthy ones broken.

A script that refuses because **this machine** cannot run it is reported as `SKIP`, not red.
Only `probe-keyboard` and `probe-tab-cycle` do that: they inject real keystrokes and need a
real foreground window, which an automation session does not have.

### Why most probes set `SkipSlowScans`

Four checks are 72 % of a sweep's scan time — measured 2026-08-24: flatten 336 s, localimage
245, stale 171, childless 159, against 347 for all the others together. A probe that wants a
window with tabs and rows in it does not need those four answers, so it sets
`$window.SkipSlowScans = $true` and their checks never start. `jf-lint.exe --skip-slow-tabs`
is the same thing from the command line.

Two things it deliberately does **not** do:

* The tabs are still built, only empty. Probes address tabs by index and count them, so a tab
  that disappeared would move every index behind it.
* A tab that never ran is left **out** of `jf-lint-history.db` rather than written as a zero.
  "Measured, nothing found" and "not measured" are different statements and a graph has to be
  able to tell them apart.

`probe-rowmenu` is the exception and must not set it: it picks a row on the childless tab, and
an empty tab there is exactly the failure it was repaired from.

**`SkipScans` goes further and starts no check at all** (6.2.0). It is for probes that time
something on the UI thread: every finished check binds its rows there, and "Missing episodes"
is 3,928 of them. `probe-scroll-smooth` went red in two of three runs while the checks were
landing, once on the deliberate notches, which have no timing to break. Waiting for the checks
is no substitute - two share a library query that takes minutes against the server.

### The config cache after a rebuild — handled, but worth knowing

The `probe-*.ps1` scripts load `jf-lint.dll` **into the PowerShell process** rather
than starting the exe, and that used to have a precondition: run the tool once by hand
first. It no longer does. `Assert-FreshBuild` rebuilds the cache itself by starting the
exe beside the dll (`--scan paths`), so a probe run straight after a build just works.

The reason there is anything to do at all: `jf-lint-config.csx` is compiled at startup and
cached against **both** the config and the tool, so **every** rebuild makes the cache stale
and the next start has to run Roslyn — and PowerShell 7 ships its own Roslyn, already
loaded, at a different version. Without the rebuild a probe dies with

```
Could not load file or assembly 'Microsoft.CodeAnalysis, Version=5.6.0.0' ...
The located assembly's manifest definition does not match the assembly reference.
```

which names neither the config nor the cache. Compiling in the tool's own process avoids the
clash entirely, and every probe after that is a cache hit and never touches Roslyn.

**It cannot be solved on the PowerShell side.** Measured 2026-09-02 on pwsh 7.6.5: three ways
of getting 5.6.0.0 into the default load context were tried and all three refused with the
same `0x80131040` — `Assembly.LoadFrom`, `AssemblyLoadContext.Default.LoadFromAssemblyPath`
on that exact file, and a `Default.Resolving` handler, which never fired at all because the
binder does not consider itself to have failed: `Microsoft.CodeAnalysis` is in pwsh's own
assembly list and wins by simple name before the version is looked at. It loads into a
*custom* context, but `jf-lint.dll` sits in the default one and would not bind to it without
turning every probe into reflection calls.

So it is not a defect in the probes and not one in the tool. It is what loading a WPF
application into a host that has its own compiler costs — and the fix belongs where the
probes already look, which is `Assert-FreshBuild`.

If the rebuild itself fails, the probe says so and names what the tool printed. By hand:

```powershell
jf-lint.cmd --scan unassigned --lang en    # cheapest scan there is; refreshes the cache
```

The six `check-csharp-*.ps1` comparisons — server log, duplicates, gone from disk, layout,
missing episodes, and a batch of six more (no season, orphaned extras, mismatch, no provider
id, subtitles, unassigned) — were removed with the PowerShell tool on 2026-09-23. Their work
was done: each of those checks had been shown to match the tool it replaced, row for row.
**Those tabs have no acceptance check of their own now.** When one of them is next changed,
it gets one written the way `check-codectag.ps1` and `check-seasonyear.ps1` are: invented
inputs through the shipped code first, the live library reported beside it.

## `invented-library.ps1` — a library nobody can tidy away

Not a check but what seven of them stand on since 2026-12-22: `check-badrelease`,
`check-episodemovie`, `check-flatten`, `check-invisible`, `probe-year-disc`,
`probe-surplus-empty` and `probe-undo-names-all`. All seven had been red because they counted real
defects of the library and the user had repaired them, and among them nobody noticed the window
probes that were red for a real fault (7.4.0).

`New-InventedSession` takes made-up items and hands back a real `JfLint.Session` whose
`HttpClient` ends in a class in this file instead of on the network. So the query, the
deserialization, the rule, the grouping and the order are the shipped code, no line of the tool
was changed for it, and no config, key or server is involved. The made-up server answers `/Items`
as Jellyfin 12.4 was measured to in the respects a query can get silently wrong: a field that
only comes when asked for is missing otherwise, and a film in a collection disappears without
`collapseBoxSetItems=false`. What it has no answer for is a 404 and is reported, so a check that
starts asking something new is seen. `New-InventedTool` adds a folder of its own for a probe that
opens the window, and with that the user's lists are never opened.

`Compare-Invented` wants exactly the expected rows in exactly the expected order. The live library
is still read by the first five and reported; a line there is judged only where tidying up cannot
turn it red.

Trusted because it was broken: 57 faults were put into the shipped code one at a time - a field no
longer requested, a boundary of a pattern gone, a threshold one off, a sort turned round, "no"
taken for "yes" - and each was caught by the check it was meant for. The first round caught 55; the
two that got through were the boundaries of the `SxxExx` pattern, which one name tested on both
sides at once, and a name for each side was added.

## `check-lang.ps1` — the language files

Rescued from the PowerShell tool's own tests, and rewritten for the half that survives it.
Two of its four checks were about `jf-lint.ps1` — the `{{Key}}` placeholders in its XAML
string and its `$Lang.Xxx` lookups — and went with that file on 2026-09-23. The other two are
about `lang\*.json` itself and hold for whatever reads them.

For the C# it asks the **built assembly**, not the sources: tab headers, column headings,
toolbar captions and menu labels are plain strings inside `TabRegistry`, `Toolbar` and
`RowMenu`, so a regex finds the 69 literal `Lang.T("…")` lookups and misses all 66 of those.

It matters because `Lang.T` answers an unknown key with `{{Key}}` — deliberate, and far
better than a blank, but only visible if somebody opens the tab it is on.

> Two false positives were fixed while rescuing it, both in the `$Lang.` pattern. `$Lang` is
> a hashtable, so `$Lang.ContainsKey($k)` looked like a key and had been reported as missing
> by **every** run of the original. And the obvious fix is not enough: without a `\b`, the
> engine backtracks until the lookahead is satisfied and reports `ContainsKe` — the same
> false positive one character shorter, with the length as the only clue.

## `probe-mismatch-ok.ps1` — the "checked, this is fine" list

Drives the real window: marks the first pending row, checks both grids and the file on disk,
takes it back, and checks both again.

**It writes the real `Jellyfin-Lint-MismatchOk.json`**, because pointing the tool at a copy
would test a path that does not exist. A byte-for-byte backup is taken first and restored
afterwards whatever happens — including when the probe itself throws — and the last line it
prints says whether the file came back identical. That file is hand-curated and cannot be
regenerated, so read that line.

## `probe-surplus-empty.ps1` — "nothing found" above a list that holds everything

Drives the real window, runs "More episodes than the catalogue has" through the tab's own
Refresh, and checks the upper grid in two cases: with every decision filed it must hold
exactly one placeholder saying "— nothing found —"; with one decision taken back it must hold
that real row and **no** placeholder. The second case is what shows the line is not simply
always there. On 3.1.4 the first case showed 0 rows — the scan had found 83, the lower list
took all of them, and nothing put the empty line back.

Since 2026-12-22 the window looks at an invented season with three surplus episodes, all three filed
beforehand, and runs from a folder of its own (`New-InventedTool`). Until then it needed the user's
list to cover every row, and rewrote that list and put it back.

## `probe-undo-names-all.ps1` — "Take back" names every decision

Drives the same tab, files every open row of the upper grid, selects every row of the lower
one and clicks Take back with a Confirm that records the lines it was handed and answers no.
Every selected entry has to be named, with no "... n" line. On 3.1.5 it got 13 lines for 83,
the last one "... 71" — a cap from the message-box days that outlived the scrolling list.

The season is invented and holds fourteen surplus episodes, because the cap only showed above
twelve; the real library had 83 when this was written and one in December. It runs from a folder
of its own like the probe above, and also reads the file afterwards: after a "no" all fourteen
decisions are still in it.

## `probe-year-disc.ps1` — "Year does not fit" and movies that are discs

Twelve invented entries through the shipped scan, of which exactly five may come back: a disc label
and a disc image whose folder is years off, a disc straight in its release folder, a film in a
collection, and a series far outside its run. Among the other seven are a disc that fits, a file
name with a year in it, a folder with two years of which one fits, a gap one short of the
threshold, and a series that fits its last year only. The live rows are reported. One is judged,
because only a fault can list it: Naufragos, a real disc image in a folder saying 2002, fits its
match and must stay out. Until 2026-12-22 five real entries were expected by name and distance.

## `probe-dup-var.ps1` — versions kept on purpose leave "Duplicate episodes"

Two parts. The rule on invented files, through reflection on the shipped build: var-A with var-B
is on purpose; var-A with an unmarked file, var-A twice, or a lone var file are not; the mark is
case-insensitive, and a word like `various` is no mark. Then the scan against the real server from
the command line: no row whose file carries a `-var-` mark, while Buck Rogers (alternate cut, not
covered by this rule yet) and Knight Rider (REMUX against x264, real copies) keep their 8 and 6
rows. On 3.1.7 the tab held 50 `-var-` rows. The expected counts are the library as it stood on
2026-09-27.

## `probe-subs-video.ps1` — "Subtitles" finds the video the way Jellyfin does

Four parts. The language rule on 17 invented remainders, through reflection on the shipped
build: the flags Jellyfin 12.1 sets aside - `forced`, `foreign`, `default` (contained, any case)
and `cc`, `hi`, `sdh` (equal) - are skipped, the first language from the end wins, titles are
walked through, and `hi` is Hindi only until another language follows. The video rule on 6
names: the subtitle's name starts with the video's name and a dot or nothing follows. The scan
against the real disk from the command line, compared BY FULL PATH with an independent walk run
in the same pass (`measure-subs-attach.ps1 -OutJson`: own walk, own matching, own pairing) - so
the part stays right while the library is being cleaned up. Until 4.0.2 it compared against a
fixed list of names, and that list went stale three times in one day. And a folder built in
`tmp\` with one file per
branch - VobSub pair, index without `.sub`, header against name, hyphen, ordinal pairing -
handed to the folder check and deleted afterwards, because the disk has no index without its
`.sub` and that branch could otherwise only ever stay silent. Broken once on purpose (pairing
without regard to case), part 4 went red on exactly `Case.de.idx` and `case.de.sub`.

On 3.2.1 part 3 was red: the group did not exist and the language group held 17 rows. It
replaces `probe-subs-forced.ps1` (3.2.1, 766 of 783 rows `.xx.forced`). When both groups are
empty, part 3 agrees over nothing and says so; part 4 is then the part that carries the proof.

## `check-audiolang.ps1` and `probe-audiolang-tab.ps1` — "Audio language"

The check has five parts. The language rules on fixed vectors: which setting names which
language (`de`, `DE`, `deu`, `ger` all name German), which track tags count for it (a region
such as `de-DE` too), and which say nothing (none, blank, `und`). The grouping through the
shipped `Run`, with a made-up fetch injected as the cache so every answer is known beforehand -
two languages over ten invented files (one of them never read, with its own sentence), once with
two groups left empty, and a fetch the server already filtered for German, which may be
regrouped under German only. Stage 1 without
the button, which must either answer from the plugin or say why it did not, never bind a zero,
and where it answers, agree with stage 3 by id. And stage 3 against a computation that shares no
code with the scan: its own request, its own stream filter, its own reading of the rule - which
is what catches an adapter that drops tracks, and section 2 cannot. And the plugin's language
filter (`AudioStreamsDB?withoutLanguage`, JFLint 12.41) against the rule over the whole library:
the route unfiltered with the rule applied here, against the route filtered, for `de`, `en` and
`German`, plus `xx`, which must be refused with 400 rather than answered with an empty list. That
is the one part of the rule that lives twice, on the server and here. Two HTTP fetches of every
track, about five minutes altogether.

The probe drives the window: the picker, the tab left unrun with its reason when no language is
picked or the plugin sends no tracks, a regroup from a planted fetch the server cannot have
produced (rows from it prove the cache was read, not the server), "none" putting it back, a pick
made while the check runs being carried to its end, and a fetch filtered for German not being
regrouped under French. Broken once on purpose - the carry-over
disabled - it went red on exactly that. Its first run also found a fault outside the tab: a tab
that had never been filled showed "(0)" in its header.

## `check-unread.ps1` — "Files never read"

Two parts. The disk reading on files made up in `tmp\unread-probe` for every branch: all zeros,
zeros for the first kilobyte and data after it (only the head counts, by design), data at the
start, an empty file, one shorter than a kilobyte, one that is not there, and a path no mapping
covers - removed again afterwards. And live, the scan's own query against the sweep's shared
fetch, which must give the same rows, with a check that the shared fetch was really used. The
rows are reported, not expected: the three zero-filled files of 2026-09-29 are going to be
replaced, and a check that bet on them would go red that day. Broken once on purpose - an empty
file counted as not checked - it went red on exactly that file.

## `check-moviefolder.ps1` — "Movie folder not recognised"

Three parts. The list rule on made-up library rows: a movie hanging off the folder its own file
lies in is flagged, a quality folder is not - neither for its recognised movies nor for a stray
file lying loose in it - and a movie with a dangling parent or no path is passed over. That rule
cannot be tested live without planting a stray file in a quality folder. The cause on folders made
up in `tmp\moviefolder-probe`: an ordinary subfolder, the folders Jellyfin skips in other letter
cases than its own lists (`SUBS`, `Theme-Music`, `Featurettes`, a dot folder, `extrafanart`), a
subfolder hidden by an empty `.ignore`, one under a `.ignore` with rules (not evaluated, so it must
stay visible), a `Sample` folder (Jellyfin ignores what is inside one, not the folder), three
videos, a subfolder and two videos at once, no video, a missing folder and an unmapped path. And
live, the scan's own query against the sweep's shared fetch, which must give the same rows. The
rows are reported, not expected. Broken once on purpose - the quality-folder exclusion taken out -
it went red on exactly the stray file.

## `check-extaudio.ps1` — "External audio"

Two parts. The walk over a tree made up in `tmp\extaudio-probe` with one case per rule: a track in
a subfolder, a `theme-music` folder (also in capitals), a subfolder hidden by an empty `.ignore` in
it or above it, one under a `.ignore` with rules, a subfolder whose parent holds no video, a dot
folder, and beside a video: tracks that belong to it (`.de.ac3` and the bare name), a theme song,
one named after another video, one named after none, and one joined with a hyphen, which is no
delimiter for Jellyfin. And the walk live over every library root, reported, not judged;
`-SkipLive` leaves it out. Broken once on purpose - the `.ignore` test taken out of the subfolder
rule - it went red on exactly the two hidden folders.

## `check-childless.ps1` — "Folders holding nothing"

Two parts since 2026-12-21. The rule on six made-up folders under a library, fed to
`ChildlessFolderScan.HoldingNothing` by reflection: one with nothing below it, one with only a
`Tonspur` subfolder, one with a film directly below, one with a film two levels down, one with a
video four levels down, one with an episode below a season folder - exactly the first two may come
back. And live, the scan as the command line runs it: the rows reported, not expected, and judged
only where tidying cannot turn them red - the Bud Spencer collection folder is not reported, no row
offers to delete, every row links to its item. Until that day the live rows were the positive
control, and two named folders went red because they had been fixed; the library also no longer held
a folder with only a subfolder left, so a rule of "no children" passed. Broken on purpose twice -
folders counted as content, and only the direct parent marked - it went red on exactly the
`Tonspur` folder and on the three deeper ones.

## `check-titleshift.ps1` — "Title belongs elsewhere"

Two parts since 2026-12-21. The whole scan on a made-up library, handed in as the sweep's shared
fetch (an internal `LibrarySnapshot` constructor over rows that are already there): a neighbour's
title, a title with hyphens as separators, `oe` against `ö`, `ss` against `ß` with another episode
spelled `ss`, a title two episodes share, a title only another series has, a file with no title,
and a three-digit double episode. Exactly four rows may come back, with their ranks and owners. And
live, reported per series, judged only where tidying cannot turn it red: no row names itself, every
row links to its item, Mission Erde S03E20 is not reported. Until that day the live numbers had
lower bounds, and four fixed series took 265 rows down to 48 - against which two of the three
extractor breaks the bounds were built for changed nothing. Broken on purpose eight ways (two-digit
marker, no hyphen split, no `ß` step, no `Ö` step, shared titles counted, series ignored, a wider
neighbour, both self-exits removed), it went red each time on the case written for it.

## `probe-copy-rows.ps1` — "Copy rows", and the clipboard it borrows

Runs the real command, so it writes to the clipboard and puts back what the user had there. The
read straight after that write fails as a rule - something else is looking at the new contents,
measured in three runs of three - and until 2026-12-22 that read counted: the probe called an intact
clipboard lost. It asks for up to three seconds now. The other direction was worse and had not
happened: a clipboard that could not be read at the START was taken for an empty one, cleared at the
end and reported as intact. Now the probe leaves it alone and says that this part was not measured.
Both were tried on purpose, with something else put back and with the first read failing.

## `probe-tab-rows.ps1` — the tab headers stay where they are

WPF's `TabPanel` moves the row holding the selected tab down to the content, so with the strip in
four rows every click reshuffled it. `FixedRowTabPanel` keeps the rows in table order. The probe
selects the first tab, one in the middle and the last, and compares the position of every header
after each. Three controls: the strip has to wrap into at least three rows (it narrows the window
until it does), every row must still be flush on both sides, and the side placement must stay
one column in table order. With the stock `TabPanel` swapped back in, all 36 headers moved and the
rows were out of table order.

## `probe-row-alignment.ps1` — no row drawn indented

The grids reuse row containers (`Recycling`) since 6.2.0, and in a two-level grouping a reused
row sometimes came back with its hidden row header visible at 6 px, which pushed its cells
right - the "one row drawn indented" of 1.4.3. `RowHeaderWidth="0"` takes that room away. The
probe runs the real "Missing episodes" tab twice: shifted sideways, 80 random jumps, the wheel,
groups collapsed and expanded, and after every step each visible row's cells against the other
visible rows at the same depth. As shipped none may be out of line; with `RowHeaderWidth` put
back to automatic it must find some, or the zero says nothing. On 2026-09-29: 0 in 2,025
placements as shipped, 21 steps with a row out of line broken. Needs the server, because the
fault needs the real grouping.

## `probe-path-clip.ps1` — the path columns keep the end

Since 6.2.2 a path column shows the whole path right-aligned and lets the cell cut off the start
(styles `Text_ClipLeft`, `Text_Mono_ClipLeft`); it replaced `probe-head-trim` with the cell class
that computed the cut. Checked on rendered pixels and on geometry: a long path ends at the box's
right edge at 21 widths and overflows to the left, a short one sits right and whole, nothing is
drawn outside the box, and in the real grid every path cell ends at its right edge and is clipped
(the column is forced to 300 px first - at the width saved on this machine the sample fit whole).
Geometry is not optional: broken to left alignment on purpose, the pixel checks alone stayed
green, because an overflowing left-aligned text also inks the box from edge to edge. The control
is the end-trimming style, whose ellipsis walks as the edge moves.

Since 6.3.0 it also checks the fade at a cut edge (`PathColumn`): a mask on exactly the cut cells
and none on the one that fits, and on the rendered grid the darkest ink of a cut cell's first
4 px against that of its text further in. Two traps on the way, both of them "found no ink at
all": `RenderTargetBitmap.Render(grid)` carries the grid's offset in its parent into the bitmap,
and the grid has no background, so its text lies on transparent pixels and has to be composited
onto white before its brightness means anything.

## `probe-scroll-smooth.ps1` — the wheel eases and accelerates

Run it in a process of its own (`pwsh -File`): a second run in the same process fails on the
mouse device, which belongs to the first UI thread. The distances are exact - one notch 48 px,
two quick ones 144, five spun 720, fourteen spun 4,560 (the ceiling of 10) - and the easing is
judged on the time from a tenth to nine tenths of the way. That span comes out longer than the
animation, because a quiet window off every screen draws only its first frames at frame rate;
the old cubic curve, built on purpose, still measured 33 and 42 ms against 187-327 ms.

## `probe-global-search.ps1` — one search over every tab

Types four needles into the global box and checks three things: how long a pass takes, that
each tab header's match count is what its grid actually shows, and that the two log tabs are
left alone.

The count is the part worth checking. It is computed for every tab, but the view is only
rebuilt for the tab in front — that split is the whole reason the search is usable, and it
is also exactly how the header could end up claiming a number nobody can see.

> Its first version waited for the status line to say something, and the status line already
> said "ready" at startup. So it stopped before the 200 ms debounce had fired, measured 30 ms
> of nothing happening, and reported a pass. It waits for the header to change now.

## `probe-tab-cycle.ps1` — does Tab come home

One trip round the window: search box, tab strip, grid, the two toolbars, back to the search
box. Five stops, and the point is the last one - **a WPF ToolBar navigates `Cycle` by
default**, so Tab that reached one went round its buttons for ever. The right-hand tray, with
its single button, trapped the keyboard just as completely and looked like a dead key.

Setting `TabNavigation="Once"` on the ToolBar is only half of it: the buttons live in the
template's own panel, which holds `Continue` as a *local* value, and a local value beats an
implicit style - measured, the style did nothing. The panel is told directly, once the
template exists.

It also checks the thing that pays for the shortcut: the arrow keys still walk along a bar.

## `probe-focus-visual.ps1` — can the focus be SEEN

The keyboard reaching a control is worth nothing if nothing shows it, and that is not a
hypothetical: a focused toolbar button drew a faint blue tint and nothing else, which reads
as hover. The keyboard had left the grid and gone up to the toolbar, and it looked like it
had got stuck.

Both kinds of button carry marching ants now - white inside a coloured one, purple on the
pale toolbar - and this renders each with and without the focus and compares the pictures.
Two things had to be learnt to photograph them at all:

* **A focus visual is an ADORNER**, so rendering the button alone leaves it out. The whole
  window is rendered and the button cut out of it.
* **WPF only draws focus visuals once the user has navigated by keyboard.** A programmatic
  `Focus()` leaves that flag off and the adorner is simply not created - the first version
  measured a missing ring that was there all along. The flag is internal, and the probe sets
  it by reflection, which is the only way that does not involve winning a fight with the
  foreground window.

It compares whole pictures rather than counting a colour: the crop takes in the page behind
the button, which is white, so "count the white pixels" counted the background.

## `probe-keyboard.ps1` — Tab and Ctrl+Tab, with the keys really pressed

> **It takes over the keyboard for about two seconds.** The window is shown at 100,100, put in
> front, and real key presses are sent through `keybd_event`. It refuses to send anything if
> the window did not come to the front, because keys go wherever the focus is.

That cost is not avoidable here: **`Keyboard.Modifiers` comes from the device, not from the
event**, so a raised `KeyEventArgs` for LeftCtrl leaves it empty. The first version of this
did exactly that, measured "Ctrl+Tab does nothing", and would have sent me looking for a
fault in a handler that was fine.

What it measures, with the focus in a grid: Ctrl+Tab walks forwards, Ctrl+Shift+Tab back, and
plain Tab leaves the tab strip alone and moves the focus out of the grid instead. The three
pull against each other - a DataGrid claims Tab with any modifier, so the handler that frees
plain Tab took Ctrl+Tab with it until the two were separated.

## `probe-search-regex.ps1` — the regex switch, and every box being a search box

Four things, each of which fails differently:

1. **Every search box is one.** The two log tabs used to build a plain `TextBox`, so they had
   no cross, no cue text and no rounded corners while the global box had all three. The probe
   selects each log tab first — a `TabControl` builds only the tab in front, so an unvisited
   tab's box is not in the visual tree at all, and counting without that finds two boxes and
   calls it a pass.
2. **The switch changes what the text means.** Measured with `trek star`: two rows as words,
   none as a pattern. The first attempt used `star trek`, where both modes happened to find
   the same two rows — a check that passes on a coincidence of the data is not a check.
3. **What `NonBacktracking` refuses still works.** `(?<=Star)\s*Trek` and `(\w+)\s+\1` throw
   at construction, so their being *accepted* is the proof that the fallback engine is
   reached.
4. **A half-typed pattern looks half-typed.** `(Star|Trek` gets the invalid flag, the rows
   stay exactly as they were, and the status line carries the compiler's own message; typing
   the closing bracket clears all three.

It also closes and reopens the window twice, because the mode is remembered — **in both
directions**. A flag that is only ever written when true looks fine until somebody switches
it off. The user's state file is backed up and put back afterwards, since these windows are
allowed to save.

## `probe-zoom-freeze.ps1` — the zoom transform must stay writable

Two things that pull against each other. A tooltip is its own popup window, so it only
scales if it is given the window's transform; but handing that transform to an implicit
`Style` **freezes** it — a Style seals on first use and sealing freezes its setter values —
after which the next Ctrl+MouseWheel throws *"Cannot set a property ... because it is in a
read-only state"*.

That crash reached the user. It looked intermittent because nothing is sealed until the
first tooltip appears, so zooming works for a while. This probe measures the trap and the
feature together: the tooltip's size on screen at two zoom levels, and `IsFrozen` afterwards.

## `probe-rowmenu.ps1` — the window, not a check

The odd one out: it builds the real window offscreen, waits for every scan, and reports per
tab whether the grid has a context menu and whether that menu's transform is **reference**
equal to the window's zoom. Both are failure modes that neither a build nor a screenshot can
see — a tab without a menu simply has no right-click, and a menu with its own transform
stays at 100 % beside content scaled to 140 %.

It also opens the menu on a tab whose rows can be removed and on one whose cannot, because
"always enabled" and "correct" look identical on one sample.

> Its first two versions found no grid at all — `FindName` does not resolve names assigned
> in code, and a `TabControl` hosts the selected content itself rather than under the
> `TabItem` — and reported *"0 tabs without a menu"* for it. There is a positive control now
> that throws instead. Worth remembering when reading any line here that says OK.

## `check-ghosts.ps1` — does the server still agree with its own database

Asks the library two ways and subtracts. The user-less recursive listing is answered from
Jellyfin's **in-memory folder tree**; the same ids asked back by id are answered from SQL.
Anything in the first and not in the second is an entry the database no longer holds and the
server is still handing out — the thing that makes a removal look as though it failed, and
that only a restart or the plugin's `ForgetCachedChildren` clears.

It prints three numbers, and the middle one is the point:

```
walked : 48831
live   : 48831
ghosts : 0
control: 48831 id(s) asked, 48831 came back (100,0 %)
```

**A route that cleared too much would also report 0 ghosts.** Only an unchanged `live` says
nothing real was lost, which is why the count is printed rather than a verdict. The control
line is there for the opposite failure: if the id route answered nothing at all, every row
would look like a ghost.

Read-only, and slow in a harmless way — 326 requests of 150 ids each, 30 s to 3 minutes
depending on what else the server is doing. Ids are batched because a URL has a length
limit, not for speed.

> Measured with it on 2026-08-07: pressing "Clear cached folders" left `walked`, `live` and
> `ghosts` exactly as they were, and the walk immediately afterwards took 23.2 s against
> 11.5 s before and 9.9–11.2 s on the three runs after. That single outlier is the folder
> tree being rebuilt from the database - an independent sign that the button did something,
> next to the plugin's own report of 98 folders.

## `probe-ask-dialog.ps1`, `probe-stale-cacheonly.ps1`, `probe-lost-messages.ps1`

Three smaller ones, each with its own positive control, because each measures something
whose failure looks like a pass:

* **`probe-ask-dialog.ps1`** — the question dialog scales with the zoom, and the restart
  button carries the number of sessions playing. A `LayoutTransform` on a **window** does
  nothing at all (712 × 122 on screen at 100 % and the same at 140 %), so this measures
  screen pixels at both zooms rather than `ActualWidth`.
* **`probe-stale-cacheonly.ps1`** — the "already removed" label on the gone-from-disk tab.
  Three rows out of three marked proves nothing, so it calls the check with a live folder
  as well, which must come back **unmarked**.
* **`probe-lost-messages.ps1`** — the three texts the port had promised in `lang\*.json` and
  never sent: the fallback warning in the tab, the folder that is gone, the program that
  cannot be started. It forces a fallback with `FirstStage = 3` and drives the two failure
  paths through a mapping pointing at a drive that does not exist, so nothing is launched.

## What "passed" means, and what it does not

`run-all.ps1` judges on the exit code and on `!!`, see "Running them". A script whose lines
are all `ok` has passed; one that prints `!!` has not, whatever its exit code says.

A check over the live library that answers zero rows is **not** a pass. `0 == 0` proves a
scan started and stopped, not that it builds the right row — which is why the checks written
since the comparisons went feed invented inputs to the shipped code before they look at the
library, and report the library without a floor.

## The comparisons that were here until 2026-09-23

They pulled the PowerShell scan out of `jf-lint.ps1` by name rather than holding a copy, so a
test could never run against something that had drifted from what the user ran. That is also
what ended them: the PowerShell half went with the tool. Keeping both tools in step had become
the cost - on 2026-09-20 five of its queries were found stale, and only one of them had shown
up as a difference. The six scripts are in the history, in the commit that removed them.
