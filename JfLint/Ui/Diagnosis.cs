#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using JfLint.Scans;

namespace JfLint.Ui;

/// <summary>
/// What the tool knows about one row, as text to paste somewhere else.
/// </summary>
/// <remarks>
/// <para>
/// This is the answer to "why is this row here?", and on the mismatch and no-provider-id
/// tabs it is the whole point of the tab: the NFO line says whether a scene <c>.nfo</c>
/// next to the video carries an IMDb id, and that single fact explains most wrong
/// identifications. A tab that lists findings without it is a list one cannot act on.
/// </para>
/// <para>
/// Three shapes, because the rows are three kinds of thing. An item row (mismatch, no id)
/// gets the server asked about the item itself - ids, fetcher order, NFOs. An episode
/// without a season gets its file, the numbers Jellyfin failed to parse out of the name,
/// and its siblings, because the naming pattern IS the defect. Everything else gets the
/// finding and its path.
/// </para>
/// <para>
/// Dispatch is one <c>switch</c> over the row types, the same way <see cref="RowFacts"/>
/// does it: a row shape added later shows up as a missing case in one file rather than as
/// a menu entry that silently produces nothing.
/// </para>
/// </remarks>
public static class Diagnosis
{
    /// <summary>Between two blocks when several rows are copied at once.</summary>
    private static readonly string Rule =
        Environment.NewLine + Environment.NewLine + new string('-', 60) + Environment.NewLine + Environment.NewLine;

    /// <summary>
    /// The libraries, for the fetcher line.
    /// </summary>
    /// <param name="client">The server.</param>
    /// <returns>The libraries, or an empty list when they cannot be had.</returns>
    /// <remarks>
    /// Fetched once per copy rather than once per row: selecting a season's worth of rows
    /// would otherwise make the same call twenty times. An empty list is not an error here -
    /// the fetcher line then says so and the rest of the diagnosis is still worth having.
    /// </remarks>
    public static IReadOnlyList<LibraryInfo> Libraries(JellyfinClient client)
    {
        try
        {
            return client.GetJson<List<LibraryInfo>>("/Library/VirtualFolders");
        }
        catch (System.Net.Http.HttpRequestException ex)
        {
            Log.Warn("could not list the libraries (" + ex.Message + ") - the diagnosis omits the fetcher order");
            return [];
        }
    }

    /// <summary>
    /// The diagnosis for several rows, as one text.
    /// </summary>
    /// <param name="rows">What the user selected.</param>
    /// <param name="context">The server and the path mapping.</param>
    /// <param name="tabLine">The line naming the tab the rows came from, see <see cref="TabLine"/>; null for none.</param>
    /// <returns>
    /// The text, how many blocks it holds, and what to call the first one; null when no row
    /// could be described.
    /// </returns>
    public static Result? Build(IEnumerable<object?> rows, DiagnosisContext context, string? tabLine = null)
    {
        var real = rows.Where(RowFacts.IsActionable).ToList();
        if (real.Count == 0)
        {
            return null;
        }

        var libraries = Libraries(context.Client);
        var described = real
            .Select(r => (Row: r, Text: Build(r, context, libraries)))
            .Where(b => b.Text is not null)
            .ToList();

        // Once on top rather than in every block: all the rows of one copy come from one tab.
        var head = tabLine is null ? string.Empty : tabLine + Environment.NewLine + Environment.NewLine;
        return described.Count == 0
            ? null
            : new Result(
                head + string.Join(Rule, described.Select(b => b.Text)),
                described.Count,
                Label(described[0].Row));
    }

    /// <summary>
    /// The line naming the tab a diagnosis was copied from.
    /// </summary>
    /// <param name="tabs">The tab, or the tabs a scan fills when the caller cannot tell which.</param>
    /// <param name="lang">The window's texts.</param>
    /// <returns>The line, or null when there is no tab to name.</returns>
    /// <remarks>
    /// Without it a pasted diagnosis does not say where it came from: the same row shape sits on
    /// several tabs, and the first question back is "which one?". In English like the rest of
    /// the text, and as the tab strip names it where that differs - the rule the "scan finished"
    /// line in the log follows, where a difference in case alone is none.
    /// </remarks>
    public static string? TabLine(IEnumerable<TabDefinition> tabs, Lang lang)
    {
        var names = tabs
            .Select(t => (English: lang.InEnglish.T(t.HeaderKey), Here: lang.T(t.HeaderKey)))
            .Select(t => "\"" + t.English + "\""
                         + (string.Equals(t.English, t.Here, StringComparison.OrdinalIgnoreCase)
                             ? string.Empty
                             : " (" + lang.Code + ": \"" + t.Here + "\")"))
            .ToList();
        return names.Count == 0 ? null : "Tab      : " + string.Join(", ", names);
    }

    /// <summary>What a diagnosis came out as.</summary>
    /// <param name="Text">The whole thing, blocks separated by a rule.</param>
    /// <param name="Count">How many rows it describes.</param>
    /// <param name="Label">What to call the first row, for the status line.</param>
    public sealed record Result(string Text, int Count, string Label);

    /// <summary>
    /// What to call a row in the status line.
    /// </summary>
    /// <param name="row">The row.</param>
    /// <returns>Its folder, file or name - the most specific one it has.</returns>
    /// <remarks>
    /// Most specific first: a folder says more than a series name when several folders of one
    /// series are on the tab, which is exactly the case these tabs are full of.
    /// </remarks>
    private static string Label(object? row) => row switch
    {
        MismatchRow m => First(m.Folder, m.JellyfinName),
        NoIdRow n => First(n.Folder, n.JellyfinName),
        UnknownRow u => First(u.File, u.Series),
        ExtraRow e => First(e.File, e.Series),
        UnassignedRow u => First(u.Folder),
        MissingRow m => First(m.Code, m.Series),
        Row r => First(r.Series, r.Finding),
        _ => string.Empty
    };

    private static string First(params string?[] candidates)
        => candidates.FirstOrDefault(c => !string.IsNullOrWhiteSpace(c)) ?? string.Empty;

    /// <summary>The diagnosis for one row.</summary>
    /// <param name="row">The row.</param>
    /// <param name="context">The server and the path mapping.</param>
    /// <param name="libraries">The libraries, for the fetcher line.</param>
    /// <returns>The text, or null when the row says nothing worth copying.</returns>
    private static string? Build(object? row, DiagnosisContext context, IReadOnlyList<LibraryInfo> libraries)
        => row switch
        {
            MismatchRow m => Item(
                m.Type, m.JellyfinName, m.JellyfinNameUser, m.Folder, m.FolderPath, m.SeriesId,
                context, libraries),

            // No user-scoped name on this shape, and that is not an omission: a row here has no
            // provider id, so it is never one of several folders merged into one series - the
            // line could only ever be empty, and an always-empty field reads as a defect.
            NoIdRow n => Item(
                n.Type, n.JellyfinName, null, n.Folder, n.FolderPath, n.SeriesId,
                context, libraries),

            UnknownRow u => Episode(u, context, libraries),
            Row r => Finding(r, context),
            ExtraRow e => Extra(e, context),
            UnassignedRow u => Unassigned(u),
            MissingRow m => Missing(m, context),
            _ => null
        };

    // ---- the three shapes ------------------------------------------------------------------

    private static string Item(
        string type,
        string name,
        string? userName,
        string folder,
        string folderPath,
        string seriesId,
        DiagnosisContext context,
        IReadOnlyList<LibraryInfo> libraries)
    {
        var item = Fetch(context.Client, seriesId);
        var text = new StringBuilder();

        // The name off the freshly fetched item when there is one: the row was built when the
        // scan ran, and the question being asked is what the server says NOW.
        var shown = item?.Name ?? name;
        text.AppendLine(userName is null
            ? "[" + type + "] Name: " + shown
            : "[" + type + "] Name (no user): " + shown + " | Name (user): " + userName);

        if (!string.IsNullOrEmpty(item?.OriginalTitle))
        {
            text.AppendLine("Original : " + item.OriginalTitle + " (" + Number(item.ProductionYear) + ")");
        }

        var windows = context.ToWindowsPath(folderPath);
        text.AppendLine("Folder   : " + folder);
        text.AppendLine("Windows  : " + (windows ?? "(no path mapping)"));
        text.AppendLine("Jellyfin : " + folderPath);
        text.AppendLine("IDs      : " + ProviderIds(item));
        text.AppendLine("Library  : " + FetcherLine(folderPath, type, libraries));
        text.Append("NFOs     : " + NfoLine(windows));

        if (Url(context, seriesId) is { } url)
        {
            text.AppendLine();
            text.Append("URL      : " + url);
        }

        return text.ToString();
    }

    private static string Episode(
        UnknownRow row, DiagnosisContext context, IReadOnlyList<LibraryInfo> libraries)
    {
        var series = Fetch(context.Client, row.SeriesId);
        var serverFolder = ParentPath(row.Path);
        var windows = FolderOf(context.ToWindowsPath(row.Path));
        var text = new StringBuilder();

        text.AppendLine(
            "[Episode without season] Series: " + row.Series + " (" + Number(row.SeriesCount) + " file(s) affected)");
        text.AppendLine("File     : " + row.File);
        text.AppendLine("Title    : " + row.Title);

        // Jellyfin derives season and episode from the file name, so what this tab reports is
        // a naming pattern it could not read. Only the episode is measured: the tab SELECTS on
        // a missing season, so that half is a constant. Printed bare it sat next to a real
        // value and read exactly like one - and a reader who takes it for a measurement
        // concludes the file name was unreadable when the episode number may be right there.
        text.AppendLine(
            "Numbers  : season=(none - this tab selects on that)  episode=" + row.EpisodeLabel);
        text.AppendLine("Windows  : " + (windows ?? "(no path mapping)"));
        text.AppendLine("Jellyfin : " + serverFolder);
        text.AppendLine("SeriesIds: " + ProviderIds(series));
        text.AppendLine("Library  : " + FetcherLine(serverFolder, "Series", libraries));

        // The siblings, because one badly named file among well named ones is a different
        // problem from a whole folder named that way.
        if (windows is not null && Directory.Exists(windows))
        {
            var videos = VideoFiles(windows);
            text.AppendLine(
                "Files    : " + Number(videos.Count) + " video(s), e.g. "
                + string.Join(" | ", videos.Take(3).Select(Path.GetFileName)));
        }

        text.Append("NFOs     : " + NfoLine(windows));

        if (Url(context, row.SeriesId) is { } url)
        {
            text.AppendLine();
            text.Append("URL      : " + url);
        }

        return text.ToString();
    }

    private static string Finding(Row row, DiagnosisContext context)
    {
        var text = new StringBuilder();
        text.AppendLine("[" + WithoutCount(row.Group) + "] " + row.Series);
        text.Append("Finding : " + row.Finding);

        if (string.IsNullOrEmpty(row.JellyfinFolder))
        {
            return text.ToString();
        }

        PathPair(text, string.Empty, row.JellyfinFolder, context);

        // Every folder the finding's number was added up from, not only the first. A row that
        // rolls several release folders into one series states their SUM; with a single path
        // under it, the reader opens that folder, counts something else, and the tool looks
        // wrong about both. Numbered from 2 because the first pair carries no index.
        var n = 2;
        foreach (var more in row.MoreFolders)
        {
            PathPair(text, n.ToString(CultureInfo.InvariantCulture), more, context);
            n++;
        }

        return text.ToString();
    }

    /// <summary>Appends one path and, unless it already is one, its Windows translation.</summary>
    /// <param name="text">The diagnosis being built.</param>
    /// <param name="index">The pair's number as text, or empty for the first pair.</param>
    /// <param name="path">The path as Jellyfin stores it.</param>
    /// <param name="context">The window's path mapping.</param>
    /// <remarks>
    /// BOTH labels carry the index, or neither does. Numbering only the path - Path, Path2,
    /// Path3 above an unchanging Windows - reads as though the Windows line belonged to the
    /// block rather than to the path directly above it, which is the one thing these pairs
    /// exist to make obvious. The first pair stays bare because most rows have exactly one
    /// folder, and a lone "Path1" promises a "Path2" that never comes.
    /// </remarks>
    private static void PathPair(StringBuilder text, string index, string path, DiagnosisContext context)
    {
        text.AppendLine();
        text.Append(Field("Path" + index) + path);

        // Only when it is not already a Windows path. The disk-based checks produce those,
        // and printing the same string twice under two headings reads as a mapping failure.
        if (IsWindowsPath(path))
        {
            return;
        }

        text.AppendLine();
        text.Append(Field("Windows" + index) + (context.ToWindowsPath(path) ?? "(no path mapping)"));
    }

    /// <summary>The field name padded so every colon in a block sits in one column.</summary>
    /// <param name="name">The field name.</param>
    /// <returns>The name, padded, with its colon.</returns>
    /// <remarks>
    /// Eight is what the existing labels already use - <c>Path</c> and <c>Windows</c> were
    /// written out with their spaces. Computed here because <c>Path10</c> is longer than both
    /// and would otherwise push its colon out of line without anyone editing this file.
    /// </remarks>
    private static string Field(string name) => name.PadRight(8) + ": ";

    private static string Extra(ExtraRow row, DiagnosisContext context)
    {
        var text = new StringBuilder();
        text.AppendLine("[" + WithoutCount(row.Group) + "] " + row.Series
            + " (" + Number(row.SeriesCount) + " file(s) affected)");
        text.AppendLine("Type    : " + row.ExtraType);
        text.AppendLine("Title   : " + row.Title);
        text.AppendLine("File    : " + row.File);
        text.AppendLine("Jellyfin: " + row.Path);
        text.Append("Windows : " + (context.ToWindowsPath(row.Path) ?? "(no path mapping)"));
        return text.ToString();
    }

    /// <summary>
    /// A missing episode: what it is, and how alone it is.
    /// </summary>
    /// <param name="row">The row.</param>
    /// <param name="context">The server, for the season link.</param>
    /// <returns>The text.</returns>
    /// <remarks>
    /// There is no file, no folder and no item, so this is the one shape that adds nothing
    /// from the disk or the server - but it is not nothing: the tab shows four columns per
    /// row and hides how many of the series are missing, which is the difference between one
    /// gap and a season nobody has. The link goes to the SEASON, because the episode does not
    /// exist and its own id would lead to a page that is not there.
    /// </remarks>
    private static string Missing(MissingRow row, DiagnosisContext context)
    {
        var text = new StringBuilder();
        text.AppendLine(
            "[Missing episode] " + row.Series
            + " (" + Number(row.SeriesMissing) + " of " + Number(row.SeriesTotal) + " missing)");
        text.AppendLine("Episode : " + row.Code);
        text.AppendLine("Title   : " + row.Title);
        text.AppendLine("Aired   : " + row.Aired);
        text.Append("Season  : " + Number(row.Season));

        if (Url(context, row.SeasonId) is { } url)
        {
            text.AppendLine();
            text.Append("URL     : " + url);
        }

        return text.ToString();
    }

    private static string Unassigned(UnassignedRow row)
    {
        var text = new StringBuilder();
        text.AppendLine("[" + WithoutCount(row.Group) + "] " + row.Folder);
        text.AppendLine("Drive   : " + row.Drive + "  (level " + row.Level + ")");
        text.AppendLine("Content : " + row.SubFolders + " subfolder(s), " + row.Videos + " video(s)");

        // Already a Windows path on this tab - it is found by walking the disk, not by asking
        // the server - so there is nothing to map and no Jellyfin path to show beside it.
        text.Append("Path    : " + row.JellyfinFolder);
        return text.ToString();
    }

    // ---- the pieces ------------------------------------------------------------------------

    /// <summary>
    /// Which library a path belongs to, and that library's fetcher order for the type.
    /// </summary>
    /// <param name="serverPath">The path as Jellyfin stores it.</param>
    /// <param name="type">Series, Movie, Season or Episode.</param>
    /// <param name="libraries">The libraries.</param>
    /// <returns>The line, or why it could not be worked out.</returns>
    /// <remarks>
    /// It reports <c>MetadataFetchers</c>, which is what is TICKED, not
    /// <c>MetadataFetcherOrder</c>, which is every known provider sorted - including the ones
    /// that are switched off. Reading the order and calling it the answer is a mistake with
    /// history here: it once had this tool claiming a library asked three providers it does
    /// not ask. The first ticked fetcher wins the match, and that is the one an NFO has to
    /// name to heal a wrong identification.
    /// </remarks>
    private static string FetcherLine(string? serverPath, string type, IReadOnlyList<LibraryInfo> libraries)
    {
        if (string.IsNullOrEmpty(serverPath))
        {
            return "(no path)";
        }

        if (libraries.Count == 0)
        {
            return "(not determinable)";
        }

        var path = serverPath.Replace('\\', '/');
        var library = libraries.FirstOrDefault(
            l => l.Locations.Any(loc => Covers(loc.Replace('\\', '/').TrimEnd('/'), path)));
        if (library is null)
        {
            return "(no library found)";
        }

        var options = library.LibraryOptions?.TypeOptions
            .FirstOrDefault(t => string.Equals(t.Type, type, StringComparison.Ordinal));
        return library.Name + " - " + type + "-Fetcher: " + string.Join(" > ", options?.MetadataFetchers ?? []);
    }

    private static bool Covers(string location, string path)
        => string.Equals(location, path, StringComparison.OrdinalIgnoreCase)
           || path.StartsWith(location + "/", StringComparison.OrdinalIgnoreCase);

    /// <summary>
    /// The <c>.nfo</c> files in a folder: how big, XML or scene text, and any IMDb id in them.
    /// </summary>
    /// <param name="windowsFolder">The folder on this machine, or null.</param>
    /// <returns>The line.</returns>
    /// <remarks>
    /// <para>
    /// The IMDb id is the reason this line exists. Jellyfin reads EVERY <c>.nfo</c> beside a
    /// video, including the release group's text file, and an <c>tt…</c> in one of those is a
    /// common cause of a wrong identification - the fix being to rename it to <c>.txt</c>,
    /// which neutralises it without throwing the provenance away.
    /// </para>
    /// <para>
    /// Collapsed by (size, kind, id) rather than listed: a season folder holds one scene
    /// <c>.nfo</c> per episode, all identical in shape, and spelling twelve of them out gave a
    /// 1,700-character line that hid every other field. What matters is how many and what is
    /// in them.
    /// </para>
    /// </remarks>
    private static string NfoLine(string? windowsFolder)
    {
        if (string.IsNullOrEmpty(windowsFolder))
        {
            return "(no Windows path)";
        }

        if (!Directory.Exists(windowsFolder))
        {
            return "(folder not reachable)";
        }

        List<string> files;
        try
        {
            files = Directory.EnumerateFiles(windowsFolder, "*.nfo", SearchOption.TopDirectoryOnly).ToList();
        }
        catch (IOException)
        {
            return "(folder not reachable)";
        }
        catch (UnauthorizedAccessException)
        {
            return "(folder not readable)";
        }

        if (files.Count == 0)
        {
            return "(none)";
        }

        var described = files.Select(f => (Name: Path.GetFileName(f), Signature: Describe(f))).ToList();
        return string.Join(
            " | ",
            described.GroupBy(d => d.Signature, StringComparer.Ordinal)
                .Select(g => g.Count() == 1
                    ? g.First().Name + " (" + g.Key + ")"
                    : Number(g.Count()) + "x (" + g.Key + "), e.g. " + g.First().Name));
    }

    private static string Describe(string file)
    {
        var content = string.Empty;
        long size = 0;
        try
        {
            size = new FileInfo(file).Length;
            content = File.ReadAllText(file);
        }
        catch (IOException)
        {
        }
        catch (UnauthorizedAccessException)
        {
        }

        var kind = System.Text.RegularExpressions.Regex.IsMatch(content, "</(movie|tvshow|episodedetails)>")
            ? "XML"
            : "Text";
        var ids = System.Text.RegularExpressions.Regex.Matches(content, @"tt\d{7,8}")
            .Select(m => m.Value).Distinct(StringComparer.Ordinal).ToList();

        return size.ToString("N0", CultureInfo.InvariantCulture) + " B, " + kind
               + (ids.Count > 0 ? ", contains " + string.Join(",", ids) : string.Empty);
    }

    private static string ProviderIds(ItemDetail? item)
    {
        var ids = item?.ProviderIds;
        if (ids is null || ids.Count == 0)
        {
            return "(none)";
        }

        var text = string.Join(", ", ids.Select(kv => kv.Key + "=" + kv.Value));

        // An item with no id at all still HAS a ProviderIds object - an empty one, which joins
        // to an empty string. Decided on the joined TEXT, or exactly the no-provider-id case
        // prints a blank where it should print "(none)".
        return string.IsNullOrEmpty(text) ? "(none)" : text;
    }

    private static ItemDetail? Fetch(JellyfinClient client, string? id)
    {
        if (string.IsNullOrEmpty(id))
        {
            return null;
        }

        try
        {
            return client
                .GetJson<ItemEnvelope>("/Items?Ids=" + id + "&Fields=Path,ProviderIds,OriginalTitle,ProductionYear")
                .Items.FirstOrDefault();
        }
        catch (System.Net.Http.HttpRequestException ex)
        {
            // The rest of the diagnosis comes off the row and off the disk, and it is the part
            // that usually holds the answer. A server that will not answer costs three lines,
            // not the whole block.
            Log.Warn("could not fetch item " + id + " (" + ex.Message + ")");
            return null;
        }
    }

    private static string? Url(DiagnosisContext context, string? id)
        => string.IsNullOrEmpty(id) || context.ServerId.Length == 0
            ? null
            : context.ServerUrl + "/web/#/details?id=" + id + "&serverId=" + context.ServerId;

    private static List<string> VideoFiles(string folder)
    {
        var extensions = new HashSet<string>(
            [".mkv", ".mp4", ".avi", ".m4v", ".ts", ".m2ts", ".mts", ".vob", ".mov", ".wmv", ".flv", ".webm",
             ".mpg", ".mpeg"],
            StringComparer.OrdinalIgnoreCase);
        try
        {
            return Directory.EnumerateFiles(folder, "*", SearchOption.TopDirectoryOnly)
                .Where(f => extensions.Contains(Path.GetExtension(f)))
                .ToList();
        }
        catch (IOException)
        {
            return [];
        }
        catch (UnauthorizedAccessException)
        {
            return [];
        }
    }

    /// <summary>The group heading without the count the window appends to it.</summary>
    /// <param name="group">The heading.</param>
    /// <returns>The heading, with a trailing "(12)" removed.</returns>
    private static string WithoutCount(string group)
        => System.Text.RegularExpressions.Regex.Replace(group, @"\s*\(\d+\)\s*$", string.Empty);

    private static bool IsWindowsPath(string path)
        => path.StartsWith(@"\\", StringComparison.Ordinal) || (path.Length > 2 && path[1] == ':');

    private static string? ParentPath(string? path)
    {
        if (string.IsNullOrEmpty(path))
        {
            return null;
        }

        var trimmed = path.TrimEnd('/', '\\');
        var cut = trimmed.LastIndexOfAny(['/', '\\']);
        return cut <= 0 ? trimmed : trimmed[..cut];
    }

    private static string? FolderOf(string? windowsFile)
        => string.IsNullOrEmpty(windowsFile) ? null : Path.GetDirectoryName(windowsFile);

    /// <summary>
    /// A number for a text that gets pasted somewhere else.
    /// </summary>
    /// <param name="value">The number.</param>
    /// <returns>Its invariant form, with no thousands separator.</returns>
    /// <remarks>
    /// <para>
    /// Invariant, not the machine's culture: this text leaves the program - clipboard, ticket,
    /// message - and a separator that depends on who copied it is exactly the kind of thing
    /// that reads wrong at the other end.
    /// </para>
    /// <para>
    /// And no grouping at all, which is not a detail. The first run of this printed a
    /// production year as <c>(2,017)</c>. A year is a label, not a quantity; so is a file
    /// count of four digits. The one place grouping belongs here is the byte size of an NFO,
    /// which asks it for explicitly.
    /// </para>
    /// </remarks>
    private static string Number(int value) => value.ToString(CultureInfo.InvariantCulture);

    private static string Number(int? value)
        => value is null ? "?" : Number(value.Value);

    // ---- what the server sends back --------------------------------------------------------

    private sealed class ItemEnvelope
    {
        public List<ItemDetail> Items { get; set; } = [];
    }

    private sealed class ItemDetail
    {
        public string? Name { get; set; }

        public string? OriginalTitle { get; set; }

        public int? ProductionYear { get; set; }

        public Dictionary<string, string> ProviderIds { get; set; } = [];
    }
}

/// <summary>One library, as far as the fetcher line is concerned.</summary>
public sealed class LibraryInfo
{
    /// <summary>Gets or sets the library's name.</summary>
    public string? Name { get; set; }

    /// <summary>Gets or sets the folders it covers.</summary>
    public List<string> Locations { get; set; } = [];

    /// <summary>Gets or sets its options, which hold the fetcher order per type.</summary>
    public LibraryOptionsInfo? LibraryOptions { get; set; }
}

/// <summary>A library's options.</summary>
public sealed class LibraryOptionsInfo
{
    /// <summary>Gets or sets one entry per item type the library handles.</summary>
    public List<TypeOptionsInfo> TypeOptions { get; set; } = [];
}

/// <summary>What one item type of a library is configured to do.</summary>
public sealed class TypeOptionsInfo
{
    /// <summary>Gets or sets the type - Series, Season, Episode, Movie.</summary>
    public string? Type { get; set; }

    /// <summary>
    /// Gets or sets the providers that are TICKED, in the order they are asked.
    /// </summary>
    /// <remarks>
    /// Not <c>MetadataFetcherOrder</c>, which sorts every provider the server knows about
    /// whether it is switched on or not.
    /// </remarks>
    public List<string> MetadataFetchers { get; set; } = [];
}

/// <summary>
/// What a diagnosis needs from the window.
/// </summary>
/// <param name="Client">The server, for the item behind a row.</param>
/// <param name="ServerUrl">Its base URL, for the link.</param>
/// <param name="ServerId">Its id, without which a Jellyfin link does not resolve.</param>
/// <param name="ToWindowsPath">The window's path mapping.</param>
public sealed record DiagnosisContext(
    JellyfinClient Client,
    string ServerUrl,
    string ServerId,
    Func<string?, string?> ToWindowsPath);
