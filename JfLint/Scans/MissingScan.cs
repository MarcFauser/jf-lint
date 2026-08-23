#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;

namespace JfLint.Scans;

/// <summary>
/// One episode a provider knows about and this library does not have.
/// </summary>
/// <param name="Group">The series heading, carrying its missing count.</param>
/// <param name="Group2">The season heading, carrying its own.</param>
/// <param name="Series">The series name.</param>
/// <param name="SeriesId">Its id, for opening the folder.</param>
/// <param name="SeasonId">The season's id.</param>
/// <param name="Season">The season number.</param>
/// <param name="Episode">The episode number, or null when even that is unknown.</param>
/// <param name="Code">SxxEyy, as shown.</param>
/// <param name="Title">The episode title the provider gives.</param>
/// <param name="Aired">When it aired, ISO, or empty.</param>
/// <param name="SeriesMissing">How many this series is missing, on every row of it.</param>
/// <param name="SeriesTotal">How many it has in total, on every row of it.</param>
/// <remarks>
/// The last two are the same on every row of a series on purpose: sorting the series groups
/// by them then keeps each series contiguous, so the tree stays intact and only the order of
/// the series changes.
/// </remarks>
public sealed record MissingRow(
    string Group,
    string? Group2,
    string Series,
    string SeriesId,
    string SeasonId,
    int Season,
    int? Episode,
    string Code,
    string Title,
    string Aired,
    int SeriesMissing,
    int SeriesTotal) : IScanRow
{
    /// <summary>Gets 0: this tab's groups have no intended order of their own.</summary>
    public int Rank => 0;

    /// <summary>Gets false: this tab has no placeholders.</summary>
    public bool IsPlaceholder => false;

    /// <summary>
    /// Gets the SEASON heading with its count left open, for redrawing under a filter.
    /// </summary>
    /// <remarks>
    /// The season level only. The series heading above it reads "3 / 24 missing", where the
    /// pair already means missing out of the episodes the series has - a second ratio in the
    /// same shape would look like the first one and mean something else. The season heading
    /// has no such pair: its number is the rows underneath it, so counting what a filter left
    /// is exactly what it already claims to say.
    /// </remarks>
    public string? Group2Format { get; init; }

    /// <summary>Gets how many rows the season group holds before any filter.</summary>
    public int Group2Total { get; init; }
}

/// <summary>
/// The episodes the library is missing - the check the tool was written for.
/// </summary>
public static class MissingScan
{
    /// <summary>
    /// Lists every aired episode a provider knows about that has no file.
    /// </summary>
    /// <param name="context">The session, progress and options.</param>
    /// <returns>One row per missing episode.</returns>
    public static IReadOnlyList<IScanRow> Run(ScanContext context)
    {
        var client = context.Session.Client;
        var lang = context.Session.Lang;
        var state = context.State;
        var user = context.Session.UserId;

        // Started FIRST and collected at the end. The totals do not depend on the episode
        // query, so running them alongside costs nothing instead of adding their second on
        // top. Failure is not fatal: the headings then show the missing count alone.
        var totals = System.Threading.Tasks.Task.Run(() => SeriesTotals(client, user));

        var items = FetchMissing(client, user, state);

        state.Phase = lang.T("PhaseFilter");

        // Specials only when asked for, and only episodes that have actually aired: despite
        // IsMissing=true Jellyfin still returns future-dated episodes and some with no date
        // at all. Neither can be obtained yet, so neither is a finding.
        var today = DateTime.Now.Date;
        var wanted = items
            .Where(i => context.Options.IncludeSpecials || i.ParentIndexNumber != 0)
            .Where(i => i.PremiereDate is not null && i.PremiereDate.Value.LocalDateTime.Date <= today)
            .ToList();

        var missBySeries = new Dictionary<string, int>(StringComparer.Ordinal);
        var missByKey = new Dictionary<string, int>(StringComparer.Ordinal);
        foreach (var i in wanted)
        {
            var name = i.SeriesName ?? string.Empty;
            missBySeries[name] = missBySeries.GetValueOrDefault(name) + 1;
            var key = name + "|" + (i.ParentIndexNumber ?? 0);
            missByKey[key] = missByKey.GetValueOrDefault(key) + 1;
        }

        state.Phase = lang.T("PhaseTotals");
        var presentBySeries = totals.GetAwaiter().GetResult();
        var totalBySeries = missBySeries.ToDictionary(
            kv => kv.Key,
            kv => presentBySeries.GetValueOrDefault(kv.Key) + kv.Value,
            StringComparer.Ordinal);

        state.Phase = lang.T("PhaseRows");
        var rows = new List<MissingRow>(wanted.Count);
        foreach (var i in wanted)
        {
            var series = i.SeriesName ?? string.Empty;
            var season = i.ParentIndexNumber ?? 0;
            var key = series + "|" + season;

            rows.Add(new MissingRow(
                Group: lang.T("GroupMissing", series, Count(missBySeries.GetValueOrDefault(series), totalBySeries.GetValueOrDefault(series))),

                // Per-season totals are deliberately not fetched: one query per season is far
                // too slow here, so the season heading shows the missing count on its own.
                Group2: lang.T("GroupSeason", season, Count(missByKey.GetValueOrDefault(key), 0)),
                Series: series,
                SeriesId: i.SeriesId ?? string.Empty,
                SeasonId: i.SeasonId ?? string.Empty,
                Season: season,
                Episode: i.IndexNumber,
                Code: string.Create(
                    CultureInfo.InvariantCulture,
                    $"S{season:D2}E{(i.IndexNumber is null ? "??" : i.IndexNumber.Value.ToString("D2", CultureInfo.InvariantCulture))}"),
                Title: i.Name ?? string.Empty,
                Aired: i.PremiereDate?.LocalDateTime.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture) ?? string.Empty,
                SeriesMissing: missBySeries.GetValueOrDefault(series),
                SeriesTotal: totalBySeries.TryGetValue(series, out var t) ? t : missBySeries.GetValueOrDefault(series))
            {
                // The season heading again with its count still open, so a search can redraw
                // it as "1/5 missing" - see GroupHeading. The series heading above is left
                // alone on purpose; the reason is on Group2Format.
                Group2Format = lang.T("GroupSeason", season, GroupHeading.CountSlot),
                Group2Total = missByKey.GetValueOrDefault(key)
            });
        }

        return rows;
    }

    /// <summary>
    /// Pages through every missing episode.
    /// </summary>
    /// <param name="client">The server.</param>
    /// <param name="userId">Whose view to query through, or empty.</param>
    /// <param name="state">Progress, which is the page count against the total.</param>
    /// <returns>The raw items.</returns>
    /// <remarks>
    /// Paged rather than fetched in one go because the total is only known after the first
    /// answer, and it is the only honest progress this scan has - everything after it is
    /// arithmetic and takes no measurable time.
    /// </remarks>
    private static List<Item> FetchMissing(JellyfinClient client, string userId, ScanState state)
    {
        var query = "/Items?Recursive=true&IncludeItemTypes=Episode&IsMissing=true"
            + "&Fields=PremiereDate,SeriesId,SeasonId&EnableImages=false"
            + "&SortBy=SeriesSortName,ParentIndexNumber,IndexNumber&SortOrder=Ascending"
            + (string.IsNullOrEmpty(userId) ? string.Empty : "&userId=" + userId);

        const int pageSize = 500;
        var items = new List<Item>();
        var total = -1;

        while (true)
        {
            var page = client.GetJson<ItemsResponse>(
                query + "&StartIndex=" + items.Count.ToString(CultureInfo.InvariantCulture)
                      + "&Limit=" + pageSize.ToString(CultureInfo.InvariantCulture));

            if (total < 0)
            {
                total = page.TotalRecordCount;
                state.Total = Math.Max(total, 1);
            }

            if (page.Items.Count == 0)
            {
                break;
            }

            items.AddRange(page.Items);
            state.Done = items.Count;

            if (items.Count >= total)
            {
                break;
            }
        }

        return items;
    }

    /// <summary>
    /// How many episodes each series actually has.
    /// </summary>
    /// <param name="client">The server.</param>
    /// <param name="userId">Whose view, or empty.</param>
    /// <returns>Episode counts by series name.</returns>
    /// <remarks>
    /// By NAME rather than by id, because that is what the headings are keyed on and because
    /// a series split across folders is several items with one name - summing them is right.
    /// A failure here is not fatal: no totals simply means the headings show the missing
    /// count alone, which is still the number that matters.
    /// </remarks>
    private static Dictionary<string, int> SeriesTotals(JellyfinClient client, string userId)
    {
        var counts = new Dictionary<string, int>(StringComparer.Ordinal);
        try
        {
            var response = client.GetJson<ItemsResponse>(
                "/Items?Recursive=true&IncludeItemTypes=Series&Fields=RecursiveItemCount&EnableImages=false"
                + (string.IsNullOrEmpty(userId) ? string.Empty : "&userId=" + userId));

            foreach (var s in response.Items)
            {
                if (string.IsNullOrEmpty(s.Name))
                {
                    continue;
                }

                counts[s.Name] = counts.GetValueOrDefault(s.Name) + (s.RecursiveItemCount ?? 0);
            }
        }
        catch (System.Net.Http.HttpRequestException ex)
        {
            if (JellyfinClient.IsAuthFailure(ex))
            {
                throw;
            }

            Log.Warn("series totals unavailable, headings will show the missing count alone: " + ex.Message);
        }

        return counts;
    }

    /// <summary>Formats "3 / 24", or just "3" when the total is unknown.</summary>
    /// <param name="missing">How many are missing.</param>
    /// <param name="total">How many there are, or 0 for unknown.</param>
    /// <returns>The text for a heading.</returns>
    private static string Count(int missing, int total) => total > 0
        ? string.Create(CultureInfo.InvariantCulture, $"{missing} / {total}")
        : missing.ToString(CultureInfo.InvariantCulture);

    private sealed class ItemsResponse
    {
        public List<Item> Items { get; set; } = [];

        public int TotalRecordCount { get; set; }
    }

    private sealed class Item
    {
        public string? Name { get; set; }

        public string? SeriesName { get; set; }

        public string? SeriesId { get; set; }

        public string? SeasonId { get; set; }

        public int? IndexNumber { get; set; }

        public int? ParentIndexNumber { get; set; }

        public DateTimeOffset? PremiereDate { get; set; }

        public int? RecursiveItemCount { get; set; }
    }
}
