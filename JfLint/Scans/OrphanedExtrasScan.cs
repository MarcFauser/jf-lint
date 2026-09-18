#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;

namespace JfLint.Scans;

/// <summary>
/// An extra that belongs to nothing.
/// </summary>
/// <param name="Group">The release-folder heading, carrying how many it holds.</param>
/// <param name="Series">The release folder.</param>
/// <param name="ExtraType">Trailer, BehindTheScenes, DeletedScene and so on.</param>
/// <param name="Title">What Jellyfin calls it.</param>
/// <param name="File">The file name alone.</param>
/// <param name="Path">The full path as Jellyfin stores it.</param>
/// <param name="SeriesCount">How many that folder holds, on every row of it.</param>
public sealed record ExtraRow(
    string Group,
    string Series,
    string ExtraType,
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
/// Extra and special-feature videos that never got attached to anything.
/// </summary>
/// <remarks>
/// The library returns each of them twice, so they are de-duplicated by path. Only real
/// extras count: the ExtraType has to be set - an empty one is a plain standalone video, a
/// home video in a "homevideos" library say, not an orphaned extra - and theme videos are
/// excluded because they are attached by convention rather than by a link.
/// </remarks>
public static class OrphanedExtrasScan
{
    /// <summary>
    /// Lists the extras with no owner.
    /// </summary>
    /// <param name="context">The session, progress and options.</param>
    /// <returns>One row per loose extra.</returns>
    public static IReadOnlyList<IScanRow> Run(ScanContext context)
    {
        var client = context.Session.Client;
        var lang = context.Session.Lang;
        var userId = context.Session.UserId;

        var videos = FetchVideos(client, userId, context.State);

        var candidates = videos
            .Where(v => string.IsNullOrEmpty(v.SeriesId)
                        && !string.IsNullOrEmpty(v.ExtraType)
                        && !string.Equals(v.ExtraType, "ThemeVideo", StringComparison.Ordinal))
            .GroupBy(v => v.Path ?? string.Empty, StringComparer.Ordinal)
            .Select(g => g.First())
            .ToList();

        var extras = candidates.Count == 0 ? candidates : DropAttached(client, userId, candidates);

        var countByFolder = new Dictionary<string, int>(StringComparer.Ordinal);
        foreach (var x in extras)
        {
            var folder = FolderOf(x.Path);
            countByFolder[folder] = countByFolder.GetValueOrDefault(folder) + 1;
        }

        return extras
            .Select(x =>
            {
                var folder = FolderOf(x.Path);
                var count = countByFolder.GetValueOrDefault(folder);
                return new ExtraRow(
                    Group: lang.T("GroupFiles", folder, count),
                    Series: folder,
                    ExtraType: x.ExtraType ?? string.Empty,
                    Title: x.Name ?? string.Empty,
                    File: string.IsNullOrEmpty(x.Path) ? string.Empty : System.IO.Path.GetFileName(x.Path),
                    Path: x.Path ?? string.Empty,
                    SeriesCount: count)
                {
                    // The same heading with the count still open, so a search can redraw it
                    // as "1/6 files" - see GroupHeading.
                    GroupFormat = lang.T("GroupFiles", folder, GroupHeading.CountSlot)
                };
            })
            .OrderBy(r => r.Series, StringComparer.CurrentCultureIgnoreCase)
            .ThenBy(r => r.File, StringComparer.CurrentCultureIgnoreCase)
            .ToList();
    }

    /// <summary>
    /// Removes the candidates that are attached after all.
    /// </summary>
    /// <param name="client">The server.</param>
    /// <param name="userId">Whose view to ask for special features through.</param>
    /// <param name="candidates">The extras with no SeriesId.</param>
    /// <returns>The ones that really are loose.</returns>
    /// <remarks>
    /// <para>
    /// An empty SeriesId is not proof. When a series is split across folders the merge
    /// de-attaches its extras, so they leak into the flat query above while still being owned
    /// by a series or movie and still being listed in that owner's <c>/SpecialFeatures</c>.
    /// Those are not orphaned and would be a false alarm.
    /// </para>
    /// <para>
    /// The owners are fetched WITHOUT a user context on purpose: the ungrouped, non-survivor
    /// folder items are the ones that actually hold the extras, and a user-scoped query
    /// merges them away. Each candidate's owner is the longest path prefix that matches.
    /// </para>
    /// </remarks>
    private static List<Video> DropAttached(JellyfinClient client, string userId, List<Video> candidates)
    {
        List<Owner> owners;
        try
        {
            owners = client.GetJson<OwnersResponse>(
                    "/Items?Recursive=true&IncludeItemTypes=Series,Movie&Fields=Path&EnableImages=false&Limit=100000"
                    + JellyfinClient.NoBoxSetCollapse)
                .Items.Where(o => !string.IsNullOrEmpty(o.Path)).ToList();
        }
        catch (System.Net.Http.HttpRequestException ex)
        {
            if (JellyfinClient.IsAuthFailure(ex))
            {
                throw;
            }

            Log.Warn("could not list owners (" + ex.Message + ") - every candidate stays in");
            return candidates;
        }

        var specialFeatures = new Dictionary<string, HashSet<string>>(StringComparer.Ordinal);
        var attached = new HashSet<string>(StringComparer.Ordinal);

        foreach (var candidate in candidates)
        {
            if (string.IsNullOrEmpty(candidate.Path))
            {
                continue;
            }

            var owner = owners
                .Where(o => candidate.Path.StartsWith(o.Path!.TrimEnd('/', '\\') + "/", StringComparison.Ordinal)
                            || candidate.Path.StartsWith(o.Path!.TrimEnd('/', '\\') + "\\", StringComparison.Ordinal))
                .OrderByDescending(o => o.Path!.Length)
                .FirstOrDefault();

            if (owner?.Id is null)
            {
                continue;
            }

            if (!specialFeatures.TryGetValue(owner.Id, out var ids))
            {
                ids = [];
                try
                {
                    var url = string.IsNullOrEmpty(userId)
                        ? "/Items/" + owner.Id + "/SpecialFeatures"
                        : "/Users/" + userId + "/Items/" + owner.Id + "/SpecialFeatures";
                    foreach (var sf in client.GetJson<List<Owner>>(url))
                    {
                        if (sf.Id is not null) { ids.Add(sf.Id); }
                    }
                }
                catch (System.Net.Http.HttpRequestException ex)
                {
                    if (JellyfinClient.IsAuthFailure(ex))
                    {
                        throw;
                    }

                    // No answer means no evidence of attachment, so the candidate stays in.
                    // Erring the other way would hide a real finding.
                }

                specialFeatures[owner.Id] = ids;
            }

            if (candidate.Id is not null && specialFeatures[owner.Id].Contains(candidate.Id))
            {
                attached.Add(candidate.Id);
            }
        }

        return candidates.Where(c => c.Id is null || !attached.Contains(c.Id)).ToList();
    }

    /// <summary>
    /// The release folder a path sits in.
    /// </summary>
    /// <param name="path">The full path.</param>
    /// <returns>The folder name to group by.</returns>
    /// <remarks>
    /// Two levels up, not one: an extra lives in <c>&lt;release&gt;/extras/&lt;file&gt;</c>,
    /// so its own parent is always called "extras" and would group everything into one heap.
    /// </remarks>
    private static string FolderOf(string? path)
    {
        if (string.IsNullOrEmpty(path))
        {
            // Kept verbatim from the PowerShell so the rows compare, German and all. It has
            // never been reached: a candidate without a path cannot be grouped by one either.
            return "(unbekannt)";
        }

        var parts = path.Split('/', '\\').Where(p => p.Length > 0).ToList();
        if (parts.Count >= 3) { return parts[^3]; }
        if (parts.Count >= 2) { return parts[^2]; }
        return path;
    }

    private static List<Video> FetchVideos(JellyfinClient client, string userId, ScanState state)
    {
        var query = "/Items?Recursive=true&IncludeItemTypes=Video&Fields=Path,ExtraType,SeriesId&EnableImages=false"
            + (string.IsNullOrEmpty(userId) ? string.Empty : "&userId=" + userId);

        const int pageSize = 1000;
        var items = new List<Video>();
        var total = -1;

        while (true)
        {
            var page = client.GetJson<VideosResponse>(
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

    private sealed class VideosResponse
    {
        public List<Video> Items { get; set; } = [];

        public int TotalRecordCount { get; set; }
    }

    private sealed class OwnersResponse
    {
        public List<Owner> Items { get; set; } = [];
    }

    private sealed class Owner
    {
        public string? Id { get; set; }

        public string? Path { get; set; }
    }

    private sealed class Video
    {
        public string? Id { get; set; }

        public string? Name { get; set; }

        public string? Path { get; set; }

        public string? ExtraType { get; set; }

        public string? SeriesId { get; set; }
    }
}
