#nullable enable

using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.RegularExpressions;

namespace JfLint.Scans;

/// <summary>
/// Films and series whose folder or file names write a codec with a separator - the H.26x
/// family or its x26x encoders: <c>.H.264</c>, <c>-h-265-</c>, <c>_h_266</c>, <c>x.265</c>.
/// </summary>
/// <remarks>
/// <para>
/// The name is unclean and the tab lists it for that reason alone - <b>whether Jellyfin was
/// affected does not decide anything</b>. Royal Pains S08 is identified since it got a
/// <c>tvshow.nfo</c>, and it belongs on this list all the same. So films, series folders and
/// file names are all listed, and neither group is ranked as worse than the other.
/// </para>
/// <para>
/// Background, not the reason: in a series folder name the tag can also break
/// identification. Jellyfin reads a series name by trying its episode expressions in order
/// (<c>Emby.Naming</c>, <c>SeriesPathParser</c>, v12.1), and the one for three-digit episode
/// numbers comes before the plain season one - it takes the 264 of <c>.H.264</c> as season 2,
/// episode 64, and everything in front of it becomes the series name.
/// </para>
/// <para>
/// One row per series or film, as in the flatten tab: the renaming is done per release
/// folder, and a series with three affected seasons is one piece of work, not three.
/// </para>
/// </remarks>
public static class CodecTagScan
{
    /// <summary>
    /// A codec written with a separator between the h or x and the number.
    /// </summary>
    /// <remarks>
    /// <para>
    /// Any mix and any number of <c>.</c>, <c>-</c>, <c>_</c> and spaces in between, either
    /// case. Not after a letter or digit of any script, so <c>x264</c>, <c>h264</c> and a word
    /// ending in h are left alone and an umlaut in front does not slip through the way it did
    /// while the guard said <c>A-Za-z0-9</c>; not before a digit, so <c>h.2640</c> is not a
    /// codec.
    /// </para>
    /// <para>
    /// The guards say what may NOT stand next to the tag rather than listing what may: the
    /// library holds only <c>.H.264-</c> and <c>.H.264.</c> today (39 names on 2026-09-23), but
    /// a list of those would miss <c>_h_264</c>, <c>[H.264]</c> and a name that ends on the tag.
    /// </para>
    /// <para>
    /// Two parts are there for names that do not exist yet. The last digit is open, because
    /// H.266 (VVC) is on its way into releases and a list of the numbers seen so far would miss
    /// it without a word. And <c>x</c> counts like <c>h</c>: 0 of 34,202 paths carried it with
    /// a separator on 2026-09-23, and it is the same fault the day one does.
    /// </para>
    /// </remarks>
    private static readonly Regex Tag = new(
        @"(?<![\p{L}\p{N}])[HhXx][.\-_ ]+26[0-9](?![0-9])",
        RegexOptions.CultureInvariant | RegexOptions.Compiled);

    private static readonly char[] Separators = ['/', '\\'];

    /// <summary>
    /// Lists the series and films whose names carry the codec with a separator.
    /// </summary>
    /// <param name="context">The session, progress and options.</param>
    /// <returns>One row per series or film.</returns>
    public static IReadOnlyList<IScanRow> Run(ScanContext context)
    {
        var lang = context.Session.Lang;
        var state = context.State;
        state.Total = -1;

        var client = context.Session.Client;
        var roots = LibraryRoots(client);

        var fallbacks = new List<ScanFallback>();
        var entries = FromRoute(client, roots, context.Options.FirstStage, fallbacks)
                      ?? FromItems(context, lang);
        state.Fallbacks = fallbacks;

        state.Total = 1;
        state.Done = 1;
        return BuildRows(entries, roots, lang);
    }

    /// <summary>
    /// Every item below the libraries, from the plugin's path route.
    /// </summary>
    /// <param name="client">The server.</param>
    /// <param name="roots">The library locations.</param>
    /// <param name="firstStage">Where to start, see <see cref="PluginRoute.Fetch{T}"/>.</param>
    /// <param name="fallbacks">Where to note a route that had to be given up on.</param>
    /// <returns>The items, or null when neither half of the route answered.</returns>
    /// <remarks>
    /// <para>
    /// ONE call for all libraries, on the folder they share - and that is measured rather than
    /// tidy. The library half of the route materialises the whole library on every call and
    /// filters in memory: 32 s for a root holding 853 items and 32 s for an empty one. One call
    /// per root would have made the insurance cost about 55 minutes across 104 roots; asked
    /// once on the common ancestor it costs those 32 s once. The database half answers the same
    /// question with one index range per stored root, so it does not care either way.
    /// </para>
    /// <para>
    /// The route refuses a bare root with 400. Libraries that share nothing but <c>/</c> never
    /// get that far - the fallback is noted here with its reason instead of being provoked.
    /// </para>
    /// </remarks>
    private static List<Entry>? FromRoute(
        JellyfinClient client, IReadOnlyList<string> roots, int firstStage, List<ScanFallback> fallbacks)
    {
        var ancestor = CommonAncestor(roots);
        if (ancestor is null)
        {
            fallbacks.Add(new ScanFallback("ItemsByPath", 3, "the libraries share no folder"));
            return null;
        }

        var rows = PluginRoute.Fetch<PathEntry>(
            client, "ItemsByPath", firstStage, fallbacks, "?path=" + Uri.EscapeDataString(ancestor));

        return rows?.Select(r => new Entry(r.Id, r.ItemType, r.Name, r.Path)).ToList();
    }

    /// <summary>
    /// The same items over HTTP, for a server without the plugin.
    /// </summary>
    /// <param name="context">The session and its texts.</param>
    /// <param name="lang">The window's texts.</param>
    /// <returns>Films, episodes, videos, audio and the series items.</returns>
    /// <remarks>
    /// The series items only for their names. One known difference to the route: v12 hides
    /// an alternate version and an owned part from every object-model query
    /// (<c>PrimaryVersionId</c>, <c>OwnerId</c>), so a tagged file name on one of those is seen
    /// by the database half and not here. It is the same filter that makes the library half of
    /// the route return 851 rows for one root where the database half returns 853
    /// (2026-09-23).
    /// </remarks>
    private static List<Entry> FromItems(ScanContext context, Lang lang)
    {
        context.State.Phase = lang.T("TabCodecTagPhase");
        return context.Session.Client.GetJson<ItemsResponse>(
                "/Items?Recursive=true&IncludeItemTypes=Series,Movie,Episode,Video,Audio&Fields=Path"
                + "&EnableImages=false&EnableUserData=false&Limit=200000"
                + JellyfinClient.NoBoxSetCollapse)
            .Items
            .Select(i => new Entry(i.Id, i.Type, i.Name, i.Path))
            .ToList();
    }

    /// <summary>
    /// The paths the media libraries are rooted at, as the server spells them.
    /// </summary>
    /// <param name="client">The server.</param>
    /// <returns>Every location of every library except the collections.</returns>
    /// <remarks>
    /// <para>
    /// Unlike the flatten tab, a failure here is not survivable. Without the roots there is no
    /// telling a release folder from the folders above it, so every row would point at the
    /// wrong place - the exception is left to reach the window.
    /// </para>
    /// <para>
    /// A <c>boxsets</c> library is left out. Its location is Jellyfin's own data directory
    /// (<c>/var/lib/jellyfin/…</c>), not media, and it holds no files - only the collection
    /// entries. Kept in, it was the one root outside the media mount: measured 2026-09-23, 8 of
    /// 9 libraries under one folder and the collections under <c>/var/lib</c>, so the folder
    /// they all share shrank to <c>/</c> and the route was never asked.
    /// </para>
    /// </remarks>
    private static List<string> LibraryRoots(JellyfinClient client)
        => client.GetJson<List<VirtualFolder>>("/Library/VirtualFolders")
            .Where(v => !string.Equals(v.CollectionType, "boxsets", StringComparison.OrdinalIgnoreCase))
            .SelectMany(v => v.Locations ?? [])
            .Where(p => !string.IsNullOrEmpty(p))
            .Select(Trim)
            .Distinct(StringComparer.Ordinal)
            .ToList();

    /// <summary>
    /// The deepest folder every library lies in.
    /// </summary>
    /// <param name="roots">The library locations.</param>
    /// <returns>That folder, or null when it would be a bare root or there are no roots.</returns>
    /// <remarks>
    /// Compared by whole segments, so <c>/a/b</c> and <c>/a/bc</c> share <c>/a</c> and not
    /// <c>/a/b</c> - the same anchoring on the separator the route itself uses.
    /// </remarks>
    private static string? CommonAncestor(IReadOnlyList<string> roots)
    {
        if (roots.Count == 0)
        {
            return null;
        }

        var split = roots.Select(r => r.Split(Separators)).ToList();
        var shared = 0;
        while (split.All(s => s.Length > shared)
               && split.All(s => string.Equals(s[shared], split[0][shared], StringComparison.Ordinal)))
        {
            shared++;
        }

        var separator = roots[0].Contains('/', StringComparison.Ordinal) ? '/' : '\\';
        var ancestor = string.Join(separator, split[0].Take(shared));
        return ancestor.Trim(Separators).Length == 0 ? null : ancestor;
    }

    /// <summary>
    /// Turns the items into one row per series or film.
    /// </summary>
    /// <param name="entries">Every item below the libraries.</param>
    /// <param name="roots">The library locations.</param>
    /// <param name="lang">The window's texts.</param>
    /// <returns>The rows, folder findings first.</returns>
    /// <remarks>
    /// <para>
    /// A pure function on purpose: the acceptance check feeds it an invented library, because
    /// the real one is being renamed out of this tab and cannot be relied on to hold a case.
    /// </para>
    /// <para>
    /// The release folder is the first folder below a library root, and only folders from there
    /// down are judged. <b>A library root is not a release</b>, and neither is anything above
    /// one: a root whose own name carried the tag would otherwise mark every entry in it.
    /// </para>
    /// </remarks>
    private static List<IScanRow> BuildRows(IEnumerable<Entry> entries, IReadOnlyList<string> roots, Lang lang)
    {
        // Longest first, so a library that sits inside another's folder claims its own items.
        var byLength = roots
            .Select(Trim)
            .Where(r => r.Length > 0)
            .Distinct(StringComparer.Ordinal)
            .OrderByDescending(r => r.Length)
            .ToList();

        var releases = new Dictionary<string, Release>(StringComparer.Ordinal);
        foreach (var entry in entries)
        {
            var path = entry.Path;
            if (string.IsNullOrEmpty(path))
            {
                continue;
            }

            var root = byLength.FirstOrDefault(r => path.Length > r.Length + 1
                                                    && path.StartsWith(r, StringComparison.Ordinal)
                                                    && Array.IndexOf(Separators, path[r.Length]) >= 0);
            if (root is null)
            {
                // The library root itself, or a path outside every library.
                continue;
            }

            var separator = path[root.Length];
            var segments = path[(root.Length + 1)..].Split(Separators);
            var folder = root + separator + segments[0];
            if (!releases.TryGetValue(folder, out var release))
            {
                release = new Release(folder);
                releases[folder] = release;
            }

            if (IsFile(entry.Type))
            {
                release.Files++;
                if (Tag.IsMatch(segments[^1]))
                {
                    release.FileHits++;
                }

                // Every folder on the way down, not only the release: a per-episode folder that
                // carries the tag is a folder to rename just the same.
                var walk = root;
                for (var i = 0; i < segments.Length - 1; i++)
                {
                    walk += separator + segments[i];
                    if (Tag.IsMatch(segments[i]))
                    {
                        release.TaggedFolders.Add(walk);
                    }
                }

                if (string.Equals(entry.Type, "Movie", StringComparison.Ordinal))
                {
                    release.FilmName ??= entry.Name;
                    release.FilmId ??= entry.Id;
                }
            }
            else if (string.Equals(entry.Type, "Series", StringComparison.Ordinal) && segments.Length == 1)
            {
                // The release folder as Jellyfin sees it. Its own name counts even when no episode
                // below it resolved - which is the very state the tag puts a series in.
                release.SeriesName ??= entry.Name;
                release.SeriesId ??= entry.Id;
                if (Tag.IsMatch(segments[0]))
                {
                    release.TaggedFolders.Add(folder);
                }
            }
        }

        return Finish(releases.Values.Where(r => r.TaggedFolders.Count > 0 || r.FileHits > 0).ToList(), lang);
    }

    /// <summary>
    /// Rolls the release folders up to one row per series or film.
    /// </summary>
    /// <param name="releases">The release folders with a finding.</param>
    /// <param name="lang">The window's texts.</param>
    /// <returns>The rows, folder findings first.</returns>
    /// <remarks>
    /// Grouped on the name Jellyfin gave the release. A series the tag has broken therefore
    /// stands on a row of its own, under the garbled name - which is where the work is. Where
    /// there is no name at all, the folder name stands in rather than an empty string, so two
    /// nameless releases do not fold into one row that adds up both.
    /// </remarks>
    private static List<IScanRow> Finish(List<Release> releases, Lang lang)
    {
        var rows = releases
            .GroupBy(r => r.SeriesName ?? r.FilmName ?? Leaf(r.Folder), StringComparer.Ordinal)
            .Select(g =>
            {
                // Ordered, because the row's numbers are sums over these folders and the one it
                // points at must not depend on enumeration order.
                var ordered = g.OrderBy(r => r.Folder, StringComparer.Ordinal).ToList();
                var folders = ordered.Sum(r => r.TaggedFolders.Count);
                var fileHits = ordered.Sum(r => r.FileHits);

                return new Row
                {
                    ItemId = ordered
                        .Select(r => r.SeriesId ?? r.FilmId)
                        .FirstOrDefault(id => !string.IsNullOrEmpty(id)) ?? string.Empty,
                    Series = g.Key,
                    Finding = lang.T("TabCodecTagFinding", folders, fileHits, ordered.Sum(r => r.Files)),
                    JellyfinFolder = ordered[0].Folder,
                    MoreFolders = ordered.Skip(1).Select(r => r.Folder).ToList(),
                    Rank = folders > 0 ? 0 : 1,
                    SortKey = SortKey(folders + fileHits)
                };
            })
            .ToList();

        var folderCount = rows.Count(r => r.Rank == 0);
        var fileCount = rows.Count(r => r.Rank == 1);
        var folderTitle = lang.T("TabCodecTagGroupFolder", folderCount);
        var fileTitle = lang.T("TabCodecTagGroupFile", fileCount);

        // An empty group has to stay visible: a missing header reads exactly like a check that
        // was never made, and WPF drops empty groups.
        if (folderCount == 0) { rows.Add(Placeholder(folderTitle, 0, lang)); }
        if (fileCount == 0) { rows.Add(Placeholder(fileTitle, 1, lang)); }

        var folderFormat = lang.T("TabCodecTagGroupFolder", GroupHeading.CountSlot);
        var fileFormat = lang.T("TabCodecTagGroupFile", GroupHeading.CountSlot);
        foreach (var row in rows)
        {
            var inFolder = row.Rank == 0;
            row.Group = inFolder ? folderTitle : fileTitle;
            row.GroupFormat = inFolder ? folderFormat : fileFormat;
            row.GroupTotal = inFolder ? folderCount : fileCount;
        }

        return rows
            .OrderBy(r => r.Rank)
            .ThenBy(r => r.SortKey, StringComparer.Ordinal)
            .ThenBy(r => r.Series, StringComparer.CurrentCultureIgnoreCase)
            .Cast<IScanRow>()
            .ToList();
    }

    /// <summary>Whether an item is a file rather than a container.</summary>
    /// <param name="type">The short type name.</param>
    /// <returns>True for films, episodes, videos and audio.</returns>
    /// <remarks>
    /// <c>Video</c> and <c>Audio</c> belong here, not just films and episodes: the second part
    /// of a stacked episode is a <c>Video</c> row of its own in the database, and so are the
    /// extras - a tagged name on either is a file name to rename all the same.
    /// </remarks>
    private static bool IsFile(string? type)
        => string.Equals(type, "Movie", StringComparison.Ordinal)
           || string.Equals(type, "Episode", StringComparison.Ordinal)
           || string.Equals(type, "Video", StringComparison.Ordinal)
           || string.Equals(type, "Audio", StringComparison.Ordinal);

    /// <summary>Most tagged names first - the biggest renaming job.</summary>
    /// <param name="names">Tagged folder and file names on the row.</param>
    /// <returns>A key that sorts as a number in a string column.</returns>
    private static string SortKey(int names)
        => (999999 - names).ToString("D6", System.Globalization.CultureInfo.InvariantCulture);

    /// <summary>Holds an empty group open.</summary>
    /// <param name="group">The group title, count included.</param>
    /// <param name="rank">Which group it belongs to.</param>
    /// <param name="lang">The window's texts.</param>
    /// <returns>The placeholder row.</returns>
    private static Row Placeholder(string group, int rank, Lang lang) => new()
    {
        Group = group,
        Rank = rank,
        Finding = lang.T("TabCodecTagEmpty"),
        IsPlaceholder = true
    };

    /// <summary>Drops a trailing separator so two spellings of one folder compare equal.</summary>
    /// <param name="path">The path to trim.</param>
    /// <returns>The path without its trailing separator.</returns>
    private static string Trim(string path) => path.TrimEnd(Separators);

    /// <summary>The last segment of a path, for a release with no name on it.</summary>
    /// <param name="path">The release folder.</param>
    /// <returns>Its folder name.</returns>
    private static string Leaf(string path)
    {
        var trimmed = Trim(path);
        var cut = trimmed.LastIndexOfAny(Separators);
        return cut >= 0 && cut < trimmed.Length - 1 ? trimmed[(cut + 1)..] : trimmed;
    }

    /// <summary>One item, whichever stage delivered it.</summary>
    /// <param name="Id">The item id.</param>
    /// <param name="Type">The short type name - <c>Series</c>, <c>Movie</c>, <c>Episode</c>, ….</param>
    /// <param name="Name">The name Jellyfin gave it.</param>
    /// <param name="Path">Its path as the server spells it.</param>
    private sealed record Entry(string? Id, string? Type, string? Name, string? Path);

    /// <summary>What one release folder holds.</summary>
    /// <param name="folder">The release folder.</param>
    private sealed class Release(string folder)
    {
        public string Folder { get; } = folder;

        /// <summary>Tagged folders at or below the release, as full paths.</summary>
        public HashSet<string> TaggedFolders { get; } = new(StringComparer.Ordinal);

        public int Files { get; set; }

        public int FileHits { get; set; }

        public string? SeriesName { get; set; }

        public string? SeriesId { get; set; }

        public string? FilmName { get; set; }

        public string? FilmId { get; set; }
    }

    /// <summary>One row of the plugin's path route.</summary>
    private sealed class PathEntry
    {
        public string? Id { get; set; }

        public string? ItemType { get; set; }

        public string? Name { get; set; }

        public string? Path { get; set; }
    }

    private sealed class VirtualFolder
    {
        public string? CollectionType { get; set; }

        public List<string>? Locations { get; set; }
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
}
