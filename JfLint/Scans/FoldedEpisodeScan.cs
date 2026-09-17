#nullable enable

using System;
using System.Collections.Generic;
using System.Linq;

namespace JfLint.Scans;

/// <summary>
/// Files Jellyfin folded onto an episode they are not - and that cannot be played on their own.
/// </summary>
/// <remarks>
/// <para>
/// Jellyfin 12 stacks several files onto one episode by itself, and it does not only do that to
/// two versions of one episode. Where a release numbers its files in a form the parser cannot
/// read - <c>…-201</c>, <c>…-202</c> - it can fold an entire season onto its first episode.
/// Those episodes are then <b>unreachable</b>: they have no item, no title, no position, and no
/// way to start them.
/// </para>
/// <para>
/// <b>Deliberately NOT a general "folded" tab.</b> Measured 2026-09-17 over all 22 stacked items
/// on the reference library: 80 files behind them, of which <b>42 are already reported by the
/// duplicates tab</b> - as a set, checked path by path, not as an equal count. Those 42 are two
/// versions of one episode: a repack beside its original, an <c>alternate.cut</c>, an
/// <c>E00a</c>/<c>E00b</c> pair of parts. Reporting them here again would make this tab
/// half redundant on the day it was born.
/// </para>
/// <para>
/// What is left is the half no tab shows: <b>38 files, and every one of them a different episode
/// than the item it hangs on</b>. The split is <see cref="StackedSources"/>'s, so the two tabs
/// cannot drift apart about the same file.
/// </para>
/// <para>
/// <b>Where the damage shows up today</b> is the missing-episode tab, with the wrong cause:
/// 9-1-1 is listed there with 28 missing, and 26 of those are on the disk. Whoever reads that
/// concludes "download them", when the fix is a rename.
/// </para>
/// <para>
/// No "checked &amp; OK" list, and that is a decision rather than an omission. The finding says
/// these episodes cannot be played individually, which is broken by definition - unlike
/// "no better release is coming" or "the catalogue counts differently on purpose", where the
/// judgement is the point. Today the tab holds exactly one series, and <b>one series is not a
/// class</b>: should a case turn up that is genuinely meant to stay, the list is one entry in
/// the tab registry, not a rebuild.
/// </para>
/// </remarks>
public static class FoldedEpisodeScan
{
    /// <summary>
    /// Lists every file that sits on an episode its own name does not claim.
    /// </summary>
    /// <param name="context">The session, progress and options.</param>
    /// <returns>One row per hidden file, grouped by series.</returns>
    public static IReadOnlyList<IScanRow> Run(ScanContext context)
    {
        var client = context.Session.Client;
        var lang = context.Session.Lang;
        var state = context.State;
        state.Total = -1;
        state.Phase = lang.T("TabFoldedPhase");

        // MediaSourceCount is ABSENT when it is 1 - the server omits null-ish fields - so the
        // property is int? and "> 1" is asked of a value that may not be there. An int would
        // read 0, the test would still be false, and it would stop being right the day the
        // server starts sending the field.
        var items = client.GetJson<ItemsResponse>(
            "/Items?Recursive=true&IncludeItemTypes=Episode"
            + "&Fields=Path,SeriesName,MediaSourceCount&EnableImages=false&EnableUserData=false"
            + "&Limit=200000").Items;

        state.Total = Math.Max(items.Count, 1);
        state.Done = state.Total;

        var stacks = StackedSources.Fetch(client, items.Where(e => e.MediaSourceCount > 1).Select(e => e.Id ?? string.Empty));
        var rows = new List<Row>();

        foreach (var stack in stacks.Values.OrderBy(s => s.SeriesName, StringComparer.CurrentCultureIgnoreCase)
                     .ThenBy(s => s.Season).ThenBy(s => s.Episode))
        {
            foreach (var file in stack.Foreign.OrderBy(f => f.Path, StringComparer.CurrentCultureIgnoreCase))
            {
                var says = StackedSources.NumberInName(file.Path);
                rows.Add(new Row
                {
                    Series = stack.SeriesName ?? string.Empty,
                    ItemId = stack.Id,
                    Finding = lang.T(
                        says.HasValue ? "TabFoldedFindingOther" : "TabFoldedFindingNone",
                        Code(stack.Season, stack.Episode),
                        says.HasValue ? Code(says.Value.Season, says.Value.Episode) : string.Empty),
                    JellyfinFolder = file.Path,
                    SortKey = SortKey(stack.Season, stack.Episode) + "|" + file.Path
                });
            }
        }

        return Finish(rows, lang);
    }

    /// <summary>
    /// Adds the group headings, and a placeholder when nothing was found.
    /// </summary>
    /// <param name="rows">The findings.</param>
    /// <param name="lang">The window's texts.</param>
    /// <returns>The rows the window binds to.</returns>
    /// <remarks>
    /// Counted per SERIES rather than per stack: "9-1-1 Notruf L.A. (38)" is the number that
    /// means something - how many episodes are out of reach - while the three stacks behind it
    /// are an implementation detail of how Jellyfin folded them.
    /// </remarks>
    private static List<IScanRow> Finish(List<Row> rows, Lang lang)
    {
        if (rows.Count == 0)
        {
            return
            [
                new Row
                {
                    // Its own key rather than the group format with an empty name: "— (0)"
                    // is what that produces, and an empty group has to read as an answer.
                    Group = lang.T("TabFoldedEmptyGroup"),
                    Finding = lang.T("TabFoldedEmpty"),
                    IsPlaceholder = true
                }
            ];
        }

        var perSeries = rows
            .GroupBy(r => r.Series, StringComparer.Ordinal)
            .ToDictionary(g => g.Key, g => g.Count(), StringComparer.Ordinal);

        foreach (var row in rows)
        {
            row.Group = lang.T("TabFoldedGroup", row.Series, perSeries[row.Series]);
            row.GroupFormat = lang.T("TabFoldedGroup", row.Series, GroupHeading.CountSlot);
            row.GroupTotal = perSeries[row.Series];
        }

        return rows
            .OrderByDescending(r => perSeries[r.Series])
            .ThenBy(r => r.Series, StringComparer.CurrentCultureIgnoreCase)
            .ThenBy(r => r.SortKey, StringComparer.Ordinal)
            .Cast<IScanRow>()
            .ToList();
    }

    private static string Code(int? season, int? episode)
        => "S" + Two(season) + "E" + Two(episode);

    private static string Two(int? value)
        => value.HasValue
            ? value.Value.ToString("d2", System.Globalization.CultureInfo.InvariantCulture)
            : "??";

    private static string SortKey(int? season, int? episode)
        => ((season ?? 0) * 1000 + (episode ?? 0)).ToString("D6", System.Globalization.CultureInfo.InvariantCulture);

    private sealed class ItemsResponse
    {
        public List<EpisodeItem> Items { get; set; } = [];
    }

    private sealed class EpisodeItem
    {
        public string? Id { get; set; }

        public int? MediaSourceCount { get; set; }
    }
}
