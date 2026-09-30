#nullable enable

using System;
using System.Collections.Generic;
using System.Linq;
using JfLint.Scans;

namespace JfLint.Ui;

/// <summary>
/// One column of a findings grid.
/// </summary>
/// <param name="HeaderKey">Its heading, as a language key.</param>
/// <param name="Binding">Which property of <see cref="Row"/> it shows.</param>
/// <param name="Width">Its width in pixels.</param>
/// <param name="HeadTrim">
/// Whether a value too long for the column loses its START instead of its end - right-aligned
/// and cut off on the left, without an ellipsis (6.2.2), faded in where it is cut
/// (<see cref="PathColumn"/>, 6.3.0).
/// </param>
/// <remarks>
/// <para>
/// Fixed widths, and none of them star-sized. With several star columns every pixel taken
/// from one is handed to the others and the drag handle springs back, which feels like
/// rubber; the widths are restored per machine anyway.
/// </para>
/// <para>
/// <paramref name="HeadTrim"/> is for the path columns. Every row of one library shares the
/// same first hundred characters - mount point, share, disk - and what tells the rows apart
/// is behind that. Trimming the end, which is all WPF's TextTrimming offers, cuts away the only
/// part worth reading. It is opt-in per column rather than guessed from the binding name, so a
/// column added later says which end it wants instead of inheriting one by accident.
/// </para>
/// </remarks>
public sealed record ColumnSpec(string HeaderKey, string Binding, double Width, bool HeadTrim = false);

/// <summary>
/// What a tab's lower list is called: its two buttons, its heading and its reason box.
/// </summary>
/// <remarks>
/// Held as seven whole keys rather than one stem the window bolts suffixes onto. The stem
/// was the first attempt and it cost the guard: <c>check-lang.ps1</c> finds keys by the
/// literal inside a <c>T("…")</c> call, so <c>T(prefix + "BtnMarkOk")</c> is invisible to
/// it - eight keys stopped being checked, four of which had been checked for weeks, and
/// nothing said so. Spelling them out here puts them back where the table probe reads them.
/// </remarks>
/// <param name="MarkOkKey">The button that files a row under "this one is fine".</param>
/// <param name="MarkOkTipKey">What that button's tooltip says.</param>
/// <param name="UndoKey">The button that takes a decision back.</param>
/// <param name="UndoTipKey">What that button's tooltip says.</param>
/// <param name="LabelKey">The heading over the lower list.</param>
/// <param name="ReasonLabelKey">The cue text in the reason box.</param>
/// <param name="ReasonTipKey">What the reason box's tooltip says.</param>
public sealed record OkPaneTexts(
    string MarkOkKey,
    string MarkOkTipKey,
    string UndoKey,
    string UndoTipKey,
    string LabelKey,
    string ReasonLabelKey,
    string ReasonTipKey);

/// <summary>
/// One tab: what fills it, what it is called, and what it shows.
/// </summary>
/// <param name="Key">Its name. Rows of a multi-tab scan carry it in <see cref="Row.TabKey"/>.</param>
/// <param name="ScanKey">Which check fills it, or null for the app's own log.</param>
/// <param name="HeaderKey">Its heading, as a language key.</param>
/// <param name="HintKey">The line above the grid explaining what the tab is for.</param>
/// <param name="Columns">Its columns, left to right.</param>
public sealed record TabDefinition(
    string Key,
    string? ScanKey,
    string HeaderKey,
    string HintKey,
    IReadOnlyList<ColumnSpec> Columns)
{
    /// <summary>
    /// Gets the row properties this tab groups by, outermost first.
    /// </summary>
    /// <remarks>
    /// One level for the findings tabs, two for the missing-episode one - series, then
    /// season. Empty means no grouping at all, which is the app log.
    /// </remarks>
    public IReadOnlyList<string> GroupBy { get; init; } = [nameof(IScanRow.Group)];

    /// <summary>
    /// Gets a value indicating whether this tab's cells are set in a fixed-width font.
    /// </summary>
    /// <remarks>
    /// For the two tabs that show log lines. Log text is written to be read in a fixed
    /// pitch: timestamps line up between rows, and the paths, ids and stack fragments inside
    /// a message are things one compares character by character down a column rather than
    /// reads as prose.
    /// </remarks>
    public bool Monospace { get; init; }

    /// <summary>
    /// Gets the columns of a second grid beneath this one, or null when there is none.
    /// </summary>
    /// <remarks>
    /// Only the name-vs-folder tab has one: its lower list holds the hits already judged
    /// fine. Expressed here rather than as a special case in the window so the split layout,
    /// the buttons and the persistence all follow from one entry - and so the next tab that
    /// wants a "checked" list is one line rather than a second copy of all of it.
    /// </remarks>
    public IReadOnlyList<ColumnSpec>? OkColumns { get; init; }

    /// <summary>
    /// Gets what that lower list and its buttons are called, or null when there is none.
    /// </summary>
    /// <remarks>
    /// Set exactly where <see cref="OkColumns"/> is. The two belong together - a tab with
    /// columns and no texts builds a pane whose buttons have no captions - and the window
    /// asserts as much rather than falling back to one tab's wording on another's list.
    /// </remarks>
    public OkPaneTexts? OkTexts { get; init; }

    /// <summary>
    /// Gets which stored list this tab files its decisions into, or null when it has none.
    /// </summary>
    /// <remarks>
    /// <para>
    /// The window used to pick the list with <c>tab.Key == "MixedQuality" ? … : …</c>, and the
    /// comment beside that line already said what should happen instead: "a third list is an
    /// entry in the registry rather than another arm of this expression". It is now, because a
    /// third list arrived - and the old expression would have been worse than a compile error:
    /// its ELSE branch was the mismatch list, so a new tab with OkColumns and no arm of its own
    /// would silently have filed its decisions into another tab's file.
    /// </para>
    /// <para>
    /// Held as a factory rather than an instance: the lists read a file when they load, and a
    /// static table is built long before the window decides which tabs it is going to show.
    /// </para>
    /// </remarks>
    public Func<IOkList>? OkListFactory { get; init; }

    /// <summary>
    /// Gets the line the upper grid shows once every finding has been filed into the lower
    /// list, or null when the tab shows nothing then.
    /// </summary>
    /// <remarks>
    /// A scan emits its "nothing found" line only when it finds nothing. On a tab with a lower
    /// list it can find rows and still leave the upper grid empty, because the split moved them
    /// all down - and a bare grid, with no heading and no line, reads as "not loaded" rather than
    /// "nothing open". The scan owns the text, so the scan provides the row; the window only adds
    /// it when nothing real is left above. Set for the surplus tab, where the 83 Voyager rows
    /// made it happen; the mixed-quality tab holds rank headings open with rows of its own, and
    /// the name-vs-folder tab does not group at all.
    /// </remarks>
    public Func<Lang, IScanRow>? OkEmptyRow { get; init; }

    /// <summary>
    /// Gets the caption of this tab's own start button, or null when the check runs by
    /// itself with all the others.
    /// </summary>
    /// <remarks>
    /// Two checks cost real time rather than a round trip: one walks every library root on
    /// the disks and the other downloads about 30 MB of server log. The PowerShell tool put
    /// both behind a button and the port started them with everything else, so every start
    /// paid for two answers nobody had asked for. A tab with a button is also the only tab
    /// that says what it is going to cost before it does it.
    /// </remarks>
    public string? ScanButtonKey { get; init; }

    /// <summary>Gets what the status line says while that button's check runs.</summary>
    public string? ScanNoticeKey { get; init; }

    /// <summary>
    /// Gets a value indicating whether this tab's FIRST group is the worse of them.
    /// </summary>
    /// <remarks>
    /// <para>
    /// Only affects the colour of the first number in the header. A tab whose rows carry more
    /// than one rank counts its groups separately either way - "(14 + 90)" rather than
    /// "(104)" - because the sum hides the only distinction the tab is drawing.
    /// </para>
    /// <para>
    /// Whether that first group is also the ALARMING one is a second question, and not one
    /// the rank can answer: rank is an order, and an order does not say that the front of it
    /// is bad. Errors before warnings, yes; folders before files in "gone from disk", no -
    /// neither of those two is worse than the other, and red there would be a claim the tab
    /// is not making.
    /// </para>
    /// </remarks>
    public bool FirstGroupIsSevere { get; init; }

    /// <summary>
    /// Gets a value indicating whether this tab's check starts with all the others although it
    /// has a button of its own.
    /// </summary>
    /// <remarks>
    /// For the audio-language tab, whose answer costs two very different amounts: about a second
    /// from the plugin's route, about two minutes over HTTP. The refresh brings the first, the
    /// button the second, and the scan tells the two runs apart by
    /// <see cref="ScanOptions.ViaButton"/>.
    /// </remarks>
    public bool RunsOnRefresh { get; init; }

    /// <summary>
    /// Gets a value indicating whether this tab carries the language picker beside its button.
    /// </summary>
    public bool AudioLanguagePicker { get; init; }

    /// <summary>Gets a value indicating whether this tab only fills when asked.</summary>
    public bool OnDemand => ScanButtonKey is not null && !RunsOnRefresh;

    /// <summary>
    /// Gets a value indicating whether this tab's check is one of the expensive ones.
    /// </summary>
    /// <remarks>
    /// <para>
    /// Measured across a full acceptance sweep on 2026-08-24: flatten 336 s, localimage 245,
    /// stale 171 and childless 159, against 347 for all the other checks together. Those four
    /// are 72 % of the scan time, and <c>--skip-slow-tabs</c> leaves them unstarted for a run
    /// that only needs a window to look at.
    /// </para>
    /// <para>
    /// Two more joined them on 2026-08-30 at the user's request, and they are a different
    /// order of magnitude: <c>invisible</c> 15.7 s and <c>titleshift</c> 14.2 s, against 0.4 s
    /// for noid, yearmatch and duplicates and 2.5 s for badrelease. So the flag no longer means
    /// only "one of the four that dominate" - it means "not worth paying for on a run that
    /// just wants a window". Both walk every episode in the library, roughly 25,000 rows, and
    /// neither answers a question one is usually asking at startup.
    /// </para>
    /// <para>
    /// Marked here rather than in a list beside the switch, for the reason the whole registry
    /// exists: the PowerShell tool keeps four hand-written lists of tabs, and that is how its
    /// seventh ended up without an ellipsis, without a scaled menu and without saved widths.
    /// </para>
    /// <para>
    /// The TAB is still built either way. Skipping the SCAN and dropping the tab are different
    /// things - the acceptance probes address tabs by index and count them, so one that
    /// vanished would move every index behind it.
    /// </para>
    /// </remarks>
    public bool Slow { get; init; }
}

/// <summary>
/// Every tab the window has, in the order they appear.
/// </summary>
/// <remarks>
/// <para>
/// One table, and everything derives from it: the tabs themselves, their columns, which scan
/// to start, where finished rows go. The PowerShell tool kept four hand-written lists of
/// grids instead, and when a seventh tab arrived it was added to one of them - so that tab
/// silently had no ellipsis, no scaled context menu and no saved column widths, and nothing
/// threw. Adding a tab here is one entry.
/// </para>
/// <para>
/// The order is a choice, not the order the scans finish in.
/// </para>
/// </remarks>
public static class TabRegistry
{
    private static readonly IReadOnlyList<ColumnSpec> FindingColumns =
    [
        new("ColSeries", nameof(Row.Series), 300),
        new("ColFinding", nameof(Row.Finding), 330),
        new("ColPath", nameof(Row.JellyfinFolder), 500, HeadTrim: true)
    ];

    /// <summary>Gets every tab, in display order.</summary>
    public static IReadOnlyList<TabDefinition> All { get; } =
    [
        // First on purpose, and with a background of its own. It is the tab that says whether
        // the numbers on all the others can be trusted - a run that fell back to a slower
        // route answers a slightly different question, and that is only visible here.
        // Its columns are named here like every other tab's, and that is not tidiness: the
        // filter searches the columns THIS TABLE names, so an empty list meant the app log's
        // box had nothing to look at and hid every line the moment anything was typed.
        new("AppLog", null, "TabAppLogHeader", "TabAppLogHint",
        [
            new("ColWhen", nameof(LogEntry.When), 90),
            new("ColLogLevel", nameof(LogEntry.Level), 70),
            new("ColMessage", nameof(LogEntry.Message), 900)
        ])
        { GroupBy = [], Monospace = true },

        // The reason the tool exists, so it comes before the checks that look for damage.
        // Two levels of grouping and its own columns - see IScanRow for why that is a
        // different row type rather than four more properties on Row.
        new("Missing", "missing", "TabMissingHeader", "TabMissingHint",
        [
            new("ColEpisode", nameof(MissingRow.Code), 100),
            new("ColTitle", nameof(MissingRow.Title), 700),
            new("ColAired", nameof(MissingRow.Aired), 100)
        ])
        {
            GroupBy = [nameof(IScanRow.Group), nameof(IScanRow.Group2)]
        },

        new("Unknown", "unknown", "TabUnknownHeader", "TabUnknownHint",
        [
            new("ColEpisode", nameof(UnknownRow.EpisodeLabel), 90),
            new("ColTitleName", nameof(UnknownRow.Title), 500),
            new("ColFile", nameof(UnknownRow.File), 360)
        ]),

        new("Extras", "extras", "TabExtrasHeader", "TabExtrasHint",
        [
            new("ColType", nameof(ExtraRow.ExtraType), 110),
            new("ColTitleName", nameof(ExtraRow.Title), 500),
            new("ColFile", nameof(ExtraRow.File), 360)
        ]),

        // Not grouped either, and worst overlap first - the order IS the ranking.
        new("Mismatch", "mismatch", "TabMismatchHeader", "TabMismatchHint",
        [
            new("ColOverlap", nameof(MismatchRow.Overlap), 70),
            new("ColType", nameof(MismatchRow.Kind), 60),
            new("ColNameNoUser", nameof(MismatchRow.JellyfinName), 300),
            new("ColNameUser", nameof(MismatchRow.JellyfinNameUser), 300),
            new("ColFolder", nameof(MismatchRow.Folder), 400)
        ])
        {
            GroupBy = [],

            // One of two tabs with a second list under it. Its own columns, because what one
            // wants to see about a decision is not what one wants to see about a hit: the
            // overlap that made it a hit is settled, the reason and the date are not.
            OkColumns =
            [
                new("ColType", nameof(MismatchRow.Kind), 90),
                new("ColName", nameof(MismatchRow.JellyfinName), 280),
                new("ColFolder", nameof(MismatchRow.Folder), 340),
                new("ColReason", nameof(MismatchRow.Reason), 260),
                new("ColSince", nameof(MismatchRow.Added), 90)
            ],
            OkTexts = new(
                "TabMismatchBtnMarkOk",
                "TabMismatchBtnMarkOkTip",
                "TabMismatchBtnUndo",
                "TabMismatchBtnUndoTip",
                "TabMismatchOkLabel",
                "TabMismatchReasonLabel",
                "TabMismatchReasonTip"),
            OkListFactory = () => MismatchOkList.Load()
        },

        // Not grouped: without an id there is nothing to group BY that is not already the
        // row itself, and a heading per item is noise.
        new("NoId", "noid", "TabNoIdHeader", "TabNoIdHint",
        [
            new("ColType", nameof(NoIdRow.Kind), 60),
            new("ColName", nameof(NoIdRow.JellyfinName), 380),
            new("ColFolder", nameof(NoIdRow.Folder), 620)
        ]) { GroupBy = [] },

        new("Layout", "layout", "TabLayoutHeader", "TabLayoutHint", FindingColumns),
        new("DupSeason", "layout", "TabDupSeasonHeader", "TabDupSeasonHint", FindingColumns),
        new("DeadEnd", "layout", "TabDeadEndHeader", "TabDeadEndHint", FindingColumns),
        new("Orphan", "unassigned", "TabOrphanHeader", "TabOrphanHint",
        [
            new("ColLevel", nameof(UnassignedRow.Level), 130),
            new("ColDrive", nameof(UnassignedRow.Drive), 150),
            new("ColFolder", nameof(UnassignedRow.Folder), 360),
            new("ColJellyfinPath", nameof(UnassignedRow.JellyfinFolder), 420, HeadTrim: true),
            new("ColSubFolders", nameof(UnassignedRow.SubFolders), 80),
            new("ColVideos", nameof(UnassignedRow.Videos), 80)
        ]),

        // No button on either of these any more: the plugin answers both in seconds - 490 KB
        // and 2.5 s where the walk cost 38.7 MB and 15 s. The fallback is still the walk, and
        // a run that has to take it says so in the tab rather than merely feeling slow.
        new("FileTitle", "filetitle", "TabFileTitleHeader", "TabFileTitleHint", FindingColumns)
        { FirstGroupIsSevere = true },

        // Directly beside it because it is the same evidence read for a different question:
        // there the file name became the TITLE, here it says the TYPE is wrong. Sixteen of the
        // 22 rows appear in both tabs and want two different repairs - a name there, a library
        // move here - which is why they are two tabs and not one list.
        new("EpisodeMovie", "episodemovie", "TabEpisodeMovieHeader", "TabEpisodeMovieHint",
            FindingColumns),

        // Beside it because it is the movie library's version of the same misreading: there a
        // file became the wrong TYPE, here a release folder became no movie at all and its video
        // was resolved on its own name. First group severe on purpose - a subfolder is the fault
        // to repair, while several videos in one folder may be deliberate and a stale folder
        // only needs its quality folder read again.
        new("MovieFolder", "moviefolder", "TabMovieFolderHeader", "TabMovieFolderHint", FindingColumns)
        { FirstGroupIsSevere = true },
        new("Flatten", "flatten", "TabFlattenHeader", "TabFlattenHint", FindingColumns)
        { FirstGroupIsSevere = true, Slow = true },

        // Beside the flatten tab because both are about a layout Jellyfin read differently
        // than it is meant - but this one costs episodes rather than tidiness: the files it
        // lists have no item at all. Grouped by series and ordered by how many are out of
        // reach there, which is the size of the job.
        //
        // No OkColumns, and that is a decision rather than an omission: "cannot be played
        // individually" is broken, not a judgement call like "no better release is coming".
        // The scan writes down what would have to turn up for that to change.
        new("Folded", "folded", "TabFoldedHeader", "TabFoldedHint", FindingColumns)
        { FirstGroupIsSevere = true, Slow = true },
        // Next to the title tab because it is the same kind of damage from the other side:
        // there a scene file supplied the NAME, here it supplies the PICTURE.
        new("LocalImage", "localimage", "TabLocalImageHeader", "TabLocalImageHint", FindingColumns)
        { FirstGroupIsSevere = true, Slow = true },

        // And next to those two because it finds the third way a scene folder misleads the
        // server: the name matched, the YEAR did not, and only the year says so.
        new("YearMatch", "yearmatch", "TabYearHeader", "TabYearHint", FindingColumns)
        { FirstGroupIsSevere = true },

        // Right after it because it covers what the year tab cannot: a folder that puts the
        // season before the year is looked up under "Show S01" and often never identified, so
        // it has no provider year to compare. The severe group is the one that broke the match.
        new("SeasonYear", "seasonyear", "TabSeasonYearHeader", "TabSeasonYearHint", FindingColumns)
        { FirstGroupIsSevere = true },

        // Beside the year tab because both read the scene name rather than the metadata - but
        // this one is not about identity. The match is right and the entry is where it belongs;
        // what is wrong is the SOURCE the file was made from.
        new("BadRelease", "badrelease", "TabBadReleaseHeader", "TabBadReleaseHint", FindingColumns)
        { FirstGroupIsSevere = true },

        // Beside the bad-release tab because it reads the same thing - the scene name - but
        // for a fault in the name itself: a codec written as .H.264 is unclean whether or not
        // Jellyfin coped. Laid out like the flatten tab, one row per series or film with every
        // affected release folder on it, because the repair is a rename per folder. Neither
        // group is marked severe: the two are the same fault in two places.
        new("CodecTag", "codectag", "TabCodecTagHeader", "TabCodecTagHint", FindingColumns),

        // Beside the bad-release tab because it is the same family - the name against the file
        // - but the opposite direction: there the name tells the truth about a poor source,
        // here the name is what is wrong while the file is fine. The badge Jellyfin shows is
        // right in every row of this tab; it comes from the stream.
        // Its own widths rather than FindingColumns, for the same reason the title tab has
        // them: the finding names the stream type AND the token to add, and at 330 px the
        // Dolby Vision rows were cut off after "add “DV.HDR” to the fold…" - measured in the
        // first render, where the useful half of the sentence was the half that vanished.
        //
        // Six groups: five repaired by editing the name - which is what makes them one tab - and
        // a last one that is a lead for a better copy (UHD.BluRay over SDR, switchable). Slow because it needs MediaStreams over every movie AND episode, about
        // 90 s; nothing else here reads that field.
        new("NameVsFile", "mediatags", "TabNameVsFileHeader", "TabNameVsFileHint",
        [
            new("ColSeries", nameof(Row.Series), 260),
            new("ColFinding", nameof(Row.Finding), 480),
            new("ColPath", nameof(Row.JellyfinFolder), 420, HeadTrim: true)
        ])
        { FirstGroupIsSevere = true, Slow = true },

        // Its own tab and not a fourth group of the one above, because the repair is different:
        // that one is fixed by editing the name, this one by MOVING the folder to another
        // quality level. Two work lists that are never done in one sitting.
        new("QualityTier", "mediatags", "TabQualityTierHeader", "TabQualityTierHint", FindingColumns)
        { FirstGroupIsSevere = true, Slow = true },

        // Third tab from the same pass, and a third repair again: that one moves a file into the
        // folder it belongs in, this one is a shopping list. A series bought season by season is
        // MEANT to be mixed for a while - the finding is "here is where a better release would
        // pay off", not "here is a mistake". The severe group is the one two steps apart.
        new("MixedQuality", "mediatags", "TabMixedQualityHeader", "TabMixedQualityHint",
        [
            new("ColSeries", nameof(Row.Series), 300),
            new("ColFinding", nameof(Row.Finding), 460),
            new("ColPath", nameof(Row.JellyfinFolder), 420, HeadTrim: true)
        ])
        {
            FirstGroupIsSevere = true,
            Slow = true,

            // The second tab with a list under it, and the one the check needs most: some of
            // these will never be uniform. One Piece holds 27 folders across three levels and
            // its early episodes were never made in anything better - without somewhere to put
            // that, it is reported for ever and hides the ones that can still be improved.
            OkColumns =
            [
                new("ColSeries", nameof(Row.Series), 280),
                new("ColFinding", nameof(Row.Finding), 380),
                new("ColReason", nameof(Row.Reason), 260),
                new("ColSince", nameof(Row.Added), 90)
            ],

            // Its own wording, not the other tab's. "OK" would be wrong here: nothing about a
            // series in three resolutions is fine, the decision is that no better release is
            // coming - which is a statement about what exists, not about the library.
            OkTexts = new(
                "TabMixedQualityBtnMarkOk",
                "TabMixedQualityBtnMarkOkTip",
                "TabMixedQualityBtnUndo",
                "TabMixedQualityBtnUndoTip",
                "TabMixedQualityOkLabel",
                "TabMixedQualityReasonLabel",
                "TabMixedQualityReasonTip"),
            OkListFactory = () => MixedQualityOkList.Load()
        },

        // Beside the missing-episode tab in spirit and deliberately NOT next to it in the list:
        // that one asks what the catalogue has and the disk does not, this one the reverse. They
        // are two ends of the same disagreement, but the missing tab is a shopping list and this
        // is a judgement call, so it sits with the other judgement calls.
        //
        // Its finding has to name two numbers - the episode and the ceiling it stands above - so
        // it takes the narrower series column and a wider finding, like the title-shift tab.
        new("Surplus", "surplus", "TabSurplusHeader", "TabSurplusHint",
        [
            new("ColSeries", nameof(Row.Series), 260),
            new("ColFinding", nameof(Row.Finding), 460),
            new("ColPath", nameof(Row.JellyfinFolder), 460, HeadTrim: true)
        ])
        {
            // The first group is the one that is a real question. The described rows come
            // second and are mostly the catalogue's own, missing an id - not "less severe" but
            // a different KIND of finding, which is why they are groups and not one ranking.
            FirstGroupIsSevere = true,

            // 16.6 s on this library, still above invisible (15.7 s) and titleshift (14.2 s),
            // both of which are marked - so the flag stays, but only just.
            //
            // It was 39.8 s until the userId came out of the query. That number is left here
            // because it is the useful half of the lesson: the first reading blamed the tool
            // for "22 s of arithmetic" over 30,000 rows, and the arithmetic was never the
            // cost. Splitting a measurement into transport and work before optimising either
            // is what found it - and the user asking whether the machine had been slow at the
            // time is what prompted the split.
            Slow = true,

            // The third tab with a list under it, and it needs one more than the other two: 83
            // of its 192 rows are one deliberate arrangement, and without somewhere to put that
            // decision the 109 open questions sit underneath it.
            OkColumns =
            [
                new("ColSeries", nameof(Row.Series), 260),
                new("ColFinding", nameof(Row.Finding), 400),
                new("ColReason", nameof(Row.Reason), 260),
                new("ColSince", nameof(Row.Added), 90)
            ],

            // Its own wording again. "OK" would be as wrong here as on the mixed-quality tab,
            // and for the mirror-image reason: nothing is being declared fine about the library.
            // The decision is that the release and the catalogue count differently ON PURPOSE.
            OkTexts = new(
                "TabSurplusBtnMarkOk",
                "TabSurplusBtnMarkOkTip",
                "TabSurplusBtnUndo",
                "TabSurplusBtnUndoTip",
                "TabSurplusOkLabel",
                "TabSurplusReasonLabel",
                "TabSurplusReasonTip"),
            OkListFactory = () => SurplusEpisodeOkList.Load(),
            OkEmptyRow = SurplusEpisodeScan.EmptyRow
        },

        // Its own widths rather than FindingColumns: the finding here has to name three
        // things - what Jellyfin shows, what the file says, and which episode that belongs
        // to - and at 330 px it was cut off mid-sentence.
        new("TitleShift", "titleshift", "TabTitleShiftHeader", "TabTitleShiftHint",
        [
            new("ColSeries", nameof(Row.Series), 240),
            new("ColFinding", nameof(Row.Finding), 620),
            new("ColPath", nameof(Row.JellyfinFolder), 420, HeadTrim: true)
        ])
        { FirstGroupIsSevere = true, Slow = true },

        // Beside the layout tabs, because it is the same kind of damage: the entries are fine
        // and the STRUCTURE above them is not. It is the only tab where a finding means the
        // series looks empty rather than wrong, so nothing on screen invites a second look.
        new("Invisible", "invisible", "TabInvisibleHeader", "TabInvisibleHint", FindingColumns)
        { FirstGroupIsSevere = true, Slow = true },

        new("Subs", "subtitles", "TabSubsHeader", "TabSubsHint", FindingColumns)
        { ScanButtonKey = "TabSubsScan", ScanNoticeKey = "StScanFolders" },

        // Beside the subtitle tab: the same walk and the same rule for which file belongs to
        // which video, asked of audio tracks. Neither group is marked severe - both are tracks
        // Jellyfin does not offer, one because of where it lies, one because of its name.
        new("ExtAudio", "extaudio", "TabExtAudioHeader", "TabExtAudioHint", FindingColumns)
        { ScanButtonKey = "TabExtAudioScan", ScanNoticeKey = "StScanAudioFolders" },

        // Beside the subtitle tab: both ask which language a file speaks. A button although it
        // starts with the others, see RunsOnRefresh. First group severe on purpose: a file whose
        // tracks all name other languages is the finding, while one with an unnamed track may
        // well have the language and cannot be told from here.
        new("AudioLang", "audiolang", "TabAudioLangHeader", "TabAudioLangHint", FindingColumns)
        {
            ScanButtonKey = "TabAudioLangScan",
            ScanNoticeKey = "StScanAudio",
            RunsOnRefresh = true,
            AudioLanguagePicker = true,
            FirstGroupIsSevere = true
        },

        // Its own columns, because the finding IS the arithmetic: two boundaries against a
        // runtime. A path and a sentence would hide exactly the numbers one wants to see.
        // Marked slow for the same reason as localimage - one request per episode and movie.
        // First group severe on purpose: a segment covering the whole item makes a client skip
        // the episode, while one overshooting the end only proves the timings are off.
        new("Segments", "segments", "TabSegmentsHeader", "TabSegmentsHint",
        [
            new("ColType", nameof(SegmentRow.Kind), 90),
            new("ColTitleName", nameof(SegmentRow.Title), 420),
            new("ColSegStart", nameof(SegmentRow.Start), 80),
            new("ColSegEnd", nameof(SegmentRow.End), 80),
            new("ColSegRuntime", nameof(SegmentRow.Runtime), 80),
            new("ColSegOver", nameof(SegmentRow.Over), 80),
            new("ColFile", nameof(SegmentRow.File), 300, HeadTrim: true)
        ])
        { FirstGroupIsSevere = true, Slow = true },

        // Beside the segment tab because both read a table rather than a file, and both report
        // arithmetic the UI cannot show: a row count has no place in a path-and-sentence layout.
        // Not marked slow - the database half answers in about a second, and the library half is
        // the fallback rather than the normal case.
        // First group severe on purpose: a duplicated image row grows without bound and is paid
        // for on every save, while a missing blurhash costs one decode per scan and nothing else.
        new("Images", "images", "TabImagesHeader", "TabImagesHint",
        [
            new("ColTitleName", nameof(ImageRow.Title), 380),
            new("ColType", nameof(ImageRow.ItemType), 100),
            new("ColImgType", nameof(ImageRow.ImageType), 110),
            new("ColImgRows", nameof(ImageRow.Rows), 70),
            new("ColFile", nameof(ImageRow.File), 420, HeadTrim: true)
        ])
        { FirstGroupIsSevere = true },

        // Directly beside the image tab because it names that tab's blind spot: an image row
        // whose item is gone is invisible there, and 11,920 of them are. This one asks the
        // question for every foreign key in the database at once.
        //
        // The four groups are four different statements and must not read alike: rows whose
        // parent is missing, a relation checked over a populated table, a relation whose table
        // is EMPTY so the check could not have failed, and one with no foreign key where nothing
        // was checked at all. The last renders a dash rather than a zero on purpose - a guard
        // that cannot fire has no business looking like a clean bill of health.
        //
        // Slow until measured. The pragma walks every child row of every constrained table and
        // looks its parent up, so the cost scales with the declared relations rather than with
        // the findings - and every stored runtime figure in this repo predates 2026-09-10, when
        // the server moved onto a hard disk. There is no valid comparison to inherit.
        new("Orphans", "orphans", "TabOrphansHeader", "TabOrphansHint",
        [
            new("ColOrphanTable", nameof(OrphanRow.Table), 210),
            new("ColOrphanColumn", nameof(OrphanRow.Column), 170),
            new("ColOrphanParent", nameof(OrphanRow.Parent), 150),
            new("ColOrphanRows", nameof(OrphanRow.Rows), 90),
            new("ColOrphanTableRows", nameof(OrphanRow.TableRows), 110),
            new("ColOrphanKeys", nameof(OrphanRow.Keys), 110)
        ])
        { FirstGroupIsSevere = true, Slow = true },

        // Behind a button for the same reason as the two above, and for a different cost: not
        // the disk but a few hundred pages on themoviedb.org. After the first run the parts
        // lists are on disk and the tab is as cheap as any other.
        // Its FIRST group is the severe one and that is a claim worth making: a film that
        // carries a collection id while sitting outside that very collection is Jellyfin
        // contradicting itself, whereas not owning part three of a trilogy is a fact about the
        // shelf rather than a fault in it.
        new("Collections", "collections", "TabCollectionsHeader", "TabCollectionsHint",
        [
            new("ColCollection", nameof(CollectionRow.Collection), 300),
            new("ColMissingPart", nameof(CollectionRow.Subject), 380),
            new("ColStock", nameof(CollectionRow.Stock), 70),
            new("ColPath", nameof(CollectionRow.Path), 460, HeadTrim: true)
        ])
        {
            ScanButtonKey = "TabCollectionsScan",
            ScanNoticeKey = "StScanCollections",
            FirstGroupIsSevere = true
        },

        new("Stale", "stale", "TabStaleHeader", "TabStaleHint", FindingColumns) { Slow = true },

        // Next to "gone from disk" because it is the same question from the other side: there
        // the path is missing, here it is present and holds nothing. Grouped by library, which
        // is the only grouping that means anything - almost all of them sit in one.
        new("Childless", "childless", "TabChildlessHeader", "TabChildlessHint", FindingColumns)
        { Slow = true },

        // Beside the two above, the third way a library entry leads to nothing: the file is there
        // and Jellyfin never read a picture out of it. First group severe on purpose - a file that
        // starts with nothing but zeros has to be replaced, while one with data only needs a
        // second look at why the probe failed.
        new("Unread", "unread", "TabUnreadHeader", "TabUnreadHint", FindingColumns)
        { FirstGroupIsSevere = true },
        new("DupEpisode", "duplicates", "TabDupEpisodeHeader", "TabDupEpisodeHint", FindingColumns),
        new("DupMovie", "duplicates", "TabDupMovieHeader", "TabDupMovieHint", FindingColumns),
        new("Log", "log", "TabLogHeader", "TabLogHint",
        [
            new("ColWhen", nameof(Row.Series), 190),
            new("ColMessage", nameof(Row.Finding), 620),
            new("ColPath", nameof(Row.JellyfinFolder), 420, HeadTrim: true)
        ])
        { Monospace = true, ScanButtonKey = "TabLogScan", ScanNoticeKey = "StScanLog", FirstGroupIsSevere = true }
    ];

    /// <summary>
    /// Checks that the tabs and the scans agree, and throws if they do not.
    /// </summary>
    /// <exception cref="InvalidOperationException">A tab has no scan, or a scan no tab.</exception>
    /// <remarks>
    /// At startup rather than never. A tab no scan fills says "loading..." for ever, and a
    /// scan no tab shows runs for nothing - both are faults that survive a whole session
    /// unnoticed, which is exactly why the PowerShell version asserts the same thing.
    /// </remarks>
    public static void Verify()
    {
        var unknown = All
            .Where(t => t.ScanKey is not null && !ScanRegistry.All.ContainsKey(t.ScanKey))
            .Select(t => t.Key + " -> " + t.ScanKey)
            .ToList();
        if (unknown.Count > 0)
        {
            throw new InvalidOperationException(
                "these tabs name a scan that does not exist: " + string.Join(", ", unknown));
        }

        var used = All.Where(t => t.ScanKey is not null).Select(t => t.ScanKey!).ToHashSet(StringComparer.OrdinalIgnoreCase);
        var idle = ScanRegistry.All.Keys.Where(k => !used.Contains(k)).ToList();
        if (idle.Count > 0)
        {
            throw new InvalidOperationException(
                "these scans fill no tab: " + string.Join(", ", idle));
        }
    }

    /// <summary>Gets the tabs one scan fills.</summary>
    /// <param name="scanKey">The scan.</param>
    /// <returns>Its tabs, usually one.</returns>
    public static IEnumerable<TabDefinition> For(string scanKey)
        => All.Where(t => string.Equals(t.ScanKey, scanKey, StringComparison.OrdinalIgnoreCase));
}
