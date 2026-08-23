#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;

namespace JfLint.Scans;

/// <summary>
/// Five questions about the shape of the library, out of one pass, filling three tabs.
/// </summary>
/// <remarks>
/// They are together because they come out of the same look at the series, seasons and
/// episodes - asking for all of that three times over would be absurd. What they have in
/// common is that none of them is about a file being wrong: they are about the library
/// describing something that is not there, or describing one thing twice.
/// </remarks>
public static class LayoutScan
{
    private static readonly string[] Kinds =
    [
        "PhantomSeason", "SeasonFolderWithoutVideo", "DuplicateSeasonNumber",
        "SeriesWithoutFiles", "OrphanedItem"
    ];

    /// <summary>
    /// Runs all five checks.
    /// </summary>
    /// <param name="context">The session, progress and options.</param>
    /// <returns>Rows for the Layout, DupSeason and DeadEnd tabs.</returns>
    public static IReadOnlyList<Row> Run(ScanContext context)
    {
        var lang = context.Session.Lang;
        var state = context.State;
        state.Total = -1;

        var fallbacks = new List<ScanFallback>();
        var found = new Dictionary<string, List<LayoutFinding>>(StringComparer.Ordinal);
        foreach (var kind in Kinds)
        {
            var rows = PluginRoute.Fetch<LayoutFinding>(
                context.Session.Client, kind, context.Options.FirstStage, fallbacks);
            if (rows is not null)
            {
                found[kind] = rows;
            }
        }

        state.Fallbacks = fallbacks;

        if (found.Count < Kinds.Length)
        {
            state.Phase = lang.T("PhaseRows");
            ComputeMissing(context, found);
        }
        else
        {
            state.Total = 1;
            state.Done = 1;
        }

        foreach (var kind in Kinds)
        {
            if (!found.ContainsKey(kind))
            {
                found[kind] = [];
            }

            // A SERIES has no SeriesName - it IS the series - so SeriesWithoutFiles comes
            // back without one and the column showed blank rows. Not the plugin's fault, it
            // is right to omit it; the caller has to know the name of the thing is in Name.
            foreach (var f in found[kind])
            {
                if (string.IsNullOrWhiteSpace(f.SeriesName))
                {
                    f.SeriesName = f.Name;
                }
            }
        }

        return BuildRows(found, lang);
    }

    private static List<Row> BuildRows(Dictionary<string, List<LayoutFinding>> found, Lang lang)
    {
        var rows = new List<Row>();

        // Layout and DupSeason group by SERIES - one series can own dozens of these folders,
        // and the count per series is the number worth seeing. DeadEnd groups by KIND,
        // because its three findings have nothing to do with one another.
        var phantomPer = PerSeries(found["PhantomSeason"]);
        foreach (var f in found["PhantomSeason"]
                     .OrderBy(f => f.SeriesName, StringComparer.CurrentCultureIgnoreCase)
                     .ThenBy(f => f.Name, StringComparer.CurrentCultureIgnoreCase))
        {
            rows.Add(new Row
            {
                TabKey = "Layout",
                Group = lang.T("TabLayoutGroup", f.SeriesName ?? string.Empty, phantomPer.GetValueOrDefault(f.SeriesName ?? string.Empty)),
                GroupFormat = lang.T("TabLayoutGroup", f.SeriesName ?? string.Empty, GroupHeading.CountSlot),
                GroupTotal = phantomPer.GetValueOrDefault(f.SeriesName ?? string.Empty),
                Series = f.SeriesName ?? string.Empty,
                Finding = f.Name ?? string.Empty,
                SortKey = "0",
                JellyfinFolder = f.Path ?? string.Empty
            });
        }

        var dupPer = PerSeries(found["DuplicateSeasonNumber"]);
        foreach (var f in found["DuplicateSeasonNumber"]
                     .OrderBy(f => f.SeriesName, StringComparer.CurrentCultureIgnoreCase)
                     .ThenBy(f => f.SeasonNumber)
                     .ThenBy(f => f.Name, StringComparer.CurrentCultureIgnoreCase))
        {
            rows.Add(new Row
            {
                TabKey = "DupSeason",
                Group = lang.T("TabDupSeasonGroup", f.SeriesName ?? string.Empty, dupPer.GetValueOrDefault(f.SeriesName ?? string.Empty)),
                GroupFormat = lang.T("TabDupSeasonGroup", f.SeriesName ?? string.Empty, GroupHeading.CountSlot),
                GroupTotal = dupPer.GetValueOrDefault(f.SeriesName ?? string.Empty),
                Series = f.SeriesName ?? string.Empty,
                Finding = lang.T("TabDupSeasonFinding", f.SeasonNumber ?? 0, f.GroupSize ?? 0),
                SortKey = (f.SeasonNumber ?? 0).ToString(CultureInfo.InvariantCulture),
                JellyfinFolder = f.Path ?? string.Empty
            });
        }

        foreach (var f in found["SeriesWithoutFiles"].OrderBy(f => f.Name, StringComparer.CurrentCultureIgnoreCase))
        {
            rows.Add(new Row
            {
                TabKey = "DeadEnd",
                Group = lang.T("TabDeadEndGroupNoFiles"),
                Series = f.SeriesName ?? string.Empty,

                // Real AND virtual rows together - that is the number that says what is
                // wrong: "78 rows, none of them with a file".
                Finding = lang.T("TabDeadEndNoFiles", f.EpisodeRowCount ?? 0),
                SortKey = (f.EpisodeRowCount ?? 0).ToString(CultureInfo.InvariantCulture),
                JellyfinFolder = f.Path ?? string.Empty
            });
        }

        foreach (var f in found["SeasonFolderWithoutVideo"]
                     .OrderBy(f => f.SeriesName, StringComparer.CurrentCultureIgnoreCase)
                     .ThenBy(f => f.Name, StringComparer.CurrentCultureIgnoreCase))
        {
            rows.Add(new Row
            {
                TabKey = "DeadEnd",
                Group = lang.T("TabDeadEndGroupNoVideo"),
                Series = f.SeriesName ?? string.Empty,
                Finding = f.Name ?? string.Empty,
                SortKey = "0",
                JellyfinFolder = f.Path ?? string.Empty
            });
        }

        foreach (var f in found["OrphanedItem"]
                     .OrderBy(f => f.SeriesName, StringComparer.CurrentCultureIgnoreCase)
                     .ThenBy(f => f.Name, StringComparer.CurrentCultureIgnoreCase))
        {
            // These rows CAN be removed: the entry points at a parent that no longer exists,
            // so it is a database leftover. WinPath stays empty - the disk gate then skips it,
            // correctly, because there is no file behind it.
            rows.Add(new Row
            {
                TabKey = "DeadEnd",
                Group = lang.T("TabDeadEndGroupOrphan"),
                Series = f.SeriesName ?? string.Empty,
                Finding = lang.T("TabDeadEndOrphan", f.DanglingLink ?? string.Empty, f.DanglingId ?? string.Empty),
                SortKey = "0",
                JellyfinFolder = f.Path ?? string.Empty,
                Victims =
                [
                    new Victim(
                        f.ItemId ?? string.Empty, f.ItemType ?? string.Empty,
                        f.Name ?? string.Empty, f.Path ?? string.Empty, null)
                ]
            });
        }

        return Finish(rows, lang);
    }

    /// <summary>
    /// Adds the headers an empty check still needs, and fills the counts in.
    /// </summary>
    /// <param name="rows">The findings.</param>
    /// <param name="lang">The window's texts.</param>
    /// <returns>The rows, ready to bind.</returns>
    /// <remarks>
    /// <para>
    /// DeadEnd's three groups are fixed, so each gets a placeholder when nothing landed in it.
    /// Layout and DupSeason group by series, so an empty tab has no group at all and gets a
    /// single "nothing found" line instead.
    /// </para>
    /// <para>
    /// The count goes into the group NAME rather than a bare ItemCount binding, because an
    /// empty group carries a placeholder row and ItemCount would read (1) where it is (0).
    /// Only DeadEnd's labels have a placeholder in them - the other two carry their count
    /// already.
    /// </para>
    /// <para>
    /// The name is also handed over a second time with the count left open, in GroupFormat,
    /// so the window can redraw the heading as "1/8" once a search has hidden the rest. That
    /// is what an ItemCount binding was wanted for in the first place; it just has to skip
    /// placeholders, which is the one thing ItemCount cannot do.
    /// </para>
    /// </remarks>
    private static List<Row> Finish(List<Row> rows, Lang lang)
    {
        var deadEndGroups = new[]
        {
            lang.T("TabDeadEndGroupNoFiles"), lang.T("TabDeadEndGroupNoVideo"), lang.T("TabDeadEndGroupOrphan")
        };

        foreach (var group in deadEndGroups)
        {
            if (!rows.Any(r => r.TabKey == "DeadEnd" && string.Equals(r.Group, group, StringComparison.Ordinal)))
            {
                rows.Add(Placeholder("DeadEnd", group, lang.T("TabDeadEndEmpty")));
            }
        }

        if (!rows.Any(r => r.TabKey == "Layout"))
        {
            rows.Add(Placeholder("Layout", lang.T("TabLayoutEmpty"), string.Empty));
        }

        if (!rows.Any(r => r.TabKey == "DupSeason"))
        {
            rows.Add(Placeholder("DupSeason", lang.T("TabDupSeasonEmpty"), string.Empty));
        }

        var perGroup = deadEndGroups.ToDictionary(g => g, _ => 0, StringComparer.Ordinal);
        foreach (var row in rows.Where(r => !r.IsPlaceholder))
        {
            if (perGroup.ContainsKey(row.Group))
            {
                perGroup[row.Group]++;
            }
        }

        foreach (var row in rows)
        {
            if (perGroup.TryGetValue(row.Group, out var count))
            {
                // The slot version first: row.Group is still the raw template on this line
                // and is about to stop being one.
                row.GroupFormat = string.Format(CultureInfo.InvariantCulture, row.Group, GroupHeading.CountSlot);
                row.GroupTotal = count;
                row.Group = string.Format(CultureInfo.InvariantCulture, row.Group, count);
            }
        }

        return rows;
    }

    private static Dictionary<string, int> PerSeries(List<LayoutFinding> findings)
    {
        var counts = new Dictionary<string, int>(StringComparer.Ordinal);
        foreach (var f in findings)
        {
            var name = f.SeriesName ?? string.Empty;
            counts[name] = counts.GetValueOrDefault(name) + 1;
        }

        return counts;
    }

    private static Row Placeholder(string tabKey, string group, string series) => new()
    {
        TabKey = tabKey,
        Group = group,
        Series = series,
        SortKey = "0",
        IsPlaceholder = true
    };

    /// <summary>
    /// Works out whichever of the five the plugin did not answer, over plain HTTP.
    /// </summary>
    /// <param name="context">The session.</param>
    /// <param name="found">What is already answered; the gaps get filled in.</param>
    /// <remarks>
    /// ALL episode rows are fetched, virtual ones included, and "real" is decided here by the
    /// presence of a Path. Measured: of 30,088 rows exactly 25,440 carry one, which is
    /// precisely what <c>IsMissing=false</c> returns - so the server-side filter buys nothing
    /// and costs the orphan check its completeness. A virtual row can dangle just as well as a
    /// real one. The virtual rows must never count as CONTENT, though, which is why every
    /// count below that means "has a file" is built only from rows with a path.
    /// </remarks>
    private static void ComputeMissing(ScanContext context, Dictionary<string, List<LayoutFinding>> found)
    {
        var client = context.Session.Client;
        var series = Fetch(client, "Series");
        var seasons = Fetch(client, "Season");
        var episodes = Fetch(client, "Episode");

        context.State.Total = Math.Max(series.Count + seasons.Count + episodes.Count, 1);
        context.State.Done = context.State.Total;

        var seriesIds = series.Select(s => s.Id ?? string.Empty).ToHashSet(StringComparer.OrdinalIgnoreCase);
        var seasonIds = seasons.Select(s => s.Id ?? string.Empty).ToHashSet(StringComparer.OrdinalIgnoreCase);

        // ParentId does not point at one KIND of thing - a season's parent is a series, an
        // episode's is a season - so it is checked against everything.
        var allIds = series.Concat(seasons).Concat(episodes)
            .Select(i => i.Id ?? string.Empty).ToHashSet(StringComparer.OrdinalIgnoreCase);

        var realBySeason = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
        var realBySeries = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
        var anyBySeries = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
        foreach (var e in episodes)
        {
            if (PluginRoute.IsSet(e.SeriesId))
            {
                anyBySeries[e.SeriesId!] = anyBySeries.GetValueOrDefault(e.SeriesId!) + 1;
            }

            if (string.IsNullOrEmpty(e.Path))
            {
                continue;
            }

            if (PluginRoute.IsSet(e.SeasonId))
            {
                realBySeason[e.SeasonId!] = realBySeason.GetValueOrDefault(e.SeasonId!) + 1;
            }

            if (PluginRoute.IsSet(e.SeriesId))
            {
                realBySeries[e.SeriesId!] = realBySeries.GetValueOrDefault(e.SeriesId!) + 1;
            }
        }

        var withFolder = seasons.Where(s => !string.IsNullOrEmpty(s.Path)).ToList();

        if (!found.ContainsKey("PhantomSeason"))
        {
            found["PhantomSeason"] = withFolder
                .Where(s => s.IndexNumber is null && realBySeason.ContainsKey(s.Id ?? string.Empty))
                .Select(s => Finding("PhantomSeason", s))
                .ToList();
        }

        if (!found.ContainsKey("SeasonFolderWithoutVideo"))
        {
            found["SeasonFolderWithoutVideo"] = withFolder
                .Where(s => !realBySeason.ContainsKey(s.Id ?? string.Empty))
                .Select(s => Finding("SeasonFolderWithoutVideo", s))
                .ToList();
        }

        if (!found.ContainsKey("DuplicateSeasonNumber"))
        {
            // Seasons with no series would all share the key (empty, IndexNumber) and report
            // each other as duplicates, so they are out before grouping.
            found["DuplicateSeasonNumber"] = seasons
                .Where(s => s.IndexNumber is not null && PluginRoute.IsSet(s.SeriesId))
                .GroupBy(s => s.SeriesId + "|" + s.IndexNumber, StringComparer.OrdinalIgnoreCase)
                .Where(g => g.Count() > 1)
                .SelectMany(g => g.Select(s =>
                {
                    var f = Finding("DuplicateSeasonNumber", s);
                    f.SeasonNumber = s.IndexNumber;
                    f.GroupSize = g.Count();
                    return f;
                }))
                .ToList();
        }

        if (!found.ContainsKey("SeriesWithoutFiles"))
        {
            found["SeriesWithoutFiles"] = series
                .Where(s => !string.IsNullOrEmpty(s.Path) && !realBySeries.ContainsKey(s.Id ?? string.Empty))
                .Select(s =>
                {
                    var f = Finding("SeriesWithoutFiles", s);
                    f.SeriesName = s.Name;
                    f.EpisodeRowCount = anyBySeries.GetValueOrDefault(s.Id ?? string.Empty);
                    return f;
                })
                .ToList();
        }

        if (!found.ContainsKey("OrphanedItem"))
        {
            var linkOrder = new (string Name, HashSet<string> Known)[]
            {
                ("SeriesId", seriesIds), ("SeasonId", seasonIds), ("ParentId", allIds)
            };

            found["OrphanedItem"] = seasons.Concat(episodes)
                .Select(i => FirstDangling(i, linkOrder))
                .Where(f => f is not null)
                .Select(f => f!)
                .ToList();
        }
    }

    /// <summary>
    /// The first link of an item that points at something no longer there.
    /// </summary>
    /// <param name="item">The item.</param>
    /// <param name="linkOrder">Which links to try, and what counts as known for each.</param>
    /// <returns>One finding, or null.</returns>
    /// <remarks>
    /// ONE finding per ITEM, not per link. A vanished series takes BOTH of its child's links
    /// with it - measured, the Young Sheldon row had SeriesId <b>and</b> ParentId pointing at
    /// the same missing series - so counting per link would report it twice. The order is
    /// fixed at SeriesId, SeasonId, ParentId so the answer is stable and the most telling link
    /// is the one named; nothing is lost, because an item whose only dangling link is ParentId
    /// still reports, carrying that name.
    /// </remarks>
    private static LayoutFinding? FirstDangling(Item item, (string Name, HashSet<string> Known)[] linkOrder)
    {
        foreach (var (name, known) in linkOrder)
        {
            var value = name switch
            {
                "SeriesId" => item.SeriesId,
                "SeasonId" => item.SeasonId,
                _ => item.ParentId
            };

            if (!PluginRoute.IsSet(value) || known.Contains(value!))
            {
                continue;
            }

            var f = Finding("OrphanedItem", item);
            f.DanglingLink = name;
            f.DanglingId = value;
            return f;
        }

        return null;
    }

    private static LayoutFinding Finding(string kind, Item item) => new()
    {
        Kind = kind,
        ItemId = item.Id,
        ItemType = item.Type,
        Name = item.Name,
        SeriesName = item.SeriesName,
        Path = item.Path
    };

    private static List<Item> Fetch(JellyfinClient client, string type)
    {
        try
        {
            return client.GetJson<ItemsResponse>(
                "/Items?Recursive=true&IncludeItemTypes=" + type
                + "&Fields=Path,ParentId&EnableImages=false&Limit=200000").Items;
        }
        catch (System.Net.Http.HttpRequestException ex)
        {
            if (JellyfinClient.IsAuthFailure(ex))
            {
                throw;
            }

            Log.Warn("could not list " + type + ": " + ex.Message);
            return [];
        }
    }

    /// <summary>
    /// One finding, in the shape the plugin's LayoutFindingDto has.
    /// </summary>
    /// <remarks>
    /// One shape serves five kinds, so most fields are null on most rows - which is exactly
    /// why the plugin now sends them as explicit nulls rather than leaving them out.
    /// </remarks>
    private sealed class LayoutFinding
    {
        public string? Kind { get; set; }

        public string? ItemId { get; set; }

        public string? ItemType { get; set; }

        public string? Name { get; set; }

        public string? SeriesName { get; set; }

        public string? Path { get; set; }

        public int? SeasonNumber { get; set; }

        public int? GroupSize { get; set; }

        public int? EpisodeRowCount { get; set; }

        public string? DanglingLink { get; set; }

        public string? DanglingId { get; set; }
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

        public string? Type { get; set; }

        public int? IndexNumber { get; set; }

        public string? SeriesId { get; set; }

        public string? SeasonId { get; set; }

        public string? SeriesName { get; set; }

        public string? ParentId { get; set; }
    }
}
