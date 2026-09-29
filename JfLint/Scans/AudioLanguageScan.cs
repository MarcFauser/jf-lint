#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;

namespace JfLint.Scans;

/// <summary>One language the audio tab can look for.</summary>
/// <param name="Code">
/// What the config and the window state store: the two-letter code, or the three-letter one for a
/// language that has no two-letter code. Empty for "no language".
/// </param>
/// <param name="Name">What the language is called in the window's language.</param>
public sealed record AudioLanguageChoice(string Code, string Name)
{
    /// <summary>Gets a value indicating whether this is the line between the top and the list.</summary>
    public bool IsSeparator { get; init; }

    /// <summary>Gets what the picker shows, for example <c>Deutsch (de)</c>.</summary>
    /// <remarks>
    /// The code rides along because it is what a track actually carries - someone comparing the
    /// list with the "Tracks" column reads <c>deu</c> there, not "Deutsch".
    /// </remarks>
    public string Label => Code.Length == 0 ? Name : Name + " (" + Code + ")";
}

/// <summary>
/// The audio tracks of the last fetch, kept so that picking another language regroups them
/// instead of asking the server again.
/// </summary>
/// <remarks>
/// It matters for the slow route only, and there it matters a lot: over HTTP the fetch is about
/// two minutes and 136 MB, and the language is a question asked of the SAME tracks. A fresh fetch
/// always replaces what is here, a failed one included, so a Refresh that could not measure also
/// leaves nothing for a later language change to regroup - pressing Refresh has to mean "ask
/// again", and regrouping yesterday's answer under it would not be that. The plugin's answer is
/// already filtered for one language, so it regroups only under that language; another one asks
/// the plugin again, which is about a second.
/// </remarks>
public sealed class AudioTrackCache
{
    private volatile AudioFetch? _last;

    /// <summary>Gets or sets the last fetch, or null when there is none.</summary>
    internal AudioFetch? Last
    {
        get => _last;
        set => _last = value;
    }
}

/// <summary>What one fetch returned.</summary>
/// <param name="Items">Movies and episodes with their audio tracks.</param>
/// <param name="Fallbacks">The routes given up on, so a regroup shows the same warning.</param>
/// <param name="Language">The language the server already left out files for, or null when
/// the fetch holds every file and can be regrouped under any language.</param>
internal sealed record AudioFetch(IReadOnlyList<AudioItem> Items, IReadOnlyList<ScanFallback> Fallbacks, string? Language);

/// <summary>One movie or episode.</summary>
/// <param name="Id">The item id.</param>
/// <param name="Label">The series for an episode, else the film.</param>
/// <param name="Path">The item's path, empty for a virtual entry.</param>
/// <param name="StreamCount">How many streams of any kind Jellyfin recorded for the file - 0 for
/// one it never read, which is the only way to tell that from a file without audio.</param>
/// <param name="Tracks">Its audio tracks, empty when Jellyfin knows none.</param>
internal sealed record AudioItem(string Id, string Label, string Path, int StreamCount, IReadOnlyList<AudioTrack> Tracks);

/// <summary>One audio track, with the fields <see cref="DuplicatesScan.AudioLabel"/> reads.</summary>
/// <param name="Index">The stream index, for the order.</param>
/// <param name="Language">The language tag, if any.</param>
/// <param name="Codec">The codec.</param>
/// <param name="Profile">The codec profile.</param>
/// <param name="Layout">The channel layout.</param>
/// <param name="Channels">The channel count.</param>
internal sealed record AudioTrack(int Index, string? Language, string? Codec, string? Profile, string? Layout, int? Channels);

/// <summary>
/// The languages the audio tab knows, and how a track's tag is matched against one.
/// </summary>
/// <remarks>
/// <para>
/// The list is .NET's neutral cultures, one per language code - 251 codes from 284 cultures on
/// 2026-09-28, 150 of them two-letter ones. Not a hand-written list: a language the tool does not offer is a
/// language nobody can look for, and a list someone typed ends where their attention did.
/// </para>
/// <para>
/// The names come out in the WINDOW's language, not the system's. <c>DisplayName</c> follows the
/// thread's UI culture - measured: "Französisch" under de-DE, "French" under en-US - and this tool
/// never sets that culture, so without the swap below an English window on a German Windows would
/// offer German names.
/// </para>
/// </remarks>
public static class AudioLanguages
{
    /// <summary>
    /// The ISO 639-2 bibliographic codes, by the terminology code .NET reports.
    /// </summary>
    /// <remarks>
    /// Twenty languages have two three-letter codes, <c>ger</c> beside <c>deu</c>. Jellyfin turns
    /// the first into the second when it reads a stream (<c>MediaStreamRepository.Map</c>, and the
    /// plugin's routes call the same lookup since JFLint 12.38), so a B code should never arrive
    /// here. It is matched anyway: one that slipped through would file a German film under "no
    /// German track", and nothing on screen would say why.
    /// </remarks>
    private static readonly Dictionary<string, string> Bibliographic = new(StringComparer.OrdinalIgnoreCase)
    {
        ["sqi"] = "alb",
        ["hye"] = "arm",
        ["eus"] = "baq",
        ["mya"] = "bur",
        ["zho"] = "chi",
        ["ces"] = "cze",
        ["nld"] = "dut",
        ["fra"] = "fre",
        ["kat"] = "geo",
        ["deu"] = "ger",
        ["ell"] = "gre",
        ["isl"] = "ice",
        ["mkd"] = "mac",
        ["mri"] = "mao",
        ["msa"] = "may",
        ["fas"] = "per",
        ["ron"] = "rum",
        ["slk"] = "slo",
        ["bod"] = "tib",
        ["cym"] = "wel"
    };

    /// <summary>One culture per language code - the plain one where there are several.</summary>
    /// <remarks>
    /// <c>zh</c> comes as <c>zh</c>, <c>zh-Hans</c> and <c>zh-Hant</c>, all neutral and all with the
    /// same code; the one whose name IS the code names the language rather than a script.
    /// </remarks>
    private static readonly Lazy<Dictionary<string, CultureInfo>> Known = new(() =>
        CultureInfo.GetCultures(CultureTypes.NeutralCultures)
            .Where(c => c.Name.Length > 0)
            .GroupBy(c => c.TwoLetterISOLanguageName, StringComparer.OrdinalIgnoreCase)
            .ToDictionary(
                g => g.Key,
                g => g.FirstOrDefault(c => string.Equals(c.Name, g.Key, StringComparison.OrdinalIgnoreCase)) ?? g.First(),
                StringComparer.OrdinalIgnoreCase));

    /// <summary>Every language, named and sorted in the window's language.</summary>
    /// <param name="uiLanguage">The window's language code.</param>
    /// <returns>The choices, without the "none" entry.</returns>
    public static IReadOnlyList<AudioLanguageChoice> All(string uiLanguage)
        => InUiLanguage(uiLanguage, () =>
        {
            var order = StringComparer.Create(CultureInfo.CurrentUICulture, ignoreCase: true);
            return Known.Value
                .Select(pair => new AudioLanguageChoice(pair.Key, pair.Value.DisplayName))
                .OrderBy(c => c.Name, order)
                .ToList();
        });

    /// <summary>
    /// The languages this Windows is set up for, as codes of this list.
    /// </summary>
    /// <returns>Each language once, in no particular order.</returns>
    /// <remarks>
    /// <para>
    /// Three places, because none of them alone says what someone means by "the languages I have
    /// set up". Measured on the user's machine on 2026-09-29: the language list under Settings
    /// (<c>HKCU\Control Panel\International\User Profile</c>, value <c>Languages</c>) held only
    /// <c>en-DE</c>, the display language was <c>en-US</c>, and German came in only through the
    /// regional format, <c>de-DE</c>. The user named "German and English" - the three together.
    /// </para>
    /// <para>
    /// The regional part is cut off, so <c>en-DE</c> and <c>en-US</c> are both English. A
    /// language this list does not have is left out rather than guessed at.
    /// </para>
    /// </remarks>
    public static IReadOnlyList<string> Windows()
    {
        var tags = new List<string>
        {
            CultureInfo.CurrentUICulture.Name,
            CultureInfo.CurrentCulture.Name
        };

        try
        {
            using var key = Microsoft.Win32.Registry.CurrentUser.OpenSubKey(@"Control Panel\International\User Profile");
            if (key?.GetValue("Languages") is string[] listed)
            {
                tags.AddRange(listed);
            }
        }
        catch (System.Security.SecurityException ex)
        {
            // The cultures above still stand; the list only adds to them.
            Log.Warn("could not read the Windows language list: " + ex.Message);
        }

        return tags
            .Select(tag => Canonical(tag.Split('-', '_')[0]))
            .OfType<string>()
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .ToList();
    }

    /// <summary>What a language is called in the window's language.</summary>
    /// <param name="code">A code <see cref="Canonical"/> returned.</param>
    /// <param name="uiLanguage">The window's language code.</param>
    /// <returns>The name, for example "Deutsch".</returns>
    public static string Name(string code, string uiLanguage)
        => InUiLanguage(uiLanguage, () => Known.Value[code].DisplayName);

    /// <summary>
    /// The code a setting names, in the form the list uses.
    /// </summary>
    /// <param name="setting">What the config or the window state holds: <c>de</c>, <c>deu</c>,
    /// <c>ger</c>, or nothing.</param>
    /// <returns>The code, or null for none and for one this tool does not know.</returns>
    public static string? Canonical(string? setting)
    {
        var wanted = setting?.Trim() ?? string.Empty;
        if (wanted.Length == 0)
        {
            return null;
        }

        if (Known.Value.ContainsKey(wanted))
        {
            return Known.Value.Keys.First(k => string.Equals(k, wanted, StringComparison.OrdinalIgnoreCase));
        }

        return Known.Value
            .Where(pair => string.Equals(pair.Value.ThreeLetterISOLanguageName, wanted, StringComparison.OrdinalIgnoreCase)
                || (Bibliographic.TryGetValue(pair.Value.ThreeLetterISOLanguageName, out var b)
                    && string.Equals(b, wanted, StringComparison.OrdinalIgnoreCase)))
            .Select(pair => pair.Key)
            .FirstOrDefault();
    }

    /// <summary>Every tag a track in this language may carry.</summary>
    /// <param name="code">A code <see cref="Canonical"/> returned.</param>
    /// <returns>For <c>de</c>: <c>de</c>, <c>deu</c> and <c>ger</c>.</returns>
    /// <remarks>
    /// The two-letter form is not theoretical: 64 episode tracks on the reference library carried
    /// a bare <c>de</c> on 2026-09-28, beside 25,145 with <c>deu</c>.
    /// </remarks>
    public static HashSet<string> Tags(string code)
    {
        var culture = Known.Value[code];
        var tags = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
        {
            culture.TwoLetterISOLanguageName,
            culture.ThreeLetterISOLanguageName
        };
        if (Bibliographic.TryGetValue(culture.ThreeLetterISOLanguageName, out var b))
        {
            tags.Add(b);
        }

        return tags;
    }

    /// <summary>Whether a track's tag names this language.</summary>
    /// <param name="tag">The track's language, as Jellyfin reports it.</param>
    /// <param name="tags">What <see cref="Tags"/> returned.</param>
    /// <returns>True for a match.</returns>
    /// <remarks>
    /// A regional tag such as <c>de-DE</c> counts for its language. Matroska allows BCP 47 tags
    /// beside the ISO 639-2 ones, and a German track does not stop being German by naming its
    /// country.
    /// </remarks>
    internal static bool Matches(string? tag, HashSet<string> tags)
    {
        if (string.IsNullOrWhiteSpace(tag))
        {
            return false;
        }

        var bare = tag.Trim();
        var cut = bare.IndexOfAny(['-', '_']);
        return tags.Contains(cut > 0 ? bare[..cut] : bare);
    }

    /// <summary>Whether a track says nothing about its language.</summary>
    /// <param name="tag">The track's language.</param>
    /// <returns>True for no tag and for <c>und</c>, "undetermined".</returns>
    internal static bool Unstated(string? tag)
        => string.IsNullOrWhiteSpace(tag) || string.Equals(tag.Trim(), "und", StringComparison.OrdinalIgnoreCase);

    /// <summary>Runs a read with the thread's UI culture set to the window's language.</summary>
    /// <typeparam name="T">What the read returns.</typeparam>
    /// <param name="uiLanguage">The window's language code.</param>
    /// <param name="read">The read.</param>
    /// <returns>Its result.</returns>
    private static T InUiLanguage<T>(string uiLanguage, Func<T> read)
    {
        var before = CultureInfo.CurrentUICulture;
        try
        {
            CultureInfo.CurrentUICulture = CultureInfo.GetCultureInfo(uiLanguage);
            return read();
        }
        finally
        {
            CultureInfo.CurrentUICulture = before;
        }
    }
}

/// <summary>
/// Movies and episodes without an audio track in the language picked in the tab.
/// </summary>
/// <remarks>
/// <para>
/// Three groups, because "no German track" is three different statements. A file whose tracks
/// all name other languages has no German track - that is the finding. A file with a track that
/// names no language, or says <c>und</c>, may well be German and cannot be told from here; it
/// gets a group of its own rather than being counted either way. And a file Jellyfin knows no
/// audio track for at all is a third thing again.
/// </para>
/// <para>
/// That third group comes FIRST (6.2.1, asked for by the user): it holds the fewest files - three
/// on the reference library - and the worst news, a file without sound or one Jellyfin never
/// managed to read. The tab counts its first group in red, so the red number is now that one.
/// </para>
/// <para>
/// Starts with every other check but answers only from the plugin's <c>AudioStreamsDB</c>, which
/// is about a second. Without that route the answer is <c>Fields=MediaStreams</c> over every movie
/// and episode - measured 2026-09-28: 136 s and 136 MB - and that is paid only when somebody
/// presses the tab's button (<see cref="ScanOptions.ViaButton"/>). Until then the tab says why it
/// is empty instead of showing a zero: "not measured" must not look like "nothing found".
/// </para>
/// <para>
/// <b>Why that route and not <c>MediaInfoDB</c>, which carried the same tracks in JFLint 12.39:</b>
/// <c>MediaInfoDB</c> starts from the video stream, so a file Jellyfin recorded no stream for is
/// not in its answer at all - three on the reference library on 2026-09-29, exactly the files the
/// first group is for. <c>AudioStreamsDB</c> starts from the items and says how many streams each
/// has, which is what tells a file that was never read from one without audio.
/// </para>
/// <para>
/// <b>The server already leaves out the files with a track in the language</b>
/// (<c>withoutLanguage</c>), and the rule is applied here all the same, because the HTTP stage
/// needs it anyway. That makes it two readings of one rule, so they are checked against each
/// other: a row the plugin kept that this rule counts as a match is logged, not dropped silently -
/// it means the plugin predates the filter or reads a language differently, and the acceptance
/// check compares both readings over the whole library.
/// </para>
/// <para>
/// No library half and no stage 2, for the reason <see cref="PluginRoute.FetchSingle{T}"/> gives:
/// stream rows can only be asked for one item at a time through the object model.
/// </para>
/// </remarks>
public static class AudioLanguageScan
{
    private const int RankNone = 0;
    private const int RankOther = 1;
    private const int RankUnstated = 2;

    /// <summary>
    /// How <see cref="PluginRoute.FetchSingle{T}"/> notes a 400 - and the only 400
    /// <c>AudioStreamsDB</c> documents is a <c>withoutLanguage</c> it does not know.
    /// </summary>
    private const string PluginRefusedLanguage = "HTTP 400";

    /// <summary>Lists the files without a track in the chosen language.</summary>
    /// <param name="context">The session, progress and the language.</param>
    /// <returns>The findings in three groups, or nothing with <see cref="ScanState.NotMeasured"/> set.</returns>
    public static IReadOnlyList<IScanRow> Run(ScanContext context)
    {
        var lang = context.Session.Lang;
        var state = context.State;
        var options = context.Options;

        var code = AudioLanguages.Canonical(options.AudioLanguage);
        if (code is null)
        {
            if (!string.IsNullOrWhiteSpace(options.AudioLanguage))
            {
                Log.Warn("AudioLanguage '" + options.AudioLanguage.Trim()
                    + "' is not a language code this tool knows - the audio language tab stays empty");
            }

            state.Total = 1;
            state.Done = 1;
            state.NotMeasured = new ScanNotMeasured(
                lang.InEnglish.T("TabAudioLangNoLanguage"), lang.T("TabAudioLangNoLanguage"));
            return [];
        }

        // A fetch the server filtered for one language regroups only under that one: the files
        // with a German track were never sent, so it cannot answer for English.
        var fetch = options.RegroupOnly ? options.AudioCache?.Last : null;
        if (fetch is not null && fetch.Language is not null
            && !string.Equals(fetch.Language, code, StringComparison.OrdinalIgnoreCase))
        {
            fetch = null;
        }

        if (fetch is null)
        {
            fetch = Fetch(context, code, out var refusal);
            if (options.AudioCache is not null)
            {
                options.AudioCache.Last = fetch;
            }

            if (fetch is null)
            {
                state.Total = 1;
                state.Done = 1;
                // Its own sentence for the one refusal that is not about tracks: the route works and
                // the server's language list lacks this one - 58 of this tool's 251, measured by the
                // plugin session on 2026-09-29 (codes from ISO 639-3 such as agq and ksh). "Sends
                // no audio tracks" would be the catch-all claiming the case it was written for.
                state.NotMeasured = refusal == PluginRefusedLanguage
                    ? new ScanNotMeasured(lang.InEnglish.T("TabAudioLangPluginUnknown"), lang.T("TabAudioLangPluginUnknown"))
                    : new ScanNotMeasured(
                        lang.InEnglish.T("TabAudioLangNeedsButton", refusal), lang.T("TabAudioLangNeedsButton", refusal));
                return [];
            }
        }

        state.Fallbacks = fetch.Fallbacks;
        state.Total = Math.Max(fetch.Items.Count, 1);
        state.Done = 0;

        var tags = AudioLanguages.Tags(code);
        var rows = new List<Row>();
        var keptWithMatch = new List<AudioItem>();
        foreach (var item in fetch.Items)
        {
            state.Advance();

            // A virtual episode is a catalogue entry, not a file - it has no tracks to lack.
            if (item.Path.Length == 0) { continue; }

            int rank;
            if (item.Tracks.Count == 0) { rank = RankNone; }
            else if (item.Tracks.Any(t => AudioLanguages.Matches(t.Language, tags)))
            {
                if (fetch.Language is not null) { keptWithMatch.Add(item); }
                continue;
            }
            else if (item.Tracks.Any(t => AudioLanguages.Unstated(t.Language))) { rank = RankUnstated; }
            else { rank = RankOther; }

            rows.Add(new Row
            {
                ItemId = item.Id,
                Series = item.Label,
                Finding = rank != RankNone
                    ? string.Join(", ", item.Tracks
                        .OrderBy(t => t.Index)
                        .Select(t => DuplicatesScan.AudioLabel(t.Language, t.Codec, t.Profile, t.Layout, t.Channels)))
                    : item.StreamCount == 0
                        ? lang.T("TabAudioLangNoStreams")
                        : lang.T("TabAudioLangNoTracks"),
                JellyfinFolder = item.Path,
                SortKey = item.Label,
                Rank = rank
            });
        }

        // Said out loud rather than dropped quietly: two readings of one rule disagreeing is a
        // finding about the tool, and the grid is the wrong place for it but the log is not.
        if (keptWithMatch.Count > 0)
        {
            Log.Warn(string.Create(
                CultureInfo.InvariantCulture,
                $"AudioStreamsDB kept {keptWithMatch.Count} file(s) with a '{code}' track although asked to leave them out - ")
                + "a plugin older than 12.41 ignores the filter, a newer one reads the language differently from this tool. "
                + "First: " + keptWithMatch[0].Path);
        }

        return Finish(rows, lang, AudioLanguages.Name(code, lang.Code));
    }

    /// <summary>
    /// Asks for the movies and episodes without a track in the language, the plugin first.
    /// </summary>
    /// <param name="context">The session and options.</param>
    /// <param name="code">The language, as <see cref="AudioLanguages.Canonical"/> returned it.</param>
    /// <param name="refusal">Why the plugin could not answer, when this returns null.</param>
    /// <returns>The fetch, or null when only HTTP could answer and nobody pressed the button.</returns>
    /// <remarks>
    /// The plugin answers for one language, HTTP for every file. A server that knows no such
    /// language answers 400, which lands here as a refusal like any other - the tab says so and
    /// the button still reaches HTTP, where the tool's own list decides.
    /// </remarks>
    private static AudioFetch? Fetch(ScanContext context, string code, out string refusal)
    {
        var client = context.Session.Client;
        var options = context.Options;
        refusal = string.Empty;

        var fallbacks = new List<ScanFallback>();
        var fast = PluginRoute.FetchSingle<RouteRow>(
            client, "AudioStreams", options.FirstStage, fallbacks, "?withoutLanguage=" + Uri.EscapeDataString(code));

        // The field is promised to be always there and never null, so a missing one is not
        // "no tracks" - reading it that way would list every file as having no audio.
        if (fast is not null && fast.Any(r => r.AudioStreams is null || r.StreamCount is null))
        {
            fallbacks.Add(new ScanFallback("AudioStreams", 3, "the route sends rows without AudioStreams or StreamCount"));
            fast = null;
        }

        if (fast is not null)
        {
            return new AudioFetch(fast.Select(Adapt).ToList(), [], code);
        }

        if (!options.ViaButton)
        {
            refusal = fallbacks.LastOrDefault()?.Reason ?? "no answer";
            return null;
        }

        // The same query the media-tag scan makes, so the two stages of both answer about the same
        // set of items. The path filter below drops the virtual episodes it returns as well.
        var items = client.GetJson<ItemsResponse>(
                "/Items?Recursive=true&IncludeItemTypes=Movie,Episode" +
                "&Fields=Path,MediaStreams,SeriesName&EnableImages=false&Limit=200000" +
                JellyfinClient.NoBoxSetCollapse)
            .Items;
        return new AudioFetch(items.Select(Adapt).ToList(), fallbacks, null);
    }

    /// <summary>Headings, placeholders and order.</summary>
    /// <param name="rows">The findings.</param>
    /// <param name="lang">The texts.</param>
    /// <param name="language">The chosen language's name, for the second heading.</param>
    /// <returns>The rows, ready for the grid.</returns>
    /// <remarks>
    /// Its own rather than <c>MediaTagScan.Finish</c>, because a heading names the language
    /// - "No German audio track" - and that helper formats a heading with its count alone.
    /// </remarks>
    private static List<IScanRow> Finish(List<Row> rows, Lang lang, string language)
    {
        // Indexed by rank, so this order IS the order on screen.
        string[] formats =
        [
            lang.T("TabAudioLangGroupNone", GroupHeading.CountSlot, language),
            lang.T("TabAudioLangGroupOther", GroupHeading.CountSlot, language),
            lang.T("TabAudioLangGroupUnstated", GroupHeading.CountSlot, language)
        ];

        for (var rank = 0; rank < formats.Length; rank++)
        {
            var total = rows.Count(r => r.Rank == rank);
            if (total == 0)
            {
                rows.Add(new Row { Finding = lang.T("TabAudioLangEmpty"), Rank = rank, IsPlaceholder = true });
            }

            foreach (var row in rows.Where(r => r.Rank == rank))
            {
                row.GroupFormat = formats[rank];
                row.GroupTotal = total;
                row.Group = GroupHeading.Render(formats[rank], formats[rank], total, total);
            }
        }

        // The path breaks the tie: every episode of one series shares its sort key, and two
        // sources hand them back in different orders - see MediaTagScan.Finish.
        return rows
            .OrderBy(r => r.Rank)
            .ThenBy(r => r.SortKey, StringComparer.CurrentCultureIgnoreCase)
            .ThenBy(r => r.JellyfinFolder, StringComparer.Ordinal)
            .Cast<IScanRow>()
            .ToList();
    }

    private static AudioItem Adapt(RouteRow row) => new(
        row.Id ?? string.Empty,
        (string.IsNullOrEmpty(row.SeriesName) ? row.Name : row.SeriesName) ?? string.Empty,
        row.Path ?? string.Empty,
        row.StreamCount!.Value,
        row.AudioStreams!
            .Select(s => new AudioTrack(s.Index, s.Language, s.Codec, s.Profile, s.ChannelLayout, s.Channels))
            .ToList());

    /// <remarks>
    /// The stream count is every stream HTTP lists, the same thing the plugin counts: only the
    /// difference between none and some is read, and that is what "never read" means on both.
    /// </remarks>
    private static AudioItem Adapt(Item item) => new(
        item.Id ?? string.Empty,
        (string.IsNullOrEmpty(item.SeriesName) ? item.Name : item.SeriesName) ?? string.Empty,
        item.Path ?? string.Empty,
        item.MediaStreams?.Count ?? 0,
        (item.MediaStreams ?? [])
            .Where(s => string.Equals(s.Type, "Audio", StringComparison.OrdinalIgnoreCase))
            .Select(s => new AudioTrack(s.Index, s.Language, s.Codec, s.Profile, s.ChannelLayout, s.Channels))
            .ToList());

    /// <summary>One row of <c>/JFLint/AudioStreamsDB</c>, the fields this scan reads.</summary>
    private sealed class RouteRow
    {
        public string? Id { get; set; }

        public string? Name { get; set; }

        public string? SeriesName { get; set; }

        public string? Path { get; set; }

        /// <summary>Streams of any kind Jellyfin recorded, 0 for a file it never read.</summary>
        /// <remarks>Nullable so that a route without the field is told from a real 0.</remarks>
        public int? StreamCount { get; set; }

        /// <summary>The audio tracks - promised never null, empty for none.</summary>
        public List<Stream>? AudioStreams { get; set; }
    }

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

        public List<Stream>? MediaStreams { get; set; }
    }

    /// <summary>One stream, as HTTP and the plugin's <c>AudioStreamDto</c> both spell it.</summary>
    /// <remarks>The plugin's list holds audio tracks only and carries no type.</remarks>
    private sealed class Stream
    {
        public string? Type { get; set; }

        public int Index { get; set; }

        public string? Codec { get; set; }

        public string? Profile { get; set; }

        public string? Language { get; set; }

        public string? ChannelLayout { get; set; }

        public int? Channels { get; set; }
    }
}
