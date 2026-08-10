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
/// Jellyfin resolves each of those folders as a <b>Season</b>, so a series shows twenty
/// seasons of one episode each and the season names are release strings. It is not a
/// metadata fault and no refresh will help: the folders have to be flattened on disk.
/// </para>
/// <para>
/// One row per SERIES, not per folder. Flattening is done per release, and 261 rows would be
/// a wall rather than a list of work - the path points at the series folder, which is where
/// it starts.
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

        state.Total = 1;
        state.Done = 1;
        return Finish(seasons, lang);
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
    /// Rolls the folders up to one row per series.
    /// </summary>
    /// <param name="seasons">The candidate folders.</param>
    /// <param name="lang">The window's texts.</param>
    /// <returns>The rows, most folders first.</returns>
    private static List<IScanRow> Finish(List<Candidate> seasons, Lang lang)
    {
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
                Group = lang.T("TabFlattenGroup"),

                // Most folders first: that is both the biggest job and the worst-looking
                // series in the library. Padded so it sorts as a number in a string column.
                SortKey = (999999 - g.Count()).ToString("D6", System.Globalization.CultureInfo.InvariantCulture)
            })
            .OrderBy(r => r.SortKey, StringComparer.Ordinal)
            .ThenBy(r => r.Series, StringComparer.CurrentCultureIgnoreCase)
            .Cast<IScanRow>()
            .ToList();

        if (rows.Count == 0)
        {
            rows.Add(new Row
            {
                Group = lang.T("TabFlattenGroup"),
                Finding = lang.T("TabFlattenEmpty"),
                IsPlaceholder = true
            });
        }

        return rows;
    }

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

    private sealed record Candidate(string? Series, string? Name, string? Path, string? Id);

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
