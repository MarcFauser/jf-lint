#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Threading.Tasks;

namespace JfLint.Scans;

/// <summary>
/// Entries whose poster is a file in the media folder rather than one Jellyfin fetched.
/// </summary>
/// <remarks>
/// <para>
/// Jellyfin prefers a local image over a downloaded one, and it finds a local image by NAME:
/// <c>cover.jpg</c>, <c>poster.jpg</c>, <c>folder.jpg</c>, or a file called like the video.
/// Scene releases ship exactly such a file - a thumbnail of about 90x140 next to the video,
/// named after the release - so the release's screenshot silently wins over the 2000x3000
/// poster the provider would have supplied. Nothing is broken, nothing is logged, and the
/// only symptom is a library that looks bad.
/// </para>
/// <para>
/// The check does NOT guess at file names. It asks the server which file each image actually
/// came from and compares it against the metadata folder, so it stays right whatever naming
/// rule Jellyfin uses today. The metadata folder is read from the server rather than assumed:
/// <c>/System/Info</c> knows where it is, and hard-coding <c>/var/lib/jellyfin</c> would have
/// made this answer wrong on any other installation.
/// </para>
/// <para>
/// Movies and series only. Every item costs one request - about 12 ms measured - so these
/// 3,932 take a few seconds, while the 30,000 episodes would take minutes and answer a
/// question nobody asked: an episode thumbnail from the media folder is normal and fine.
/// </para>
/// </remarks>
public static class LocalImageScan
{
    /// <summary>
    /// The width below which a poster is not a poster.
    /// </summary>
    /// <remarks>
    /// Measured on this library: the offenders cluster at 75-100 px wide (release thumbnails)
    /// and at 400-800 (a real, if small, <c>cover.jpg</c>). 400 separates them cleanly, and
    /// the split is what makes the tab worth having - 538 rows say "look at all of this", 143
    /// under this line say "these are the ones that actually look wrong".
    /// </remarks>
    private const int UsableWidth = 400;

    /// <summary>
    /// Above this width-to-height ratio an image is not a poster.
    /// </summary>
    /// <remarks>
    /// <para>
    /// A hair over square rather than a real threshold, because there is nothing in between:
    /// measured over 3,932 entries, 3,795 are portrait, 107 are between 2.37:1 and 2.41:1,
    /// and NOT ONE is square-ish. The gap is the finding - anything not portrait here is a
    /// video frame in scope, so where exactly the line sits does not matter.
    /// </para>
    /// <para>
    /// It holds only because this scan asks about MOVIES AND SERIES. Whoever extends it to
    /// episodes must drop this check rather than carry it along: an episode's image is a
    /// 16:9 still by design, so landscape there is not a finding but the norm, and the same
    /// rule would report some thirty thousand of them. Measured on this library: 107
    /// landscape entries, every single one a film, not one series - which is what makes the
    /// check meaningful at this level and meaningless one level down.
    /// </para>
    /// </remarks>
    private const double Landscape = 1.05;

    /// <summary>
    /// Lists every movie and series whose primary image is not one Jellyfin downloaded.
    /// </summary>
    /// <param name="context">The session and progress.</param>
    /// <returns>One row per entry, worst first.</returns>
    public static IReadOnlyList<IScanRow> Run(ScanContext context)
    {
        var lang = context.Session.Lang;
        var state = context.State;
        var client = context.Session.Client;

        var programData = client.GetJson<SystemInfo>("/System/Info").ProgramDataPath;
        if (string.IsNullOrWhiteSpace(programData))
        {
            // Without it there is no way to tell a fetched image from a local one, and a
            // guess here would mislabel every row. Better to say so than to answer wrongly.
            throw new InvalidOperationException(
                "/System/Info returned no ProgramDataPath, so the metadata folder is unknown.");
        }

        var metadataRoot = programData.TrimEnd('/') + "/metadata/";

        var items = client.GetJson<ItemsResponse>(
                "/Items?Recursive=true&IncludeItemTypes=Movie,Series&Fields=Path" +
                "&EnableImages=false&Limit=100000" + JellyfinClient.NoBoxSetCollapse)
            .Items
            .Where(i => !string.IsNullOrEmpty(i.Id))
            .ToList();

        state.Phase = lang.T("TabLocalImagePhase");
        state.Total = Math.Max(items.Count, 1);
        state.Done = 0;

        // One slot per item, written by exactly one task each, so no lock is needed - the
        // same shape the stale-path check uses. Collecting into a shared list instead would
        // also shuffle the rows between runs, which Finish would then have to undo.
        var found = new Row?[items.Count];

        Parallel.ForEach(
            Enumerable.Range(0, items.Count),
            new ParallelOptions { MaxDegreeOfParallelism = 16 },
            index =>
            {
                found[index] = Judge(client, items[index], metadataRoot, lang);
                state.Advance();
            });

        return Finish(found.OfType<Row>().ToList(), lang);
    }

    /// <summary>Decides whether one item's primary image is a local file.</summary>
    /// <param name="client">The server.</param>
    /// <param name="item">The movie or series.</param>
    /// <param name="metadataRoot">Where Jellyfin keeps the images it fetched.</param>
    /// <param name="lang">The window's texts.</param>
    /// <returns>A row, or null when the image is Jellyfin's own or there is none.</returns>
    private static Row? Judge(JellyfinClient client, Item item, string metadataRoot, Lang lang)
    {
        List<ImageInfo> images;
        try
        {
            images = client.GetJson<List<ImageInfo>>("/Items/" + item.Id + "/Images");
        }
        catch (Exception ex) when (ex is not OutOfMemoryException)
        {
            // One item that cannot be asked is not a reason to lose the other 3,931. It is
            // reported as a row rather than swallowed, because a check that quietly skips
            // things reads as a check that found nothing.
            return new Row
            {
                ItemId = item.Id ?? string.Empty,
                Series = item.Name ?? string.Empty,
                Finding = lang.T("TabLocalImageError", ex.Message),
                JellyfinFolder = item.Path ?? string.Empty,
                Rank = 0,
                SortKey = "0000 " + (item.Name ?? string.Empty)
            };
        }

        var primary = images.FirstOrDefault(
            i => string.Equals(i.ImageType, "Primary", StringComparison.Ordinal));

        // No primary at all belongs here rather than in a tab of its own, and not because it
        // is tidy: it is what renaming the local file LEAVES BEHIND. Jellyfin does not fall
        // back to the provider on its own - the entry simply has no poster until something
        // refreshes it. Measured: renaming a batch of cover.jpg took this library from 57
        // such entries to 272 in an hour, and a tab that showed only the 323 remaining local
        // files would have hidden the larger half of its own subject.
        if (primary?.Path is not { Length: > 0 } path)
        {
            return new Row
            {
                ItemId = item.Id ?? string.Empty,
                Series = item.Name ?? string.Empty,
                Finding = lang.T("TabLocalImageFindingNone", Kind(lang, item.Type)),
                JellyfinFolder = item.Path ?? string.Empty,
                Rank = 2,
                SortKey = "99999 " + (item.Name ?? string.Empty)
            };
        }

        var width = primary.Width ?? 0;
        var height = primary.Height ?? 0;

        if (path.StartsWith(metadataRoot, StringComparison.Ordinal))
        {
            // Jellyfin's own image, so nothing to rename - but it may not be a POSTER. A
            // primary at 2.39:1 is a film frame or a backdrop that ended up in the poster
            // slot, and it makes the tile the wrong shape in every view. Measured on this
            // library: 107 of 3,932, all of them between 2.37:1 and 2.41:1, which is cinema
            // scope rather than anything a cover would be.
            return height > 0 && (double)width / height > Landscape
                ? new Row
                {
                    ItemId = item.Id ?? string.Empty,
                    Series = item.Name ?? string.Empty,
                    Finding = lang.T(
                        "TabLocalImageFindingWide",
                        Kind(lang, item.Type),
                        width.ToString(CultureInfo.InvariantCulture),
                        height.ToString(CultureInfo.InvariantCulture)),
                    JellyfinFolder = item.Path ?? string.Empty,
                    Rank = 3,
                    SortKey = "88888 " + (item.Name ?? string.Empty)
                }
                : null;
        }

        return new Row
        {
            ItemId = item.Id ?? string.Empty,
            Series = item.Name ?? string.Empty,
            Finding = lang.T(
                "TabLocalImageFinding",
                Kind(lang, item.Type),
                width.ToString(CultureInfo.InvariantCulture),
                height.ToString(CultureInfo.InvariantCulture),
                System.IO.Path.GetFileName(path)),
            JellyfinFolder = path,
            Rank = width < UsableWidth ? 0 : 1,

            // Width first, zero-padded, so the sort is by how bad it is rather than
            // alphabetical - and padded because "100" sorts before "75" as text.
            SortKey = width.ToString("D5", CultureInfo.InvariantCulture)
                      + " " + (item.Name ?? string.Empty)
        };
    }

    private static string Kind(Lang lang, string? type)
        => lang.T(string.Equals(type, "Movie", StringComparison.Ordinal) ? "KindMovie" : "KindSeries");

    /// <summary>Groups and sorts the rows.</summary>
    /// <param name="rows">The findings.</param>
    /// <param name="lang">The window's texts.</param>
    /// <returns>The sorted rows.</returns>
    /// <remarks>
    /// Split by whether the image could pass for a poster, because the two want different
    /// answers: under the line the file is a release thumbnail and wants deleting, over it
    /// it is a real cover and the only question is whether the provider has a better one.
    /// Both groups always show, even empty - a group that is simply absent looks exactly
    /// like a check that was never made.
    /// </remarks>
    private static List<IScanRow> Finish(List<Row> rows, Lang lang)
    {
        // Three groups, by rank, and the table is what the loop below reads - adding a fourth
        // is one entry rather than another branch in three places.
        var titles = new[]
        {
            lang.T("TabLocalImageGroupTiny", rows.Count(r => r.Rank == 0)),
            lang.T("TabLocalImageGroupOk", rows.Count(r => r.Rank == 1)),
            lang.T("TabLocalImageGroupNone", rows.Count(r => r.Rank == 2)),
            lang.T("TabLocalImageGroupWide", rows.Count(r => r.Rank == 3))
        };

        var formats = new[]
        {
            lang.T("TabLocalImageGroupTiny", GroupHeading.CountSlot),
            lang.T("TabLocalImageGroupOk", GroupHeading.CountSlot),
            lang.T("TabLocalImageGroupNone", GroupHeading.CountSlot),
            lang.T("TabLocalImageGroupWide", GroupHeading.CountSlot)
        };

        var totals = new int[titles.Length];
        for (var rank = 0; rank < titles.Length; rank++)
        {
            totals[rank] = rows.Count(r => r.Rank == rank);

            // Every group always shows, even empty - a group that is simply absent looks
            // exactly like a check that was never made.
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
            .ThenBy(r => r.SortKey, StringComparer.Ordinal)
            .Cast<IScanRow>()
            .ToList();
    }

    private static Row Placeholder(string group, int rank, Lang lang) => new()
    {
        Group = group,
        Finding = lang.T("TabLocalImageEmpty"),
        Rank = rank,
        IsPlaceholder = true
    };

    private sealed class SystemInfo
    {
        public string? ProgramDataPath { get; set; }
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
    }

    private sealed class ImageInfo
    {
        public string? ImageType { get; set; }

        public string? Path { get; set; }

        public int? Width { get; set; }

        public int? Height { get; set; }
    }
}
