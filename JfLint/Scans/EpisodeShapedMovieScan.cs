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
/// <b>Three computations agree on the 22, which is the only reason the fast route may
/// REPLACE the walk rather than merely precede it.</b> Measured on 2026-09-03 once the user
/// had installed plugin 11.18.0.0: <c>EpisodeShapedMovieDB</c> 22, <c>EpisodeShapedMovie</c>
/// 22 in the same order, and the walk below the same 22 items. The plugin computed them from
/// its own port of the pattern, this from the pattern here.
/// </para>
/// <para>
/// The response shape was READ from the running route rather than taken from the message
/// that described it - and that was not pedantry: the field is <c>ItemId</c>, and a first
/// comparison written against <c>Id</c> threw on every row while its final line still printed
/// "identical", because two empty joins compare equal. A DTO from second hand fails exactly
/// that quietly.
/// </para>
/// <para>
/// <b>The stage order is the house pattern and it costs something here, which is worth
/// knowing rather than discovering.</b> Measured through the tool, same 22 rows each time:
/// stage 1 (the database route) 0.0 s, stage 2 (the plugin's <c>ILibraryManager</c> route)
/// <b>6.6 s</b>, stage 3 (the walk below) <b>0.1 s</b>. So unlike every other paired check -
/// where the walk is the expensive one, 38.7 MB and 15 s for the file-name titles - here the
/// middle stage is the slow one and falling back to it is 60× worse than simply computing
/// the answer locally. Left as it is: the chain is shared machinery, the tool says which
/// route it used, and a check that is cheap either way is a poor reason to special-case it.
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

        var fallbacks = new List<ScanFallback>();
        var fromPlugin = PluginRoute.Fetch<MovieFinding>(
            context.Session.Client, "EpisodeShapedMovie", context.Options.FirstStage, fallbacks);
        state.Fallbacks = fallbacks;
        if (fromPlugin is not null)
        {
            state.Total = 1;
            state.Done = 1;
            return Finish(FromPlugin(fromPlugin, lang), lang);
        }

        return Finish(FromWalk(context, lang, state), lang);
    }

    /// <summary>Turns the plugin's answer into rows.</summary>
    /// <param name="found">What the route returned.</param>
    /// <param name="lang">The window's texts.</param>
    /// <returns>The rows, ungrouped.</returns>
    /// <remarks>
    /// The marker comes from the plugin's own <c>Reasons</c> where it is there - it is their
    /// finding, so their evidence - and falls back to matching here. Both are the same
    /// pattern; the fallback matters only if the two ever drift, and then an empty marker is
    /// a better symptom than a confident wrong one.
    /// </remarks>
    private static List<Row> FromPlugin(List<MovieFinding> found, Lang lang)
        => found.Select(f =>
        {
            var path = f.Path ?? string.Empty;
            var marker = (f.Reasons ?? [])
                .FirstOrDefault(r => r.StartsWith("marker ", StringComparison.Ordinal))
                ?.Substring("marker ".Length)
                ?? EpisodeMarker.Match(Leaf(path)).Value.Trim('.', '_', ' ', '-');

            return new Row
            {
                ItemId = f.ItemId ?? string.Empty,
                Series = f.Name ?? string.Empty,
                Finding = lang.T("TabEpisodeMovieFinding", marker),
                JellyfinFolder = path,
                Group = lang.T("TabEpisodeMovieGroup", Leaf(Parent(path))),
                SortKey = Leaf(path)
            };
        }).ToList();

    /// <summary>
    /// The same finding computed here, for a server without the plugin.
    /// </summary>
    /// <param name="context">The session and progress.</param>
    /// <param name="lang">The window's texts.</param>
    /// <param name="state">Where to report progress.</param>
    /// <returns>The rows, ungrouped.</returns>
    private static List<Row> FromWalk(ScanContext context, Lang lang, ScanState state)
    {
        // One flat query. The marker is in the name, so there is nothing per item to ask -
        // this is the cheapest check in the tool after the childless folders.
        var items = context.Session.Client.GetJson<ItemsResponse>(
                "/Items?Recursive=true&IncludeItemTypes=Movie"
                + "&Fields=Path&EnableImages=false&Limit=200000"
                + JellyfinClient.NoBoxSetCollapse)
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

        return rows;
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

    /// <summary>One finding from the plugin's own route.</summary>
    /// <remarks>
    /// The shared <c>LayoutFindingDto</c>, of which this kind fills five members - read off
    /// the running route on 2026-09-03, not off the message that described it. The other
    /// eight members come back as an explicit <c>null</c> rather than being absent, because
    /// the plugin carries <c>JsonIgnoreCondition.Never</c>; <c>SeriesName</c> is one of them
    /// and stays null on purpose, since a film has no series.
    /// </remarks>
    private sealed class MovieFinding
    {
        public string? ItemId { get; set; }

        public string? ItemType { get; set; }

        public string? Name { get; set; }

        public string? Path { get; set; }

        public IReadOnlyList<string>? Reasons { get; set; }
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
    }
}
