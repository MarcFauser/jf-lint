#nullable enable

using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.RegularExpressions;

namespace JfLint.Scans;

/// <summary>
/// Series folders whose name puts the season BEFORE the year: <c>Show.S01.2016…</c>.
/// </summary>
/// <remarks>
/// <para>
/// Jellyfin cuts the series name at the year, so everything in front of it becomes the name:
/// <c>Lucifer.S01.2016.German…</c> is looked up as "Lucifer S01", and under that name no
/// provider finds anything. The same folder written <c>Lucifer.2016.S01…</c> is identified.
/// The year tab never sees these: it needs the provider's year to compare with, and an entry
/// that was not identified has none.
/// </para>
/// <para>
/// Measured on 2026-09-23: 6 of 1,685 series folders have this form, and only one of them
/// (Lucifer S01) is unidentified because of it - the other five were identified all the same.
/// So the two groups want different things: the upper one is broken, the lower one is only
/// the form. Both are repaired the same way, by moving the year in front of the season.
/// </para>
/// <para>
/// Series only, one entry per release folder (no user context). A film folder carries no
/// season, and a season folder's name is read for its number, not for the series name.
/// </para>
/// </remarks>
public static class SeasonYearScan
{
    /// <summary>
    /// A season marker directly followed by a year, separated by dots, hyphens, underscores or
    /// spaces.
    /// </summary>
    /// <remarks>
    /// The guards say what may not stand next to the pair: a letter or digit in front of the
    /// <c>S</c> (so <c>AS01</c> is not a season) and behind the year (so <c>2016p</c> and
    /// <c>20160</c> are not years). The year range is the one the year tab uses.
    /// </remarks>
    internal static readonly Regex SeasonThenYear = new(
        @"(?<![\p{L}\p{N}])(?<season>S\d{1,2}(?:E\d{1,3})?)(?<sep>[.\-_ ]+)(?<year>19[0-9]{2}|20[0-4][0-9])(?![\p{L}\p{N}])",
        RegexOptions.IgnoreCase | RegexOptions.CultureInvariant | RegexOptions.Compiled);

    /// <summary>
    /// Lists every series folder with the season before the year.
    /// </summary>
    /// <param name="context">The session and progress.</param>
    /// <returns>The findings, unidentified entries first.</returns>
    public static IReadOnlyList<IScanRow> Run(ScanContext context)
    {
        var lang = context.Session.Lang;

        // No user context: a series merged from several release folders then shows one entry
        // per folder, and it is exactly the badly named folder that matters here.
        var items = context.Session.Client.GetJson<ItemsResponse>(
                "/Items?Recursive=true&IncludeItemTypes=Series&Fields=Path,ProviderIds"
                + "&EnableImages=false&Limit=100000" + JellyfinClient.NoBoxSetCollapse)
            .Items;

        context.State.Total = Math.Max(items.Count, 1);
        context.State.Done = 0;

        var entries = new List<Entry>();
        foreach (var item in items)
        {
            context.State.Advance();
            if (string.IsNullOrEmpty(item.Path)) { continue; }

            // The same notion of "identified" the no-provider-id and file-title tabs use.
            var identified = item.ProviderIds is not null
                             && item.ProviderIds.Keys.Any(NoProviderIdScan.RealIds.Contains);
            entries.Add(new Entry(item.Id ?? string.Empty, item.Name ?? string.Empty, item.Path, identified));
        }

        return BuildRows(entries, lang);
    }

    /// <summary>
    /// The folder name with the year moved in front of the season, or null when the name does
    /// not have the form.
    /// </summary>
    /// <param name="folder">The release folder's name.</param>
    /// <returns>The repaired name, keeping the separator the name already uses.</returns>
    internal static string? Suggest(string folder)
    {
        var m = SeasonThenYear.Match(folder);
        if (!m.Success) { return null; }

        return folder[..m.Index]
               + m.Groups["year"].Value + m.Groups["sep"].Value + m.Groups["season"].Value
               + folder[(m.Index + m.Length)..];
    }

    /// <summary>Turns the series entries into rows.</summary>
    /// <param name="entries">One entry per release folder.</param>
    /// <param name="lang">The window's texts.</param>
    /// <returns>The sorted rows, with a placeholder for an empty group.</returns>
    /// <remarks>Separate from <see cref="Run"/> so the acceptance check can feed it invented folders.</remarks>
    internal static List<IScanRow> BuildRows(List<Entry> entries, Lang lang)
    {
        var rows = new List<Row>();
        foreach (var e in entries)
        {
            var folder = Leaf(e.Path);
            var m = SeasonThenYear.Match(folder);
            if (!m.Success) { continue; }

            rows.Add(new Row
            {
                ItemId = e.Id,
                Series = string.IsNullOrEmpty(e.Name) ? folder : e.Name,
                Finding = lang.T(
                    "TabSeasonYearFinding",
                    m.Groups["season"].Value,
                    m.Groups["year"].Value,
                    Suggest(folder) ?? folder),
                JellyfinFolder = e.Path,
                Rank = e.Identified ? 1 : 0,
                SortKey = folder
            });
        }

        var titles = new[]
        {
            lang.T("TabSeasonYearGroupNoId", rows.Count(r => r.Rank == 0)),
            lang.T("TabSeasonYearGroupHasId", rows.Count(r => r.Rank == 1))
        };
        var formats = new[]
        {
            lang.T("TabSeasonYearGroupNoId", GroupHeading.CountSlot),
            lang.T("TabSeasonYearGroupHasId", GroupHeading.CountSlot)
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
            .ThenBy(r => r.SortKey, StringComparer.OrdinalIgnoreCase)
            .Cast<IScanRow>()
            .ToList();
    }

    private static string Leaf(string path)
    {
        var trimmed = path.TrimEnd('/', '\\');
        return trimmed[(trimmed.LastIndexOfAny(['/', '\\']) + 1)..];
    }

    private static Row Placeholder(string group, int rank, Lang lang) => new()
    {
        Group = group,
        Finding = lang.T("TabSeasonYearEmpty"),
        Rank = rank,
        IsPlaceholder = true
    };

    /// <summary>One release folder, as the scan needs it.</summary>
    /// <param name="Id">The series item's id.</param>
    /// <param name="Name">What Jellyfin calls it.</param>
    /// <param name="Path">The release folder.</param>
    /// <param name="Identified">Whether it carries an identifying provider id.</param>
    internal sealed record Entry(string Id, string Name, string Path, bool Identified);

    private sealed class ItemsResponse
    {
        public List<Item> Items { get; set; } = [];
    }

    private sealed class Item
    {
        public string? Id { get; set; }

        public string? Name { get; set; }

        public string? Path { get; set; }

        public Dictionary<string, string>? ProviderIds { get; set; }
    }
}
