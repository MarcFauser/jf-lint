#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Net.Http;

namespace JfLint.Scans;

/// <summary>
/// Two questions in one pass: which episode numbers are covered by more than one file, and
/// which movie identities are carried by more than one file.
/// </summary>
/// <remarks>
/// <para>
/// Every other check looks at one folder against itself, so a series present twice is
/// invisible - both folders are internally perfect and the library just shows a season with
/// every number listed twice. The trigger here is a <b>number covered twice</b>, not "the
/// series lives in several folders": a season legitimately split by episode range never
/// collides and stays silent.
/// </para>
/// <para>
/// Three stages per question, as agreed: the plugin's direct-database route, the plugin's
/// library route, and failing both, plain HTTP here. A 401 or 403 is <b>not</b> a reason to
/// fall back - a rejected key must not quietly turn into the slowest route with a different
/// answer.
/// </para>
/// </remarks>
public static class DuplicatesScan
{
    private const string EpisodeKind = "DuplicateEpisode";
    private const string MovieKind = "DuplicateMovie";
    private const long Megabyte = 1024 * 1024;

    /// <summary>
    /// The words a release uses to say "this is a different cut of the same thing".
    /// </summary>
    /// <remarks>
    /// <para>
    /// Anchored on separators so a title cannot trip them: a film called <c>Extended Family</c>
    /// is not an extended cut. Deliberately does not include resolution or source tokens - two
    /// files of one episode in 720p and 1080p ARE a duplicate, and the point of the tab is to
    /// let one of them go.
    /// </para>
    /// <para>
    /// <c>Remastered</c> is deliberately NOT in here, and it was at first. A remaster is a
    /// different transfer of the same cut, so it is exactly the case where one file should
    /// go - measured on Captain Future, where a 1642 MB remaster sits beside an 818 MB older
    /// encode of the same episode, forty times over. Listing it as "another version" would
    /// have moved eighty rows out of reach of the tab that exists to resolve them.
    /// </para>
    /// </remarks>
    private static readonly System.Text.RegularExpressions.Regex EditionMarker = new(
        @"(^|[.\-_ ])(alternate[.\-_ ]?cut|alternative[.\-_ ]?cut|director'?s[.\-_ ]?cut"
        + @"|final[.\-_ ]?cut|extended[.\-_ ]?(cut|edition|version)|uncut|unrated"
        + @"|theatrical|open[.\-_ ]?matte|imax|special[.\-_ ]?edition)([.\-_ ]|$)",
        System.Text.RegularExpressions.RegexOptions.IgnoreCase
        | System.Text.RegularExpressions.RegexOptions.Compiled);

    /// <summary>
    /// A file that covers several episode numbers at once, <c>S01E01E02</c> or <c>E01-E02</c>.
    /// </summary>
    /// <remarks>
    /// Jellyfin files it under the FIRST number, so it lands on top of the single episode that
    /// already carries that number - which looks exactly like a second copy and is not one.
    /// </remarks>
    private static readonly System.Text.RegularExpressions.Regex MultiEpisode = new(
        @"[sS]\d{1,2}[eE]\d{1,3}(?:[eE]\d{1,3})+|[eE]\d{1,3}\s*-\s*[eE]\d{1,3}",
        System.Text.RegularExpressions.RegexOptions.Compiled);

    /// <summary>
    /// An episode number with a letter after it, <c>S02E20a</c>.
    /// </summary>
    /// <remarks>
    /// <para>
    /// The user's own notation for "an extra episode belongs at this position" - a crossover
    /// filed between E20 and E21, for instance. Jellyfin drops the letter and files the file
    /// under the plain number, so it lands on top of the episode that already carries it and
    /// reads as a second copy. It is not one: the two are different episodes of different
    /// series that happen to share a slot.
    /// </para>
    /// <para>
    /// The letter must not be followed by a digit or another letter, which is what keeps
    /// <c>s01e01e02</c> out: there the <c>e</c> is followed by <c>0</c>. Without that guard
    /// every multi-episode file would match here as well and the two rules would fight.
    /// </para>
    /// </remarks>
    private static readonly System.Text.RegularExpressions.Regex NumberedSuffix = new(
        @"[sS]\d{1,2}[eE]\d{1,3}([a-zA-Z])(?![a-zA-Z0-9])",
        System.Text.RegularExpressions.RegexOptions.Compiled);

    /// <summary>
    /// Lists every file that shares an episode number or a movie identity with another.
    /// </summary>
    /// <param name="context">The session, progress and options.</param>
    /// <returns>Rows for both tabs, tagged with <see cref="Row.TabKey"/>.</returns>
    public static IReadOnlyList<Row> Run(ScanContext context)
    {
        var client = context.Session.Client;
        var lang = context.Session.Lang;
        var state = context.State;
        state.Total = -1;

        var fallbacks = new List<ScanFallback>();
        var first = context.Options.FirstStage;
        var episodes = PluginRoute.Fetch<DupEpisode>(client, EpisodeKind, first, fallbacks);
        var movies = PluginRoute.Fetch<DupMovie>(client, MovieKind, first, fallbacks);
        state.Fallbacks = fallbacks;

        if (episodes is null)
        {
            state.Phase = lang.T("PhaseRows");
            episodes = EpisodesOverHttp(client, state);
        }

        if (movies is null)
        {
            state.Phase = lang.T("PhaseRows");
            movies = MoviesOverHttp(client, context.Session.UserId);
        }

        // Derived, never taken on trust from whichever stage answered. The PowerShell
        // version read a GroupSize the objects were expected to carry; stage 3 built it and
        // the plugin does not send it, so the tab died the day the plugin was installed - a
        // route that had only ever been tested at the endpoint, not end to end. In C# the
        // crash could not happen, which is worse rather than better: an absent JSON property
        // leaves the field at 0, so it would have read "copy 1 of 0" and nobody would have
        // looked twice. Counting here is what actually fixes it in either language.
        var episodeSize = episodes.GroupBy(EpisodeKey, StringComparer.Ordinal)
            .ToDictionary(g => g.Key, g => g.Count(), StringComparer.Ordinal);
        var movieSize = movies.GroupBy(m => m.IdentityKey ?? string.Empty, StringComparer.Ordinal)
            .ToDictionary(g => g.Key, g => g.Count(), StringComparer.Ordinal);

        var rows = new List<Row>();
        AddEpisodeRows(rows, episodes, episodeSize, lang);
        AddMovieRows(rows, movies, movieSize, lang);

        if (!rows.Any(r => r.TabKey == "DupEpisode"))
        {
            rows.Add(Placeholder("DupEpisode", lang.T("TabDupEpisodeEmpty")));
        }

        if (!rows.Any(r => r.TabKey == "DupMovie"))
        {
            rows.Add(Placeholder("DupMovie", lang.T("TabDupMovieEmpty")));
        }

        if (state.Total < 0)
        {
            state.Total = 1;
            state.Done = 1;
        }

        return rows;
    }

    /// <summary>
    /// What a file says about which cut it is, as one comparable string.
    /// </summary>
    /// <param name="e">The file.</param>
    /// <returns>Its edition tokens and whether it spans several numbers.</returns>
    /// <remarks>
    /// The FILE NAME is the evidence, because it is the only place the distinction survives:
    /// Jellyfin gives both files the same season, the same number and the same title, so
    /// nothing in the library says one of them is an alternate cut.
    /// </remarks>
    /// <summary>The letter after a file's episode number, or null when it has none.</summary>
    /// <param name="e">The file.</param>
    /// <returns>The upper-case letter.</returns>
    private static char? SuffixLetter(DupEpisode e)
    {
        var leaf = (e.Path ?? string.Empty).Split('/', '\\').LastOrDefault() ?? string.Empty;
        var m = NumberedSuffix.Match(leaf);
        return m.Success ? char.ToUpperInvariant(m.Groups[1].Value[0]) : null;
    }

    /// <summary>
    /// Whether a number's suffix letters are an enumeration of parts rather than noise.
    /// </summary>
    /// <param name="letters">The distinct letters found on that number, sorted.</param>
    /// <returns>True when they run a, a+b, a+b+c and so on.</returns>
    /// <remarks>
    /// Parts are counted from the beginning: <c>E00a</c>, <c>E00b</c>, <c>E00c</c>. A lone
    /// letter further along the alphabet is a typo in a release name, and treating it as a
    /// marker excuses a real duplicate. Measured on Supergirl, where season 1 is a complete
    /// duplicate set of nineteen episodes and exactly one of them is called
    /// <c>s01e14e</c> while every sibling is <c>s01eXX</c> - a stray letter, not a part.
    /// </remarks>
    private static bool AreParts(IReadOnlyList<char> letters)
    {
        if (letters.Count == 0)
        {
            return false;
        }

        for (var i = 0; i < letters.Count; i++)
        {
            if (letters[i] != (char)('A' + i))
            {
                return false;
            }
        }

        return true;
    }

    private static string EditionSignature(DupEpisode e, bool useSuffix)
    {
        var leaf = (e.Path ?? string.Empty).Split('/', '\\').LastOrDefault() ?? string.Empty;
        var tokens = EditionMarker.Matches(leaf)
            .Select(m => m.Groups[2].Value.ToUpperInvariant()
                .Replace(".", string.Empty, StringComparison.Ordinal)
                .Replace("-", string.Empty, StringComparison.Ordinal)
                .Replace("_", string.Empty, StringComparison.Ordinal)
                .Replace(" ", string.Empty, StringComparison.Ordinal))
            .Distinct(StringComparer.Ordinal)
            .OrderBy(x => x, StringComparer.Ordinal);

        var suffix = useSuffix ? SuffixLetter(e) : null;
        return string.Join("+", tokens)
               + (MultiEpisode.IsMatch(leaf) ? "|multi" : string.Empty)
               + (suffix.HasValue ? "|suffix" + suffix.Value : string.Empty);
    }

    private static void AddEpisodeRows(
        List<Row> rows, List<DupEpisode> episodes, Dictionary<string, int> sizes, Lang lang)
    {
        // Classified per GROUP, not per row, and on DIFFERENCE rather than on presence. If one
        // file of a number is an alternate cut then the collision has a reason that is not
        // duplication - and the other file is not a "copy 1 of 2" either, it is the ordinary
        // cut. Moving only the marked row would leave the plain one under a heading that has
        // become false.
        //
        // Difference is the part that took a second measurement. Asking "does any file carry a
        // marker" put Knight Rider here, where BOTH files are S02E21E22 and differ only in the
        // encode - two copies of one double episode, which is precisely what the tab is for.
        // Two files that agree about what they are are copies, whatever they agree on.
        var alternate = episodes
            .GroupBy(EpisodeKey, StringComparer.Ordinal)
            .Where(g =>
            {
                // Whether the letters count is decided per NUMBER, not per file: a part
                // enumeration starts at "a", and a lone letter from further along is noise.
                var letters = g.Select(SuffixLetter).Where(c => c.HasValue).Select(c => c!.Value)
                    .Distinct().OrderBy(c => c).ToList();
                var useSuffix = AreParts(letters);
                return g.Select(e => EditionSignature(e, useSuffix))
                    .Distinct(StringComparer.Ordinal).Count() > 1;
            })
            .Select(g => g.Key)
            .ToHashSet(StringComparer.Ordinal);
        // Count GROUPS per series, not rows: "3 episodes with copies" is the number that
        // means something, and every row of a group would otherwise count again.
        //
        // Counted per NAME AND group rather than by attributing each group to one name,
        // because a group can carry two names. Measured 2026-08-02: 12 of 701 groups hold
        // both "Angeloid" and "Heaven's Lost Property the Movie: The Angeloid of Clockwork" -
        // one series to Jellyfin, two names on the two folder items. Taking the first row's
        // name left every row carrying the other one counting zero, and PowerShell, which
        // took the last row's name, printed nothing at all there. Both were wrong in the
        // same place; the comparison is what showed it.
        // Counted once per kind, so a series with both says "3 with copies" and "2 with
        // another version" rather than "5" twice.
        var perSeries = episodes
            .Select(e => (Name: e.SeriesName ?? string.Empty, Key: EpisodeKey(e)))
            .Distinct()
            .Where(x => !alternate.Contains(x.Key))
            .GroupBy(x => x.Name, StringComparer.Ordinal)
            .ToDictionary(g => g.Key, g => g.Count(), StringComparer.Ordinal);

        var perSeriesAlt = episodes
            .Select(e => (Name: e.SeriesName ?? string.Empty, Key: EpisodeKey(e)))
            .Distinct()
            .Where(x => alternate.Contains(x.Key))
            .GroupBy(x => x.Name, StringComparer.Ordinal)
            .ToDictionary(g => g.Key, g => g.Count(), StringComparer.Ordinal);

        string? lastKey = null;
        var shade = false;
        var copy = 0;

        foreach (var e in episodes
                     .OrderBy(e => e.SeriesName, StringComparer.CurrentCultureIgnoreCase)
                     .ThenBy(e => e.SeasonNumber)
                     .ThenBy(e => e.EpisodeNumber)
                     .ThenBy(e => e.Path, StringComparer.CurrentCultureIgnoreCase))
        {
            var key = EpisodeKey(e);
            if (!string.Equals(key, lastKey, StringComparison.Ordinal))
            {
                shade = !shade;
                copy = 0;
                lastKey = key;
            }

            copy++;
            var series = e.SeriesName ?? string.Empty;
            var isAlt = alternate.Contains(key);
            rows.Add(new Row
            {
                TabKey = "DupEpisode",
                Group = isAlt
                    ? lang.T("TabDupEpisodeGroupAlt", series, perSeriesAlt.GetValueOrDefault(series))
                    : lang.T("TabDupEpisodeGroup", series, perSeries.GetValueOrDefault(series)),
                GroupFormat = isAlt
                    ? lang.T("TabDupEpisodeGroupAlt", series, GroupHeading.CountSlot)
                    : lang.T("TabDupEpisodeGroup", series, GroupHeading.CountSlot),
                GroupTotal = isAlt
                    ? perSeriesAlt.GetValueOrDefault(series)
                    : perSeries.GetValueOrDefault(series),
                Series = series,
                Finding = lang.T(
                    isAlt ? "TabDupEpisodeFindingAlt" : "TabDupEpisodeFinding",
                    Number(e.SeasonNumber),
                    Number(e.EpisodeNumber),
                    copy,
                    sizes[key],
                    Detail(e.Width, e.Height, e.Size, e.Path)),
                SortKey = ((e.SeasonNumber ?? 0) * 1000 + (e.EpisodeNumber ?? 0))
                    .ToString(CultureInfo.InvariantCulture),
                JellyfinFolder = e.Path ?? string.Empty,
                Shade = shade
            });
        }
    }

    private static void AddMovieRows(
        List<Row> rows, List<DupMovie> movies, Dictionary<string, int> sizes, Lang lang)
    {
        // The group header is keyed on the IDENTITY, never on the name. In the most
        // interesting case the names differ - four separate Ghost in the Shell films matched
        // to one TMDB id - and a name-keyed header splits exactly the group that needed to
        // be seen whole.
        var labels = new Dictionary<string, string>(StringComparer.Ordinal);
        var formats = new Dictionary<string, string>(StringComparer.Ordinal);
        foreach (var m in movies.OrderBy(m => m.Name, StringComparer.CurrentCultureIgnoreCase))
        {
            var identity = m.IdentityKey ?? string.Empty;
            if (!labels.ContainsKey(identity))
            {
                labels[identity] = lang.T("TabDupMovieGroup", m.Name ?? string.Empty, sizes[identity]);
                formats[identity] = lang.T("TabDupMovieGroup", m.Name ?? string.Empty, GroupHeading.CountSlot);
            }
        }

        // No shade here: a movie group is exactly one identity, so every row in it already
        // belongs together.
        foreach (var m in movies
                     .OrderBy(m => m.IdentityKey, StringComparer.CurrentCultureIgnoreCase)
                     .ThenBy(m => m.Name, StringComparer.CurrentCultureIgnoreCase)
                     .ThenBy(m => m.Path, StringComparer.CurrentCultureIgnoreCase))
        {
            var identity = m.IdentityKey ?? string.Empty;

            // A copy already linked as an alternate version is a settled decision, not a
            // finding - marked rather than hidden, so the group still adds up.
            var mark = string.IsNullOrEmpty(m.PrimaryVersionId)
                ? string.Empty
                : " — " + lang.T("TabDupMovieLinked");

            rows.Add(new Row
            {
                TabKey = "DupMovie",
                Group = labels[identity],
                GroupFormat = formats[identity],
                GroupTotal = sizes[identity],
                Series = m.Name ?? string.Empty,
                Finding = lang.T("TabDupMovieFinding", Detail(m.Width, m.Height, m.Size, m.Path), identity) + mark,
                SortKey = "0",
                JellyfinFolder = m.Path ?? string.Empty
            });
        }
    }

    /// <summary>
    /// Works the episode duplicates out over plain HTTP, for a server without the plugin.
    /// </summary>
    /// <param name="client">The server.</param>
    /// <param name="state">Progress.</param>
    /// <returns>The duplicate episodes.</returns>
    /// <remarks>
    /// <para>
    /// The RIGHT key is <c>SeriesPresentationUniqueKey</c> - that is what Jellyfin merges a
    /// multi-folder series on. It is a column on <c>BaseItemEntity</c> and is NOT in
    /// <c>BaseItemDto</c>, so no HTTP query can reach it: measured, requesting it returned
    /// the field on 0 of 25,693 episodes while <c>SeriesName</c> in the same query came back
    /// on all of them.
    /// </para>
    /// <para>
    /// Grouping on <c>SeriesId</c> instead is not a lesser approximation, it is the wrong
    /// answer - over HTTP every folder of a series is its own Series item, so a duplicate
    /// spread over two folders lands in two buckets and vanishes. Measured on the live
    /// server: 67 findings by SeriesId against ~768 by name, and Death Note, the case that
    /// prompted all of this, was missing from the first entirely. A user-scoped query does
    /// not help either: the same 67, and 43 s instead of 19.
    /// </para>
    /// <para>
    /// So this groups by NAME and says so. Two distinct series sharing a title - the user
    /// owns two called ONE PIECE - can produce a false positive here. That is the price of
    /// stage 3, and the reason the plugin route exists. Measured 2026-09-17 against the
    /// route: <b>102 rows</b> come from that, on a library that now holds 36 items named
    /// "Die Simpsons", 28 "One Piece" and 26 "Doctor Who". It grows with the library and
    /// there is no HTTP fix - the key that would settle it is not in the DTO.
    /// </para>
    /// <para>
    /// <b>The other half of the gap WAS fixable and is fixed here.</b> Jellyfin 12 hides
    /// alternate versions from every object-model query, so two files stacked onto one
    /// episode arrive as ONE item and the second file is invisible - 42 rows the route sees
    /// and this did not, measured the same day. They are not unreachable, only not items:
    /// the primary carries them in <c>MediaSources</c>. So this counts FILES, not items.
    /// </para>
    /// <para>
    /// Fetched in two steps rather than one, because asking for <c>MediaSources</c> on every
    /// episode costs 205 s against 45 s. <c>MediaSourceCount</c> rides along in the bulk
    /// query for free (45.7 s against 44.6 s) and is <b>absent when it is 1</b> - Jellyfin
    /// omits null-ish fields - so only the handful that carry it need the second call. On
    /// the reference library that is 22 items in one request.
    /// </para>
    /// </remarks>
    private static List<DupEpisode> EpisodesOverHttp(JellyfinClient client, ScanState state)
    {
        var items = client.GetJson<ItemsResponse<EpisodeItem>>(
            "/Items?Recursive=true&IncludeItemTypes=Episode"
            + "&Fields=Path,SeriesName,Width,Height,MediaSourceCount&EnableImages=false&Limit=200000").Items;

        state.Total = Math.Max(items.Count, 1);
        state.Done = state.Total;

        var stacked = StackedFiles(client, items);

        return items
            .Where(e => !string.IsNullOrEmpty(e.Path) && e.IndexNumber.HasValue)
            .GroupBy(e => (e.SeriesName ?? string.Empty) + "|" + e.ParentIndexNumber + "|" + e.IndexNumber,
                StringComparer.Ordinal)

            // On FILES, not on items. An episode whose only sibling is a hidden alternate
            // version has one item and two files - counting items would drop it entirely,
            // which is exactly how those 42 rows went missing.
            .Where(g => g.Sum(e => FilesOf(e, stacked).Count) > 1)
            .SelectMany(g => g.SelectMany(e => FilesOf(e, stacked).Select(f => new DupEpisode
            {
                SeriesName = e.SeriesName,
                SeriesKey = e.SeriesName,
                SeasonNumber = e.ParentIndexNumber,
                EpisodeNumber = e.IndexNumber,
                Name = e.Name,
                Path = f.Path,
                Size = f.Size,
                Width = f.Width ?? e.Width,
                Height = f.Height ?? e.Height
            })))
            .ToList();
    }

    /// <summary>
    /// The files behind one episode item: its own, or every source when it is stacked.
    /// </summary>
    /// <param name="item">The episode.</param>
    /// <param name="stacked">What the second query found, keyed on item id.</param>
    /// <returns>One entry per file on disk.</returns>
    private static List<EpisodeFile> FilesOf(EpisodeItem item, Dictionary<string, List<EpisodeFile>> stacked)
    {
        if (item.Id is not null && stacked.TryGetValue(item.Id, out var files) && files.Count > 0)
        {
            return files;
        }

        return [new EpisodeFile(item.Path ?? string.Empty, null, item.Width, item.Height)];
    }

    /// <summary>
    /// The season and episode a file NAMES, or null when it names none.
    /// </summary>
    /// <param name="path">The file.</param>
    /// <returns>Season and episode as the name spells them.</returns>
    private static (int Season, int Episode)? NumberInName(string path)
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

    /// <summary>
    /// Resolves the episodes that carry more than one media source into their files.
    /// </summary>
    /// <param name="client">The server.</param>
    /// <param name="items">Everything the bulk query returned.</param>
    /// <returns>Item id to its files, empty when nothing is stacked.</returns>
    /// <remarks>
    /// <para>
    /// <b>A source is only taken when its own file name names the item's number.</b> That
    /// condition is not decoration: Jellyfin's automatic stacking also merges files that are
    /// NOT the same episode. Measured 2026-09-17 on <c>9-1-1</c> season 2, where E01 carries
    /// <b>18</b> sources - <c>…-201</c> through <c>…-218</c>, the entire season folded into
    /// one item. Attributing the item's number to all of them invented 18 duplicates of an
    /// episode that has exactly one file.
    /// </para>
    /// <para>
    /// The split is clean in both directions, which is why this is a rule and not a guess:
    /// of the 80 files behind the 22 stacked items, <b>42 name the item's own number and the
    /// route reports every one of them; 38 do not, and the route reports none of them</b>.
    /// No exception either way.
    /// </para>
    /// <para>
    /// The item's OWN file is always kept, confirmed or not - it exists, and dropping it
    /// because a release group numbers its files <c>-201</c> would lose a real episode. Only
    /// the ADDITIONAL sources have to earn their place.
    /// </para>
    /// <para>
    /// Chunked, because the ids go into the query string: 22 of them are fine and a library
    /// where every episode is stacked would not be. A failure here is NOT fatal - the result
    /// then simply lacks the hidden files, which is the behaviour this method replaced, so
    /// the tab degrades to the old answer instead of to no answer.
    /// </para>
    /// </remarks>
    private static Dictionary<string, List<EpisodeFile>> StackedFiles(
        JellyfinClient client, List<EpisodeItem> items)
    {
        var result = new Dictionary<string, List<EpisodeFile>>(StringComparer.Ordinal);
        var ids = items
            .Where(e => e.MediaSourceCount > 1 && !string.IsNullOrEmpty(e.Id))
            .Select(e => e.Id!)
            .ToList();
        if (ids.Count == 0)
        {
            return result;
        }

        for (var offset = 0; offset < ids.Count; offset += 100)
        {
            var slice = string.Join(",", ids.Skip(offset).Take(100));
            List<EpisodeItem> detailed;
            try
            {
                detailed = client.GetJson<ItemsResponse<EpisodeItem>>(
                    "/Items?Ids=" + slice + "&Fields=MediaSources&EnableImages=false").Items;
            }
            catch (HttpRequestException ex)
            {
                if (JellyfinClient.IsAuthFailure(ex))
                {
                    throw;
                }

                Log.Warn("could not read media sources (" + ex.Message
                         + ") - stacked alternate versions will be missing from this tab");
                return result;
            }

            foreach (var item in detailed)
            {
                if (item.Id is null || item.MediaSources is null || !item.IndexNumber.HasValue)
                {
                    continue;
                }

                var own = items.FirstOrDefault(x => string.Equals(x.Id, item.Id, StringComparison.Ordinal));
                var ownPath = own?.Path ?? item.Path ?? string.Empty;
                var wanted = (Season: item.ParentIndexNumber ?? 0, Episode: item.IndexNumber.Value);

                var files = item.MediaSources
                    .Where(s => !string.IsNullOrEmpty(s.Path))
                    .Where(s => string.Equals(s.Path, ownPath, StringComparison.OrdinalIgnoreCase)
                                || NumberInName(s.Path!) == wanted)
                    .Select(s =>
                    {
                        var video = s.MediaStreams?
                            .FirstOrDefault(t => string.Equals(t.Type, "Video", StringComparison.Ordinal));
                        return new EpisodeFile(s.Path!, s.Size, video?.Width, video?.Height);
                    })
                    .ToList();

                // Only worth recording when it actually adds something. One file means the
                // ordinary path through FilesOf, and an entry here would only be the same
                // answer by a longer route.
                if (files.Count > 1)
                {
                    result[item.Id] = files;
                }
            }
        }

        return result;
    }

    /// <summary>One file on disk behind an episode item.</summary>
    /// <param name="Path">Where it sits.</param>
    /// <param name="Size">Bytes, when the source reported them.</param>
    /// <param name="Width">Pixels across, from this file's own video stream.</param>
    /// <param name="Height">Pixels down, from this file's own video stream.</param>
    private sealed record EpisodeFile(string Path, long? Size, int? Width, int? Height);

    /// <summary>
    /// Works the movie duplicates out over plain HTTP.
    /// </summary>
    /// <param name="client">The server.</param>
    /// <param name="userId">Whose view. Required on Jellyfin 12, see the remarks.</param>
    /// <returns>The duplicate movies.</returns>
    /// <remarks>
    /// Identity is the provider id, never name plus year: the user owns distinct films that
    /// share a title, and a false positive costs more here than a miss.
    /// <c>PrimaryVersionId</c> would say which copies are already linked as alternate
    /// versions - like the key above it is a column on <c>BaseItemEntity</c> and absent from
    /// <c>BaseItemDto</c>, so over HTTP that distinction is simply not available.
    /// The user context is not optional. Without it Jellyfin 12 answers a movie library
    /// short: 1691 of 2342 films server-wide, measured 2026-09-10, with Jellyfin's own
    /// /Items/Counts agreeing on 2342. This tab paid the full price for that, because a
    /// duplicate needs BOTH copies to show up - 45 identity groups instead of 101, 92 films
    /// instead of 216. It is not the type filter: the same library queried UNTYPED without a
    /// user loses the same entries. The filter does have a separate defect - without a user,
    /// BoxSets come back for IncludeItemTypes=Movie - and passing the user settles that too.
    /// </remarks>
    private static List<DupMovie> MoviesOverHttp(JellyfinClient client, string userId)
    {
        var items = client.GetJson<ItemsResponse<MovieItem>>(
            "/Items?Recursive=true&IncludeItemTypes=Movie&Fields=Path,ProviderIds,Width,Height&EnableImages=false&Limit=200000"
            + (string.IsNullOrEmpty(userId) ? string.Empty : "&userId=" + userId)).Items;

        return items
            .Where(m => !string.IsNullOrEmpty(m.Path))
            .Select(m => (Movie: m, Key: IdentityOf(m)))
            .Where(x => x.Key is not null)
            .GroupBy(x => x.Key!, StringComparer.Ordinal)
            .Where(g => g.Count() > 1)
            .SelectMany(g => g.Select(x => new DupMovie
            {
                Name = x.Movie.Name,
                ProductionYear = x.Movie.ProductionYear,
                IdentityKey = g.Key,
                Path = x.Movie.Path,
                Width = x.Movie.Width,
                Height = x.Movie.Height
            }))
            .ToList();
    }

    private static string? IdentityOf(MovieItem movie)
    {
        if (movie.ProviderIds is null)
        {
            return null;
        }

        if (movie.ProviderIds.TryGetValue("Tmdb", out var tmdb)) { return "Tmdb:" + tmdb; }
        if (movie.ProviderIds.TryGetValue("Imdb", out var imdb)) { return "Imdb:" + imdb; }
        return null;
    }

    private static string EpisodeKey(DupEpisode e)
        => e.SeriesKey + "|" + e.SeasonNumber + "|" + e.EpisodeNumber;

    private static string Number(int? value)
        => value.HasValue ? value.Value.ToString("d2", CultureInfo.InvariantCulture) : "??";

    /// <summary>
    /// Size and resolution, which is what decides which copy goes.
    /// </summary>
    /// <param name="width">Pixels across, if known.</param>
    /// <param name="height">Pixels down, if known.</param>
    /// <param name="size">Bytes, if known.</param>
    /// <param name="path">The file, for when neither is known.</param>
    /// <returns>The detail text.</returns>
    /// <remarks>
    /// In the finding rather than behind a double-click, because it is the whole basis of
    /// the decision. Invariant formatting: this string is compared and sorted, not only read.
    /// </remarks>
    private static string Detail(int? width, int? height, long? size, string? path)
    {
        var bits = new List<string>(2);
        if (width is > 0 && height is > 0)
        {
            bits.Add(string.Create(CultureInfo.InvariantCulture, $"{width}x{height}"));
        }

        if (size is > 0)
        {
            bits.Add(Math.Round((double)size.Value / Megabyte).ToString(CultureInfo.InvariantCulture) + " MB");
        }

        if (bits.Count == 0)
        {
            bits.Add(System.IO.Path.GetFileName(path ?? string.Empty));
        }

        return string.Join(" · ", bits);
    }

    private static Row Placeholder(string tabKey, string text) => new()
    {
        TabKey = tabKey,
        Group = text,
        Series = text,
        Finding = string.Empty,
        SortKey = "0",
        JellyfinFolder = string.Empty,
        IsPlaceholder = true
    };

    private sealed class ItemsResponse<T>
    {
        public List<T> Items { get; set; } = [];
    }

    private sealed class EpisodeItem
    {
        public string? Id { get; set; }

        public string? Name { get; set; }

        public string? Path { get; set; }

        public string? SeriesName { get; set; }

        public int? IndexNumber { get; set; }

        public int? ParentIndexNumber { get; set; }

        public int? Width { get; set; }

        public int? Height { get; set; }

        /// <summary>
        /// How many files Jellyfin stacked onto this episode.
        /// </summary>
        /// <remarks>
        /// Nullable on purpose: the server OMITS the field when it is 1, so an <c>int</c>
        /// would read 0 and "&gt; 1" would still be false - right answer, wrong reason, and
        /// it would stop being right the day the server starts sending it.
        /// </remarks>
        public int? MediaSourceCount { get; set; }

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

    private sealed class MovieItem
    {
        public string? Name { get; set; }

        public string? Path { get; set; }

        public int? ProductionYear { get; set; }

        public Dictionary<string, string>? ProviderIds { get; set; }

        public int? Width { get; set; }

        public int? Height { get; set; }
    }

    private sealed class DupEpisode
    {
        public string? SeriesName { get; set; }

        public string? SeriesKey { get; set; }

        public int? SeasonNumber { get; set; }

        public int? EpisodeNumber { get; set; }

        public string? Name { get; set; }

        public string? Path { get; set; }

        public long? Size { get; set; }

        public int? Width { get; set; }

        public int? Height { get; set; }
    }

    private sealed class DupMovie
    {
        public string? Name { get; set; }

        public int? ProductionYear { get; set; }

        public string? IdentityKey { get; set; }

        public string? Path { get; set; }

        public long? Size { get; set; }

        public int? Width { get; set; }

        public int? Height { get; set; }

        public string? PrimaryVersionId { get; set; }
    }
}
