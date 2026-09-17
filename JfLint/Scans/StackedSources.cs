#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Net.Http;

namespace JfLint.Scans;

/// <summary>
/// The files behind the episodes Jellyfin folded into one item, and which of them belong there.
/// </summary>
/// <remarks>
/// <para>
/// Jellyfin 12 stacks several files onto one episode by itself and then hides the extra ones
/// from every object-model query (<c>ApplyGeneralFiltering</c> drops rows with a
/// <c>PrimaryVersionId</c>). They are still reachable, just not as items: the surviving item
/// lists them in <c>MediaSources</c>.
/// </para>
/// <para>
/// <b>Two tabs need this and they need OPPOSITE halves of it</b>, which is why it lives here
/// rather than in either of them. The duplicates fallback wants the files that really are the
/// same episode; the folded-episode check wants the ones that are not. One rule, one place -
/// two copies of it could drift apart, and then the two tabs would disagree about the same
/// file while both looked right.
/// </para>
/// <para>
/// <b>The rule: a source belongs to the item when its own file name names the item's season
/// and episode.</b> Measured 2026-09-17 over all 22 stacked items on the reference library:
/// of the 80 files behind them, 42 name the number and the duplicates route reports every one
/// of them; 38 do not, and it reports none. No exception in either direction.
/// </para>
/// <para>
/// The counter-example the rule exists for is <c>9-1-1</c> season 2: E01 carries <b>18</b>
/// sources, <c>…-201</c> through <c>…-218</c> - an entire season folded into one item, and
/// seventeen episodes that cannot be played on their own.
/// </para>
/// </remarks>
public static class StackedSources
{
    /// <summary>
    /// One file on disk behind a stacked episode.
    /// </summary>
    /// <param name="Path">Where it sits.</param>
    /// <param name="Size">Bytes, when the source reported them.</param>
    /// <param name="Width">Pixels across, from this file's own video stream.</param>
    /// <param name="Height">Pixels down, from this file's own video stream.</param>
    /// <param name="Confirms">Whether its name names the item's season and episode.</param>
    public sealed record StackedFile(string Path, long? Size, int? Width, int? Height, bool Confirms);

    /// <summary>
    /// One episode item that holds more than one file.
    /// </summary>
    /// <param name="Id">The surviving item.</param>
    /// <param name="SeriesName">Its series, as Jellyfin names it.</param>
    /// <param name="Season">The season it sits in.</param>
    /// <param name="Episode">The number it carries.</param>
    /// <param name="OwnPath">The file the item itself points at.</param>
    /// <param name="Files">Every file behind it, its own included.</param>
    public sealed record Stack(
        string Id,
        string? SeriesName,
        int? Season,
        int? Episode,
        string OwnPath,
        IReadOnlyList<StackedFile> Files)
    {
        /// <summary>Gets the files that really are this episode - its own always among them.</summary>
        public IEnumerable<StackedFile> Belonging
            => Files.Where(f => f.Confirms
                                || string.Equals(f.Path, OwnPath, StringComparison.OrdinalIgnoreCase));

        /// <summary>Gets the files whose name names a DIFFERENT episode, or none at all.</summary>
        /// <remarks>
        /// The item's own file is never here, confirmed or not. It exists and it is reachable;
        /// a release group that numbers its files <c>-201</c> must not lose a real episode to
        /// this rule.
        /// </remarks>
        public IEnumerable<StackedFile> Foreign
            => Files.Where(f => !f.Confirms
                                && !string.Equals(f.Path, OwnPath, StringComparison.OrdinalIgnoreCase));
    }

    /// <summary>
    /// Resolves the given episode items into their files.
    /// </summary>
    /// <param name="client">The server.</param>
    /// <param name="ids">The items whose <c>MediaSourceCount</c> is above one.</param>
    /// <returns>Item id to its stack, empty when nothing was asked for or the call failed.</returns>
    /// <remarks>
    /// <para>
    /// Asked in a second call on purpose: <c>Fields=MediaSources</c> over every episode costs
    /// 205 s against 45 s, while <c>MediaSourceCount</c> rides along in the caller's bulk query
    /// for free (45.7 s against 44.6 s). On the reference library that leaves 22 items, which is
    /// one request.
    /// </para>
    /// <para>
    /// Chunked, because the ids go into the query string. A failure is NOT fatal: the caller
    /// then sees no stacks, which is the behaviour it had before this existed - the tab degrades
    /// to the old answer rather than to no answer.
    /// </para>
    /// </remarks>
    public static Dictionary<string, Stack> Fetch(JellyfinClient client, IEnumerable<string> ids)
    {
        var result = new Dictionary<string, Stack>(StringComparer.Ordinal);
        var wanted = ids.Where(i => !string.IsNullOrEmpty(i)).Distinct(StringComparer.Ordinal).ToList();
        if (wanted.Count == 0)
        {
            return result;
        }

        for (var offset = 0; offset < wanted.Count; offset += 100)
        {
            List<StackedItem> detailed;
            try
            {
                detailed = client.GetJson<ItemsResponse>(
                    "/Items?Ids=" + string.Join(",", wanted.Skip(offset).Take(100))
                    + "&Fields=MediaSources&EnableImages=false").Items;
            }
            catch (HttpRequestException ex)
            {
                if (JellyfinClient.IsAuthFailure(ex))
                {
                    throw;
                }

                Log.Warn("could not read media sources (" + ex.Message
                         + ") - files folded into another episode will be missing from this run");
                return result;
            }

            foreach (var item in detailed)
            {
                if (item.Id is null || item.MediaSources is null || !item.IndexNumber.HasValue)
                {
                    continue;
                }

                var own = item.Path ?? string.Empty;
                var wantedNumber = (Season: item.ParentIndexNumber ?? 0, Episode: item.IndexNumber.Value);
                var files = item.MediaSources
                    .Where(s => !string.IsNullOrEmpty(s.Path))
                    .Select(s =>
                    {
                        var video = s.MediaStreams?
                            .FirstOrDefault(t => string.Equals(t.Type, "Video", StringComparison.Ordinal));
                        return new StackedFile(
                            s.Path!, s.Size, video?.Width, video?.Height,
                            NumberInName(s.Path!) == wantedNumber);
                    })
                    .ToList();
                if (files.Count > 1)
                {
                    result[item.Id] = new Stack(
                        item.Id, item.SeriesName, item.ParentIndexNumber, item.IndexNumber, own, files);
                }
            }
        }

        return result;
    }

    /// <summary>
    /// The season and episode a file NAMES, or null when it names none.
    /// </summary>
    /// <param name="path">The file.</param>
    /// <returns>Season and episode as the name spells them.</returns>
    public static (int Season, int Episode)? NumberInName(string path)
    {
        var leaf = path.Split('/', '\\').LastOrDefault() ?? string.Empty;
        var m = SeasonEpisode.Match(leaf);
        return m.Success
            ? (int.Parse(m.Groups[1].Value, CultureInfo.InvariantCulture),
               int.Parse(m.Groups[2].Value, CultureInfo.InvariantCulture))
            : null;
    }

    private static readonly System.Text.RegularExpressions.Regex SeasonEpisode = new(
        @"[sS](\d{1,3})[eE](\d{1,3})",
        System.Text.RegularExpressions.RegexOptions.Compiled);

    private sealed class ItemsResponse
    {
        public List<StackedItem> Items { get; set; } = [];
    }

    private sealed class StackedItem
    {
        public string? Id { get; set; }

        public string? Path { get; set; }

        public string? SeriesName { get; set; }

        public int? IndexNumber { get; set; }

        public int? ParentIndexNumber { get; set; }

        public List<MediaSourceInfo>? MediaSources { get; set; }
    }

    private sealed class MediaSourceInfo
    {
        public string? Path { get; set; }

        public long? Size { get; set; }

        public List<MediaStreamInfo>? MediaStreams { get; set; }
    }

    private sealed class MediaStreamInfo
    {
        public string? Type { get; set; }

        public int? Width { get; set; }

        public int? Height { get; set; }
    }
}
