#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text.RegularExpressions;

namespace JfLint.Scans;

/// <summary>
/// Entries whose folder names a year far from the one Jellyfin has.
/// </summary>
/// <remarks>
/// <para>
/// A wrong match usually keeps a plausible NAME - that is why it matched - so the name-versus-
/// folder check does not see it. The year does: a folder called
/// <c>His.and.Hers.2026.S01…</c> matched to a series that ran 1970-1972 is off by 54 years,
/// and no amount of title similarity explains that.
/// </para>
/// <para>
/// Compared against the RUN RANGE, not the start year, and that is what makes it usable. A
/// series folder normally carries the year of its SEASON: <c>Babylon.S05.1998</c> against a
/// series that ran 1993-1998 is not an error, and against the start year alone it would be a
/// five-year "finding". Measured on this library, the range check drops the raw 71 hits to 55
/// and removes almost only false ones.
/// </para>
/// <para>
/// What it cannot separate, and the tab says so: a GERMAN release year later than the original
/// run looks exactly like a wrong match. Both are "the folder is later than the show". The
/// user's own example is Babylon 5, where every season folder says 1998 - inside the run range
/// there, but a dub released in 2005 would show up here and be perfectly fine.
/// </para>
/// </remarks>
public static class YearMismatchScan
{
    /// <summary>
    /// How many years apart before it is worth showing.
    /// </summary>
    /// <remarks>
    /// Measured: at 2 years the list fills with production-versus-release differences - the
    /// same film dated 2016 in the folder and 2018 by the provider - which are not findings.
    /// At 4 the list is almost entirely real.
    /// </remarks>
    private const int Interesting = 4;

    /// <summary>Where a difference stops being arguable.</summary>
    private const int Blatant = 10;

    private static readonly Regex Year = new(
        @"(?<![0-9])(19[0-9]{2}|20[0-4][0-9])(?![0-9])", RegexOptions.Compiled);

    private static readonly Regex VideoFile = new(
        @"\.(mkv|mp4|avi|m4v|ts|m2ts|mts|vob|mov|wmv|flv|webm|mpg|mpeg|iso)$",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);

    /// <summary>
    /// Lists every movie and series whose folder year is far from its own.
    /// </summary>
    /// <param name="context">The session and progress.</param>
    /// <returns>One row per entry, worst first.</returns>
    public static IReadOnlyList<IScanRow> Run(ScanContext context)
    {
        var lang = context.Session.Lang;
        var state = context.State;

        // One query, no per-item calls: everything needed is a field on the item.
        var items = context.Session.Client.GetJson<ItemsResponse>(
                "/Items?Recursive=true&IncludeItemTypes=Movie,Series" +
                "&Fields=Path,ProductionYear,EndDate&EnableImages=false&Limit=100000" +
                JellyfinClient.NoBoxSetCollapse)
            .Items;

        state.Total = Math.Max(items.Count, 1);
        state.Done = 0;

        var rows = new List<Row>();
        foreach (var item in items)
        {
            state.Advance();

            if (item.ProductionYear is not { } from || string.IsNullOrEmpty(item.Path)) { continue; }

            var folder = FolderName(item.Path, item.Type);
            var years = Year.Matches(folder)
                .Select(m => int.Parse(m.Value, CultureInfo.InvariantCulture))
                .ToList();

            if (years.Count == 0) { continue; }

            // A season released in the last year of a run is not a finding, so the whole run
            // counts - plus a year either side for the usual off-by-one between a premiere and
            // the year a release is labelled with.
            var to = item.EndDate?.Year is { } end && end > from ? end : from;
            var distance = years.Min(y => y < from - 1 ? from - 1 - y
                : y > to + 1 ? y - (to + 1)
                : 0);

            if (distance < Interesting) { continue; }

            rows.Add(new Row
            {
                ItemId = item.Id ?? string.Empty,
                Series = item.Name ?? string.Empty,
                Finding = lang.T(
                    "TabYearFinding",
                    Kind(lang, item.Type),
                    string.Join("/", years.Select(y => y.ToString(CultureInfo.InvariantCulture))),
                    from == to
                        ? from.ToString(CultureInfo.InvariantCulture)
                        : from.ToString(CultureInfo.InvariantCulture) + "–" + to.ToString(CultureInfo.InvariantCulture),
                    distance.ToString(CultureInfo.InvariantCulture)),
                JellyfinFolder = item.Path,
                Rank = distance >= Blatant ? 0 : 1,

                // By distance, biggest first, so the worst sits at the top of its group.
                // Padded because "9" sorts after "54" as text.
                SortKey = (9999 - distance).ToString("D4", CultureInfo.InvariantCulture)
                          + " " + (item.Name ?? string.Empty)
            });
        }

        return Finish(rows, lang);
    }

    /// <summary>The folder whose name should carry the year.</summary>
    /// <param name="path">The item's path.</param>
    /// <param name="type">The item type, Movie or Series.</param>
    /// <returns>The leaf folder name.</returns>
    /// <remarks>
    /// <para>
    /// For a series Path IS the folder; for a movie it is usually the video file, and then the
    /// folder above it is the one named after the film. Reading the file name instead makes
    /// <c>blade2049.2160p-spectre.mkv</c> look like a film from 2049 - which it did, until this
    /// was split.
    /// </para>
    /// <para>
    /// A movie that is a DISC is the third case. Its path ends in the disc's own folder or image,
    /// not in a video file, and that leaf is often a label with no year in it:
    /// <c>.../Blackout.2007.BluRay.../BLACKOUT</c>, <c>.../Naufragos...2002.PAL.DVDR.../lod-naufragos_dvdr.img</c>.
    /// Reading the leaf found no year and dropped the movie, so a release folder four years off
    /// its match never showed - measured on 2026-09-27, two of 2333 movies, one of them a real
    /// finding. So a movie leaf without a year falls back to the folder above. A disc whose
    /// BDMV sits straight in the release folder keeps its leaf, which is that folder and carries
    /// the year.
    /// </para>
    /// </remarks>
    private static string FolderName(string path, string? type)
    {
        var trimmed = path.TrimEnd('/', '\\');
        var leaf = trimmed[(trimmed.LastIndexOfAny(['/', '\\']) + 1)..];
        var isDiscWithoutYear = string.Equals(type, "Movie", StringComparison.Ordinal) && !Year.IsMatch(leaf);
        if (!VideoFile.IsMatch(leaf) && !isDiscWithoutYear) { return leaf; }

        var cut = trimmed.LastIndexOfAny(['/', '\\']);
        if (cut <= 0) { return leaf; }

        var parent = trimmed[..cut];
        return parent[(parent.LastIndexOfAny(['/', '\\']) + 1)..];
    }

    private static string Kind(Lang lang, string? type)
        => lang.T(string.Equals(type, "Movie", StringComparison.Ordinal) ? "KindMovie" : "KindSeries");

    private static List<IScanRow> Finish(List<Row> rows, Lang lang)
    {
        var titles = new[]
        {
            lang.T("TabYearGroupBlatant", rows.Count(r => r.Rank == 0)),
            lang.T("TabYearGroupClose", rows.Count(r => r.Rank == 1))
        };

        var formats = new[]
        {
            lang.T("TabYearGroupBlatant", GroupHeading.CountSlot),
            lang.T("TabYearGroupClose", GroupHeading.CountSlot)
        };

        var totals = new int[titles.Length];
        for (var rank = 0; rank < titles.Length; rank++)
        {
            totals[rank] = rows.Count(r => r.Rank == rank);
            if (totals[rank] == 0) { rows.Add(Placeholder(titles[rank], rank, lang)); }
        }

        foreach (var row in rows)
        {
            row.Group = titles[row.Rank];
            row.GroupFormat = formats[row.Rank];
            row.GroupTotal = totals[row.Rank];
        }

        return rows
            .OrderBy(r => r.Rank)
            .ThenBy(r => r.SortKey, StringComparer.Ordinal)
            .Cast<IScanRow>()
            .ToList();
    }

    private static Row Placeholder(string group, int rank, Lang lang) => new()
    {
        Group = group,
        Finding = lang.T("TabYearEmpty"),
        Rank = rank,
        IsPlaceholder = true
    };

    private sealed class ItemsResponse
    {
        public List<Item> Items { get; set; } = [];
    }

    private sealed class Item
    {
        public string? Id { get; set; }

        public string? Name { get; set; }

        public string? Path { get; set; }

        public string? Type { get; set; }

        public int? ProductionYear { get; set; }

        public DateTime? EndDate { get; set; }
    }
}
