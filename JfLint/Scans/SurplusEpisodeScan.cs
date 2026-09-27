#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;

namespace JfLint.Scans;

/// <summary>
/// Episodes that lie on the disk above everything the catalogue knows for their season.
/// </summary>
/// <remarks>
/// <para>
/// A release and a catalogue do not always count the same way. Where the release splits a
/// season into more parts than the provider carries, the surplus files still find a slot -
/// Jellyfin reads <c>SxxExx</c> off the name and creates the entry - but no provider has
/// anything to attach to it: no title, no overview, no image, no id. The entry exists, plays,
/// and is nameless.
/// </para>
/// <para>
/// <b>This is deliberately a list of DECISIONS, not of defects.</b> The user's words on
/// 2026-09-03, after this check had been dismissed as noise: <i>"für mich ist das schon ein
/// Fehler, ich muss mich ja nach Jellyfin richten, und wenn das Release es falsch aufgeteilt
/// hat, dann will ich das prüfen und entscheiden."</i> Whether a differently-split season is a
/// fault is not the tool's call - it is his, and he cannot make it for rows he never sees.
/// </para>
/// <para>
/// <b>The two groups are ranked by EVIDENCE, and the second group exists because the ceiling
/// this check measures against is not perfectly reliable.</b> Measured on 2026-09-03: 190 rows,
/// of which <b>71 have nothing attached at all</b> - no id and no overview - and 119 carry a
/// description. A described entry is one the catalogue almost certainly does cover; what it
/// lost is its id, and with it the ceiling rose no further. <i>Hoff the Record</i> S02 is the
/// case that showed this: E02 and E03 carry only a defunct TvRage id, E04 to E06 carry none at
/// all, and every one of them has a real German title and about 380 characters of overview.
/// Reporting those as surplus would be wrong; hiding them would be a claim this check cannot
/// support. So they are shown, second, and labelled for what they are.
/// </para>
/// <para>
/// The strong group is 71 rows over 15 series and <b>not one of them is in season 0</b>. The
/// rows run in unbroken blocks that start mid-season - Danger Mouse S01E12 to E52, Pippi
/// Langstrumpf S01E14 to E21, Der sechs Millionen Dollar Mann S01E14 to E17 - which is the
/// signature of a catalogue holding fewer episodes than the release, rather than of a handful
/// of stray files.
/// </para>
/// <para>
/// <b>An id is any provider id, not one of the three big ones, and that too was measured.</b>
/// A first version asked only for TVDB, IMDb and TMDB and reported two more rows than this
/// one - the two <i>Hoff the Record</i> episodes whose only id is TvRage. TvRage has been dead
/// since 2018 and the reflex is to discount it; the episodes it names have full titles and
/// overviews, so something did vouch for them. 9,456 episodes on this library carry a TvRage
/// id.
/// </para>
/// <para>
/// <b>The key is the SERIES id and the season NUMBER, never <c>SeasonId</c>, and that is
/// measured rather than preferred.</b> The first version of this rule keyed on
/// <c>SeasonId</c> and silently dropped every row whose episode did not carry one - 299 of
/// 30,858 episodes on this library, among them the whole four-series set that had been
/// created minutes earlier. It therefore missed <i>Sieben Kontinente - Ein Planet S01E08</i>,
/// the single case the rule had been written for, while confidently reporting 191 others.
/// <c>SeriesId</c> is absent on none of the 30,858. A rule that needs a field must be built on
/// the field that is always there, not on the one that reads more precise.
/// </para>
/// <para>
/// That failure was caught by a positive control and by nothing else, which is why both
/// controls are part of the acceptance probe rather than a note here: <i>Sieben Kontinente
/// S01E08</i> must appear, and <i>Doctor Who</i> - 573 episodes, healthy - must contribute
/// nothing.
/// </para>
/// <para>
/// <b>Season 0 is not a group of its own, and that is a correction.</b> The first draft split
/// the tab into real seasons and S00, on the assumption that S00 is where the deliberate
/// arrangements live. It is - the Star Trek Voyager bonus material, 83 rows, numbered into S00
/// by this tool's own earlier work - but the split was the wrong axis: every one of those rows
/// carries a description, so the evidence grouping puts them in the weak group by itself, and
/// the strong group came out with zero S00 rows without being told to. A grouping that falls
/// out of the data beats one that encodes what the author expected to find.
/// </para>
/// <para>
/// The OK list is still what stops them coming back, and it is per EPISODE rather than per
/// series: Voyager's 83 are 83 separate judgements, and rolling them into one would hide an
/// 84th arriving later.
/// </para>
/// </remarks>
public static class SurplusEpisodeScan
{
    /// <summary>
    /// Lists every episode numbered above what the catalogue holds for its season.
    /// </summary>
    /// <param name="context">The session and progress.</param>
    /// <returns>One row per episode, grouped by series.</returns>
    public static IReadOnlyList<IScanRow> Run(ScanContext context)
    {
        var lang = context.Session.Lang;
        var state = context.State;

        // One flat query over every episode, real and virtual alike. The virtual ones are the
        // point: they are what the provider says the season contains, so they carry the ceiling
        // this check measures against. Nothing here is asked per item.
        //
        // NO userId, and that is worth 22 seconds - more than half the scan. Measured on
        // 2026-09-03, three runs each, 30,858 episodes:
        //
        //     without userId                     16.6 s        with userId    39.8 s
        //     userId + EnableTotalRecordCount    39.7 s        no help
        //     userId + EnableUserData=false      43.9 s        WORSE
        //
        // So it is the user scoping itself, not the UserData fields hanging off it, and there
        // is no flag that buys it back. The rows are identical either way - same 30,858, same
        // 4,802 virtual, the same 190 findings, compared element by element and not merely
        // counted.
        //
        // The price is named rather than hidden: a query without a user is answered from
        // Folder.QueryRecursive's in-memory tree, so a deleted item can still come back in one.
        // That is real - 22 deleted films did exactly that on this server the same day. It
        // costs a false row, never a missed one, the tab's OK list can hold it, and "Clear
        // cached folders" is the cure. episodemovie already queries this way for the same
        // reason.
        var items = context.Session.Client.GetJson<ItemsResponse>(
                "/Items?Recursive=true&IncludeItemTypes=Episode"
                + "&Fields=Path,ProviderIds,SeriesId,Overview&EnableImages=false&Limit=200000")
            .Items;

        state.Total = Math.Max(items.Count, 1);
        state.Done = 0;

        var ceiling = Ceilings(items);
        var rows = new List<Row>();

        foreach (var item in items)
        {
            state.Advance();

            if (!IsSurplus(item, ceiling))
            {
                continue;
            }

            var season = item.ParentIndexNumber ?? 0;
            var code = Code(season, item.IndexNumber ?? 0);
            var series = item.SeriesName ?? string.Empty;

            rows.Add(new Row
            {
                // The episode itself, so the row opens where the decision is made. NOT a
                // deletion candidate: the file is real and plays, and what is in question is
                // how the catalogue counts, not whether the file belongs here.
                ItemId = item.Id ?? string.Empty,
                Series = series,
                Finding = lang.T("TabSurplusFinding", code, Ceiling(item, ceiling)),
                JellyfinFolder = item.Path ?? string.Empty,

                // Evidence, not season: an entry with a description is one the catalogue very
                // likely does cover, so it is the weaker finding of the two. See the class
                // remarks - the S00 split this replaced was the author's expectation rather
                // than the data's shape.
                Rank = string.IsNullOrEmpty(item.Overview) ? 0 : 1,
                SortKey = code,

                // Stable across a rebuilt entry, which the item id is not: a series that is
                // deleted and re-read keeps its provider-derived series id, and the season and
                // episode numbers come off the file name. The series NAME is the fallback for
                // the case the series id itself moves - a corrected provider id does that.
                DecisionKey = (item.SeriesId ?? string.Empty) + "|" + code,
                FallbackKey = string.IsNullOrEmpty(series) ? string.Empty : series + " " + code
            });
        }

        return Finish(rows, lang);
    }

    /// <summary>
    /// The highest episode number the catalogue holds, per series and season.
    /// </summary>
    /// <param name="items">Every episode, real and virtual.</param>
    /// <returns>The ceiling by season key.</returns>
    /// <remarks>
    /// Two kinds of entry count as "the catalogue said so": one carrying a provider id, and a
    /// VIRTUAL one, which exists only because a provider listed an episode no file covers.
    /// Both are the provider speaking. An entry with a file and no id is exactly what this
    /// check is looking for and must never raise the ceiling it is measured against.
    /// </remarks>
    private static Dictionary<string, int> Ceilings(List<Item> items)
    {
        var ceiling = new Dictionary<string, int>(StringComparer.Ordinal);

        foreach (var item in items)
        {
            var key = SeasonKey(item);
            if (key is null || item.IndexNumber is not int number)
            {
                continue;
            }

            var virtualEntry = string.IsNullOrEmpty(item.Path);
            if (!virtualEntry && !HasProviderId(item))
            {
                continue;
            }

            if (!ceiling.TryGetValue(key, out var known) || known < number)
            {
                ceiling[key] = number;
            }
        }

        return ceiling;
    }

    /// <summary>Whether one episode is above its season's ceiling.</summary>
    /// <param name="item">The episode.</param>
    /// <param name="ceiling">What the catalogue holds, by season key.</param>
    /// <returns>True when the file exists, has no id of its own, and is numbered higher.</returns>
    /// <remarks>
    /// A season with NO ceiling at all is skipped rather than reported. There the provider said
    /// nothing about the season, so "above what it said" has no meaning - and a season where
    /// every episode lacks an id is a mis-identified series, which is the no-provider-id tab's
    /// finding and not this one's.
    /// </remarks>
    private static bool IsSurplus(Item item, Dictionary<string, int> ceiling)
    {
        if (string.IsNullOrEmpty(item.Path) || HasProviderId(item) || item.IndexNumber is not int number)
        {
            return false;
        }

        var key = SeasonKey(item);
        return key is not null && ceiling.TryGetValue(key, out var known) && number > known;
    }

    /// <summary>The ceiling for an episode's season, as text for the finding.</summary>
    /// <param name="item">The episode.</param>
    /// <param name="ceiling">What the catalogue holds, by season key.</param>
    /// <returns>The highest number the catalogue knows.</returns>
    private static string Ceiling(Item item, Dictionary<string, int> ceiling)
    {
        var key = SeasonKey(item);
        return key is not null && ceiling.TryGetValue(key, out var known)
            ? known.ToString(CultureInfo.InvariantCulture)
            : "0";
    }

    /// <summary>
    /// What identifies one season for this check.
    /// </summary>
    /// <param name="item">The episode.</param>
    /// <returns>The key, or null when the episode cannot be placed.</returns>
    /// <remarks>
    /// The series id and the season NUMBER, deliberately not <c>SeasonId</c> - see the remarks
    /// on the class. Do not "simplify" this back: the field that reads more precise is the one
    /// that is sometimes absent, and its absence removes rows silently instead of failing.
    /// </remarks>
    private static string? SeasonKey(Item item) => SeasonKeyOf(item.SeriesId, item.ParentIndexNumber);

    /// <summary>
    /// The season key from its two parts.
    /// </summary>
    /// <param name="seriesId">The series id, which every episode on this server carries.</param>
    /// <param name="season">The season number, read off the file name.</param>
    /// <returns>The key, or null when either part is missing.</returns>
    /// <remarks>
    /// Split out and made visible so the acceptance probe can hold the keying itself to
    /// account without a library to run against. That is not symmetry for its own sake: the
    /// bug this rule shipped with on its first day was a key built from <c>SeasonId</c>, and no
    /// test of the surplus PREDICATE could have seen it - the predicate was right and never got
    /// the rows. A rule can be correct and still be fed nothing.
    /// </remarks>
    internal static string? SeasonKeyOf(string? seriesId, int? season)
        => string.IsNullOrEmpty(seriesId) || season is not int number
            ? null
            : seriesId + "|" + number.ToString(CultureInfo.InvariantCulture);

    /// <summary>Whether any of the three providers named this entry.</summary>
    /// <param name="item">The episode.</param>
    /// <returns>True when it carries a TVDB, IMDb or TMDB id.</returns>
    private static bool HasProviderId(Item item)
    {
        var ids = item.ProviderIds;
        if (ids is null)
        {
            return false;
        }

        return ids.Count > 0 && ids.Any(p => !string.IsNullOrEmpty(p.Value));
    }

    /// <summary>An episode code in the usual shape.</summary>
    /// <param name="season">The season number.</param>
    /// <param name="episode">The episode number.</param>
    /// <returns><c>SxxEyy</c>, invariantly formatted because it becomes a stored key.</returns>
    private static string Code(int season, int episode)
        => string.Create(CultureInfo.InvariantCulture, $"S{season:00}E{episode:00}");

    /// <summary>Groups and orders the rows, and says so when there is nothing to show.</summary>
    /// <param name="rows">What was found.</param>
    /// <param name="lang">The window's texts.</param>
    /// <returns>The rows to show.</returns>
    private static List<Row> Finish(List<Row> rows, Lang lang)
    {
        foreach (var group in rows.GroupBy(r => new { r.Rank, r.Series }))
        {
            var heading = group.Key.Rank == 0 ? "TabSurplusGroupBare" : "TabSurplusGroupDescribed";
            var total = group.Count();
            foreach (var row in group)
            {
                row.Group = lang.T(heading, row.Series, total.ToString(CultureInfo.InvariantCulture));
                row.GroupFormat = lang.T(heading, row.Series, GroupHeading.CountSlot);
                row.GroupTotal = total;
            }
        }

        var ordered = rows
            .OrderBy(r => r.Rank)
            .ThenByDescending(r => r.GroupTotal)
            .ThenBy(r => r.Series, StringComparer.CurrentCultureIgnoreCase)
            .ThenBy(r => r.SortKey, StringComparer.Ordinal)
            .ToList();

        if (ordered.Count == 0)
        {
            ordered.Add(EmptyRow(lang));
        }

        return ordered;
    }

    /// <summary>The line this tab shows when there is nothing to look at.</summary>
    /// <param name="lang">The window's texts.</param>
    /// <returns>A placeholder row under the tab's own heading.</returns>
    /// <remarks>
    /// Also handed to the window through the tab table: when every finding has been filed as
    /// counted differently on purpose, the scan DID find rows and so never emits this line, and
    /// the upper grid was left bare - seen 2026-09-27 with all 83 Voyager specials filed.
    /// </remarks>
    internal static Row EmptyRow(Lang lang) => new()
    {
        Group = lang.T("TabSurplusGroupEmpty"),
        Finding = lang.T("TabSurplusEmpty"),
        IsPlaceholder = true
    };

    /// <summary>
    /// Whether an episode counts as surplus, for the acceptance vectors.
    /// </summary>
    /// <param name="hasFile">Whether a file backs the entry.</param>
    /// <param name="hasProviderId">Whether a provider named it.</param>
    /// <param name="number">Its episode number.</param>
    /// <param name="catalogueCeiling">The highest number the catalogue holds, or null.</param>
    /// <returns>True when this row belongs in the tab.</returns>
    /// <remarks>
    /// Exposed so the probe can put the rule to cases this library does not happen to contain -
    /// a season with no ceiling at all, an episode exactly ON the ceiling. A library where a
    /// form does not occur cannot tell a correct rule from a broken one.
    /// </remarks>
    internal static bool IsSurplus(bool hasFile, bool hasProviderId, int number, int? catalogueCeiling)
        => hasFile && !hasProviderId && catalogueCeiling is int known && number > known;

    private sealed class ItemsResponse
    {
        public List<Item> Items { get; set; } = [];
    }

    private sealed class Item
    {
        public string? Id { get; set; }

        public string? Path { get; set; }

        public string? SeriesId { get; set; }

        public string? SeriesName { get; set; }

        public string? Overview { get; set; }

        public int? IndexNumber { get; set; }

        public int? ParentIndexNumber { get; set; }

        public Dictionary<string, string>? ProviderIds { get; set; }
    }
}
