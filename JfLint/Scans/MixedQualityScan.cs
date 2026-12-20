#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text.RegularExpressions;

namespace JfLint.Scans;

/// <summary>
/// A series whose release folders do not all sit at the same quality level.
/// </summary>
/// <remarks>
/// <para>
/// The gap this fills was named in <see cref="MediaTagScan"/> before it was written: the tier
/// check is movies only, because letting episodes in produced 1,084 rows against 13 - a folder
/// is chosen once for a whole run and its episodes vary, so per-episode is the wrong unit. The
/// comment there ends "what WOULD work for series is a row per series rather than per episode",
/// and this is that.
/// </para>
/// <para>
/// It answers a different question from the tier check, which is why it is a third tab rather
/// than a third group. The tier check asks whether a file matches the folder it was FILED in -
/// a mistake, repaired by moving it. This asks whether a series is INTERNALLY inconsistent,
/// which is not a mistake at all: it is the normal state of a series bought season by season,
/// and the repair is to obtain a better release, or to decide none exists.
/// </para>
/// <para>
/// Grouping is on the series' effective provider key rather than on the item, and that is the
/// whole point. Nine folders of one series are nine <c>Series</c> items; grouping by item id
/// would give nine findings of one tier each and therefore no finding at all. The key follows
/// Jellyfin's own rule from <c>Series.GetUserDataKeys</c> - Custom, then Tvdb, then Imdb, each
/// inserted at the front, so the last one inserted wins.
/// </para>
/// </remarks>
internal static class MixedQualityScan
{
    /// <summary>One video file, reduced to what this check needs.</summary>
    /// <param name="Path">Where it lives on the server.</param>
    /// <param name="Width">Stored width in pixels.</param>
    /// <param name="Height">Stored height in pixels.</param>
    internal readonly record struct Video(string Path, int Width, int Height);

    /// <summary>One series folder, reduced to what this check needs.</summary>
    /// <param name="Path">The folder, as the server sees it.</param>
    /// <param name="Name">What the library calls the series.</param>
    /// <param name="Key">Its effective grouping key, or null when it has none.</param>
    /// <param name="Id">
    /// The library entry for THIS folder, so the row can link to it. Nine folders are nine
    /// <c>Series</c> items merged into one page, so any of them opens the same page - the one
    /// carried here is the folder the row points at, which keeps the link and the path talking
    /// about the same copy.
    /// </param>
    internal readonly record struct SeriesFolder(string Path, string Name, string? Key, string Id);

    /// <summary>
    /// The season a release folder holds, when its name says so.
    /// </summary>
    /// <remarks>
    /// Only <c>.Sxx.</c>, deliberately not a looser pattern. A folder that does not say is
    /// reported by count instead of by season - saying "S03-S09" when the folders never claimed
    /// a season would be inventing the very fact the reader wants to act on.
    /// </remarks>
    private static readonly Regex SeasonToken = new(@"[.\s]S(\d{1,2})[.\s]", RegexOptions.Compiled);

    /// <summary>Lists series whose folders sit at more than one quality level.</summary>
    /// <param name="videos">Every episode file with its dimensions.</param>
    /// <param name="folders">Every series folder with its grouping key.</param>
    /// <param name="band">The quality band of a picture - <see cref="MediaTagScan"/> owns the rule.</param>
    /// <param name="rank">How the bands order, low to high.</param>
    /// <param name="lang">The texts.</param>
    /// <returns>One row per affected series.</returns>
    public static List<Row> Rows(
        IReadOnlyList<Video> videos,
        IReadOnlyList<SeriesFolder> folders,
        Func<int, int, string> band,
        Func<string, int> rank,
        Lang lang)
    {
        // Longest path first, so a nested folder wins over its parent. Without that a series
        // whose folder happens to sit inside another series' folder would be attributed upwards.
        var byPath = folders
            .Where(f => !string.IsNullOrEmpty(f.Path) && f.Key is not null)
            .OrderByDescending(f => f.Path.Length)
            .ToList();

        var lookup = byPath.ToDictionary(f => Normalise(f.Path), f => f, StringComparer.OrdinalIgnoreCase);

        // key -> band -> the folders seen at that band
        var series = new Dictionary<string, SeriesTally>(StringComparer.Ordinal);

        foreach (var video in videos)
        {
            if (video.Width <= 0 || video.Height <= 0) { continue; }

            var folder = FindFolder(video.Path, lookup);
            if (folder is not { } owner) { continue; }

            if (!series.TryGetValue(owner.Key!, out var tally))
            {
                tally = new SeriesTally(owner.Name);
                series[owner.Key!] = tally;
            }

            tally.Add(band(video.Width, video.Height), owner);
        }

        var rows = new List<Row>();
        foreach (var entry in series)
        {
            var tally = entry.Value;
            if (tally.Bands.Count < 2) { continue; }

            var ordered = tally.Bands
                .OrderByDescending(b => rank(b.Key))
                .ToList();

            var spread = rank(ordered[0].Key) - rank(ordered[^1].Key);

            // The LOWEST band's folder, because that is the one being replaced. A path that
            // sends the reader to the copy that is already fine would be worse than none.
            var worst = ordered[^1].Value.Values.First();

            rows.Add(new Row
            {
                TabKey = "MixedQuality",
                Series = tally.Name,
                Finding = string.Join(
                    " · ",
                    ordered.Select(b => lang.T("TabMixedQualityPart", b.Key, Describe(b.Value.Values)))),

                // The whole path, not the folder's name. It was the name until 2026-09-02, which
                // reads the same in a trimmed column and is not the same thing at all: opening the
                // row in Explorer maps a PATH, and a bare name maps to nothing. Found by the
                // acceptance check asking whether every row of this scan links to its item.
                JellyfinFolder = worst.Path,
                ItemId = worst.Id,

                // Two steps or more first: 480p beside 2160p is a different errand from 1080p
                // beside 720p, and it is the one worth doing tonight.
                Rank = spread >= 2 ? 0 : 1,
                SortKey = tally.Name,

                // What a "no better release exists" decision is filed under. The grouping key
                // rather than a path, because this row IS several folders - and the name beside
                // it as a fallback for the day the key moves, which adding a customid does.
                DecisionKey = entry.Key,
                FallbackKey = tally.Name
            });
        }

        return rows;
    }

    /// <summary>Walks up a file's path until it reaches a known series folder.</summary>
    /// <param name="path">The video file.</param>
    /// <param name="lookup">Series folders by normalised path.</param>
    /// <returns>The folder that owns it, or null.</returns>
    /// <remarks>
    /// Walking rather than taking the parent directly, because 3,958 of 26,033 episodes in this
    /// library are one level deeper than their series folder - a season subfolder, or one folder
    /// per episode. Measured 2026-09-02; matching only the parent would silently drop 15 % of
    /// the library and report a smaller, cleaner-looking answer.
    /// </remarks>
    private static SeriesFolder? FindFolder(string path, Dictionary<string, SeriesFolder> lookup)
    {
        var current = Normalise(path);
        for (var depth = 0; depth < 6; depth++)
        {
            var cut = current.LastIndexOf('/', StringComparison.Ordinal);
            if (cut <= 0) { return null; }

            current = current[..cut];
            if (lookup.TryGetValue(current, out var folder)) { return folder; }
        }

        return null;
    }

    private static string Normalise(string path) => path.Replace('\\', '/').TrimEnd('/');

    private static string Leaf(string path)
    {
        var n = Normalise(path);
        var cut = n.LastIndexOf('/', StringComparison.Ordinal);
        return cut < 0 ? n : n[(cut + 1)..];
    }

    /// <summary>
    /// Says which folders a band covers - by season where the names say so, else by count.
    /// </summary>
    /// <param name="folders">The folders at that band.</param>
    /// <returns>Something like <c>S03-S09</c>, or <c>7x</c>.</returns>
    private static string Describe(IEnumerable<SeriesFolder> folders)
    {
        // By NAME, distinct: the same release folder can appear under two roots, and counting
        // it twice would say "8x" where the reader can see seven.
        var names = new SortedSet<string>(folders.Select(f => Leaf(f.Path)), StringComparer.Ordinal);

        var seasons = new SortedSet<int>();
        foreach (var name in names)
        {
            var m = SeasonToken.Match(name);
            if (!m.Success) { return string.Create(CultureInfo.InvariantCulture, $"{names.Count}x"); }

            seasons.Add(int.Parse(m.Groups[1].Value, CultureInfo.InvariantCulture));
        }

        if (seasons.Count != names.Count)
        {
            return string.Create(CultureInfo.InvariantCulture, $"{names.Count}x");
        }

        return string.Join(", ", Ranges(seasons));
    }

    /// <summary>Collapses consecutive numbers, so nine seasons do not print as nine tokens.</summary>
    /// <param name="numbers">The season numbers, ascending and distinct.</param>
    /// <returns>Runs as <c>S03-S09</c>, singles as <c>S01</c>.</returns>
    private static IEnumerable<string> Ranges(SortedSet<int> numbers)
    {
        var list = numbers.ToList();
        var start = 0;
        for (var i = 1; i <= list.Count; i++)
        {
            if (i < list.Count && list[i] == list[i - 1] + 1) { continue; }

            yield return start == i - 1
                ? string.Create(CultureInfo.InvariantCulture, $"S{list[start]:00}")
                : string.Create(CultureInfo.InvariantCulture, $"S{list[start]:00}-S{list[i - 1]:00}");

            start = i;
        }
    }

    private sealed class SeriesTally(string name)
    {
        public string Name { get; } = name;

        /// <summary>Band, then the folders at it, keyed and ordered by their full path.</summary>
        /// <remarks>
        /// By path rather than by name, so "the first one" is the same folder on every run: two
        /// release folders under different roots can carry the same name, and a dictionary keyed
        /// on that would drop one of them and pick between the rest by whichever episode the
        /// media pass happened to return first.
        /// </remarks>
        public Dictionary<string, SortedDictionary<string, SeriesFolder>> Bands { get; } =
            new(StringComparer.Ordinal);

        public void Add(string band, SeriesFolder folder)
        {
            if (!Bands.TryGetValue(band, out var set))
            {
                set = new SortedDictionary<string, SeriesFolder>(StringComparer.Ordinal);
                Bands[band] = set;
            }

            set[folder.Path] = folder;
        }
    }
}
