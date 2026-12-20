#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;

namespace JfLint.Scans;

/// <summary>
/// Series that hold episodes the server no longer shows under them.
/// </summary>
/// <remarks>
/// <para>
/// The episodes are in the database, they have a path, the files are on the disk - and the
/// series lists none of them. Jellyfin walks series to season to episode, and when the season
/// in the middle is replaced the episodes are left hanging off nothing. Measured on
/// NCIS: Origins on 2026-08-30, minutes after it happened, from the server's own log:
/// </para>
/// <code>
/// 14:06:49  Creating Season "Season 1" entry for "NCIS: Origins"
/// 14:07:32  "NCIS: Origins" (...) will be refreshed.
/// 14:07:32  Removing virtual season 1 in series "NCIS: Origins"
/// 14:07:34  Creating Season "Season 1" entry for "NCIS: Origins"
/// </code>
/// <para>
/// The middle two lines are the fault. "will be refreshed" is the file refresher, which is
/// what <c>POST /Library/Media/Updated</c> triggers; the TheTVDB plugin's
/// <c>DeleteVirtualItems</c> then drops a season that happens to be empty at that instant
/// without checking <c>IsVirtualItem</c>, and the freshly made one is empty for exactly that
/// instant. Reporting the same folder as new several times makes the race more likely to be
/// lost, which is how the user found it.
/// </para>
/// <para>
/// Nothing else in this tool sees it. Measured across five checks on the same library while
/// 18 NCIS episodes were invisible: <c>missing</c>, <c>noid</c>, <c>filetitle</c>,
/// <c>layout</c> and <c>childless</c> reported zero rows for it. There is nothing to notice -
/// every field of every episode is correct, and the series simply does not name them.
/// </para>
/// <para>
/// FIVE cheaper signals were measured and every one of them is wrong, which is why this check
/// costs a request per candidate rather than none. <c>SeasonId</c> and <c>SeriesId</c> are not
/// valid <c>ItemFields</c> values at all (asked of the running OpenAPI: 49 values, neither is
/// among them). <c>ChildCount</c> IS valid and still comes back empty for all 9,737 seasons.
/// An empty <c>ParentId</c> alone marks 375 episodes across 19 series, but Cosmo &amp; Wanda is
/// perfectly healthy with 19 of them - it displays all 20 episodes. And the orphan trick that
/// works for deleted items, comparing the user-scoped view against the plain one, finds
/// nothing here: all 30,180 episodes appear in both.
/// </para>
/// <para>
/// So the only reliable question is the expensive one - does the series actually list them? -
/// and the saving is to ask it of few series rather than all. The user proposed exactly that:
/// filter cheaply, then verify. An empty or dangling <c>ParentId</c> is a NECESSARY condition
/// for an episode to be unreachable, so it can cut 1,584 series to 29 without losing a case.
/// Measured: 64 s down to 21.8 s, verification from 46.1 s to 0.9 s, and all three known
/// broken series survive the filter.
/// </para>
/// </remarks>
public static class InvisibleEpisodeScan
{
    /// <summary>
    /// Lists every series that shows fewer episodes than it holds.
    /// </summary>
    /// <param name="context">The session and progress.</param>
    /// <returns>One row per series, the ones showing nothing at all first.</returns>
    public static IReadOnlyList<IScanRow> Run(ScanContext context)
    {
        var lang = context.Session.Lang;
        var state = context.State;
        var client = context.Session.Client;

        var episodes = client.GetJson<ItemsResponse>(
                "/Items?Recursive=true&IncludeItemTypes=Episode" +
                "&Fields=Path,ParentId&EnableImages=false&Limit=200000")
            .Items
            .Where(e => !string.IsNullOrEmpty(e.Path))
            .ToList();

        // Everything an episode is allowed to hang from. Two types, because a series whose
        // episodes sit directly in the release folder has no season of its own.
        var parents = client.GetJson<ItemsResponse>(
                "/Items?Recursive=true&IncludeItemTypes=Season,Series&EnableImages=false&Limit=200000")
            .Items
            .Select(p => p.Id)
            .Where(id => !string.IsNullOrEmpty(id))
            .ToHashSet(StringComparer.Ordinal)!;

        var held = new Dictionary<string, int>(StringComparer.Ordinal);
        var names = new Dictionary<string, string>(StringComparer.Ordinal);
        var folders = new Dictionary<string, string>(StringComparer.Ordinal);
        var suspect = new HashSet<string>(StringComparer.Ordinal);

        foreach (var episode in episodes)
        {
            if (string.IsNullOrEmpty(episode.SeriesId)) { continue; }

            held.TryGetValue(episode.SeriesId, out var count);
            held[episode.SeriesId] = count + 1;
            names.TryAdd(episode.SeriesId, episode.SeriesName ?? string.Empty);
            folders.TryAdd(episode.SeriesId, FolderOf(episode.Path!));

            // The cheap filter, and it is a NECESSARY condition rather than a sufficient one:
            // an episode the series cannot reach is either parented to nothing or to something
            // that has been deleted. Plenty of healthy episodes look like this too - hence the
            // verification below rather than reporting straight from here.
            var parent = episode.ParentId;
            if (string.IsNullOrEmpty(parent) || !parents.Contains(parent))
            {
                suspect.Add(episode.SeriesId);
            }
        }

        state.Total = Math.Max(suspect.Count, 1);
        state.Done = 0;

        // Said out loud, because it is the one number that stays checkable after the library
        // has been repaired. With nothing wrong this check reports no rows, and then an empty
        // result and a prefilter that silently stopped selecting anything look exactly alike.
        // The candidate count tells them apart: it comes from the 375 parentless episodes that
        // are a normal feature of this library, so it stays well above zero either way.
        Log.Info(string.Format(
            CultureInfo.InvariantCulture,
            "invisible: {0} of {1} series to verify, from {2} episodes with a missing or dangling parent",
            suspect.Count,
            held.Count,
            episodes.Count(e => string.IsNullOrEmpty(e.ParentId) || !parents.Contains(e.ParentId!))));

        var rows = new List<Row>();
        foreach (var seriesId in suspect)
        {
            state.Advance();

            var shown = client.GetJson<ItemsResponse>(
                    "/Items?parentId=" + seriesId +
                    "&Recursive=true&IncludeItemTypes=Episode&Fields=Path&Limit=2000&EnableImages=false")
                .Items
                .Count(e => !string.IsNullOrEmpty(e.Path));

            var total = held[seriesId];
            if (shown >= total) { continue; }

            var missing = total - shown;
            rows.Add(new Row
            {
                ItemId = seriesId,
                Series = names[seriesId],
                Finding = lang.T(
                    "TabInvisibleFinding",
                    missing.ToString(CultureInfo.InvariantCulture),
                    total.ToString(CultureInfo.InvariantCulture),
                    shown.ToString(CultureInfo.InvariantCulture)),
                JellyfinFolder = folders[seriesId],

                // Showing NOTHING is the worse case, and not by degree: the series looks empty
                // rather than incomplete, so there is nothing on screen to notice.
                Rank = shown == 0 ? 0 : 1,
                SortKey = (9999 - missing).ToString("D4", CultureInfo.InvariantCulture)
                          + " " + names[seriesId]
            });
        }

        return Finish(rows, lang);
    }

    /// <summary>The folder the episodes sit in.</summary>
    /// <param name="path">An episode's path.</param>
    /// <returns>The directory, so a double-click lands somewhere useful.</returns>
    private static string FolderOf(string path)
    {
        var windows = path.Replace('/', '\\');
        var cut = windows.LastIndexOf('\\', StringComparison.Ordinal);
        return cut <= 0 ? path : path[..path.LastIndexOfAny(['/', '\\'])];
    }

    private static List<IScanRow> Finish(List<Row> rows, Lang lang)
    {
        var titles = new[]
        {
            lang.T("TabInvisibleGroupAll", rows.Count(r => r.Rank == 0)),
            lang.T("TabInvisibleGroupSome", rows.Count(r => r.Rank == 1))
        };

        var formats = new[]
        {
            lang.T("TabInvisibleGroupAll", GroupHeading.CountSlot),
            lang.T("TabInvisibleGroupSome", GroupHeading.CountSlot)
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
        Finding = lang.T("TabInvisibleEmpty"),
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

        public string? Path { get; set; }

        public string? ParentId { get; set; }

        public string? SeriesId { get; set; }

        public string? SeriesName { get; set; }
    }
}
