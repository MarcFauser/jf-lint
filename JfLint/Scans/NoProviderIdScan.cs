#nullable enable

using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.RegularExpressions;

namespace JfLint.Scans;

/// <summary>
/// A series or movie Jellyfin never managed to identify.
/// </summary>
/// <param name="Kind">"Series" or "Movie", translated.</param>
/// <param name="Type">The same, untranslated, for anything that has to branch on it.</param>
/// <param name="JellyfinName">What the library calls it.</param>
/// <param name="Year">Its production year, if it has one.</param>
/// <param name="Folder">The folder name on disk.</param>
/// <param name="Path">The item's own folder, for opening it.</param>
/// <param name="FolderPath">Its parent, which is what a diagnosis needs.</param>
/// <param name="Series">The folder again, so the shared toolbar can read one name.</param>
/// <param name="SeriesId">Its id.</param>
public sealed record NoIdRow(
    string Kind,
    string Type,
    string JellyfinName,
    int? Year,
    string Folder,
    string Path,
    string FolderPath,
    string Series,
    string SeriesId) : IScanRow
{
    /// <summary>Gets 0: this tab's groups have no intended order of their own.</summary>
    public int Rank => 0;

    /// <summary>Gets an empty heading: this tab is not grouped.</summary>
    public string Group => string.Empty;

    /// <summary>Gets null: this tab is not grouped.</summary>
    public string? Group2 => null;

    /// <summary>Gets false: this tab has no placeholders.</summary>
    public bool IsPlaceholder => false;
}

/// <summary>
/// Entries with no provider id at all.
/// </summary>
/// <remarks>
/// Without one an entry has no identity that survives anything: it cannot be re-matched, a
/// rebuilt database will not find it again, and nothing pins it to the film or series it is
/// supposed to be.
/// </remarks>
public static class NoProviderIdScan
{
    /// <summary>
    /// The ids that establish identity.
    /// </summary>
    /// <remarks>
    /// TvdbCollection, TvdbSlug and TmdbCollection are deliberately absent: they come along
    /// for the ride with a real id and say nothing on their own, so counting them would hide
    /// exactly the items this looks for.
    /// </remarks>
    internal static readonly HashSet<string> RealIds = new(StringComparer.Ordinal)
    {
        "Tmdb", "Tvdb", "Imdb", "AniList", "AniDb", "AniSearch", "TvRage", "Zap2It"
    };

    private static readonly Regex VideoFile = new(
        @"\.(mkv|mp4|avi|m4v|ts|m2ts|mts|vob|mov|wmv|flv|webm|mpg|mpeg|iso)$",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);

    /// <summary>
    /// Lists every series and movie without an identifying id.
    /// </summary>
    /// <param name="context">The session and progress.</param>
    /// <returns>One row per unidentified entry.</returns>
    /// <remarks>
    /// No user context, deliberately, exactly like the mismatch check: merged and orphaned
    /// entries stay visible that way, and those are the ones worth seeing here.
    /// </remarks>
    public static IReadOnlyList<IScanRow> Run(ScanContext context)
    {
        var lang = context.Session.Lang;
        var state = context.State;

        var items = context.Session.Client.GetJson<ItemsResponse>(
                "/Items?Recursive=true&IncludeItemTypes=Series,Movie&Fields=Path,ProviderIds,ProductionYear"
                + "&EnableImages=false&Limit=100000")
            .Items
            .Where(i => !string.IsNullOrEmpty(i.Path) && !string.IsNullOrEmpty(i.Name))
            .ToList();

        state.Total = Math.Max(items.Count, 1);
        state.Done = 0;

        var rows = new List<NoIdRow>();
        foreach (var item in items)
        {
            state.Advance();

            if (item.ProviderIds is not null && item.ProviderIds.Keys.Any(RealIds.Contains))
            {
                continue;
            }

            var trimmed = item.Path!.TrimEnd('/', '\\');
            var rawLeaf = trimmed.Split('/', '\\').LastOrDefault() ?? string.Empty;

            // A movie's path is usually the video file itself; its folder is the useful one.
            var isFile = VideoFile.IsMatch(rawLeaf);
            var folderServerPath = isFile
                ? trimmed[..Math.Max(trimmed.LastIndexOfAny(['/', '\\']), 0)]
                : trimmed;
            var leaf = isFile
                ? folderServerPath.Split('/', '\\').LastOrDefault() ?? string.Empty
                : rawLeaf;

            rows.Add(new NoIdRow(
                Kind: lang.T(string.Equals(item.Type, "Movie", StringComparison.Ordinal) ? "KindMovie" : "KindSeries"),
                Type: item.Type ?? string.Empty,
                JellyfinName: item.Name!,
                Year: item.ProductionYear,
                Folder: leaf,

                // "Open folder" opens the PARENT of Path, so the leaf is appended once more
                // to land on the item's own folder rather than on the one above it.
                Path: folderServerPath.TrimEnd('/', '\\') + "/" + leaf,
                FolderPath: folderServerPath.TrimEnd('/', '\\'),
                Series: leaf,
                SeriesId: item.Id ?? string.Empty));
        }

        // Path as a third key: two folders of one series carry the same Kind and the same
        // name, so the first two are a tie for them - 15 of 149 rows here. LINQ's OrderBy is
        // stable and PowerShell's Sort-Object is not, which is how the difference showed up,
        // but the real point is that a tie left unbroken is an order nobody can reproduce.
        return rows
            .OrderBy(r => r.Kind, StringComparer.CurrentCultureIgnoreCase)
            .ThenBy(r => r.JellyfinName, StringComparer.CurrentCultureIgnoreCase)
            .ThenBy(r => r.Path, StringComparer.CurrentCultureIgnoreCase)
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

        public string? Type { get; set; }

        public int? ProductionYear { get; set; }

        public Dictionary<string, string>? ProviderIds { get; set; }
    }
}
