#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;

namespace JfLint.Scans;

/// <summary>
/// Library entries whose path is no longer on disk.
/// </summary>
/// <remarks>
/// The reverse of the "unassigned folders" check: there the folder is on disk and Jellyfin
/// does not know it, here Jellyfin knows a path that is not there any more. Both are ways a
/// library and a set of disks drift apart, and neither shows up in the other.
/// </remarks>
public static class StalePathScan
{
    /// <summary>
    /// Lists every item pointing at a path that has gone.
    /// </summary>
    /// <param name="context">The session, progress and the config's path mappings.</param>
    /// <returns>The findings, split into folders and files.</returns>
    public static IReadOnlyList<Row> Run(ScanContext context)
    {
        var lang = context.Session.Lang;
        var state = context.State;

        // Longest prefix first, so a mapping nested inside another one still wins.
        var prefixes = context.Session.User.GetPathMappings()
            .Where(m => !string.IsNullOrEmpty(m.JellyfinPath) && !string.IsNullOrEmpty(m.LocalPath))
            .OrderByDescending(m => m.JellyfinPath.Length)
            .ToList();

        if (prefixes.Count == 0)
        {
            state.Total = 1;
            state.Done = 1;
            return [];
        }

        state.Total = 4;
        state.Done = 0;
        state.Phase = lang.T("TabStalePhaseFetch");

        // 'Folder' is in that list for a reason. A release that puts every episode in its own
        // sub-folder gives Jellyfin a generic Folder item per episode, and without them the
        // scan reported the dead series but not the twelve dead folders under it - which is
        // what made the removal fail. Measured 2026-08-01 on one stale series: 1 item found
        // without 'Folder', 13 with it.
        var response = context.Session.Client.GetJson<ItemsResponse>(
            "/Items?Recursive=true&IncludeItemTypes=Series,Season,Episode,Movie,Folder&Fields=Path"
            + "&EnableImages=false&Limit=200000"
            + JellyfinClient.NoBoxSetCollapse);

        // Items without a path are virtual provider entries - the "missing episodes" the
        // first tab is about. They cannot be stale; there is nothing to be stale.
        var items = response.Items
            .Where(i => !string.IsNullOrWhiteSpace(i.Path))
            .ToList();
        state.Done = 1;

        state.Phase = lang.T("TabStalePhaseMap");
        var mapped = items.Select(i => Translate(i, prefixes)).ToList();
        state.Done = 2;

        state.Phase = lang.T("TabStalePhaseDisk");
        var gone = FindGone(mapped);

        var rows = BuildRows(items, mapped, gone, lang);
        state.Done = 3;

        state.Phase = lang.T("TabStalePhaseVerify");
        MarkCacheOnly(context.Session.Client, rows, lang);
        state.Done = 4;

        return Finish(rows, lang);
    }

    /// <summary>
    /// Turns a Jellyfin path into one this machine can look at.
    /// </summary>
    /// <param name="item">The library entry.</param>
    /// <param name="prefixes">The mappings, longest first.</param>
    /// <returns>The translated paths, all null when no mapping covers it.</returns>
    /// <remarks>
    /// A path no mapping covers is left null and never checked: Jellyfin's own data
    /// directory and mounts outside the shares are unreachable from here, and calling them
    /// gone would be a false alarm.
    /// </remarks>
    private static MappedItem Translate(Item item, List<PathMapping> prefixes)
    {
        var path = item.Path ?? string.Empty;
        foreach (var m in prefixes)
        {
            if (!path.StartsWith(m.JellyfinPath, StringComparison.OrdinalIgnoreCase))
            {
                continue;
            }

            var win = (m.LocalPath + path[m.JellyfinPath.Length..]).Replace('/', '\\').TrimEnd('\\');
            return new MappedItem(win, Path.GetDirectoryName(win), Path.GetFileName(win));
        }

        return new MappedItem(null, null, null);
    }

    /// <summary>
    /// Which of the mapped items are not on disk any more.
    /// </summary>
    /// <param name="mapped">The translated paths, by item index.</param>
    /// <returns>The indexes that are gone.</returns>
    /// <remarks>
    /// <para>
    /// One listing per distinct parent rather than one <c>File.Exists</c> per item: over SMB
    /// the round trip is the cost, and a season folder holds dozens of items that share one.
    /// The names go into a case-INSENSITIVE set, because Windows paths are case-insensitive
    /// and Jellyfin's stored casing does not always match what is on the disk - an ordinal
    /// comparison would report healthy items as gone.
    /// </para>
    /// <para>
    /// And the listings run at once, because they are all waiting on the network. The result
    /// is collected into a flag per item and the list is built afterwards in INDEX order, so
    /// it does not depend on which share answered first - a parallel loop that let completion
    /// order leak into the output would make the rows shuffle between runs.
    /// </para>
    /// </remarks>
    private static List<int> FindGone(List<MappedItem> mapped)
    {
        var byParent = new Dictionary<string, List<int>>(StringComparer.OrdinalIgnoreCase);
        for (var n = 0; n < mapped.Count; n++)
        {
            var parent = mapped[n].Parent;
            if (string.IsNullOrEmpty(parent))
            {
                continue;
            }

            if (!byParent.TryGetValue(parent, out var list))
            {
                list = [];
                byParent[parent] = list;
            }

            list.Add(n);
        }

        // One flag per item, written by exactly one task each, so no lock is needed.
        var isGone = new bool[mapped.Count];
        System.Threading.Tasks.Parallel.ForEach(
            byParent,
            new System.Threading.Tasks.ParallelOptions { MaxDegreeOfParallelism = 32 },
            entry =>
            {
                HashSet<string>? names;
                try
                {
                    names = Directory.EnumerateFileSystemEntries(entry.Key)
                        .Select(Path.GetFileName)
                        .Where(n => n is not null)
                        .ToHashSet(StringComparer.OrdinalIgnoreCase)!;
                }
                catch (IOException)
                {
                    names = null;   // the parent itself is gone, or the share is unreachable
                }
                catch (UnauthorizedAccessException)
                {
                    names = null;
                }

                foreach (var n in entry.Value)
                {
                    isGone[n] = names is null || !names.Contains(mapped[n].Leaf ?? string.Empty);
                }
            });

        var gone = new List<int>();
        for (var n = 0; n < isGone.Length; n++)
        {
            if (isGone[n]) { gone.Add(n); }
        }

        return gone;
    }

    /// <summary>
    /// Turns the gone items into one row per topmost gone path.
    /// </summary>
    /// <param name="items">The library entries.</param>
    /// <param name="mapped">Their translated paths.</param>
    /// <param name="gone">Which of them are gone.</param>
    /// <param name="lang">The window's texts.</param>
    /// <returns>The rows, before the groups are labelled.</returns>
    /// <remarks>
    /// A gone series folder drags its seasons and episodes with it. Reporting all fourteen
    /// would bury the one line that matters, so only the topmost gone path becomes a row and
    /// the rest are counted into it - and carried in <see cref="Row.Victims"/>, because a
    /// removal has to delete them individually, deepest first.
    /// </remarks>
    private static List<Row> BuildRows(
        List<Item> items, List<MappedItem> mapped, List<int> gone, Lang lang)
    {
        var goneSet = gone
            .Select(n => mapped[n].WinPath!)
            .ToHashSet(StringComparer.OrdinalIgnoreCase);

        var hiddenBelow = new Dictionary<string, List<int>>(StringComparer.OrdinalIgnoreCase);
        var tops = new List<int>();
        foreach (var n in gone)
        {
            var ancestor = NearestGoneAncestor(mapped[n].WinPath!, goneSet);
            if (ancestor is null)
            {
                tops.Add(n);
                continue;
            }

            if (!hiddenBelow.TryGetValue(ancestor, out var list))
            {
                list = [];
                hiddenBelow[ancestor] = list;
            }

            list.Add(n);
        }

        var rows = new List<Row>(tops.Count);
        foreach (var n in tops)
        {
            var type = items[n].Type ?? string.Empty;
            var isFolder = type is "Series" or "Season";
            var descendants = hiddenBelow.GetValueOrDefault(mapped[n].WinPath!) ?? [];

            var victims = descendants
                .OrderByDescending(d => mapped[d].WinPath!.Length)
                .Select(d => ToVictim(items[d], mapped[d]))
                .ToList();
            victims.Add(ToVictim(items[n], mapped[n]));

            rows.Add(new Row
            {
                Series = items[n].Name ?? string.Empty,
                Finding = descendants.Count > 0
                    ? lang.T("TabStaleGoneWith", type, descendants.Count)
                    : lang.T("TabStaleGone", type),

                // Sorts the ones that hide the most behind them to the top.
                SortKey = (999999 - descendants.Count).ToString("D6", CultureInfo.InvariantCulture)
                    + " " + type,

                // The Jellyfin path, not the Windows one: this is the string that stands in
                // the database, and the diagnosis translates it back on demand.
                JellyfinFolder = items[n].Path ?? string.Empty,
                Rank = isFolder ? 0 : 1,
                Victims = victims
            });
        }

        return rows;
    }

    /// <summary>
    /// Says which findings the database has already forgotten.
    /// </summary>
    /// <param name="client">The server.</param>
    /// <param name="rows">The findings, which are annotated in place.</param>
    /// <param name="lang">The window's texts.</param>
    /// <remarks>
    /// <para>
    /// A removed entry can keep turning up here. Measured 2026-08-06 on three of them: the
    /// database no longer holds them - the plugin's route answers <c>[]</c> where it returns
    /// rows for a live folder - while <c>/Items</c> without a user context still lists them.
    /// It is not a cache in front of the database; a query without a user is answered from
    /// Jellyfin's in-memory folder tree (<c>Folder.QueryRecursive</c> takes the
    /// <c>GetRecursiveChildren</c> branch when <c>query.User is null</c>), and that tree
    /// keeps the entry until the server restarts.
    /// </para>
    /// <para>
    /// The row STAYS, and that is the point. Filtering it out would take a false alarm away
    /// and the fault with it - the tool would know the server contradicts itself and say
    /// nothing. So it is labelled instead: the finding is real, its cause is not on the disk.
    /// </para>
    /// <para>
    /// One call per row, and one is enough: the route returns the path and everything below
    /// it, so a row's hidden descendants are covered by the same answer. Without the plugin
    /// nothing is said at all - not knowing and knowing it is fine look the same otherwise.
    /// </para>
    /// </remarks>
    private static void MarkCacheOnly(JellyfinClient client, List<Row> rows, Lang lang)
    {
        foreach (var row in rows)
        {
            if (string.IsNullOrEmpty(row.JellyfinFolder))
            {
                continue;
            }

            List<PathEntry> inDatabase;
            try
            {
                inDatabase = client.GetJson<List<PathEntry>>(
                    "/JFLint/ItemsByPathDB?path=" + Uri.EscapeDataString(row.JellyfinFolder));
            }
            catch (System.Net.Http.HttpRequestException)
            {
                return;
            }

            if (inDatabase.Count == 0)
            {
                row.CacheOnly = true;
                row.Finding += "  -  " + lang.T("TabStaleCacheOnly");
            }
        }
    }

    private static string? NearestGoneAncestor(string winPath, HashSet<string> goneSet)
    {
        var walk = Path.GetDirectoryName(winPath);
        while (!string.IsNullOrEmpty(walk))
        {
            if (goneSet.Contains(walk))
            {
                return walk;
            }

            var next = Path.GetDirectoryName(walk);
            if (string.Equals(next, walk, StringComparison.Ordinal))
            {
                break;
            }

            walk = next;
        }

        return null;
    }

    private static Victim ToVictim(Item item, MappedItem mapped) => new(
        item.Id ?? string.Empty,
        item.Type ?? string.Empty,
        item.Name ?? string.Empty,
        item.Path ?? string.Empty,
        mapped.WinPath);

    /// <summary>
    /// Labels the two groups and keeps an empty one visible.
    /// </summary>
    /// <param name="rows">The findings.</param>
    /// <param name="lang">The window's texts.</param>
    /// <returns>The sorted rows.</returns>
    /// <remarks>
    /// Both categories always show, even empty ones: a group that is simply absent looks
    /// exactly like a check that was never made. WPF drops empty groups, so an empty one gets
    /// a placeholder row - and because that row would falsify an ItemCount in the header, the
    /// count travels in the group name instead.
    /// </remarks>
    private static List<Row> Finish(List<Row> rows, Lang lang)
    {
        var folderCount = rows.Count(r => r.Rank == 0);
        var fileCount = rows.Count(r => r.Rank == 1);
        var folderTitle = lang.T("TabStaleGroupFolder", folderCount);
        var fileTitle = lang.T("TabStaleGroupFile", fileCount);

        if (folderCount == 0) { rows.Add(Placeholder(folderTitle, 0, lang)); }
        if (fileCount == 0) { rows.Add(Placeholder(fileTitle, 1, lang)); }

        // The same sentence with the count still open, for the heading to be redrawn against
        // a filter - see GroupHeading.
        var folderFormat = lang.T("TabStaleGroupFolder", GroupHeading.CountSlot);
        var fileFormat = lang.T("TabStaleGroupFile", GroupHeading.CountSlot);
        foreach (var row in rows)
        {
            var isFolder = row.Rank == 0;
            row.Group = isFolder ? folderTitle : fileTitle;
            row.GroupFormat = isFolder ? folderFormat : fileFormat;
            row.GroupTotal = isFolder ? folderCount : fileCount;
        }

        return rows
            .OrderBy(r => r.Rank)
            .ThenBy(r => r.SortKey, StringComparer.Ordinal)
            .ThenBy(r => r.Series, StringComparer.CurrentCultureIgnoreCase)
            .ToList();
    }

    private static Row Placeholder(string group, int rank, Lang lang) => new()
    {
        Group = group,
        Finding = lang.T("TabStaleEmpty"),
        Rank = rank,
        IsPlaceholder = true
    };

    private sealed record MappedItem(string? WinPath, string? Parent, string? Leaf);

    private sealed class ItemsResponse
    {
        public List<Item> Items { get; set; } = [];
    }

    /// <summary>One row of the plugin's path route - only the count is read.</summary>
    private sealed class PathEntry
    {
        public string? Id { get; set; }
    }

    private sealed class Item
    {
        public string? Id { get; set; }

        public string? Name { get; set; }

        public string? Path { get; set; }

        public string? Type { get; set; }
    }
}
