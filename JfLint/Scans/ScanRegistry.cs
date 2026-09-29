#nullable enable

using System;
using System.Collections.Generic;

namespace JfLint.Scans;

/// <summary>
/// One check: its name and how to run it.
/// </summary>
/// <param name="Key">What it is called, on the command line and in the tab table.</param>
/// <param name="Run">The check itself.</param>
public sealed record ScanDefinition(string Key, Func<ScanContext, IReadOnlyList<IScanRow>> Run);

/// <summary>
/// Every check the tool knows, in one place.
/// </summary>
/// <remarks>
/// <para>
/// One table, because everything that needs to know "which checks are there" has to read the
/// same answer: the command line, the window's tabs, the initial load, "refresh all". The
/// PowerShell tool learned this the hard way - four hand-written lists of grids, and the
/// seventh tab was added to one of them, so it silently had no ellipsis, no scaled context
/// menu and no saved column widths, without a single error.
/// </para>
/// <para>
/// When the window arrives, each entry grows a list of the tabs it fills, and the window
/// asserts at startup that every tab is fed by exactly one scan - the same check the
/// PowerShell version already makes, because a tab no scan fills says "loading..." for ever
/// and that is the sort of fault that survives a whole session unnoticed.
/// </para>
/// <para>
/// <c>--scan paths</c> is deliberately NOT in here. It lists what the config's own code
/// found, which is a diagnostic rather than a check: it fills no tab, and putting it in the
/// table would make it fail that very assertion.
/// </para>
/// </remarks>
public static class ScanRegistry
{
    /// <summary>Gets every check, by key.</summary>
    public static IReadOnlyDictionary<string, ScanDefinition> All { get; } =
        new Dictionary<string, ScanDefinition>(StringComparer.OrdinalIgnoreCase)
        {
            ["log"] = new("log", c => ServerLogScan.Run(
                c.Session.Client, c.State, c.Session.Lang, c.Options.LogDays)),

            // Two tabs from one pass: both questions come out of the same look at the
            // library, and asking twice would be absurd. The rows say which tab they belong
            // to in Row.TabKey.
            ["duplicates"] = new("duplicates", DuplicatesScan.Run),

            // Touches the disk, but only the parent directory of each item rather than
            // walking whole shares, so it is cheap enough to load on its own. A warning
            // nobody clicks is a warning nobody sees.
            ["stale"] = new("stale", StalePathScan.Run),

            // Three tabs from one pass, and five questions inside it. They belong together
            // because they all come out of the same look at the series, seasons and episodes.
            ["layout"] = new("layout", LayoutScan.Run),

            // The one the tool was written for. Its rows are a different shape from every
            // other check's - an episode code, a title and an air date under two levels of
            // grouping rather than a finding under one - which is what IScanRow is for.
            ["missing"] = new("missing", MissingScan.Run),
            ["unknown"] = new("unknown", UnknownSeasonScan.Run),
            ["extras"] = new("extras", OrphanedExtrasScan.Run),
            ["noid"] = new("noid", NoProviderIdScan.Run),
        ["filetitle"] = new("filetitle", FileTitleScan.Run),

            // One flat query and a regex over the file name - the cheapest check here after
            // the childless folders. No plugin route in front of it yet, on purpose; the scan
            // says why.
            ["episodemovie"] = new("episodemovie", EpisodeShapedMovieScan.Run),

        ["flatten"] = new("flatten", PerEpisodeFolderScan.Run),

            // One bulk query plus one small second call for the handful of stacked items -
            // MediaSourceCount rides along in the first for free. Its own key rather than a
            // second tab off the duplicates pass, because it answers the opposite question
            // about the same files and the two are useful at different times.
            ["folded"] = new("folded", FoldedEpisodeScan.Run),

            ["childless"] = new("childless", ChildlessFolderScan.Run),

            // Width and height from the sweep's shared fetch, then the first kilobyte of each
            // listed file - three files on the reference library, so the disk costs nothing.
            ["unread"] = new("unread", UnreadFileScan.Run),

            // One request per movie and series - about 12 ms each, so a few seconds in
            // parallel. It is the only way to ask WHICH FILE an image came from; no /Items
            // field carries an image path, only the hash.
            ["localimage"] = new("localimage", LocalImageScan.Run),

            // One query and some arithmetic - no per-item calls, because the year is a field
            // on the item. Cheap enough to run with everything else.
            ["yearmatch"] = new("yearmatch", YearMismatchScan.Run),

            // One query over the series and a regex over the folder name - the year tab's
            // blind spot: an entry the form kept from being identified has no year to compare.
            ["seasonyear"] = new("seasonyear", SeasonYearScan.Run),

            // One query and a regex over the name. It asks for movies AND episodes in the same
            // pass, so it is the widest query here at about 27,000 rows - still one round trip,
            // and measured at a couple of seconds. Deliberately reads no MediaStreams: bitrate
            // and resolution were measured against the known bad releases and do not separate
            // them, see the scan's own remarks.
            ["badrelease"] = new("badrelease", BadReleaseScan.Run),

            // ONE call to the plugin's path route on the folder all libraries share - about
            // 34,000 rows - and a regex over folder and file names. Not per library root: the
            // route's library half costs 32 s per call whatever it returns, see the scan.
            ["codectag"] = new("codectag", CodecTagScan.Run),

            // One query over every episode, then a lookup table of title to position built in
            // memory. It is the widest query here after badrelease - about 25,000 rows with a
            // path - and still one round trip.
            ["titleshift"] = new("titleshift", TitleShiftScan.Run),

            // Two flat queries and then ONE request per suspect series - 29 of 1,584 on this
            // library, because an empty or dangling ParentId is a necessary condition for an
            // episode to be unreachable. Measured 21.8 s against 64 s for asking every series.
            ["invisible"] = new("invisible", InvisibleEpisodeScan.Run),
            // Two tabs from one pass, for the same reason as duplicates: both answers come out
            // of one look at the library, and MediaStreams over 2,374 movies is the expensive
            // part at about 19 s. Two tabs rather than one because the repair differs - a wrong
            // HDR label is renamed, a misfiled film is moved.
            ["mediatags"] = new("mediatags", MediaTagScan.Run),

            // One flat query over every episode, real and virtual, and then arithmetic - the
            // virtual entries ARE the catalogue, so no provider has to be asked separately. It
            // is the same width as titleshift, about 30,000 rows in one round trip, and unlike
            // that one it reads no titles, so it is not marked slow.
            ["surplus"] = new("surplus", SurplusEpisodeScan.Run),

            // The only check that asks something OUTSIDE Jellyfin, and it was measured before
            // it was built: no route here can name the films of a TMDB collection - the box-set
            // search returns Name, ProviderIds and ImageUrl, and the TMDB API without a key
            // answers 401. Jellyfin only ever files the films it HAS. So the parts list is read
            // from the collection's public page and kept on disk for thirty days, which is why
            // this one sits behind a button: minutes on the first run, instant afterwards.
            ["collections"] = new("collections", IncompleteCollectionScan.Run),

            ["mismatch"] = new("mismatch", MismatchScan.Run),
            ["unassigned"] = new("unassigned", UnassignedScan.Run),

            // The only one that walks whole shares rather than asking the server: about
            // 13,000 directories over SMB. In the PowerShell tool it sits behind a button for
            // that reason, and it will here too once there are buttons.
            ["subtitles"] = new("subtitles", SubtitleScan.Run),

            // The same walk for audio tracks, behind a button of its own rather than folded into
            // the subtitle pass: each would otherwise pay for an answer nobody asked for.
            ["extaudio"] = new("extaudio", ExternalAudioScan.Run),

            // Movie and folder rows from the sweep's shared fetch, then one directory listing per
            // folder on the list - thirteen on the reference library, so the disk costs nothing.
            ["moviefolder"] = new("moviefolder", MovieFolderScan.Run),

            // One plugin route, about a second - or, only when its button is pressed, the
            // MediaStreams of every movie and episode over HTTP, about two minutes.
            ["audiolang"] = new("audiolang", AudioLanguageScan.Run),

            // One request per episode and movie, because /MediaSegments/{id} is the only route
            // there is - no query returns segments in bulk. Same shape as localimage, same
            // parallelism. It asks no segment provider and needs no plugin: the fault is
            // arithmetic between two numbers the server already holds.
            ["segments"] = new("segments", MediaSegmentScan.Run),

            // One plugin route for all three image checks, and the only one of them that HTTP
            // cannot answer in bulk is the duplicate count: ImageTags is a dictionary keyed by
            // image type, so a row that exists many times looks like one that exists once.
            ["images"] = new("images", ImageScan.Run),

            // One plugin route again, and this one has no library twin that COULD exist: the
            // rows it reports are defined by their parent being gone, so ILibraryManager has
            // nothing to return for any of them.
            ["orphans"] = new("orphans", OrphanRowScan.Run),
        };
}
