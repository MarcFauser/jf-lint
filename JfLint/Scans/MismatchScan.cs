#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;

namespace JfLint.Scans;

/// <summary>
/// An entry whose folder name and recognised name have little in common.
/// </summary>
/// <param name="JellyfinName">The name in the flat, unscoped list.</param>
/// <param name="JellyfinNameUser">The name a user sees, or empty when there is none.</param>
/// <param name="Folder">The folder on disk.</param>
/// <param name="Kind">"Series" or "Movie", translated.</param>
/// <param name="Type">The same, untranslated.</param>
/// <param name="Overlap">How much they share, as a percentage.</param>
/// <param name="OverlapVal">The same as a number, which is what it sorts on.</param>
/// <param name="Path">The item's own folder, for opening it.</param>
/// <param name="FolderPath">Its parent - the stable key for the "checked, this is fine" list.</param>
/// <param name="Series">The folder again, for the shared toolbar.</param>
/// <param name="SeriesId">Its id.</param>
public sealed record MismatchRow(
    string JellyfinName,
    string JellyfinNameUser,
    string Folder,
    string Kind,
    string Type,
    string Overlap,
    double OverlapVal,
    string Path,
    string FolderPath,
    string Series,
    string SeriesId) : IScanRow
{
    /// <summary>Gets 0: this tab's groups have no intended order of their own.</summary>
    public int Rank => 0;

    /// <summary>Gets an empty heading: this tab is not grouped.</summary>
    public string Group => string.Empty;

    /// <summary>Gets null: this tab is not grouped.</summary>
    public string? Group2 => null;

    /// <summary>Gets false: this tab has no placeholders.</summary>
    public bool IsPlaceholder => false;

    /// <summary>Gets why this hit was marked as fine, or empty.</summary>
    /// <remarks>
    /// The next three are not scan output - the scan never sets them. They are filled in when
    /// a row is matched against the "checked, this is fine" list on bind, and they exist here
    /// rather than on a second row type because the lower grid shows the SAME row, only with
    /// the decision attached. A second type would mean the diagnosis, the toolbar and the
    /// double-click all needing a case for it.
    /// </remarks>
    public string Reason { get; init; } = string.Empty;

    /// <summary>Gets the day it was marked, as <c>yyyy-MM-dd</c>, or empty.</summary>
    public string Added { get; init; } = string.Empty;

    /// <summary>
    /// Gets a value indicating whether this is a stored decision the scan no longer returns.
    /// </summary>
    /// <remarks>
    /// Such an entry is still listed, greyed out, rather than dropped: the folder may have
    /// been renamed, or the mis-identification may have been fixed, and either way the
    /// decision should be visible so it can be removed instead of sitting in the file unseen.
    /// </remarks>
    public bool IsMissing { get; init; }
}

/// <summary>
/// Items whose on-disk folder does not look like the name Jellyfin recognised.
/// </summary>
/// <remarks>
/// <para>
/// A cheap signal for a wrong provider match. The folder's title part - everything before
/// the year or the Sxx token - is tokenised and compared to the recognised name; anything
/// below half overlap is listed, worst first.
/// </para>
/// <para>
/// The primary query is deliberately NOT user-scoped, which is aggressive on purpose: it
/// also surfaces the non-survivor folders of merged series and items whose flat record is
/// still stale after an in-place fix. A second, user-scoped query supplies the name a user
/// actually sees, in its own column, so a genuinely wrong item can be told apart from one
/// that is already fixed but not yet re-cached.
/// </para>
/// </remarks>
public static class MismatchScan
{
    /// <summary>List a row when less than half the title words overlap.</summary>
    private const double Threshold = 0.5;

    /// <summary>
    /// Words that carry no identity: articles and prepositions in five languages, and the
    /// usual scene-release tags. Dropped from both sides before comparing.
    /// </summary>
    private static readonly HashSet<string> StopWords = new(StringComparer.OrdinalIgnoreCase)
    {
        "the", "a", "an", "of", "and", "or", "to", "in", "on", "at", "for",
        "der", "die", "das", "ein", "eine", "und", "von", "im", "zu", "den", "dem",
        "le", "la", "les", "el", "los", "las", "il", "lo",
        "german", "english", "dubbed", "uncut", "remastered", "ws", "complete", "anime",
        "dl", "ml", "dvdrip", "bdrip", "bluray", "webrip", "web", "hdtv", "hdrip", "dvd",
        "x264", "x265", "h264", "h265", "hevc", "avc", "ac3", "ac3d", "aac", "dts", "dtsd",
        "dd", "ddp", "eac3",
        "720p", "1080p", "2160p", "480p", "uhd", "hd", "sd", "nf", "repack", "proper",
        "internal", "extended"
    };

    private static readonly Regex Marks = new(@"\p{Mn}+", RegexOptions.Compiled);
    private static readonly Regex Separators = new(@"[._\-]", RegexOptions.Compiled);
    private static readonly Regex NotWordChars = new(@"[^A-Z0-9 ]", RegexOptions.Compiled);
    private static readonly Regex Spaces = new(@"\s+", RegexOptions.Compiled);
    private static readonly Regex Digits = new(@"^\d+$", RegexOptions.Compiled);
    private static readonly Regex NotAlphanumeric = new(@"[^A-Z0-9]", RegexOptions.Compiled);

    // Everything up to the first year or Sxx / SxxExx token.
    private static readonly Regex TitlePart = new(
        @"^(.+?)[.\s_-]+((?:19|20)\d{2}|[Ss]\d{1,2}(?:[Ee]\d+)?)(?=[.\s_-]|$)", RegexOptions.Compiled);

    private static readonly Regex VideoFile = new(
        @"\.(mkv|mp4|avi|m4v|ts|m2ts|mts|vob|mov|wmv|flv|webm|mpg|mpeg|iso)$",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);

    /// <summary>
    /// Lists every item whose folder and name disagree.
    /// </summary>
    /// <param name="context">The session and progress.</param>
    /// <returns>One row per suspect item, worst overlap first.</returns>
    public static IReadOnlyList<IScanRow> Run(ScanContext context)
    {
        var client = context.Session.Client;
        var lang = context.Session.Lang;

        // Series without a user context, movies with one - see Fetch for why they cannot
        // share a query on Jellyfin 12.
        var items = Fetch(client, "Series", null)
            .Concat(Fetch(client, "Movie", context.Session.UserId))
            .Where(i => !string.IsNullOrEmpty(i.Path) && !string.IsNullOrEmpty(i.Name))
            .ToList();

        context.State.Total = Math.Max(items.Count, 1);
        context.State.Done = 0;

        var userNames = UserNames(client, context.Session.UserId);

        var rows = new List<MismatchRow>();
        foreach (var item in items)
        {
            context.State.Advance();

            var trimmed = item.Path!.TrimEnd('/', '\\');
            var rawLeaf = trimmed.Split('/', '\\').LastOrDefault() ?? string.Empty;

            // Movie paths are usually the video file: use its parent folder as the leaf.
            var isFile = VideoFile.IsMatch(rawLeaf);
            var folderServerPath = isFile
                ? trimmed[..Math.Max(trimmed.LastIndexOfAny(['/', '\\']), 0)]
                : trimmed;
            var leaf = isFile
                ? folderServerPath.Split('/', '\\').LastOrDefault() ?? string.Empty
                : rawLeaf;

            var title = FolderTitle(leaf);
            var folderTokens = Tokenize(title);
            if (folderTokens.Count == 0)
            {
                continue;
            }

            // Compared against BOTH the localised name and the original title, taking the
            // better of the two: a German name against an English release folder, or the
            // other way round, is not a mis-match and would otherwise fill the tab.
            var overlap = Jaccard(folderTokens, Tokenize(item.Name));
            if (!string.IsNullOrEmpty(item.OriginalTitle))
            {
                overlap = Math.Max(overlap, Jaccard(folderTokens, Tokenize(item.OriginalTitle)));
            }

            if (overlap < 0 || overlap >= Threshold)
            {
                continue;   // nothing comparable on either side, or close enough
            }

            // Safety net for word-splitting and spelling: if the squished folder title
            // contains the name or the original, or the other way round, it is the same
            // title written differently - "Dragon Ball" against "Dragonball".
            var squishedFolder = Squish(title);
            if (SubstringMatch(squishedFolder, Squish(item.Name))
                || (!string.IsNullOrEmpty(item.OriginalTitle)
                    && SubstringMatch(squishedFolder, Squish(item.OriginalTitle))))
            {
                continue;
            }

            rows.Add(new MismatchRow(
                JellyfinName: item.Name!,
                JellyfinNameUser: item.Id is not null && userNames.TryGetValue(item.Id, out var un) ? un : string.Empty,
                Folder: leaf,
                Kind: lang.T(string.Equals(item.Type, "Movie", StringComparison.Ordinal) ? "KindMovie" : "KindSeries"),
                Type: item.Type ?? string.Empty,
                Overlap: ((int)Math.Round(overlap * 100)).ToString(CultureInfo.InvariantCulture) + " %",
                OverlapVal: overlap,

                // Synthesised so the shared "open folder" helper - which opens the PARENT of
                // Path - lands on the item's own folder for both movies and series.
                Path: folderServerPath.TrimEnd('/', '\\') + "/" + leaf,
                FolderPath: folderServerPath.TrimEnd('/', '\\'),
                Series: leaf,
                SeriesId: item.Id ?? string.Empty));
        }

        return rows
            .OrderBy(r => r.OverlapVal)
            .ThenBy(r => r.JellyfinName, StringComparer.CurrentCultureIgnoreCase)
            .ThenBy(r => r.Path, StringComparer.CurrentCultureIgnoreCase)
            .ToList();
    }

    /// <summary>
    /// Id to the name a user sees, for the comparison column.
    /// </summary>
    /// <param name="client">The server.</param>
    /// <param name="userId">Whose view, or empty to skip it.</param>
    /// <returns>The map; merged series leave their non-survivors out of it.</returns>
    /// <remarks>
    /// It costs about a second, five times the unscoped query, and in a library where nothing
    /// is mid-repair it shows nothing new - measured 2,911 identical, 0 different, 1,063
    /// blank. But that is the RESTING state. The column earns its place in the minutes after
    /// a fix, when the flat list is still stale and this is what says the item is already
    /// done, which is exactly when this tab is open.
    /// </remarks>
    /// <summary>
    /// Fetches one item type, with or without a user context.
    /// </summary>
    /// <param name="client">The server.</param>
    /// <param name="type">The single <c>IncludeItemTypes</c> value.</param>
    /// <param name="userId">The user, or <c>null</c> for the unmerged view.</param>
    /// <returns>The items of that type.</returns>
    /// <remarks>
    /// Series and movies cannot share one query on Jellyfin 12. Dropping the user context
    /// pulls the two in OPPOSITE directions, measured per library on 2026-09-10 (untyped,
    /// with ParentId): Movies 1738 without against 2066 with, Anime Movies 315 against 436 -
    /// both LOSE entries - while Series gains 33146 against 26186 and Anime Series 13003
    /// against 10789. This check needs both halves: the series SPLIT across release folders,
    /// which only the unmerged view shows and which is the whole point of comparing a folder
    /// against a name, and the COMPLETE movies, 651 of which the unscoped query drops.
    /// The loss is NOT the type filter: the same movie library queried UNTYPED without a
    /// user loses the same 486 entries (1427 of 1913 either way). The filter has a separate
    /// defect beside it - without a user, BoxSets come back for IncludeItemTypes=Movie, and
    /// their path points into Jellyfin's own data directory, so every one of them would land
    /// here as a folder that disagrees with its name. Asking with a user for movies settles
    /// both, and it is faster, not slower: fewer rows come back.
    /// A server-wide untyped count hides all of this, because the series surplus outweighs
    /// the movie loss - so this is measured per library, never globally.
    /// </remarks>
    private static List<Item> Fetch(JellyfinClient client, string type, string? userId)
        => client.GetJson<ItemsResponse>(
            "/Items?Recursive=true&IncludeItemTypes=" + type
            + "&Fields=Path,OriginalTitle&EnableImages=false&Limit=100000"
            + (string.IsNullOrEmpty(userId) ? string.Empty : "&userId=" + userId)).Items;

    private static Dictionary<string, string> UserNames(JellyfinClient client, string userId)
    {
        var map = new Dictionary<string, string>(StringComparer.Ordinal);
        if (string.IsNullOrEmpty(userId))
        {
            return map;
        }

        try
        {
            foreach (var item in client.GetJson<ItemsResponse>(
                         "/Items?Recursive=true&IncludeItemTypes=Series,Movie&Fields=Path"
                         + "&EnableImages=false&Limit=100000&userId=" + userId).Items)
            {
                if (item.Id is not null)
                {
                    map[item.Id] = item.Name ?? string.Empty;
                }
            }
        }
        catch (System.Net.Http.HttpRequestException ex)
        {
            if (JellyfinClient.IsAuthFailure(ex))
            {
                throw;
            }

            Log.Warn("user-scoped names unavailable (" + ex.Message + ") - that column stays empty");
        }

        return map;
    }

    private static string FolderTitle(string leaf)
    {
        var m = TitlePart.Match(leaf);
        return m.Success ? m.Groups[1].Value : leaf;
    }

    /// <summary>
    /// Splits a title into the words that carry identity.
    /// </summary>
    /// <param name="text">The title.</param>
    /// <returns>Upper-cased tokens, stop words and bare numbers removed.</returns>
    /// <remarks>
    /// <para>
    /// German umlauts are transliterated rather than stripped, so "Auslöschung" and
    /// "Ausloeschung" agree. Everything else accented is folded by decomposing and dropping
    /// the combining marks, which is why the umlauts have to go first: otherwise Ü would
    /// become U rather than UE.
    /// </para>
    /// <para>
    /// Capital ẞ needs a line of its own. Unlike the umlauts it does NOT fold under
    /// ToUpperInvariant - ß stays ß and ẞ stays ẞ - so one replacement catches only one of
    /// the two spellings, and the other survives to be stripped as a non-letter. The former
    /// lower-casing hid this, because ToLowerInvariant does map ẞ to ß. Measured: without the
    /// second line "STRAẞE" normalises to STRAE while "Straße" gives STRASSE.
    /// </para>
    /// <para>
    /// And then AE, OE and UE fold to the bare vowel, on both sides alike - see
    /// <see cref="FoldVowels"/>.
    /// </para>
    /// </remarks>
    private static List<string> Tokenize(string? text)
    {
        if (string.IsNullOrWhiteSpace(text))
        {
            return [];
        }

        var t = text.ToUpperInvariant()
            .Replace("Ä", "AE", StringComparison.Ordinal)
            .Replace("Ö", "OE", StringComparison.Ordinal)
            .Replace("Ü", "UE", StringComparison.Ordinal)
            .Replace("ß", "SS", StringComparison.Ordinal)
            .Replace("ẞ", "SS", StringComparison.Ordinal);

        t = FoldVowels(Marks.Replace(t.Normalize(NormalizationForm.FormD), string.Empty));
        t = NotWordChars.Replace(Separators.Replace(t, " "), " ");

        return Spaces.Split(t)
            .Where(w => w.Length >= 2 && !StopWords.Contains(w) && !Digits.IsMatch(w))
            .ToList();
    }

    /// <summary>How much two token lists share, as intersection over union.</summary>
    /// <param name="a">One side.</param>
    /// <param name="b">The other.</param>
    /// <returns>0 to 1, or -1 when either side has nothing comparable.</returns>
    private static double Jaccard(List<string> a, List<string> b)
    {
        if (a.Count == 0 || b.Count == 0)
        {
            return -1;
        }

        var intersection = new HashSet<string>(a, StringComparer.OrdinalIgnoreCase);
        var union = new HashSet<string>(a, StringComparer.OrdinalIgnoreCase);
        intersection.IntersectWith(b);
        union.UnionWith(b);
        return union.Count > 0 ? (double)intersection.Count / union.Count : 0;
    }

    /// <summary>The title with every separator removed, for the substring safety net.</summary>
    /// <param name="text">The title.</param>
    /// <returns>Upper-cased, folded, alphanumeric only.</returns>
    private static string Squish(string? text)
    {
        if (string.IsNullOrWhiteSpace(text))
        {
            return string.Empty;
        }

        var s = text.ToUpperInvariant()
            .Replace("Ä", "AE", StringComparison.Ordinal)
            .Replace("Ö", "OE", StringComparison.Ordinal)
            .Replace("Ü", "UE", StringComparison.Ordinal)
            .Replace("ß", "SS", StringComparison.Ordinal)
            .Replace("ẞ", "SS", StringComparison.Ordinal);

        s = FoldVowels(Marks.Replace(s.Normalize(NormalizationForm.FormD), string.Empty));
        return NotAlphanumeric.Replace(s, string.Empty);
    }

    /// <summary>AE, OE and UE reduced to the bare vowel, for comparing only.</summary>
    /// <param name="upper">Upper-cased, umlauts already transliterated.</param>
    /// <returns>The folded text.</returns>
    /// <remarks>
    /// <para>
    /// A German umlaut reaches this tab in THREE spellings, not two: Ragnarök, Ragnaroek - and
    /// Ragnarok, the way an English provider name writes it. The transliteration above makes
    /// the first two agree; this makes the third agree with both. <c>Record of Ragnarok</c>
    /// against the folder <c>Ragnaroek.S01…</c> shared no word and sat on the tab at 0 %,
    /// though the match was right.
    /// </para>
    /// <para>
    /// Applied to both sides, so a word that simply contains the letters (QUEEN, POE, BLUE)
    /// changes the same way on each and still compares equal to itself. Measured on 2026-09-23
    /// over the 70 rows on the tab: it clears the three Record of Ragnarok folders and no other
    /// row.
    /// </para>
    /// </remarks>
    private static string FoldVowels(string upper) => upper
        .Replace("AE", "A", StringComparison.Ordinal)
        .Replace("OE", "O", StringComparison.Ordinal)
        .Replace("UE", "U", StringComparison.Ordinal);

    /// <summary>
    /// Whether the shorter of two squished titles is contained in the longer.
    /// </summary>
    /// <param name="a">One side.</param>
    /// <param name="b">The other.</param>
    /// <returns>True when they are the same title written differently.</returns>
    /// <remarks>
    /// Both have to be at least five characters. Below that a substring match says nothing -
    /// almost any short string is inside almost any long one.
    /// </remarks>
    private static bool SubstringMatch(string a, string b)
    {
        if (a.Length < 5 || b.Length < 5)
        {
            return false;
        }

        return a.Length >= b.Length
            ? a.Contains(b, StringComparison.Ordinal)
            : b.Contains(a, StringComparison.Ordinal);
    }

    private sealed class ItemsResponse
    {
        public List<Item> Items { get; set; } = [];
    }

    private sealed class Item
    {
        public string? Id { get; set; }

        public string? Name { get; set; }

        public string? OriginalTitle { get; set; }

        public string? Path { get; set; }

        public string? Type { get; set; }
    }
}
