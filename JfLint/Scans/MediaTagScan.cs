#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text.RegularExpressions;

namespace JfLint.Scans;

/// <summary>
/// Two questions about the same thing: does the folder name agree with the file inside it?
/// </summary>
/// <remarks>
/// <para>
/// One pass fills two tabs, because both answers come out of the same look at the library and
/// the query is the expensive part - <c>MediaStreams</c> over 2,374 movies costs about 19 s,
/// and asking for it twice would double that for nothing. The rows say which tab they belong
/// to in <see cref="Row.TabKey"/>, the same arrangement the duplicates check uses.
/// </para>
/// <para>
/// They are two tabs rather than one because the REPAIR differs. A wrong HDR label is fixed by
/// renaming the folder; a film in the wrong quality level is fixed by moving it. Putting both
/// under one heading would mix two work lists that are never done in the same sitting.
/// </para>
/// <para>
/// Neither check reads the badge Jellyfin shows. Badges come from the stream and are therefore
/// right by construction; what can be wrong is the NAME beside them.
/// </para>
/// </remarks>
public static class MediaTagScan
{
    /// <summary>A name token that announces high dynamic range.</summary>
    /// <remarks>
    /// <para>
    /// Anchored at both ends against the delimiter-split token rather than searched inside the
    /// string, which is what keeps <c>HDRip</c> out - that is "HD Rip" and has nothing to do
    /// with HDR. <c>DV</c> is the token that would be dangerous with a substring search, since
    /// <c>DVDRip</c> and <c>DVD</c> contain it; split on delimiters they are their own tokens
    /// and never match.
    /// </para>
    /// <para>
    /// Measured against the whole library on 2026-08-30: the token <c>DV</c> appears on exactly
    /// zero SDR films, so the pattern produces no false positive in the direction that would
    /// matter. That control is worth more than the reasoning above it.
    /// </para>
    /// </remarks>
    private static readonly Regex HdrToken = new(
        @"^(HDR\d*(PLUS)?|DV|DOVI|DOLBYVISION|HLG|PQ10?)$",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);

    private static readonly Regex Separators = new(@"[.\-_ +\[\]()]+", RegexOptions.Compiled);

    /// <summary>
    /// Which quality level a folder name stands for, and which levels cannot be told apart.
    /// </summary>
    /// <remarks>
    /// <c>DVD</c>, <c>480p</c> and <c>350p</c> all map to SD on purpose. <c>DVD</c> names a
    /// SOURCE rather than a resolution, and a DVD rip is 576 or 480 lines high - the same band
    /// the other two occupy. Separating them by pixels would report every one of the 54 films
    /// in those three levels against each other, which is a scan that finds only itself.
    /// </remarks>
    private static readonly Dictionary<string, string> LevelGroup =
        new(StringComparer.OrdinalIgnoreCase)
        {
            ["4k"] = "UHD",
            ["2160p"] = "UHD",
            ["1080p"] = "FHD",
            ["720p"] = "HD",
            ["480p"] = "SD",
            ["350p"] = "SD",
            ["DVD"] = "SD"
        };

    /// <summary>Lists folders whose name disagrees with the file inside.</summary>
    /// <param name="context">The session and progress.</param>
    /// <returns>Rows for both tabs, tagged with <see cref="Row.TabKey"/>.</returns>
    public static IReadOnlyList<IScanRow> Run(ScanContext context)
    {
        var lang = context.Session.Lang;
        var state = context.State;

        // Two stages, not the usual three: MediaInfo has no ILibraryManager half, and
        // PluginRoute.FetchSingle carries the measurement that says why.
        var fallbacks = new List<ScanFallback>();
        var fast = PluginRoute.FetchSingle<MediaInfoRow>(
            context.Session.Client, "MediaInfo", context.Options.FirstStage, fallbacks);
        state.Fallbacks = fallbacks;

        // Movies AND episodes in one pass. Over HTTP it is the expensive query in this tool -
        // about 76 s and 117 MB, because MediaStreams returns every track of every file - which
        // is why the tabs are marked slow. Measured against it on 2026-09-01, the plugin route
        // answers the same 27,958 rows in 0.7 s and 12 MB. Asking twice would double the slow
        // one, which is why one pass fills both tabs either way.
        var items = fast is not null
            ? fast.Select(Adapt).ToList()
            : context.Session.Client.GetJson<ItemsResponse>(
                    "/Items?Recursive=true&IncludeItemTypes=Movie,Episode" +
                    "&Fields=Path,MediaStreams,SeriesName&EnableImages=false&Limit=200000" +
                    JellyfinClient.NoBoxSetCollapse)
                .Items;

        state.Total = Math.Max(items.Count, 1);
        state.Done = 0;

        var hdr = new List<Row>();
        var tier = new List<Row>();

        foreach (var item in items)
        {
            state.Advance();

            if (string.IsNullOrEmpty(item.Path)) { continue; }

            var video = item.MediaStreams?.FirstOrDefault(
                s => string.Equals(s.Type, "Video", StringComparison.OrdinalIgnoreCase));
            if (video is null) { continue; }

            AddNameRow(hdr, item, video, lang);
            AddTierRow(tier, item, video, lang);
        }

        var rows = new List<IScanRow>();
        rows.AddRange(Finish(hdr, "NameVsFile", "TabNameVsFileEmpty", lang,
            "TabNameVsFileGroupHdrLies", "TabNameVsFileGroupResolution", "TabNameVsFileGroupHdrSilent"));
        rows.AddRange(Finish(tier, "QualityTier", "TabQualityTierEmpty", lang,
            "TabQualityTierGroupBetter", "TabQualityTierGroupWorse"));
        rows.AddRange(Finish(MixedQuality(items, context), "MixedQuality", "TabMixedQualityEmpty", lang,
            "TabMixedQualityGroupWide", "TabMixedQualityGroupNear"));
        return rows;
    }

    /// <summary>
    /// The third tab out of this pass: series that sit at more than one quality level.
    /// </summary>
    /// <param name="items">Everything the pass already fetched.</param>
    /// <param name="context">The session, for the one extra query.</param>
    /// <returns>Rows for the mixed-quality tab.</returns>
    /// <remarks>
    /// <para>
    /// Here rather than in its own scan because the expensive part is already paid for: the
    /// dimensions of every episode are what the pass fetched, and asking again would cost the
    /// whole query a second time to learn nothing new.
    /// </para>
    /// <para>
    /// The one thing it does add is the series list, which carries the provider ids this has to
    /// group on and the MediaInfo route does not return. Measured 2026-09-02: 1,614 series in
    /// 142 ms, against 1.0 s for the MediaInfo route itself. Deliberately without a user - the
    /// same choice the mismatch and no-id checks make - because a user-scoped query answers with
    /// the MERGED view, one entry per series, and this needs one entry per FOLDER.
    /// </para>
    /// </remarks>
    private static List<Row> MixedQuality(IReadOnlyList<Item> items, ScanContext context)
    {
        var folders = context.Session.Client.GetJson<ItemsResponse>(
                "/Items?Recursive=true&IncludeItemTypes=Series&Fields=Path,ProviderIds"
                + "&EnableImages=false&Limit=100000")
            .Items
            .Where(s => !string.IsNullOrEmpty(s.Path))
            .Select(s => new MixedQualityScan.SeriesFolder(
                s.Path!, s.Name ?? string.Empty, GroupingKey(s.ProviderIds), s.Id ?? string.Empty))
            .ToList();

        var videos = new List<MixedQualityScan.Video>();
        foreach (var item in items)
        {
            // Episodes only: a movie owns its folder, so it cannot be inconsistent with itself.
            if (item.SeriesName is null || string.IsNullOrEmpty(item.Path)) { continue; }

            var video = item.MediaStreams?.FirstOrDefault(
                s => string.Equals(s.Type, "Video", StringComparison.OrdinalIgnoreCase));
            if (video?.Width is not { } width || video.Height is not { } height) { continue; }

            videos.Add(new MixedQualityScan.Video(item.Path!, width, height));
        }

        return MixedQualityScan.Rows(videos, folders, Group, Rankable, context.Session.Lang);
    }

    /// <summary>
    /// The id Jellyfin would group this series by.
    /// </summary>
    /// <param name="ids">The series' provider ids.</param>
    /// <returns>The key, or null when the series has none of the three.</returns>
    /// <remarks>
    /// Custom, then Tvdb, then Imdb, and in that order because <c>Series.GetUserDataKeys</c>
    /// inserts each at position 0 - so the LAST one inserted ends up first, and
    /// <c>CreatePresentationUniqueKey</c> takes <c>userdatakeys[0]</c>. Tmdb is absent from that
    /// list in Jellyfin and therefore absent here; a series identified only by Tmdb does not
    /// merge across folders at all, so it has nothing to be inconsistent with.
    /// </remarks>
    private static string? GroupingKey(Dictionary<string, string>? ids)
    {
        if (ids is null) { return null; }

        foreach (var field in new[] { "Custom", "Tvdb", "Imdb" })
        {
            if (ids.TryGetValue(field, out var value) && !string.IsNullOrEmpty(value))
            {
                return field + "=" + value;
            }
        }

        return null;
    }

    /// <summary>What to show as the entry's name: the series for an episode, else its own.</summary>
    /// <param name="item">The entry.</param>
    /// <returns>A label for the first column.</returns>
    private static string Label(Item item) => item.SeriesName ?? item.Name ?? string.Empty;

    /// <summary>
    /// The token this library itself writes for a given stream type.
    /// </summary>
    /// <param name="rangeType">Jellyfin's <c>VideoRangeType</c>.</param>
    /// <returns>What to add to the folder name.</returns>
    /// <remarks>
    /// Read off the 233 folders in this library that already label their HDR correctly, on
    /// 2026-08-30, rather than taken from any scene convention: <c>HDR10</c> and
    /// <c>HDR10Plus</c> are written <c>HDR</c> (51 of 51), everything Dolby Vision based is
    /// written <c>DV.HDR</c> (177 of 180), and plain <c>DOVI</c> without an HDR10 layer is
    /// written <c>DV</c> (2 of 2). Suggesting anything else would be inventing a house style
    /// the user has repeatedly said he does not have.
    /// </remarks>
    private static string Suggest(string? rangeType) => rangeType switch
    {
        "DOVI" => "DV",
        null => "HDR",
        var t when t.StartsWith("DOVI", StringComparison.OrdinalIgnoreCase) => "DV.HDR",
        _ => "HDR"
    };

    /// <summary>
    /// Everything the name says, folder and file together.
    /// </summary>
    /// <param name="path">The item's path.</param>
    /// <returns>The tokens of both, upper case.</returns>
    /// <remarks>
    /// Both halves, because this library keeps the tag in either - the same reason the
    /// bad-release check reads both. A pipe would be pointless here since the parts are split
    /// into tokens anyway and a token cannot form across the join.
    /// </remarks>
    private static List<string> NameTokens(string path)
    {
        var windows = path.Replace('/', '\\');
        var cut = windows.LastIndexOf('\\');
        var file = windows[(cut + 1)..];

        var dot = file.LastIndexOf('.');
        if (dot > 0) { file = file[..dot]; }

        var parent = cut <= 0 ? string.Empty : windows[..cut];
        var folder = parent[(parent.LastIndexOf('\\') + 1)..];

        return Separators.Split(folder + "." + file)
            .Where(t => t.Length > 0)
            .Select(t => t.ToUpperInvariant())
            .Distinct(StringComparer.Ordinal)
            .ToList();
    }

    /// <summary>
    /// Three ways a name can disagree with the file, all repaired by editing the name.
    /// </summary>
    /// <param name="rows">Where to add.</param>
    /// <param name="item">The entry.</param>
    /// <param name="video">Its video stream.</param>
    /// <param name="lang">The texts.</param>
    /// <remarks>
    /// One row per entry at most, and the order of the tests is the order of severity: a name
    /// that overstates sends you to the wrong copy when you are choosing between two, while a
    /// name that merely says less costs nothing until you are looking for it.
    /// </remarks>
    private static void AddNameRow(List<Row> rows, Item item, Stream video, Lang lang)
    {
        if (item.Path is null) { return; }

        var tokens = NameTokens(item.Path);
        var isHdr = string.Equals(video.VideoRange, "HDR", StringComparison.OrdinalIgnoreCase);
        var hdrTokens = tokens.Where(t => HdrToken.IsMatch(t)).ToList();

        if (hdrTokens.Count > 0 && !isHdr)
        {
            Add(rows, item, 0, lang.T("TabNameVsFileHdrLies", string.Join(", ", hdrTokens)));
            return;
        }

        // The resolution claim, and only when the name makes exactly one. A name carrying two
        // is not a finding as long as ONE of them is right: measured across the whole library,
        // all 148 such entries have a matching token, the commonest being a folder that says
        // 1080p and 4K over a 1080p file. Reporting those would be reporting a naming habit.
        if (video.Width is { } w && video.Height is { } h)
        {
            var claimed = tokens
                .Where(TokenBand.ContainsKey)
                .Select(t => TokenBand[t])
                .Distinct(StringComparer.Ordinal)
                .ToList();

            if (claimed.Count == 1 && !string.Equals(claimed[0], Group(w, h), StringComparison.Ordinal))
            {
                Add(rows, item, 1, lang.T(
                    "TabNameVsFileResolution",
                    claimed[0],
                    string.Create(CultureInfo.InvariantCulture, $"{w}x{h}"),
                    Group(w, h)));
                return;
            }
        }

        if (!isHdr || hdrTokens.Count > 0) { return; }

        Add(rows, item, 2, lang.T(
            "TabNameVsFileHdrSilent", video.VideoRangeType ?? "HDR", Suggest(video.VideoRangeType)));

        void Add(List<Row> target, Item entry, int rank, string finding) => target.Add(new Row
        {
            TabKey = "NameVsFile",
            ItemId = entry.Id ?? string.Empty,
            Series = Label(entry),
            Finding = finding,
            JellyfinFolder = entry.Path ?? string.Empty,
            Rank = rank,
            SortKey = Label(entry)
        });
    }

    /// <summary>What a resolution token in a name claims.</summary>
    /// <remarks>
    /// <c>UHD</c> is deliberately absent, and the user is the reason it was checked: it names a
    /// SOURCE - the UHD disc - rather than an output resolution. Measured on 2026-08-30, this
    /// library holds 13 folders saying both <c>1080p</c> and <c>UHD</c>, and 12 of them are HDR
    /// 1080p downscales. Treating <c>UHD</c> as a resolution claim would report every one.
    /// </remarks>
    private static readonly Dictionary<string, string> TokenBand =
        new(StringComparer.OrdinalIgnoreCase)
        {
            ["2160P"] = "UHD",
            ["4K"] = "UHD",
            ["1080P"] = "FHD",
            ["720P"] = "HD",
            ["576P"] = "SD",
            ["480P"] = "SD",
            ["360P"] = "SD",
            ["350P"] = "SD"
        };

    /// <summary>Reports an entry that sits in the wrong quality level.</summary>
    /// <param name="rows">Where to add.</param>
    /// <param name="item">The entry.</param>
    /// <param name="video">Its video stream.</param>
    /// <param name="lang">The texts.</param>
    /// <remarks>
    /// <para>
    /// Movies only, and that is measured rather than an oversight. A film owns its folder, so
    /// the level is a statement about that one file; a SERIES folder is chosen once for the
    /// whole run and its episodes vary. Letting episodes in produced 1,084 rows on 2026-08-30
    /// against 13 for movies - 604 of them from <c>Anime Series/720p</c> alone, where 1024x576
    /// is what an anime group calls 720p. A tab of a thousand rows that are all the same
    /// non-finding is a tab nobody opens twice.
    /// </para>
    /// <para>
    /// What WOULD work for series is a row per series rather than per episode, judged on the
    /// majority of its files. That is a different check and is not this one.
    /// </para>
    /// </remarks>
    private static void AddTierRow(List<Row> rows, Item item, Stream video, Lang lang)
    {
        if (item.SeriesName is not null) { return; }
        if (video.Width is not { } width || video.Height is not { } height) { return; }
        if (item.Path is null) { return; }

        string? level = null;
        foreach (var part in item.Path.Split('/'))
        {
            if (LevelGroup.ContainsKey(part)) { level = part; }
        }

        if (level is null) { return; }

        var actual = Group(width, height);
        var expected = LevelGroup[level];
        if (string.Equals(actual, expected, StringComparison.Ordinal)) { return; }

        // Better than the folder claims comes first. That is the one that costs something: a
        // 4K film filed under 1080p is the copy you delete when weeding duplicates, because
        // everything on screen says it is the lesser one.
        var better = Rankable(actual) > Rankable(expected);

        rows.Add(new Row
        {
            TabKey = "QualityTier",
            ItemId = item.Id ?? string.Empty,
            Series = Label(item),
            Finding = lang.T(
                "TabQualityTierFinding",
                level,
                string.Create(CultureInfo.InvariantCulture, $"{width}x{height}"),
                actual),
            JellyfinFolder = item.Path,
            Rank = better ? 0 : 1,
            SortKey = Label(item)
        });
    }

    /// <summary>Which quality band a picture really is.</summary>
    /// <param name="width">Stored width in pixels.</param>
    /// <param name="height">Stored height in pixels.</param>
    /// <returns>UHD, FHD, HD or SD.</returns>
    /// <remarks>
    /// <para>
    /// The 16:9-equivalent height, and neither dimension on its own - both were measured and
    /// both are wrong. Width alone reported 42 findings of which 41 were false: this library
    /// holds 4:3 and narrow-format films at full height, <em>Der Zauberer von Oz</em> at
    /// 1488x1080 and <em>Vom Winde verweht</em> at 1480x1080, which are properly filed 1080p
    /// and merely not widescreen. Height alone fails the other way, because a 4K scope film is
    /// 3840x1600 and 1600 lines would read as 1080p.
    /// </para>
    /// <para>
    /// The thresholds sit below the nominal values on purpose - 1700 rather than 2160 - because
    /// cropped black bars are normal here. Widths of 1912, 1916 and 1918 are ordinary 1080p in
    /// this library, and a threshold at the round number would report a hundred non-findings.
    /// </para>
    /// <para>
    /// The FHD threshold is 1000 and was 900 for an hour. Nothing in this library moves either
    /// way - measured 2026-08-30, not one movie has an effective height between 900 and 999, and
    /// the tab reports the same thirteen rows with either number. It was raised because the lower
    /// one is wrong for 4:3 material that nobody here happens to own as a MOVIE: a 1280x960
    /// picture is a 720p encode of a 4:3 source and is named 720p, but 960 is above 900 and would
    /// have been called FHD. The library holds thirteen such EPISODES - Record of Lodoss War -
    /// which is what exposed it. A number that is right by luck is worth correcting even when the
    /// correction changes no row.
    /// </para>
    /// </remarks>
    private static string Group(int width, int height)
    {
        var effective = Math.Max(height, (int)Math.Round(width * 9.0 / 16.0));
        if (effective >= 1700) { return "UHD"; }
        if (effective >= 1000) { return "FHD"; }
        return effective >= 620 ? "HD" : "SD";
    }

    private static int Rankable(string group) => group switch
    {
        "UHD" => 3,
        "FHD" => 2,
        "HD" => 1,
        _ => 0
    };

    /// <summary>Names the groups, holds empty ones open and orders the rows.</summary>
    /// <param name="rows">The tab's rows.</param>
    /// <param name="tabKey">Which tab they belong to.</param>
    /// <param name="emptyKey">What an empty group says.</param>
    /// <param name="lang">The texts.</param>
    /// <param name="groupKeys">One heading per rank, in rank order.</param>
    /// <returns>The rows, ready for the grid.</returns>
    /// <remarks>
    /// Takes as many headings as it is given rather than exactly two, because the name tab has
    /// three and the tier tab two. <see cref="TabHeader.Split"/> counts whatever it finds, so
    /// the header reads "(1 + 47 + 58)" without anything else changing.
    /// </remarks>
    private static List<IScanRow> Finish(
        List<Row> rows, string tabKey, string emptyKey, Lang lang, params string[] groupKeys)
    {
        var titles = groupKeys
            .Select((key, rank) => lang.T(key, rows.Count(r => r.Rank == rank)))
            .ToArray();

        var formats = groupKeys.Select(key => lang.T(key, GroupHeading.CountSlot)).ToArray();

        var totals = new int[titles.Length];
        for (var rank = 0; rank < titles.Length; rank++)
        {
            totals[rank] = rows.Count(r => r.Rank == rank);
            if (totals[rank] == 0)
            {
                rows.Add(new Row
                {
                    TabKey = tabKey,
                    Group = titles[rank],
                    Finding = lang.T(emptyKey),
                    Rank = rank,
                    IsPlaceholder = true
                });
            }
        }

        foreach (var row in rows)
        {
            row.Group = titles[row.Rank];
            row.GroupFormat = formats[row.Rank];
            row.GroupTotal = totals[row.Rank];
        }

        // The path breaks the tie, and it has to. SortKey is the SERIES for an episode, so every
        // episode of one series carries the same key and the order among them was whatever the
        // source happened to return. That was invisible while there was one source; with the
        // plugin route beside the HTTP query there are two, and they disagree - measured on
        // 2026-09-01, the same 145 findings came out in a different order at 51 positions, all
        // of them inside five series. Identical rows in a different order is still a list that
        // moves under the reader between runs.
        return rows
            .OrderBy(r => r.Rank)
            .ThenBy(r => r.SortKey, StringComparer.CurrentCultureIgnoreCase)
            .ThenBy(r => r.JellyfinFolder, StringComparer.Ordinal)
            .Cast<IScanRow>()
            .ToList();
    }

    /// <summary>
    /// Turns a plugin row into the shape the rest of this scan already reads.
    /// </summary>
    /// <param name="row">One row of <c>/JFLint/MediaInfoDB</c>.</param>
    /// <returns>The same entry as the HTTP query would have produced.</returns>
    /// <remarks>
    /// <para>
    /// Adapting at the door rather than branching further in, so both stages run through exactly
    /// the same tests. A second code path would be a second set of rules to keep in step, and
    /// the point of keeping the slow stage is that it answers the SAME question - it cannot do
    /// that if it takes a different route through the checks.
    /// </para>
    /// <para>
    /// <c>SeriesName</c> has to stay null for a movie, because that null is what tells the tier
    /// tab a film from an episode. Measured on 2026-09-01 before relying on it: the route sends
    /// literal <c>null</c> for all 2,375 movies and never an empty string, so the distinction
    /// survives the trip. <c>ItemType</c> would answer the same question and is deliberately not
    /// used - one discriminator, not two that can disagree.
    /// </para>
    /// </remarks>
    private static Item Adapt(MediaInfoRow row) => new()
    {
        Id = row.Id,
        Name = row.Name,
        SeriesName = string.IsNullOrEmpty(row.SeriesName) ? null : row.SeriesName,
        Path = row.Path,
        MediaStreams =
        [
            new Stream
            {
                Type = "Video",
                VideoRange = row.VideoRange,
                VideoRangeType = row.VideoRangeType,
                Width = row.Width,
                Height = row.Height
            }
        ]
    };

    private sealed class ItemsResponse
    {
        public List<Item> Items { get; set; } = [];
    }

    /// <summary>One row of the plugin's media-info route.</summary>
    /// <remarks>
    /// <c>Width</c> and <c>Height</c> come from the ITEM rather than the stream, which is what
    /// the other plugin routes report and therefore the same numbers the rest of this tool uses.
    /// The stream carries its own pair and the two are not always equal; if they ever disagree
    /// here that is a finding in its own right, not a reason to switch fields.
    /// </remarks>
    private sealed class MediaInfoRow
    {
        public string? Id { get; set; }

        public string? ItemType { get; set; }

        public string? Name { get; set; }

        public string? SeriesName { get; set; }

        public string? Path { get; set; }

        public int? Width { get; set; }

        public int? Height { get; set; }

        public string? VideoRange { get; set; }

        public string? VideoRangeType { get; set; }
    }

    private sealed class Item
    {
        public string? Id { get; set; }

        public string? Name { get; set; }

        /// <summary>Set on an episode, absent on a movie - so the label falls back to Name.</summary>
        public string? SeriesName { get; set; }

        public string? Path { get; set; }

        /// <summary>Only the series query fills this; the media pass never asks for it.</summary>
        public Dictionary<string, string>? ProviderIds { get; set; }

        public List<Stream>? MediaStreams { get; set; }
    }

    private sealed class Stream
    {
        public string? Type { get; set; }

        public string? VideoRange { get; set; }

        public string? VideoRangeType { get; set; }

        public int? Width { get; set; }

        public int? Height { get; set; }
    }
}
