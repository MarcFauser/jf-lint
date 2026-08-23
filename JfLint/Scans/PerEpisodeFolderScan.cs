#nullable enable

using System;
using System.Collections.Generic;
using System.Linq;

namespace JfLint.Scans;

/// <summary>
/// Releases that put every episode in a folder of its own.
/// </summary>
/// <remarks>
/// <para>
/// Two findings, and the difference is one token in the folder name. Where the per-episode
/// folder is called <c>…S01E01.…</c>, Jellyfin reads season and episode from it and resolves
/// everything correctly - the folders are still there, but nothing looks wrong. Where it is
/// called <c>…E01.…</c> without a season, Jellyfin cannot place it and turns the folder into
/// a <b>Season</b> of its own, so the series shows one season per episode and the season
/// names are release strings.
/// </para>
/// <para>
/// The second kind is the urgent one and it is what this check used to look for - by asking
/// for seasons whose NAME looks like a file name. That is the symptom, not the structure, and
/// it measured far less than it promised: on the reference library the symptom shows on 14
/// series while 104 have the structure. Chicago Fire with 252 folders, The X-Files with 217
/// and TNG with 176 were all invisible because their file names carry <c>SxxExx</c> and
/// Jellyfin therefore copes.
/// </para>
/// <para>
/// So both are reported, ranked and grouped apart: the ones Jellyfin got wrong first, the
/// merely untidy ones below. Neither is a metadata fault and no refresh helps either of them;
/// the folders have to be flattened on disk.
/// </para>
/// <para>
/// One row per SERIES, not per folder. Flattening is done per release, and several hundred
/// rows would be a wall rather than a list of work - the path points at the folder where it
/// starts.
/// </para>
/// </remarks>
public static class PerEpisodeFolderScan
{
    /// <summary>
    /// Lists the series whose episodes each sit in their own folder.
    /// </summary>
    /// <param name="context">The session, progress and options.</param>
    /// <returns>One row per series.</returns>
    public static IReadOnlyList<IScanRow> Run(ScanContext context)
    {
        var lang = context.Session.Lang;
        var state = context.State;
        state.Total = -1;

        var fallbacks = new List<ScanFallback>();
        var found = PluginRoute.Fetch<Finding>(
            context.Session.Client, "PerEpisodeFolder", context.Options.FirstStage, fallbacks);
        state.Fallbacks = fallbacks;

        var seasons = found is not null
            ? found.Select(f => new Candidate(f.SeriesName, f.Name, f.Path, f.ItemId)).ToList()
            : FromWalk(context, lang);

        var releases = FromEpisodePaths(context, lang);

        state.Total = 1;
        state.Done = 1;
        return Finish(seasons, releases, lang);
    }

    /// <summary>
    /// The same finding computed here, for a server without the plugin.
    /// </summary>
    /// <param name="context">The session and its texts.</param>
    /// <param name="lang">The window's texts.</param>
    /// <returns>The candidate season folders.</returns>
    /// <remarks>
    /// One query rather than two: the first version also fetched all 30,297 episodes to prove
    /// each folder holds one, and the count turned out to say nothing the name does not - the
    /// ten seasons with a path that hold more are exactly the ten whose name is an ordinary
    /// <c>Season 1</c>. Two conditions agreeing without being the same condition is worth
    /// more as a control than as a second clause.
    /// <para>
    /// It cannot be done with <c>Fields=ChildCount</c>, which is worth a warning: the server
    /// does not return that field for seasons at all - 0 of 10,002 rows carried it - so a
    /// filter on it compares against a missing value and passes everything. It looked like a
    /// perfect measurement and tested nothing.
    /// </para>
    /// </remarks>
    private static List<Candidate> FromWalk(ScanContext context, Lang lang)
    {
        context.State.Phase = lang.T("TabFlattenPhase");
        return context.Session.Client.GetJson<ItemsResponse>(
                "/Items?Recursive=true&IncludeItemTypes=Season&Fields=Path"
                + "&EnableImages=false&Limit=200000")
            .Items
            .Where(i => !string.IsNullOrEmpty(i.Path)
                        && !string.IsNullOrWhiteSpace(i.Name)
                        && FileTitleScan.LooksLikeAFileName(i.Name!))
            .Select(i => new Candidate(i.SeriesName, i.Name, i.Path, i.Id))
            .ToList();
    }

    /// <summary>
    /// The releases that hold one folder per episode, read off the episode paths.
    /// </summary>
    /// <param name="context">The session and its texts.</param>
    /// <param name="lang">The window's texts.</param>
    /// <returns>One entry per release folder.</returns>
    /// <remarks>
    /// <para>
    /// This finds the STRUCTURE and does not care whether Jellyfin coped with it, which is the
    /// whole point: the check above only ever saw the releases that broke season detection.
    /// </para>
    /// <para>
    /// The rule needs nothing but the paths. A folder holding <b>exactly one</b> episode is a
    /// candidate, and a folder holding several such folders is a release. The second half is
    /// what keeps an ordinary season that happens to have one episode out of the list - it has
    /// no siblings of its own kind.
    /// </para>
    /// <para>
    /// The threshold is a knob, not a truth. At three folders per release the reference
    /// library gives 273 releases across 104 series; at two it would also catch the small
    /// releases, at the price of every two-part season looking like one.
    /// </para>
    /// </remarks>
    private static List<Release> FromEpisodePaths(ScanContext context, Lang lang)
    {
        context.State.Phase = lang.T("TabFlattenPhaseFolders");

        var items = context.Session.Client.GetJson<ItemsResponse>(
            "/Items?Recursive=true&IncludeItemTypes=Episode&Fields=Path"
            + "&EnableImages=false&EnableUserData=false&Limit=200000").Items;

        var perFolder = new Dictionary<string, (int Count, string? Series)>(StringComparer.OrdinalIgnoreCase);
        foreach (var item in items)
        {
            if (string.IsNullOrEmpty(item.Path))
            {
                continue;
            }

            var folder = Parent(item.Path);
            if (folder.Length == 0 || string.Equals(folder, item.Path, StringComparison.Ordinal))
            {
                continue;
            }

            perFolder.TryGetValue(folder, out var seen);
            perFolder[folder] = (seen.Count + 1, seen.Series ?? item.SeriesName);
        }

        var perRelease = new Dictionary<string, (int Folders, string? Series)>(StringComparer.OrdinalIgnoreCase);
        foreach (var (folder, info) in perFolder)
        {
            if (info.Count != 1)
            {
                continue;
            }

            var release = Parent(folder);
            if (release.Length == 0 || string.Equals(release, folder, StringComparison.OrdinalIgnoreCase))
            {
                continue;
            }

            perRelease.TryGetValue(release, out var seen);
            perRelease[release] = (seen.Folders + 1, seen.Series ?? info.Series);
        }

        return perRelease
            .Where(r => r.Value.Folders >= MinFoldersPerRelease)
            .Select(r => new Release(r.Value.Series, r.Key, r.Value.Folders))
            .ToList();
    }

    /// <summary>
    /// Rolls the folders up to one row per series.
    /// </summary>
    /// <param name="seasons">The candidate folders.</param>
    /// <param name="lang">The window's texts.</param>
    /// <returns>The rows, most folders first.</returns>
    private static List<IScanRow> Finish(List<Candidate> seasons, List<Release> releases, Lang lang)
    {
        // The release a mis-resolved season sits in. Those releases have the structure too, so
        // without this they would be reported twice - once as broken, once as merely untidy.
        var broken = seasons
            .Select(s => Parent(s.Path))
            .Where(p => p.Length > 0)
            .ToHashSet(StringComparer.OrdinalIgnoreCase);

        var rows = seasons
            .GroupBy(s => s.Series ?? string.Empty, StringComparer.Ordinal)
            .Select(g => new Row
            {
                // The season's id, because that is what the route hands back and it opens the
                // folder Jellyfin actually made. There is no series id in the shared DTO.
                ItemId = g.First().Id ?? string.Empty,
                Series = g.Key,
                Finding = lang.T("TabFlattenFinding", g.Count()),
                JellyfinFolder = Parent(g.First().Path),
                Rank = 0,
                SortKey = SortKey(g.Count())
            })
            .ToList();

        rows.AddRange(releases
            .Where(r => !broken.Contains(r.Folder))
            .GroupBy(r => r.Series ?? string.Empty, StringComparer.Ordinal)
            .Select(g => new Row
            {
                Series = g.Key,
                Finding = lang.T("TabFlattenFinding", g.Sum(r => r.Folders)),

                // The release folder itself: unlike a season item, that IS where the work
                // starts, and its parent is only the resolution folder.
                JellyfinFolder = g.First().Folder,
                Rank = 1,
                SortKey = SortKey(g.Sum(r => r.Folders))
            }));

        var brokenCount = rows.Count(r => r.Rank == 0);
        var okCount = rows.Count(r => r.Rank == 1);
        var brokenTitle = lang.T("TabFlattenGroupBroken", brokenCount);
        var okTitle = lang.T("TabFlattenGroupOk", okCount);

        // An empty group has to stay visible: a missing header reads exactly like a check that
        // was never made, and WPF drops empty groups.
        if (brokenCount == 0) { rows.Add(Placeholder(brokenTitle, 0, lang)); }
        if (okCount == 0) { rows.Add(Placeholder(okTitle, 1, lang)); }

        // Group is the finished sentence and stays the grouping key. GroupFormat is the same
        // sentence with the count still open, so the window can redraw it as "(1/14)" once a
        // search has hidden the rest - see GroupHeading.
        var brokenFormat = lang.T("TabFlattenGroupBroken", GroupHeading.CountSlot);
        var okFormat = lang.T("TabFlattenGroupOk", GroupHeading.CountSlot);
        foreach (var row in rows)
        {
            var madeSeasons = row.Rank == 0;
            row.Group = madeSeasons ? brokenTitle : okTitle;
            row.GroupFormat = madeSeasons ? brokenFormat : okFormat;
            row.GroupTotal = madeSeasons ? brokenCount : okCount;
        }

        return rows
            .OrderBy(r => r.Rank)
            .ThenBy(r => r.SortKey, StringComparer.Ordinal)
            .ThenBy(r => r.Series, StringComparer.CurrentCultureIgnoreCase)
            .Cast<IScanRow>()
            .ToList();
    }

    /// <summary>Most folders first - the biggest job and the worst-looking series.</summary>
    /// <param name="folders">How many per-episode folders the series has.</param>
    /// <returns>A key that sorts as a number in a string column.</returns>
    private static string SortKey(int folders)
        => (999999 - folders).ToString("D6", System.Globalization.CultureInfo.InvariantCulture);

    /// <summary>Holds an empty group open.</summary>
    /// <param name="group">The group title, count included.</param>
    /// <param name="rank">Which group it belongs to.</param>
    /// <param name="lang">The window's texts.</param>
    /// <returns>The placeholder row.</returns>
    private static Row Placeholder(string group, int rank, Lang lang) => new()
    {
        Group = group,
        Rank = rank,
        Finding = lang.T("TabFlattenEmpty"),
        IsPlaceholder = true
    };

    /// <summary>The folder holding the season folder - the series folder.</summary>
    /// <param name="path">A season's path.</param>
    /// <returns>Its parent, or the path itself when it has none.</returns>
    private static string Parent(string? path)
    {
        if (string.IsNullOrEmpty(path))
        {
            return string.Empty;
        }

        var trimmed = path.TrimEnd('/', '\\');
        var cut = trimmed.LastIndexOfAny(['/', '\\']);
        return cut > 0 ? trimmed[..cut] : trimmed;
    }

    /// <summary>
    /// How many per-episode folders a release needs before it is reported.
    /// </summary>
    /// <remarks>
    /// Three, measured: it gives 273 releases across 104 series on the reference library. Two
    /// would also catch small releases and would start calling every two-part season one.
    /// </remarks>
    private const int MinFoldersPerRelease = 3;

    private sealed record Candidate(string? Series, string? Name, string? Path, string? Id);

    /// <summary>A release folder that holds one folder per episode.</summary>
    /// <param name="Series">The series it belongs to, as Jellyfin names it.</param>
    /// <param name="Folder">The release folder - where the flattening starts.</param>
    /// <param name="Folders">How many per-episode folders it holds.</param>
    private sealed record Release(string? Series, string Folder, int Folders);

    /// <summary>One finding from the plugin, of the shared layout shape.</summary>
    private sealed class Finding
    {
        public string? ItemId { get; set; }

        public string? Name { get; set; }

        public string? SeriesName { get; set; }

        public string? Path { get; set; }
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

        public string? SeriesName { get; set; }
    }
}
