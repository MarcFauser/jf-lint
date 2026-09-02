#nullable enable

using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.RegularExpressions;

namespace JfLint.Scans;

/// <summary>
/// Films whose file is really an episode - a season folder the server read as movies.
/// </summary>
/// <remarks>
/// <para>
/// In a library with no <c>CollectionType</c> Jellyfin decides <b>per folder</b> whether what
/// it finds is a film or a series. Where it decides "film" for a season folder, every episode
/// becomes its own Movie item: no series, no season, no numbering, and the episodes of one
/// season sit in the library as unrelated films.
/// </para>
/// <para>
/// Measured here on 2026-09-03: 2,368 movies, of which <b>22 carry an episode marker in the
/// file name</b>, all in the <c>Doku</c> library, in four folders - 8, 6, 5 and 3. Both other
/// mixed libraries are clean, and no film outside a mixed library matches at all.
/// </para>
/// <para>
/// <b>Why this is not the "title is a file name" tab.</b> That one asks whether the TITLE is
/// just a file name; this asks whether the TYPE is wrong. Sixteen of the 22 appear in both,
/// and they want two different repairs - a name there, a library move here. The overlap is
/// not a duplicate and must not be tidied into one.
/// </para>
/// <para>
/// Three of the four folders were visible in the duplicate-movies tab as a side effect: every
/// episode of a documentary season resolves to the IMDb id of the SERIES, so the whole season
/// lands in one group and looks like a pile of duplicates. The fourth folder does not - its
/// three files do not share an id - which is the reason this check exists rather than a note
/// on that tab. <b>A rule that only sees a fault where it happens to collide finds a subset,
/// and cannot say how large the subset is.</b>
/// </para>
/// <para>
/// No plugin route in front of it yet, and deliberately not:
/// <see cref="PluginRoute.Fetch{T}"/> on a route that does not exist records a stage-3
/// fallback, so every run would raise the warning banner and claim the plugin was broken.
/// </para>
/// <para>
/// <b>The routes exist but this server does not have them.</b> The plugin published
/// <c>EpisodeShapedMovie</c> and <c>…DB</c> in 11.17.0.0 on 2026-09-03; measured the same
/// hour, the server runs 11.16.0.0 and <c>/api-docs/openapi.json</c> knows neither route.
/// That is not a lag to wait out - <c>autoUpdate</c> is off on purpose, so a plugin arrives
/// when the user installs it. Wiring the fast stages needs the response shape READ from the
/// running route rather than taken from a message, so it waits for that install; the check
/// answers in 0.1 s meanwhile, which is why nothing is urgent about it.
/// </para>
/// </remarks>
public static class EpisodeShapedMovieScan
{
    /// <summary>
    /// A season and episode marker in a file name.
    /// </summary>
    /// <remarks>
    /// <para>
    /// <b>Taken verbatim from the plugin side, which owns this text.</b> That is the opposite
    /// direction from <c>FileTitleScan.Evidence</c>, and for a stated reason: a rule text
    /// belongs where it is executed first, and this check was written there before it was
    /// written here. Owning a pattern no local code calls would leave dead code, and dead code
    /// is what the next tidy-up removes - breaking the coupling exactly where it should hold.
    /// </para>
    /// <para>
    /// Deliberately NOT the <c>S\d{1,2}E\d{1,3}</c> token from
    /// <see cref="FileTitleScan.HasReleaseEvidence"/>. There it is one alternative among many
    /// establishing "this is a release name"; here it is the sole criterion, so precision
    /// outweighs reach. This form additionally accepts the separated conventions
    /// <c>S01.E01</c> and <c>S01-E01</c>, which that token misses, and refuses an embedded
    /// match without boundaries (<c>abcS01E01xyz</c>), which is where false positives start.
    /// Measured by the plugin side over 2,368 movies: identical result to the shorter token,
    /// 22 rows either way. The choice was therefore free today and better tomorrow.
    /// </para>
    /// </remarks>
    private static readonly Regex EpisodeMarker = new(
        @"(^|[._ \-])s\d{1,2}[._ \-]?e\d{1,3}([._ \-]|$)",
        RegexOptions.IgnoreCase | RegexOptions.Compiled,
        TimeSpan.FromSeconds(2));

    /// <summary>
    /// Lists every film whose file name carries a season and episode marker.
    /// </summary>
    /// <param name="context">The session and progress.</param>
    /// <returns>One row per film, grouped by the folder they share.</returns>
    public static IReadOnlyList<IScanRow> Run(ScanContext context)
    {
        var lang = context.Session.Lang;
        var state = context.State;

        // One flat query. The marker is in the name, so there is nothing per item to ask -
        // this is the cheapest check in the tool after the childless folders.
        var items = context.Session.Client.GetJson<ItemsResponse>(
                "/Items?Recursive=true&IncludeItemTypes=Movie"
                + "&Fields=Path&EnableImages=false&Limit=200000")
            .Items;

        state.Total = Math.Max(items.Count, 1);
        state.Done = 0;

        var rows = new List<Row>();
        foreach (var item in items)
        {
            state.Advance();

            if (string.IsNullOrEmpty(item.Path))
            {
                continue;
            }

            // The FILE, not the folder, and that is measured rather than chosen. A folder
            // criterion would additionally match Gintama.S00.The.Movie.1 and .2 - real films,
            // correctly filed, where S00 is the release convention for a special and not an
            // episode marker. Two false and none right: the folder may name a reason, never
            // trigger one.
            var leaf = Leaf(item.Path);
            var marker = EpisodeMarker.Match(leaf);
            if (!marker.Success)
            {
                continue;
            }

            var folder = Leaf(Parent(item.Path));
            rows.Add(new Row
            {
                // The film itself, so the row opens in Jellyfin. Not a deletion candidate:
                // the file is fine and belongs in the library, it is the folder's placement
                // that is wrong, and a row whose repair is a move must not offer to delete.
                ItemId = item.Id ?? string.Empty,
                Series = item.Name ?? string.Empty,
                Finding = lang.T("TabEpisodeMovieFinding", marker.Value.Trim('.', '_', ' ', '-')),
                JellyfinFolder = item.Path,
                Group = lang.T("TabEpisodeMovieGroup", folder),
                SortKey = leaf
            });
        }

        return Finish(rows, lang);
    }

    /// <summary>Orders the rows and says so when there is nothing to show.</summary>
    /// <param name="rows">What was found.</param>
    /// <param name="lang">The window's texts.</param>
    /// <returns>The rows to show.</returns>
    private static List<Row> Finish(List<Row> rows, Lang lang)
    {
        var ordered = rows
            .OrderBy(r => r.Group, StringComparer.CurrentCultureIgnoreCase)
            .ThenBy(r => r.SortKey, StringComparer.CurrentCultureIgnoreCase)
            .ToList();

        if (ordered.Count == 0)
        {
            ordered.Add(new Row
            {
                Group = lang.T("TabEpisodeMovieGroupEmpty"),
                Finding = lang.T("TabEpisodeMovieEmpty"),
                IsPlaceholder = true
            });
        }

        return ordered;
    }

    /// <summary>The last part of a path.</summary>
    /// <param name="path">The path.</param>
    /// <returns>What follows the last separator, or the whole thing.</returns>
    private static string Leaf(string? path)
        => string.IsNullOrEmpty(path)
            ? string.Empty
            : path.TrimEnd('/', '\\').Split('/', '\\').LastOrDefault() ?? string.Empty;

    /// <summary>The folder a path sits in, or empty.</summary>
    /// <param name="path">The path.</param>
    /// <returns>Everything before the last separator.</returns>
    private static string Parent(string? path)
    {
        if (string.IsNullOrEmpty(path))
        {
            return string.Empty;
        }

        var trimmed = path.TrimEnd('/', '\\');
        var cut = trimmed.LastIndexOfAny(['/', '\\']);
        return cut <= 0 ? string.Empty : trimmed[..cut];
    }

    /// <summary>Whether a file name reads as an episode.</summary>
    /// <param name="fileName">The file name, with or without its extension.</param>
    /// <returns>True when it carries a season and episode marker.</returns>
    /// <remarks>
    /// Exposed for the acceptance vectors. The pattern is a hand-carried copy of the plugin's,
    /// and a library where a form happens not to occur cannot tell a correct copy from a
    /// broken one - the same reason <see cref="FileTitleScan.HasReleaseEvidence"/> is public.
    /// </remarks>
    internal static bool ReadsAsEpisode(string fileName) => EpisodeMarker.IsMatch(fileName);

    private sealed class ItemsResponse
    {
        public List<Item> Items { get; set; } = [];
    }

    private sealed class Item
    {
        public string? Id { get; set; }

        public string? Name { get; set; }

        public string? Path { get; set; }
    }
}
