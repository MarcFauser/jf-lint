#nullable enable

using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;

namespace JfLint.Scans;

/// <summary>
/// Release folders Jellyfin did not recognise as a movie, and what on disk keeps it from doing so.
/// </summary>
/// <remarks>
/// <para>
/// <b>How the server shows it.</b> A recognised movie folder is not an item of its own: the movie
/// hangs directly off the folder above (<c>2160p</c>), and its file lies one level deeper. When
/// <c>MovieResolver.FindMovie</c> (v12.1, lines 411-503) gives up on a folder, the folder becomes a
/// plain <c>Folder</c> item and every video in it a movie of its own, resolved without the folder -
/// so the movie's parent is the folder its file lies in. That is the whole test, and it needs no
/// disk: parent path equals the file's directory. Measured on 2026-09-30 over 2,336 movies: 15
/// such movies in 13 folders, <i>Gladiator II</i> - fixed the day before - not among them.
/// </para>
/// <para>
/// <b>Why it matters.</b> The folder name no longer names the film, so the lookup runs on the file
/// name - a VECTOR release is called <c>Nobody 2 (2025).mkv</c> and gets away with it, an EFQ one
/// <c>efq-hit1080p.mkv</c> would not - and the release folder's NFO and images belong to no movie.
/// It was found by hand on 2026-09-29, while looking at <i>Gladiator II</i>'s audio subfolder.
/// </para>
/// <para>
/// <b>A quality folder must not pass that test</b>, and one with a stray file in it would: the
/// stray file's parent is also the folder it lies in. The way out is in the same fetch - a
/// quality folder holds recognised movies, whose files lie DEEPER than their parent, and a release
/// folder never does. Measured the same day: every quality folder has between 11 and 338 of them,
/// every flagged release folder none. Its subfolders, by contrast, are no way out: twelve of the
/// thirteen release folders have one as an item of their own - the very subfolder that caused it.
/// </para>
/// <para>
/// <b>The cause comes from the disk</b>, and only for the folders on the list. In FindMovie's
/// order: any subfolder that is not an extras folder and not one Jellyfin ignores stops it
/// (<c>hasOtherSubfolders</c>, line 483); otherwise more than one video does (line 479 wants
/// exactly one); otherwise nothing on disk explains it any more, and the folder has changed since
/// Jellyfin read it - the eleven VECTOR folders were flattened on 2026-09-29 and not yet reported,
/// which is exactly that group.
/// </para>
/// <para>
/// <b>And that last group needs the folder ABOVE read again, not the folder itself</b>, which the
/// first wording of the tab got wrong. A report of the release folder (<c>Media/Updated</c>) finds
/// its existing <c>Folder</c> item and refreshes that item (<c>FileRefresher.GetAffectedBaseItem</c>,
/// v12.1 lines 182-208); whether a path is a movie is decided only when its PARENT resolves its
/// children again. Measured on 2026-09-30: eleven folders reported in one call, and the eight that
/// had a sibling in the same call were fixed - the sibling rule moves the refresher onto the common
/// parent and adds the parent's path (<c>LibraryMonitor.CreateRefresher</c>, lines 447-453) - while
/// the three that stood alone in their quality folder stayed plain folders.
/// </para>
/// <para>
/// Out of scope: a video lying loose in a quality folder, next to other films' folders. That is
/// a movie without a folder of its own rather than a folder without a movie, and the container
/// test above passes over it by design.
/// </para>
/// </remarks>
public static class MovieFolderScan
{
    private const int RankSubfolder = 0;
    private const int RankVideos = 1;
    private const int RankStale = 2;
    private const int RankUnchecked = 3;

    /// <summary>Lists the unrecognised movie folders and looks into each.</summary>
    /// <param name="context">The session, progress and the sweep's shared fetch.</param>
    /// <returns>The findings in four groups.</returns>
    public static IReadOnlyList<IScanRow> Run(ScanContext context)
    {
        var lang = context.Session.Lang;
        var state = context.State;

        var items = context.Shared is { } shared
            ? shared.OfType("Movie").Concat(shared.OfType("Folder")).ToList()
            : context.Session.Client.GetJson<ItemsResponse>(
                    "/Items?Recursive=true&IncludeItemTypes=Movie,Folder" +
                    "&Fields=Path,ParentId&EnableImages=false&EnableUserData=false&Limit=200000" +
                    JellyfinClient.NoBoxSetCollapse)
                .Items;

        var map = new PathMap(context.Session.User.GetPathMappings());
        var candidates = Flag(items);
        state.Total = Math.Max(candidates.Count, 1);
        state.Done = 0;

        var rows = new List<Row>();
        foreach (var (folder, movies) in candidates)
        {
            state.Advance();
            var (rank, finding) = Inspect(map, folder.Path!, lang);
            var label = folder.Path![(folder.Path!.LastIndexOf('/', StringComparison.Ordinal) + 1)..];
            rows.Add(new Row
            {
                // One movie: its own page is the useful one. Several: the folder, which lists them.
                ItemId = (movies.Count == 1 ? movies[0].Id : folder.Id) ?? string.Empty,
                Series = label,
                Finding = finding,
                JellyfinFolder = folder.Path!,
                SortKey = label,
                Rank = rank
            });
        }

        return Finish(rows, lang);
    }

    /// <summary>The folders whose movies hang off the folder their own file lies in.</summary>
    /// <param name="items">Movie and Folder rows with id, type, path and parent.</param>
    /// <returns>Each such folder with its movies, in the order the rows came.</returns>
    /// <remarks>
    /// Internal for the acceptance check, which hands it made-up rows - the container rule in
    /// particular cannot be tested on the live library without a stray file in a quality folder.
    /// </remarks>
    internal static List<(SnapshotItem Folder, List<SnapshotItem> Movies)> Flag(IReadOnlyList<SnapshotItem> items)
    {
        var folders = items
            .Where(i => string.Equals(i.Type, "Folder", StringComparison.Ordinal) && i.Id is not null && !string.IsNullOrEmpty(i.Path))
            .ToDictionary(i => i.Id!, StringComparer.Ordinal);

        var flatMovies = new Dictionary<string, List<SnapshotItem>>(StringComparer.Ordinal);
        var order = new List<string>();
        var containers = new HashSet<string>(StringComparer.Ordinal);
        foreach (var movie in items.Where(i => string.Equals(i.Type, "Movie", StringComparison.Ordinal)))
        {
            if (string.IsNullOrEmpty(movie.Path) || movie.ParentId is null
                || !folders.TryGetValue(movie.ParentId, out var parent))
            {
                continue;
            }

            // Jellyfin's own paths, so '/' - the server runs on Linux, and a path stored with the
            // other separator would simply never be flagged rather than be flagged wrongly.
            var cut = movie.Path.LastIndexOf('/', StringComparison.Ordinal);
            var directory = cut < 0 ? string.Empty : movie.Path[..cut];
            if (string.Equals(directory, parent.Path, StringComparison.Ordinal))
            {
                if (!flatMovies.TryGetValue(parent.Id!, out var list))
                {
                    flatMovies[parent.Id!] = list = [];
                    order.Add(parent.Id!);
                }

                list.Add(movie);
            }
            else
            {
                containers.Add(parent.Id!);
            }
        }

        return order
            .Where(id => !containers.Contains(id))
            .Select(id => (folders[id], flatMovies[id]))
            .ToList();
    }

    /// <summary>What the folder on disk says about why it is no movie.</summary>
    /// <param name="map">Jellyfin paths to Windows ones.</param>
    /// <param name="path">The folder as Jellyfin names it.</param>
    /// <param name="lang">The texts.</param>
    /// <returns>The group and the sentence for the row.</returns>
    /// <remarks>
    /// The two exceptions are the contract of listing a directory: gone or unreachable is an
    /// <c>IOException</c> (<c>DirectoryNotFoundException</c> is one), denied an
    /// <c>UnauthorizedAccessException</c>. Either way the row says so and why instead of guessing.
    /// </remarks>
    internal static (int Rank, string Finding) Inspect(PathMap map, string path, Lang lang)
    {
        var local = map.ToWindows(path);
        if (local is null)
        {
            return (RankUnchecked, lang.T("TabMovieFolderNoMapping"));
        }

        try
        {
            var dir = new DirectoryInfo(local);
            var videos = dir.EnumerateFiles().Count(f => SubtitleScan.VideoExtensions.Contains(f.Extension));
            var blocking = dir.EnumerateDirectories()
                .Where(d => !JellyfinFolderRules.ExtrasFolderNames.Contains(d.Name)
                            && !JellyfinFolderRules.IsIgnoredName(d.Name)
                            && !JellyfinFolderRules.HasEmptyIgnore(d.FullName))
                .Select(d => lang.T("TabMovieFolderQuote", d.Name))
                .Order(StringComparer.CurrentCultureIgnoreCase)
                .ToList();

            if (blocking.Count > 0)
            {
                return (RankSubfolder, lang.T("TabMovieFolderSubfolders", string.Join(", ", blocking), videos));
            }

            return videos switch
            {
                > 1 => (RankVideos, lang.T("TabMovieFolderVideos", videos)),
                1 => (RankStale, lang.T("TabMovieFolderStale")),
                _ => (RankStale, lang.T("TabMovieFolderNoVideo"))
            };
        }
        catch (IOException ex)
        {
            return (RankUnchecked, lang.T("TabMovieFolderNotReadable", ex.Message));
        }
        catch (UnauthorizedAccessException ex)
        {
            return (RankUnchecked, lang.T("TabMovieFolderNotReadable", ex.Message));
        }
    }

    /// <summary>Headings, placeholders and order.</summary>
    /// <param name="rows">The findings.</param>
    /// <param name="lang">The texts.</param>
    /// <returns>The rows, ready for the grid.</returns>
    private static List<IScanRow> Finish(List<Row> rows, Lang lang)
    {
        string[] formats =
        [
            lang.T("TabMovieFolderGroupSubfolder", GroupHeading.CountSlot),
            lang.T("TabMovieFolderGroupVideos", GroupHeading.CountSlot),
            lang.T("TabMovieFolderGroupStale", GroupHeading.CountSlot),
            lang.T("TabMovieFolderGroupUnchecked", GroupHeading.CountSlot)
        ];

        for (var rank = 0; rank < formats.Length; rank++)
        {
            var total = rows.Count(r => r.Rank == rank);
            if (total == 0)
            {
                rows.Add(new Row { Finding = lang.T("TabMovieFolderEmptyGroup"), Rank = rank, IsPlaceholder = true });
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

    // The shared fetch's own row type, so both routes into Flag are the same shape.
    private sealed class ItemsResponse
    {
        public List<SnapshotItem> Items { get; set; } = [];
    }
}
