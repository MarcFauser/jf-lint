#nullable enable

using System;
using System.Collections.Generic;
using System.Linq;

namespace JfLint.Scans;

/// <summary>
/// Entries whose title is really just the name of the file or folder they came from.
/// </summary>
/// <remarks>
/// <para>
/// A title like <c>Trio.mit.vier.Faeusten.S02E01.Unheilvoller.Besuch</c> is what is left when
/// nothing better was found - the release name, shown to everybody who opens the library. It
/// usually means the match failed, but not always: measured here, 83 of them carry provider
/// ids and are simply named badly.
/// </para>
/// <para>
/// <b>Why this is not the "no provider id" tab with more item types.</b> Measured on 44,288
/// entries: extending that check to seasons and episodes would add 2,083 rows, of which
/// 1,464 are perfectly fine - "Season 1", "Ein mörderisches Spiel". An episode or a season
/// without an id of its own is the normal case, not a finding, so the extension would bury
/// the 619 real ones. And it would still miss the 83 that have ids.
/// </para>
/// </remarks>
public static class FileTitleScan
{
    /// <summary>
    /// Lists every entry whose title looks like a file name.
    /// </summary>
    /// <param name="context">The session and progress.</param>
    /// <returns>The findings, grouped by whether the entry was identified at all.</returns>
    /// <remarks>
    /// No user context: a series merged from several release folders shows one entry per
    /// folder that way, and it is exactly the badly named folder that matters here.
    /// </remarks>
    public static IReadOnlyList<IScanRow> Run(ScanContext context)
    {
        var lang = context.Session.Lang;
        var state = context.State;

        state.Phase = lang.T("TabFileTitlePhaseFetch");

        // EnableImages=false halves it: 68.8 MB and 26 s against 38.7 MB and 15 s, measured
        // three times each. Even so this is the one check that has to look at every episode
        // in the library, which is why the tab has a button rather than running at startup.
        var items = context.Session.Client.GetJson<ItemsResponse>(
                "/Items?Recursive=true&IncludeItemTypes=Series,Season,Episode,Movie"
                + "&Fields=Path,ProviderIds&EnableImages=false&Limit=200000")
            .Items
            .Where(i => !string.IsNullOrWhiteSpace(i.Name))
            .ToList();

        state.Phase = lang.T("TabFileTitlePhaseJudge");
        state.Total = Math.Max(items.Count, 1);
        state.Done = 0;

        var rows = new List<Row>();
        foreach (var item in items)
        {
            state.Advance();

            var name = item.Name!;
            var leaf = Leaf(item.Path);
            if (!LooksLikeAFileName(name) && !IsTheLeaf(name, leaf))
            {
                continue;
            }

            var identified = item.ProviderIds is not null && item.ProviderIds.Count > 0;
            rows.Add(new Row
            {
                Series = name,
                Finding = lang.T("TabFileTitleFinding", Kind(lang, item.Type)),
                JellyfinFolder = item.Path ?? string.Empty,
                Rank = identified ? 1 : 0,
                SortKey = (item.Type ?? string.Empty) + " " + name
            });
        }

        return Finish(rows, lang);
    }

    /// <summary>
    /// Whether a title is a dotted release name rather than a title.
    /// </summary>
    /// <param name="name">The title.</param>
    /// <returns>True when it reads as a file name.</returns>
    /// <remarks>
    /// Three things together, and the third is the one that matters: dots, at least three
    /// pieces that are WORDS, and no spaces anywhere.
    /// <para>
    /// Counting dots alone does not work, and the reason is a whole family of real titles:
    /// an acronym has single letters between its dots. Measured here, "more than three dots"
    /// catches 37 of them - <c>S.W.A.T.</c> three times over, <c>C.R.E.A.M.</c>,
    /// <c>P.A.T.R.I.C.I.A.</c>, <c>Codename U.N.C.L.E.</c> - while missing 66 file-name
    /// titles that happen to have fewer dots. Requiring pieces of two characters or more
    /// excludes every one of the acronyms by construction.
    /// </para>
    /// </remarks>
    private static bool LooksLikeAFileName(string name)
    {
        if (name.Contains(' ', StringComparison.Ordinal))
        {
            return false;
        }

        var dots = name.Length - name.Replace(".", string.Empty, StringComparison.Ordinal).Length;
        if (dots < 2)
        {
            return false;
        }

        return name.Split('.').Count(piece => piece.Length >= 2) >= 3;
    }

    /// <summary>Whether the title is simply the file or folder it came from.</summary>
    /// <param name="name">The title.</param>
    /// <param name="leaf">The last part of its path.</param>
    /// <returns>True when they are the same, with or without the extension.</returns>
    /// <remarks>
    /// The dotted rule misses these: <c>S01E00 - Bonus (english)</c> has spaces and one dot
    /// and is still nothing but the file name. Measured, 66 entries only this half finds.
    /// </remarks>
    private static bool IsTheLeaf(string name, string leaf)
    {
        if (string.IsNullOrEmpty(leaf))
        {
            return false;
        }

        var dot = leaf.LastIndexOf('.');
        var bare = dot > 0 ? leaf[..dot] : leaf;
        return string.Equals(name, leaf, StringComparison.OrdinalIgnoreCase)
               || string.Equals(name, bare, StringComparison.OrdinalIgnoreCase);
    }

    private static string Leaf(string? path)
        => string.IsNullOrEmpty(path)
            ? string.Empty
            : path.TrimEnd('/', '\\').Split('/', '\\').LastOrDefault() ?? string.Empty;

    private static string Kind(Lang lang, string? type) => type switch
    {
        "Series" => lang.T("KindSeries"),
        "Movie" => lang.T("KindMovie"),
        "Season" => lang.T("KindSeason"),
        "Episode" => lang.T("KindEpisode"),
        _ => type ?? string.Empty
    };

    /// <summary>
    /// Labels the two groups and keeps an empty one visible.
    /// </summary>
    /// <param name="rows">The findings.</param>
    /// <param name="lang">The window's texts.</param>
    /// <returns>The sorted rows.</returns>
    /// <remarks>
    /// Split by whether the entry has an id at all, because the two want different repairs:
    /// without one the MATCH failed and the folder or an NFO has to say what this is; with
    /// one only the name is wrong, and a rename or a title in the NFO settles it.
    /// <para>
    /// Both groups always show, even empty, for the same reason the gone-from-disk tab does
    /// it: a group that is simply absent looks exactly like a check that was never made.
    /// </para>
    /// </remarks>
    private static List<IScanRow> Finish(List<Row> rows, Lang lang)
    {
        var lost = rows.Count(r => r.Rank == 0);
        var named = rows.Count(r => r.Rank == 1);
        var lostTitle = lang.T("TabFileTitleGroupNoId", lost);
        var namedTitle = lang.T("TabFileTitleGroupHasId", named);
        foreach (var row in rows)
        {
            row.Group = row.Rank == 0 ? lostTitle : namedTitle;
        }

        if (lost == 0) { rows.Add(Placeholder(lostTitle, 0, lang)); }
        if (named == 0) { rows.Add(Placeholder(namedTitle, 1, lang)); }

        return rows
            .OrderBy(r => r.Rank)
            .ThenBy(r => r.SortKey, StringComparer.CurrentCultureIgnoreCase)
            .Cast<IScanRow>()
            .ToList();
    }

    private static Row Placeholder(string group, int rank, Lang lang) => new()
    {
        Group = group,
        Finding = lang.T("TabFileTitleEmpty"),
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

        public Dictionary<string, string>? ProviderIds { get; set; }
    }
}
