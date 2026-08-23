#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;

namespace JfLint.Scans;

/// <summary>
/// An episode file the library has, sitting under no season at all.
/// </summary>
/// <param name="Group">The series heading, carrying how many it has.</param>
/// <param name="Series">The series name.</param>
/// <param name="SeriesId">Its id.</param>
/// <param name="EpisodeLabel">Exx, or a dash when even that is unknown.</param>
/// <param name="EpisodeNo">The number, or int.MaxValue so the unnumbered sort last.</param>
/// <param name="Title">What Jellyfin calls the episode.</param>
/// <param name="File">The file name alone.</param>
/// <param name="Path">The full path as Jellyfin stores it.</param>
/// <param name="SeriesCount">How many this series has, on every row of it.</param>
public sealed record UnknownRow(
    string Group,
    string Series,
    string SeriesId,
    string EpisodeLabel,
    int EpisodeNo,
    string Title,
    string File,
    string Path,
    int SeriesCount) : IScanRow
{
    /// <summary>Gets 0: this tab's groups have no intended order of their own.</summary>
    public int Rank => 0;

    /// <summary>Gets null: this tab groups once.</summary>
    public string? Group2 => null;

    /// <summary>Gets false: this tab has no placeholders.</summary>
    public bool IsPlaceholder => false;

    /// <summary>Gets the heading with its count left open, for redrawing under a filter.</summary>
    public string? GroupFormat { get; init; }

    /// <summary>Gets how many rows the group holds before any filter.</summary>
    public int GroupTotal => SeriesCount;
}

/// <summary>
/// Episodes Jellyfin could not put in a season.
/// </summary>
/// <remarks>
/// They are on disk and they play, but they hang off the series directly, so they are absent
/// from every season view and from anything that counts per season. Usually a file whose name
/// carries no SxxEyy at all.
/// </remarks>
public static class UnknownSeasonScan
{
    private const string Kind = "EpisodesWithoutSeason";

    /// <summary>
    /// Lists every episode with no season number.
    /// </summary>
    /// <param name="context">The session, progress and options.</param>
    /// <returns>One row per episode.</returns>
    public static IReadOnlyList<IScanRow> Run(ScanContext context)
    {
        var client = context.Session.Client;
        var state = context.State;

        var fallbacks = new List<ScanFallback>();
        var found = PluginRoute.Fetch<Episode>(client, Kind, context.Options.FirstStage, fallbacks);
        state.Fallbacks = fallbacks;

        if (found is null)
        {
            found = OverHttp(client, context.Session.UserId, state);
        }
        else
        {
            // At 28 ms the progress bar is only flicker; one number keeps the header sane.
            state.Total = Math.Max(found.Count, 1);
            state.Done = state.Total;
        }

        var countBySeries = new Dictionary<string, int>(StringComparer.Ordinal);
        foreach (var e in found)
        {
            var name = e.SeriesName ?? string.Empty;
            countBySeries[name] = countBySeries.GetValueOrDefault(name) + 1;
        }

        return found.Select(e =>
        {
            var name = e.SeriesName ?? string.Empty;
            var count = countBySeries.GetValueOrDefault(name);
            return new UnknownRow(
                Group: context.Session.Lang.T("GroupFiles", name, count),
                Series: name,
                SeriesId: e.SeriesId ?? string.Empty,
                EpisodeLabel: e.IndexNumber is null
                    ? "—"
                    : "E" + e.IndexNumber.Value.ToString("D2", CultureInfo.InvariantCulture),
                EpisodeNo: e.IndexNumber ?? int.MaxValue,
                Title: e.Name ?? string.Empty,
                File: string.IsNullOrEmpty(e.Path) ? string.Empty : System.IO.Path.GetFileName(e.Path),
                Path: e.Path ?? string.Empty,
                SeriesCount: count)
            {
                // The same heading with the count still open, so a search can redraw it as
                // "1/6 files" - see GroupHeading.
                GroupFormat = context.Session.Lang.T("GroupFiles", name, GroupHeading.CountSlot)
            };
        }).ToList();
    }

    /// <summary>
    /// The same answer without the plugin, and the slowest thing this tool does over HTTP.
    /// </summary>
    /// <param name="client">The server.</param>
    /// <param name="userId">Whose view, or empty.</param>
    /// <param name="state">Progress.</param>
    /// <returns>The episodes with no season.</returns>
    /// <remarks>
    /// What this looks for - an episode with NO ParentIndexNumber - cannot be asked for
    /// server-side, so every episode has to come across. Measured against 25,440 of them: 26
    /// requests at 1000 took 46.9 s, 6 at 5000 took 38.0 s, 2 at 20000 took 35.0 s. So about
    /// 12 s of it is round trips and 35 s is the server building the items, and only the
    /// first part is ours to save. 5000 takes most of that saving while still moving the
    /// percentage five times; 20000 would buy 3 s more and leave the tab at 0 % for half a
    /// minute.
    /// </remarks>
    private static List<Episode> OverHttp(JellyfinClient client, string userId, ScanState state)
    {
        var query = "/Items?Recursive=true&IncludeItemTypes=Episode&IsMissing=false"
            + "&Fields=ParentIndexNumber,IndexNumber,Path,SeriesId,SeriesName&EnableImages=false"
            + (string.IsNullOrEmpty(userId) ? string.Empty : "&userId=" + userId);

        const int pageSize = 5000;
        var items = new List<Episode>();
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

        return items.Where(e => e.ParentIndexNumber is null).ToList();
    }

    private sealed class ItemsResponse
    {
        public List<Episode> Items { get; set; } = [];

        public int TotalRecordCount { get; set; }
    }

    private sealed class Episode
    {
        public string? Name { get; set; }

        public string? Path { get; set; }

        public string? SeriesId { get; set; }

        public string? SeriesName { get; set; }

        public int? IndexNumber { get; set; }

        public int? ParentIndexNumber { get; set; }
    }
}
