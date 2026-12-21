#nullable enable

using System;
using System.Collections.Generic;
using System.Threading;

namespace JfLint.Scans;

/// <summary>
/// The library, fetched once for a whole sweep and read by every scan that needs it.
/// </summary>
/// <remarks>
/// <para>
/// Ten scans fetch the library in bulk, each with its own <c>Fields</c>. Measured 2026-09-18
/// against the live server: those ten queries cost <b>346.2 s</b> together, and one query
/// carrying the union of their fields costs <b>56.5 s</b> - an 84 % saving, and roughly the
/// whole cost of a sweep, which took 353.6 s.
/// </para>
/// <para>
/// <b>The cost runs with the ROW COUNT, not with the fields</b>, which is what makes sharing
/// work at all. Same 31,646 episodes: <c>Path</c> alone 33.2 s, nine fields 36.2 s - eight
/// extra fields for 3 s. Adding <c>Overview</c> puts 10.7 MB more on the wire and costs
/// <b>0.1 s</b>. Rows, meanwhile, are about 1.1 ms each: 1,872 movies come back in 0.6 s.
/// So a shared fetch may ask for every field anyone wants; it may NOT quietly grow its type
/// list.
/// </para>
/// <para>
/// <b><c>MediaStreams</c> is excluded and that is measured, not squeamishness</b>: adding it
/// took the episode query from 36.2 s to 154.2 s - <b>+118 s</b>, four times the rest put
/// together. Exactly one scan wants it, and that scan already has its own plugin route
/// (<c>MediaInfoDB</c>).
/// </para>
/// <para>
/// <b>Why there is no user context here, and why that is not an oversight.</b> On Jellyfin 12
/// a query with a user and one without return DIFFERENT SETS, in both directions - measured
/// the same day over all types:
/// </para>
/// <code>
/// without userId   Movie  1,669   Season 10,032   Series 1,668   total 48,292
/// with    userId   Movie  2,345   Season  1,897   Series   533   total 39,698
/// </code>
/// <para>
/// <b>That is TWO mechanisms, not one</b>, both keyed on the same <c>User is null</c> test and
/// pulling opposite ways - which is why the server-wide total looks like "without a user you
/// get more" and hides the movie loss completely. Read at tag v12.1 on 2026-09-18:
/// </para>
/// <code>
/// // Folder.CollapseBoxSetItems, line 1303 - reached ONLY when there is no user
/// return (queryHasMovies || queryHasSeries) &amp;&amp; AllowBoxSetCollapsing(query);
///
/// // BaseItemRepository.EnableGroupByPresentationUniqueKey, line 213
/// if (query.User is null) { return false; }
/// </code>
/// <para>
/// The first never reads <c>EnableGroupingMoviesIntoCollections</c>, which is OFF on this
/// server - so without a user 203 collections REPLACE their 676 member films, and the box-set
/// rows that turn up under <c>IncludeItemTypes=Movie</c> are those same collections, not a
/// separate type-filter defect. The second is why seasons and series stay unmerged: every
/// release folder keeps its own row.
/// </para>
/// <para>
/// <b>Only the first is a defect for us, and the query settles it</b> - see
/// <c>collapseBoxSetItems=false</c> below. Measured: the movie rows then match the user's view
/// by HASH over id, type, path and name, while the 1,668 series rows come back byte-identical
/// with and without the flag. The unmerged seasons are exactly what every path-based check
/// needs, so this snapshot stays user-less on purpose - and is now correct for movies too,
/// which is what lets a movie scan read it at all.
/// </para>
/// <para>
/// <b>Lifetime is one sweep.</b> A new one when a sweep begins; handed out only while that
/// sweep is open, so a single-tab refresh outside it gets none and asks for itself - which is
/// right twice over: there is nobody to share with, and pressing Refresh has to mean "ask
/// again", not "show me what you fetched a minute ago". The window keeps the old instance
/// until the next sweep replaces it, so "while that sweep is open" is decided in
/// <c>MainWindow.StartScan</c> and has to be read there before anything else sets the flag.
/// </para>
/// </remarks>
public sealed class LibrarySnapshot
{
    /// <summary>
    /// The types and fields every sharing scan reads from, in one place.
    /// </summary>
    /// <remarks>
    /// Deliberately NOT a parameter. A snapshot keyed on what each caller asked for would
    /// hand out one entry per field list and share nothing at all - which is the failure that
    /// looks like success, because every scan still gets correct rows.
    /// <para>
    /// <b><see cref="JellyfinClient.NoBoxSetCollapse"/> is load-bearing, not tidiness.</b>
    /// Without it this query returns 1,669 movies and 203 collection folders in their place;
    /// with it, 2,345 movies and no collection folders - and every other row byte-identical.
    /// The reason lives on the constant, so that all eleven call sites share one explanation
    /// rather than eleven copies of a literal nobody dares delete.
    /// </para>
    /// </remarks>
    private const string Query =
        "/Items?Recursive=true&IncludeItemTypes=Series,Season,Episode,Movie,Folder"
        + "&Fields=Path,SeriesName,SeriesId,ParentId,ProviderIds,Width,Height"
        + ",MediaSourceCount,Overview,ProductionYear"
        + "&EnableImages=false&EnableUserData=false&Limit=200000"
        + JellyfinClient.NoBoxSetCollapse;

    private readonly Lazy<IReadOnlyList<SnapshotItem>> _items;

    /// <summary>
    /// Initializes a new instance of the <see cref="LibrarySnapshot"/> class.
    /// </summary>
    /// <param name="client">The server to ask, when somebody does.</param>
    /// <remarks>
    /// Nothing is fetched here. A sweep that skips the slow scans may never need it, and a
    /// 56-second query nobody reads is worse than no sharing at all.
    /// <para>
    /// <see cref="LazyThreadSafetyMode.ExecutionAndPublication"/> rather than the default,
    /// and it is the whole point: the scans run in parallel and would otherwise each start
    /// their own copy of the very query this exists to avoid. With it, the first one in
    /// fetches and the rest wait for that same list.
    /// </para>
    /// </remarks>
    public LibrarySnapshot(JellyfinClient client)
    {
        _items = new Lazy<IReadOnlyList<SnapshotItem>>(
            () =>
            {
                var watch = System.Diagnostics.Stopwatch.StartNew();
                var items = client.GetJson<ItemsResponse>(Query).Items;
                watch.Stop();
                Log.Info(string.Create(
                    System.Globalization.CultureInfo.InvariantCulture,
                    $"shared fetch: {items.Count} item(s) in {watch.Elapsed.TotalSeconds:F1} s, read by every scan that needs them"));
                return items;
            },
            LazyThreadSafetyMode.ExecutionAndPublication);
    }

    /// <summary>
    /// Initializes a new instance of the <see cref="LibrarySnapshot"/> class over rows that
    /// are already there.
    /// </summary>
    /// <param name="items">The library to hand out, usually an invented one.</param>
    /// <remarks>
    /// For the acceptance checks, which reach it by reflection: a scan that reads the shared
    /// fetch can then be run end to end on a library nobody can tidy away. The real library
    /// keeps losing the cases a check needs - the title-shift check lost its four series to a
    /// clean-up on 2026-09-24 and its extractor breaks became invisible against what was left.
    /// </remarks>
    internal LibrarySnapshot(IReadOnlyList<SnapshotItem> items)
    {
        _items = new Lazy<IReadOnlyList<SnapshotItem>>(items);
    }

    /// <summary>Gets whether anybody has actually asked for the rows yet.</summary>
    /// <remarks>
    /// For the acceptance check: "it fetched once" and "it never fetched" both leave one
    /// value behind, and only this tells them apart.
    /// </remarks>
    public bool Fetched => _items.IsValueCreated;

    /// <summary>
    /// Gets every item, fetching on the first call and reusing it afterwards.
    /// </summary>
    /// <returns>The rows, of every type this snapshot carries.</returns>
    public IReadOnlyList<SnapshotItem> All() => _items.Value;

    /// <summary>
    /// Gets the items of one type.
    /// </summary>
    /// <param name="type">Jellyfin's own type name - <c>Episode</c>, <c>Movie</c>, …</param>
    /// <returns>Those rows, in the order the server sent them.</returns>
    /// <remarks>
    /// Filtered on each call rather than grouped once and cached. Measured on the reference
    /// library it is a walk over 48,292 references - microseconds against the 56 seconds this
    /// class exists to save - and a cached grouping would be a second thing that can go stale.
    /// </remarks>
    public IReadOnlyList<SnapshotItem> OfType(string type)
    {
        var list = new List<SnapshotItem>();
        foreach (var item in _items.Value)
        {
            if (string.Equals(item.Type, type, StringComparison.Ordinal))
            {
                list.Add(item);
            }
        }

        return list;
    }

    private sealed class ItemsResponse
    {
        public List<SnapshotItem> Items { get; set; } = [];
    }
}

/// <summary>
/// One library row, carrying the union of what the sharing scans read.
/// </summary>
/// <remarks>
/// Every field is optional and every scan reads only its own - a row that carries more than
/// a caller wants is free, while a row that carries less is a second query.
/// </remarks>
public sealed class SnapshotItem
{
    /// <summary>Gets or sets the item id.</summary>
    public string? Id { get; set; }

    /// <summary>Gets or sets what it is called.</summary>
    public string? Name { get; set; }

    /// <summary>Gets or sets Jellyfin's type name.</summary>
    public string? Type { get; set; }

    /// <summary>Gets or sets the file or folder behind it.</summary>
    public string? Path { get; set; }

    /// <summary>Gets or sets the series it belongs to, as Jellyfin names it.</summary>
    public string? SeriesName { get; set; }

    /// <summary>Gets or sets the id of that series.</summary>
    public string? SeriesId { get; set; }

    /// <summary>Gets or sets the parent it hangs off.</summary>
    public string? ParentId { get; set; }

    /// <summary>Gets or sets the episode number, where it has one.</summary>
    public int? IndexNumber { get; set; }

    /// <summary>Gets or sets the season number, where it has one.</summary>
    public int? ParentIndexNumber { get; set; }

    /// <summary>Gets or sets the year, for the release-name check.</summary>
    public int? ProductionYear { get; set; }

    /// <summary>Gets or sets pixels across.</summary>
    public int? Width { get; set; }

    /// <summary>Gets or sets pixels down.</summary>
    public int? Height { get; set; }

    /// <summary>Gets or sets how many files Jellyfin stacked onto this item.</summary>
    /// <remarks>
    /// Nullable because the server OMITS the field when it is 1 - an <c>int</c> would read 0,
    /// and "&gt; 1" would be false for the right answer by the wrong route.
    /// </remarks>
    public int? MediaSourceCount { get; set; }

    /// <summary>Gets or sets the provider ids.</summary>
    public Dictionary<string, string>? ProviderIds { get; set; }

    /// <summary>Gets or sets the description, which the surplus check reads.</summary>
    public string? Overview { get; set; }
}
