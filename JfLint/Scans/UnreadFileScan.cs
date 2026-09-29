#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;

namespace JfLint.Scans;

/// <summary>
/// Movies and episodes Jellyfin never read a picture out of, and what the file on disk starts with.
/// </summary>
/// <remarks>
/// <para>
/// A file Jellyfin could not probe gets no stream rows, so it has no picture size - and nothing in
/// the library says so. It sits there with a title and a poster and does not play. Measured on
/// 2026-09-29: of 29,424 movies and episodes with a path, exactly three had neither width nor
/// height, and those were the three files the plugin's <c>AudioStreamsDB</c> reports with no stream
/// at all. All three turned out to be zeros on disk.
/// </para>
/// <para>
/// <b>The list costs nothing in a sweep</b>: width and height are in the library fetch every
/// refresh makes anyway (<see cref="LibrarySnapshot"/>). A refresh of this tab alone asks for
/// itself - about 35 s for the same fields.
/// </para>
/// <para>
/// <b>The disk says which of two faults it is</b>, from the first kilobyte of each listed file
/// (the user's call: a container starts with its signature, so the head tells an empty or
/// unfinished file from one that is there and was merely not understood). Nothing but zeros means
/// the file has to be replaced; data means the probe failed on a real file. Only the files on the
/// list are read, one kilobyte each.
/// </para>
/// </remarks>
public static class UnreadFileScan
{
    private const int RankZeros = 0;
    private const int RankData = 1;
    private const int RankUnchecked = 2;

    /// <summary>How much of each file is read: its head, where a container's signature sits.</summary>
    private const int HeadBytes = 1024;

    private const long Megabyte = 1024 * 1024;

    /// <summary>Lists the files without a picture size and looks at the start of each.</summary>
    /// <param name="context">The session, progress and the sweep's shared fetch.</param>
    /// <returns>The findings in three groups.</returns>
    public static IReadOnlyList<IScanRow> Run(ScanContext context)
    {
        var lang = context.Session.Lang;
        var state = context.State;

        var items = context.Shared is { } shared
            ? FromSnapshot(shared)
            : context.Session.Client.GetJson<ItemsResponse>(
                    "/Items?Recursive=true&IncludeItemTypes=Movie,Episode" +
                    "&Fields=Path,SeriesName,Width,Height&EnableImages=false&EnableUserData=false&Limit=200000" +
                    JellyfinClient.NoBoxSetCollapse)
                .Items;

        var map = new PathMap(context.Session.User.GetPathMappings());
        state.Total = Math.Max(items.Count, 1);
        state.Done = 0;

        var rows = new List<Row>();
        foreach (var item in items)
        {
            state.Advance();

            // A virtual episode has no file to read; a file with a picture size was read.
            if (string.IsNullOrEmpty(item.Path)) { continue; }
            if (item.Width is > 0 && item.Height is > 0) { continue; }

            var label = (string.IsNullOrEmpty(item.SeriesName) ? item.Name : item.SeriesName) ?? string.Empty;
            var (rank, finding) = Inspect(map, item.Path, lang);
            rows.Add(new Row
            {
                ItemId = item.Id ?? string.Empty,
                Series = label,
                Finding = finding,
                JellyfinFolder = item.Path,
                SortKey = label,
                Rank = rank
            });
        }

        return Finish(rows, lang);
    }

    /// <summary>What the start of one file on disk says.</summary>
    /// <param name="map">Jellyfin paths to Windows ones.</param>
    /// <param name="path">The file as Jellyfin names it.</param>
    /// <param name="lang">The texts.</param>
    /// <returns>The group and the sentence for the row.</returns>
    /// <remarks>
    /// The two exceptions are the contract of opening and reading a file - an <c>IOException</c>
    /// covers a file or folder that is gone and a share that is down, and a denied share is an
    /// <c>UnauthorizedAccessException</c>, which is not one of them. Either way the file could not be
    /// looked at, and the row says so and why instead of guessing.
    /// </remarks>
    internal static (int Rank, string Finding) Inspect(PathMap map, string path, Lang lang)
    {
        var local = map.ToWindows(path);
        if (local is null)
        {
            return (RankUnchecked, lang.T("TabUnreadNoMapping"));
        }

        try
        {
            // No read-ahead buffer (bufferSize 1 switches it off), so one kilobyte is what crosses
            // the share, not the stream's default of four.
            using var stream = new FileStream(
                local, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete, bufferSize: 1);
            var length = stream.Length;
            if (length == 0)
            {
                return (RankZeros, lang.T("TabUnreadEmpty"));
            }

            var head = new byte[HeadBytes];
            var read = stream.ReadAtLeast(head, head.Length, throwOnEndOfStream: false);
            return head.AsSpan(0, read).IndexOfAnyExcept((byte)0) < 0
                ? (RankZeros, lang.T("TabUnreadZeros", Size(length), read.ToString(CultureInfo.InvariantCulture)))
                : (RankData, lang.T("TabUnreadHasData", Size(length)));
        }
        catch (IOException ex)
        {
            return (RankUnchecked, lang.T("TabUnreadNotReadable", ex.Message));
        }
        catch (UnauthorizedAccessException ex)
        {
            return (RankUnchecked, lang.T("TabUnreadNotReadable", ex.Message));
        }
    }

    /// <summary>A file size as the duplicates tab writes it: whole megabytes, bytes below one.</summary>
    /// <param name="bytes">The size.</param>
    /// <returns>For example <c>2751 MB</c>.</returns>
    private static string Size(long bytes)
        => bytes < Megabyte
            ? bytes.ToString(CultureInfo.InvariantCulture) + " B"
            : Math.Round((double)bytes / Megabyte).ToString(CultureInfo.InvariantCulture) + " MB";

    /// <summary>Headings, placeholders and order.</summary>
    /// <param name="rows">The findings.</param>
    /// <param name="lang">The texts.</param>
    /// <returns>The rows, ready for the grid.</returns>
    private static List<IScanRow> Finish(List<Row> rows, Lang lang)
    {
        string[] formats =
        [
            lang.T("TabUnreadGroupZeros", GroupHeading.CountSlot),
            lang.T("TabUnreadGroupData", GroupHeading.CountSlot),
            lang.T("TabUnreadGroupUnchecked", GroupHeading.CountSlot)
        ];

        for (var rank = 0; rank < formats.Length; rank++)
        {
            var total = rows.Count(r => r.Rank == rank);
            if (total == 0)
            {
                rows.Add(new Row { Finding = lang.T("TabUnreadEmptyGroup"), Rank = rank, IsPlaceholder = true });
            }

            foreach (var row in rows.Where(r => r.Rank == rank))
            {
                row.GroupFormat = formats[rank];
                row.GroupTotal = total;
                row.Group = GroupHeading.Render(formats[rank], formats[rank], total, total);
            }
        }

        return rows
            .OrderBy(r => r.Rank)
            .ThenBy(r => r.SortKey, StringComparer.CurrentCultureIgnoreCase)
            .ThenBy(r => r.JellyfinFolder, StringComparer.Ordinal)
            .Cast<IScanRow>()
            .ToList();
    }

    private static List<Item> FromSnapshot(LibrarySnapshot shared)
        => shared.OfType("Movie").Concat(shared.OfType("Episode"))
            .Select(s => new Item { Id = s.Id, Name = s.Name, SeriesName = s.SeriesName, Path = s.Path, Width = s.Width, Height = s.Height })
            .ToList();

    private sealed class ItemsResponse
    {
        public List<Item> Items { get; set; } = [];
    }

    private sealed class Item
    {
        public string? Id { get; set; }

        public string? Name { get; set; }

        /// <summary>Set on an episode, absent on a movie - so the label falls back to Name.</summary>
        public string? SeriesName { get; set; }

        public string? Path { get; set; }

        /// <summary>Pixels across; absent when Jellyfin never read a picture out of the file.</summary>
        public int? Width { get; set; }

        public int? Height { get; set; }
    }
}
