#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Net.Http;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace JfLint.Scans;

/// <summary>
/// One gap in a film series, or one film that is not in its own collection.
/// </summary>
/// <param name="Group">Which of the two groups this belongs to.</param>
/// <param name="Rank">0 for the local inconsistency, 1 for the incomplete series.</param>
/// <param name="Collection">What the collection is called.</param>
/// <param name="Subject">The missing part, or the film that is not filed.</param>
/// <param name="Stock">"2 of 4", or the collection's own name for the other group.</param>
/// <param name="Year">The missing part's year, empty when the page does not say.</param>
/// <param name="Path">A folder of a part that IS here, so "open folder" has a target.</param>
/// <param name="GroupTotal">How many rows the group holds before any filter.</param>
public sealed record CollectionRow(
    string Group,
    int Rank,
    string Collection,
    string Subject,
    string Stock,
    string Year,
    string Path,
    int GroupTotal) : IScanRow
{
    /// <summary>Gets null: this tab groups once.</summary>
    public string? Group2 => null;

    /// <summary>Gets false: this tab has no placeholders.</summary>
    public bool IsPlaceholder => false;

    /// <summary>Gets the heading with its count left open, for redrawing under a filter.</summary>
    public string? GroupFormat { get; init; }
}

/// <summary>
/// Film series with parts missing, and films not filed in their own collection.
/// </summary>
/// <remarks>
/// <para>
/// TWO questions in one tab, and they are answered from different places - which is the whole
/// reason this check needed thinking about rather than writing.
/// </para>
/// <para>
/// <b>Group 0 is local and instant.</b> A film carries <c>TmdbCollection</c>, the matching
/// BoxSet exists in the library, and the film is not among its children. Nothing external is
/// involved; Jellyfin contradicts itself and both halves of the contradiction are here.
/// </para>
/// <para>
/// <b>Group 1 cannot be asked of Jellyfin at all</b>, and that was worth measuring before
/// building: <c>POST /Items/RemoteSearch/BoxSet</c> answers with <c>Name</c>,
/// <c>ProviderIds</c> and <c>ImageUrl</c> - no member list - and
/// <c>api.themoviedb.org/3/collection/{id}</c> without a key answers 401. Jellyfin never loads
/// a collection's full cast of films; it only ever files the ones it has. So the parts list
/// comes from the collection's public page, and that is a deliberate outside dependency rather
/// than an oversight.
/// </para>
/// <para>
/// <b>Hence the cache, and hence the button.</b> About 0.9 s per collection page and a few
/// hundred collections is minutes, which is why this tab has a start button like the two other
/// expensive ones. The list of films in a series changes when a sequel is announced, so a
/// cached answer is good for weeks; entries older than <see cref="CacheDays"/> are re-fetched
/// and everything else is read from disk, which makes every run after the first one instant.
/// </para>
/// <para>
/// <b>Not every collection without a BoxSet is a defect.</b> The TMDb Box Sets plugin only
/// creates one once two of its films are here, so a single owned film out of five has no
/// BoxSet at all - and THAT is the interesting row, not a fault in the library. Group 1 is
/// therefore keyed on the collection id the films carry, not on the BoxSets that exist.
/// </para>
/// </remarks>
public static class IncompleteCollectionScan
{
    /// <summary>How long a fetched parts list is trusted.</summary>
    /// <remarks>
    /// A series gains a film every few years. Thirty days is short enough that an announced
    /// sequel turns up within a month and long enough that the tab is free almost always.
    /// </remarks>
    private const int CacheDays = 30;

    /// <summary>
    /// The film cards on a collection page: the id sits in the link, the title in the poster.
    /// </summary>
    /// <remarks>
    /// Eiched against three collections of known size on 2026-09-10 - A Quiet Place 3, Star
    /// Wars 9, James Bond 27 - because a parser that finds SOME of the parts would report
    /// films as missing that are not. A count that is too low here is indistinguishable from a
    /// gap in the library, which is exactly the answer this tab exists to give.
    /// </remarks>
    private static readonly Regex PartOnPage = new(
        @"(?s)href=""/movie/(\d+)[^""]*""(.{0,400}?)alt=""([^""]*)""", RegexOptions.Compiled);

    private static readonly HttpClient Web = CreateClient();

    /// <summary>
    /// Lists the gaps in every film series the library touches.
    /// </summary>
    /// <param name="context">The session and progress.</param>
    /// <returns>One row per missing part, and one per film not filed in its collection.</returns>
    public static IReadOnlyList<IScanRow> Run(ScanContext context)
    {
        var client = context.Session.Client;
        var lang = context.Session.Lang;
        var state = context.State;
        var user = context.Session.UserId;

        // With the user context, deliberately. Without it Jellyfin 12 answers a movie library
        // 651 films short and mixes BoxSets into IncludeItemTypes=Movie - the BoxSets would
        // then be counted as films that belong to a collection, which is nonsense twice over.
        var movies = client.GetJson<ItemsResponse>(
                "/Items?Recursive=true&IncludeItemTypes=Movie&Fields=Path,ProviderIds"
                + "&EnableImages=false&Limit=200000&userId=" + user)
            .Items;

        var boxSets = client.GetJson<ItemsResponse>(
                "/Items?Recursive=true&IncludeItemTypes=BoxSet&Fields=ProviderIds"
                + "&EnableImages=false&Limit=200000&userId=" + user)
            .Items;

        var owned = new HashSet<string>(StringComparer.Ordinal);
        var byCollection = new Dictionary<string, List<Item>>(StringComparer.Ordinal);
        foreach (var movie in movies)
        {
            var tmdb = Id(movie, "Tmdb");
            if (tmdb is not null)
            {
                owned.Add(tmdb);
            }

            var collection = Id(movie, "TmdbCollection");
            if (collection is null)
            {
                continue;
            }

            if (!byCollection.TryGetValue(collection, out var list))
            {
                list = [];
                byCollection[collection] = list;
            }

            list.Add(movie);
        }

        var rows = new List<CollectionRow>();
        rows.AddRange(Unfiled(client, boxSets, byCollection, user, lang));

        state.Total = Math.Max(byCollection.Count, 1);
        state.Done = 0;
        state.Phase = lang.T("PhaseRows");

        var cache = CollectionCache.Load();
        var gaps = new List<CollectionRow>();
        foreach (var (collectionId, films) in byCollection.OrderBy(p => p.Key, StringComparer.Ordinal))
        {
            state.Advance();

            var parts = cache.Parts(collectionId);
            if (parts is null)
            {
                continue;
            }

            var missing = parts.Films.Where(f => !owned.Contains(f.Id)).ToList();
            if (missing.Count == 0)
            {
                continue;
            }

            var here = parts.Films.Count - missing.Count;

            // A part list that says the library holds NONE of them is the parser having failed
            // or the collection having been renumbered - either way the row would claim every
            // film is missing, so it is dropped rather than shown. The films are demonstrably
            // here; they carry this very collection id.
            if (here == 0)
            {
                continue;
            }

            var stock = string.Format(
                CultureInfo.InvariantCulture, "{0}/{1}", here, parts.Films.Count);
            var anchor = films.Select(f => f.Path).FirstOrDefault(p => !string.IsNullOrEmpty(p)) ?? string.Empty;

            foreach (var film in missing)
            {
                gaps.Add(new CollectionRow(
                    Group: string.Empty,
                    Rank: 1,
                    Collection: parts.Name,
                    Subject: film.Title,
                    Stock: stock,
                    Year: film.Year,
                    Path: FolderOf(anchor),
                    GroupTotal: 0));
            }
        }

        cache.Save();

        rows.AddRange(Heading(gaps, lang.T("CollGapGroup")));
        return rows
            .OrderBy(r => r.Rank)
            .ThenBy(r => r.Collection, StringComparer.CurrentCultureIgnoreCase)
            .ThenBy(r => r.Subject, StringComparer.CurrentCultureIgnoreCase)
            .ToList();
    }

    /// <summary>
    /// Finds films whose collection exists here and which are not in it.
    /// </summary>
    /// <param name="client">The server.</param>
    /// <param name="boxSets">Every collection in the library.</param>
    /// <param name="byCollection">The films, keyed by the collection id they carry.</param>
    /// <param name="user">Whose view.</param>
    /// <param name="lang">For the group heading.</param>
    /// <returns>One row per unfiled film.</returns>
    /// <remarks>
    /// This half needs nothing from outside and would be worth a tab on its own. It found four
    /// rows on this library, all of one collection - the sort of thing that stays invisible
    /// because both the film and the collection look perfectly fine on their own page.
    /// </remarks>
    private static List<CollectionRow> Unfiled(
        JellyfinClient client,
        List<Item> boxSets,
        Dictionary<string, List<Item>> byCollection,
        string user,
        Lang lang)
    {
        var setByTmdb = new Dictionary<string, Item>(StringComparer.Ordinal);
        foreach (var set in boxSets)
        {
            var tmdb = Id(set, "Tmdb");
            if (tmdb is not null)
            {
                setByTmdb[tmdb] = set;
            }
        }

        var found = new List<CollectionRow>();
        foreach (var (collectionId, films) in byCollection)
        {
            if (!setByTmdb.TryGetValue(collectionId, out var set) || set.Id is null)
            {
                continue;
            }

            var members = new HashSet<string>(
                client.GetJson<ItemsResponse>(
                        "/Items?ParentId=" + set.Id + "&EnableImages=false&Limit=2000&userId=" + user)
                    .Items.Select(i => i.Id ?? string.Empty),
                StringComparer.Ordinal);

            foreach (var film in films.Where(f => f.Id is not null && !members.Contains(f.Id)))
            {
                found.Add(new CollectionRow(
                    Group: string.Empty,
                    Rank: 0,
                    Collection: set.Name ?? string.Empty,
                    Subject: film.Name ?? string.Empty,
                    Stock: string.Empty,
                    Year: string.Empty,
                    Path: FolderOf(film.Path ?? string.Empty),
                    GroupTotal: 0));
            }
        }

        return Heading(found, lang.T("CollUnfiledGroup"));
    }

    /// <summary>Stamps a finished group's heading and total onto its rows.</summary>
    /// <param name="rows">The rows of one group.</param>
    /// <param name="text">The heading, without its count.</param>
    /// <returns>The same rows, with the heading filled in.</returns>
    private static List<CollectionRow> Heading(List<CollectionRow> rows, string text)
    {
        var format = text + " (" + GroupHeading.CountSlot + ")";
        var heading = text + " (" + rows.Count.ToString(CultureInfo.InvariantCulture) + ")";
        return rows
            .Select(r => r with { Group = heading, GroupTotal = rows.Count, GroupFormat = format })
            .ToList();
    }

    /// <summary>Reads one provider id, or null when the item does not carry it.</summary>
    /// <param name="item">The film or collection.</param>
    /// <param name="key">Which id.</param>
    /// <returns>The value, or null. An empty value counts as absent.</returns>
    /// <remarks>
    /// Jellyfin leaves a missing field OUT rather than sending null, and it also sends
    /// <c>key=""</c> for "has this provider at all" - which would group every such film under
    /// one imaginary collection.
    /// </remarks>
    private static string? Id(Item item, string key)
    {
        if (item.ProviderIds is null || !item.ProviderIds.TryGetValue(key, out var value))
        {
            return null;
        }

        return string.IsNullOrWhiteSpace(value) ? null : value;
    }

    /// <summary>Turns a film's path into the folder "open folder" should land on.</summary>
    /// <param name="path">The item's path, usually the video file.</param>
    /// <returns>The folder, or the path unchanged when it is one already.</returns>
    private static string FolderOf(string path)
    {
        var trimmed = path.TrimEnd('/', '\\');
        var cut = trimmed.LastIndexOfAny(['/', '\\']);
        return cut > 0 && trimmed.Contains('.', StringComparison.Ordinal) ? trimmed[..cut] : trimmed;
    }

    private static HttpClient CreateClient()
    {
        var web = new HttpClient { Timeout = TimeSpan.FromSeconds(20) };

        // The page is served to browsers; without this it answers differently.
        web.DefaultRequestHeaders.Add("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64)");
        return web;
    }

    /// <summary>One film of a collection, as the collection's page names it.</summary>
    /// <param name="Id">Its TMDB id.</param>
    /// <param name="Title">Its title in the language the page serves.</param>
    /// <param name="Year">Its year, empty when the page does not say.</param>
    internal sealed record Part(string Id, string Title, string Year);

    /// <summary>A collection's parts list as fetched, with the day it was fetched.</summary>
    /// <param name="Name">What the collection is called.</param>
    /// <param name="Films">Its films, in the order the page lists them.</param>
    /// <param name="FetchedUtc">When this was read, for ageing it out.</param>
    internal sealed record Parts(string Name, List<Part> Films, DateTime FetchedUtc);

    /// <summary>
    /// The parts lists on disk, so the second run of this tab costs nothing.
    /// </summary>
    private sealed class CollectionCache
    {
        private readonly Dictionary<string, Parts> _entries;
        private bool _dirty;
        private int _sinceSave;

        private CollectionCache(Dictionary<string, Parts> entries) => _entries = entries;

        private static string File_ => Path.Combine(Paths.Root, "Jellyfin-Lint-TmdbCollections.json");

        public static CollectionCache Load()
        {
            if (!System.IO.File.Exists(File_))
            {
                return new CollectionCache(new Dictionary<string, Parts>(StringComparer.Ordinal));
            }

            // A cache that cannot be read is rebuilt; it holds nothing that cannot be fetched
            // again. This is the one place in this file where swallowing is right, and it is
            // narrow on purpose - the alternative is a tab that never opens again because one
            // truncated write happened months ago.
            try
            {
                var text = System.IO.File.ReadAllText(File_);
                var parsed = JsonSerializer.Deserialize<Dictionary<string, Parts>>(text);
                return new CollectionCache(
                    parsed ?? new Dictionary<string, Parts>(StringComparer.Ordinal));
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or JsonException)
            {
                Log.Warn("collection cache unreadable (" + ex.Message + ") - rebuilding it");
                return new CollectionCache(new Dictionary<string, Parts>(StringComparer.Ordinal));
            }
        }

        public Parts? Parts(string collectionId)
        {
            if (_entries.TryGetValue(collectionId, out var cached)
                && (DateTime.UtcNow - cached.FetchedUtc).TotalDays < CacheDays)
            {
                return cached;
            }

            var fresh = Fetch(collectionId);
            if (fresh is null)
            {
                // Keep a stale entry rather than dropping the collection: last month's parts
                // list is a far better answer than none, and the alternative is that one
                // unreachable page silently removes a series from the tab.
                return cached;
            }

            _entries[collectionId] = fresh;
            _dirty = true;

            // Written along the way, not only at the end. The first run costs minutes, and a
            // cache that is saved once at the finish loses ALL of it to a closed window or a
            // cancelled scan - so the second attempt would be just as expensive as the first,
            // which is the one thing this cache exists to prevent. Every 25 pages is about
            // twenty seconds of work at risk instead of six minutes.
            if (++_sinceSave >= 25)
            {
                Save();
            }

            return fresh;
        }

        public void Save()
        {
            if (!_dirty)
            {
                return;
            }

            try
            {
                System.IO.File.WriteAllText(
                    File_, JsonSerializer.Serialize(_entries, new JsonSerializerOptions { WriteIndented = true }));
                _dirty = false;
                _sinceSave = 0;
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
            {
                Log.Warn("could not write the collection cache (" + ex.Message + ")");
            }
        }

        private static Parts? Fetch(string collectionId)
        {
            try
            {
                var url = "https://www.themoviedb.org/collection/" + collectionId;
                var html = Web.GetStringAsync(url).GetAwaiter().GetResult();

                var name = Regex.Match(html, "<title>([^<]*)</title>").Groups[1].Value;
                var cut = name.IndexOf(" &#8212;", StringComparison.Ordinal);
                if (cut > 0)
                {
                    name = name[..cut];
                }

                var seen = new HashSet<string>(StringComparer.Ordinal);
                var films = new List<Part>();
                foreach (Match m in PartOnPage.Matches(html))
                {
                    var id = m.Groups[1].Value;
                    if (!seen.Add(id))
                    {
                        continue;
                    }

                    films.Add(new Part(id, m.Groups[3].Value, string.Empty));
                }

                return films.Count == 0 ? null : new Parts(name.Trim(), films, DateTime.UtcNow);
            }
            catch (Exception ex) when (ex is HttpRequestException or System.Threading.Tasks.TaskCanceledException)
            {
                Log.Warn("collection " + collectionId + " could not be read (" + ex.Message + ")");
                return null;
            }
        }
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

        public Dictionary<string, string>? ProviderIds { get; set; }
    }
}
