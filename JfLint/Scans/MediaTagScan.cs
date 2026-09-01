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

        var items = context.Session.Client.GetJson<ItemsResponse>(
                "/Items?Recursive=true&IncludeItemTypes=Movie" +
                "&Fields=Path,MediaStreams&EnableImages=false&Limit=200000")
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

            var folder = Leaf(item.Path);
            AddHdrRow(hdr, item, video, folder, lang);
            AddTierRow(tier, item, video, lang);
        }

        var rows = new List<IScanRow>();
        rows.AddRange(Finish(hdr, "HdrLabel", "TabHdrLabelGroupLies", "TabHdrLabelGroupSilent", "TabHdrLabelEmpty", lang));
        rows.AddRange(Finish(tier, "QualityTier", "TabQualityTierGroupBetter", "TabQualityTierGroupWorse", "TabQualityTierEmpty", lang));
        return rows;
    }

    /// <summary>The folder the file sits in.</summary>
    /// <param name="path">The item's path.</param>
    /// <returns>The last directory name, or the whole path if there is none.</returns>
    private static string Leaf(string path)
    {
        var windows = path.Replace('/', '\\');
        var cut = windows.LastIndexOf('\\');
        if (cut <= 0) { return windows; }

        var parent = windows[..cut];
        return parent[(parent.LastIndexOf('\\') + 1)..];
    }

    /// <summary>Whether the folder name announces HDR, and with which tokens.</summary>
    /// <param name="folder">The folder name.</param>
    /// <returns>The tokens it uses, upper case, empty when it says nothing.</returns>
    private static List<string> HdrTokens(string folder)
        => Separators.Split(folder)
            .Where(t => t.Length > 0 && HdrToken.IsMatch(t))
            .Select(t => t.ToUpperInvariant())
            .Distinct(StringComparer.Ordinal)
            .ToList();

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

    private static void AddHdrRow(List<Row> rows, Item item, Stream video, string folder, Lang lang)
    {
        var isHdr = string.Equals(video.VideoRange, "HDR", StringComparison.OrdinalIgnoreCase);
        var tokens = HdrTokens(folder);

        // The folder promises something the file does not deliver. Worse than the other way
        // round, so it leads: a name that overstates sends you to the wrong copy when you are
        // choosing between two, while a name that says nothing merely tells you less.
        if (tokens.Count > 0 && !isHdr)
        {
            rows.Add(new Row
            {
                TabKey = "HdrLabel",
                ItemId = item.Id ?? string.Empty,
                Series = item.Name ?? string.Empty,
                Finding = lang.T("TabHdrLabelLies", string.Join(", ", tokens)),
                JellyfinFolder = item.Path ?? string.Empty,
                Rank = 0,
                SortKey = item.Name ?? string.Empty
            });
            return;
        }

        if (!isHdr || tokens.Count > 0) { return; }

        rows.Add(new Row
        {
            TabKey = "HdrLabel",
            ItemId = item.Id ?? string.Empty,
            Series = item.Name ?? string.Empty,
            Finding = lang.T("TabHdrLabelSilent", video.VideoRangeType ?? "HDR", Suggest(video.VideoRangeType)),
            JellyfinFolder = item.Path ?? string.Empty,
            Rank = 1,
            SortKey = item.Name ?? string.Empty
        });
    }

    private static void AddTierRow(List<Row> rows, Item item, Stream video, Lang lang)
    {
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
            Series = item.Name ?? string.Empty,
            Finding = lang.T(
                "TabQualityTierFinding",
                level,
                string.Create(CultureInfo.InvariantCulture, $"{width}x{height}"),
                actual),
            JellyfinFolder = item.Path,
            Rank = better ? 0 : 1,
            SortKey = item.Name ?? string.Empty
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

    private static List<IScanRow> Finish(
        List<Row> rows, string tabKey, string firstKey, string secondKey, string emptyKey, Lang lang)
    {
        var titles = new[]
        {
            lang.T(firstKey, rows.Count(r => r.Rank == 0)),
            lang.T(secondKey, rows.Count(r => r.Rank == 1))
        };

        var formats = new[]
        {
            lang.T(firstKey, GroupHeading.CountSlot),
            lang.T(secondKey, GroupHeading.CountSlot)
        };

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

        return rows
            .OrderBy(r => r.Rank)
            .ThenBy(r => r.SortKey, StringComparer.CurrentCultureIgnoreCase)
            .Cast<IScanRow>()
            .ToList();
    }

    private sealed class ItemsResponse
    {
        public List<Item> Items { get; set; } = [];
    }

    private sealed class Item
    {
        public string? Id { get; set; }

        public string? Name { get; set; }

        public string? Path { get; set; }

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
