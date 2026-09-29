#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;

namespace JfLint.Scans;

/// <summary>
/// Three things about subtitles that only the disk can answer.
/// </summary>
/// <remarks>
/// <para>
/// All come out of ONE traversal per library root - about 13,000 directories over SMB, a
/// minute and a half all told, which is why this sits behind a button rather than running at
/// startup. It was three times that before two fixes worth remembering: the roots were walked
/// twice, once for directories and once for <c>*.idx</c>, and every idx header was read even
/// inside a Subs folder, where a missing language tag is normal - that produced 6,141 rows
/// saying nothing.
/// </para>
/// <para>
/// The checks are unrelated except in what they cost. Two are about subtitles Jellyfin does
/// not show at all - in a sub-folder, or next to a video they do not belong to; the third about
/// subtitles that name two different languages depending on who is reading.
/// </para>
/// </remarks>
public static class SubtitleScan
{
    // Internal because ExternalAudioScan asks the same question of the same folders: which
    // videos lie here, and which of them does a file belong to.
    internal static readonly HashSet<string> VideoExtensions = new(StringComparer.OrdinalIgnoreCase)
    {
        ".mkv", ".mp4", ".avi", ".m4v", ".ts", ".m2ts", ".mts", ".mov", ".wmv", ".webm",
        ".mpg", ".mpeg", ".iso"
    };

    private static readonly HashSet<string> SubExtensions = new(StringComparer.OrdinalIgnoreCase)
    {
        ".srt", ".idx", ".sub", ".ass", ".ssa", ".ssf", ".smi", ".vtt", ".sup"
    };

    // What Jellyfin 12.1 takes for an external subtitle: NamingOptions.SubtitleFileExtensions
    // (lines 162-173) plus .idx, which ExternalPathParser admits on its own (lines 48-51). Not
    // the list above, which counts files in Subs folders and knows .ssf but not .mks and
    // .sami; neither difference had a single file on 2026-09-28.
    private static readonly HashSet<string> JellyfinSubtitleExtensions = new(StringComparer.OrdinalIgnoreCase)
    {
        ".ass", ".mks", ".sami", ".smi", ".srt", ".ssa", ".sub", ".sup", ".vtt", ".idx"
    };

    private static readonly HashSet<string> SubFolderNames = new(StringComparer.OrdinalIgnoreCase)
    {
        "subs", "subtitles", "untertitel"
    };

    private static readonly Regex IdHeader = new(@"^\s*id:\s*([A-Za-z]{2,3})\b", RegexOptions.Compiled);

    // Jellyfin's MediaForcedFlags and MediaDefaultFlags (NamingOptions, v12.1), matched the
    // way ExternalPathParser matches them: with Contains, not Equals.
    private static readonly string[] ForcedAndDefaultFlags = ["foreign", "forced", "default"];

    /// <summary>
    /// Walks the library roots and reports the three subtitle problems.
    /// </summary>
    /// <param name="context">The session, progress and the config's mappings.</param>
    /// <returns>The findings, in three groups.</returns>
    public static IReadOnlyList<IScanRow> Run(ScanContext context)
    {
        var lang = context.Session.Lang;
        var state = context.State;

        var roots = LibraryRoots(context);
        if (roots is null)
        {
            state.Total = 1;
            state.Done = 1;
            return [];
        }

        state.Total = Math.Max(roots.Count, 1);
        state.Done = 0;

        var twoLetter = LanguageMap();
        var perRoot = new System.Collections.Concurrent.ConcurrentBag<List<Row>>();

        // The roots are walked at once. Every second of this is waiting on SMB, and the order
        // rows come out in stopped mattering the moment Finish started sorting them - before
        // that, letting completion order through would have shuffled the tab between runs.
        System.Threading.Tasks.Parallel.ForEach(
            roots,
            new System.Threading.Tasks.ParallelOptions { MaxDegreeOfParallelism = 8 },
            root =>
            {
                state.Phase = lang.T("TabSubsScanRunning", Path.GetFileName(root));

                var mine = new List<Row>();
                var entries = Walk(root);
                var filesByFolder = entries.Files
                    .GroupBy(f => f.DirectoryName ?? string.Empty, StringComparer.OrdinalIgnoreCase)
                    .ToDictionary(g => g.Key, g => g.ToList(), StringComparer.OrdinalIgnoreCase);

                AddSubFolderRows(mine, entries.Directories, filesByFolder, lang);
                AddAttachmentRows(mine, filesByFolder, twoLetter, lang);

                perRoot.Add(mine);
                state.Advance();
            });

        state.Phase = string.Empty;
        return Finish(perRoot.SelectMany(r => r).ToList(), lang);
    }

    /// <summary>
    /// The library roots on disk: every mapping's share combined with every media folder name
    /// from the config, where that directory exists.
    /// </summary>
    /// <param name="context">The session with the config's mappings.</param>
    /// <returns>The roots, or null when the config names no mapping or no media folder.</returns>
    internal static List<string>? LibraryRoots(ScanContext context)
    {
        var mappings = context.Session.User.GetPathMappings()
            .Where(m => !string.IsNullOrEmpty(m.LocalPath))
            .ToList();
        var baseNames = (context.Session.Config.MediaFolders ?? [])
            .Where(n => !string.IsNullOrWhiteSpace(n))
            .ToList();

        if (mappings.Count == 0 || baseNames.Count == 0)
        {
            return null;
        }

        return (from m in mappings
                from b in baseNames
                let p = Path.Combine(m.LocalPath, b)
                where Directory.Exists(p)
                select p).ToList();
    }

    /// <summary>
    /// Subtitles sitting in a sub-folder, where Jellyfin never looks.
    /// </summary>
    /// <param name="rows">Where to add the findings.</param>
    /// <param name="directories">Every directory under the root.</param>
    /// <param name="filesByFolder">Its files, so nothing here touches the disk again.</param>
    /// <param name="lang">The window's texts.</param>
    /// <remarks>
    /// <c>MediaInfoResolver</c> searches the video's OWN folder and Jellyfin's metadata path,
    /// and nothing else - not <c>Subs</c>, not <c>Subtitles</c>. For Jellyfin these files do
    /// not exist.
    /// </remarks>
    private static void AddSubFolderRows(
        List<Row> rows,
        List<DirectoryInfo> directories,
        Dictionary<string, List<FileInfo>> filesByFolder,
        Lang lang)
    {
        foreach (var dir in directories)
        {
            if (!SubFolderNames.Contains(dir.Name))
            {
                continue;
            }

            var inside = filesByFolder.GetValueOrDefault(dir.FullName) ?? [];
            var subs = inside.Count(f => SubExtensions.Contains(f.Extension));
            if (subs == 0)
            {
                continue;
            }

            var parent = dir.Parent;
            var siblings = parent is null ? [] : filesByFolder.GetValueOrDefault(parent.FullName) ?? [];
            var videos = siblings.Count(f => VideoExtensions.Contains(f.Extension));

            rows.Add(new Row
            {
                Group = lang.T("TabSubsGroupFolder"),
                Series = parent?.Name ?? string.Empty,
                Finding = lang.T("TabSubsFolder", subs, dir.Name, videos),

                // The column sorts on this, not on the text: sorting the sentence puts 150
                // between 13 and 190, which is what a string comparison does and never what
                // anyone wants. Subtitles plus videos is the size of the job in that folder.
                SortKey = (subs + videos).ToString(CultureInfo.InvariantCulture),
                JellyfinFolder = dir.FullName
            });
        }
    }

    /// <summary>
    /// Subtitles Jellyfin attaches to no video, and VobSub files whose header and file name
    /// name different languages.
    /// </summary>
    /// <param name="rows">Where to add the findings.</param>
    /// <param name="filesByFolder">Every file under the root, by folder.</param>
    /// <param name="twoLetter">Language tokens to their two-letter form.</param>
    /// <param name="lang">The window's texts.</param>
    /// <remarks>
    /// <para>
    /// Both follow the way Jellyfin 12.1 finds a video's external files
    /// (<c>MediaInfoResolver.GetExternalFiles</c>, lines 204-271). It looks in the video's own
    /// folder, and a file belongs to the video when its name starts with the video's name and
    /// a dot or nothing follows (lines 257-259; <c>MediaFlagDelimiters</c> holds only the
    /// dot). Of a VobSub pair it probes the <c>.idx</c> and passes over the <c>.sub</c>; an
    /// <c>.idx</c> without its <c>.sub</c> it leaves out altogether (lines 234-245 and
    /// 325-394). A subtitle that fails either test is shown by Jellyfin nowhere. Until 3.2.1
    /// the scan called such a file "without a language", which was true and beside the point:
    /// 15 of the 17 language rows of 2026-09-28 were of that kind, <c>...x264-excited-forced.idx</c>
    /// among them, where the hyphen is no delimiter.
    /// </para>
    /// <para>
    /// The language check reads only what comes AFTER the video's name, as Jellyfin does, so a
    /// release name ending in "German" can no longer pass for the file's language. Different
    /// consumers read different sources: ffmpeg takes the <c>id:</c> header, a player that only
    /// looks at names takes the file name. Jellyfin 12.1 takes both, in that order - the probed
    /// header first, the name only when the header gives none
    /// (<c>MediaInfoResolver.MergeMetadata</c>, line 431; 10.11 ignored the header). A file
    /// where they disagree shows a different language depending on which player is used, and
    /// nothing warns about it.
    /// </para>
    /// <para>
    /// Not inside a Subs folder. What sits there is already reported by the other check, and a
    /// language tag in the name is not customary there anyway - including them produced 6,141
    /// rows saying nothing, all of them called "Subs".
    /// </para>
    /// </remarks>
    private static void AddAttachmentRows(
        List<Row> rows,
        Dictionary<string, List<FileInfo>> filesByFolder,
        Dictionary<string, string> twoLetter,
        Lang lang)
    {
        foreach (var (folder, files) in filesByFolder)
        {
            if (SubFolderNames.Contains(Path.GetFileName(folder)))
            {
                continue;
            }

            var subtitles = files.Where(f => JellyfinSubtitleExtensions.Contains(f.Extension)).ToList();
            if (subtitles.Count == 0)
            {
                continue;
            }

            var videos = files
                .Where(f => VideoExtensions.Contains(f.Extension))
                .Select(f => Path.GetFileNameWithoutExtension(f.Name))
                .ToList();
            var idxNames = BaseNames(subtitles, ".idx");
            var subNames = BaseNames(subtitles, ".sub");

            foreach (var file in subtitles)
            {
                var name = Path.GetFileNameWithoutExtension(file.Name);
                var isIdx = string.Equals(file.Extension, ".idx", StringComparison.OrdinalIgnoreCase);

                if (string.Equals(file.Extension, ".sub", StringComparison.OrdinalIgnoreCase) && idxNames.Contains(name))
                {
                    continue;   // Jellyfin probes its .idx instead, and that file stands for the pair
                }

                if (isIdx && !subNames.Contains(name))
                {
                    rows.Add(UnattachedRow(file, lang.T("TabSubsIdxNoSub"), lang));
                    continue;
                }

                // The longest match is the video the file names most exactly. Jellyfin attaches
                // the file to every video it matches; on 2026-09-28 no file matched two.
                var video = videos
                    .Where(v => BelongsTo(name, v))
                    .OrderByDescending(v => v.Length)
                    .FirstOrDefault();
                if (video is null)
                {
                    rows.Add(UnattachedRow(file, lang.T("TabSubsNoVideo"), lang));
                    continue;
                }

                if (isIdx)
                {
                    AddLanguageRow(rows, file, name[video.Length..], twoLetter, lang);
                }
            }
        }
    }

    // MediaInfoResolver, v12.1 lines 257-259: the name starts with the video's name, and a dot
    // or nothing follows.
    internal static bool BelongsTo(string subtitleName, string videoName) =>
        subtitleName.StartsWith(videoName, StringComparison.OrdinalIgnoreCase)
        && (subtitleName.Length == videoName.Length || subtitleName[videoName.Length] == '.');

    // Ordinal, because Jellyfin pairs .idx and .sub with StringComparer.Ordinal (line 364).
    private static HashSet<string> BaseNames(List<FileInfo> files, string extension) =>
        files.Where(f => string.Equals(f.Extension, extension, StringComparison.OrdinalIgnoreCase))
            .Select(f => Path.GetFileNameWithoutExtension(f.Name))
            .ToHashSet(StringComparer.Ordinal);

    private static Row UnattachedRow(FileInfo file, string finding, Lang lang) => new()
    {
        Group = lang.T("TabSubsGroupUnattached"),
        Series = file.Directory?.Name ?? string.Empty,
        Finding = finding,
        SortKey = "0",
        JellyfinFolder = file.FullName
    };

    private static void AddLanguageRow(
        List<Row> rows, FileInfo file, string remainder, Dictionary<string, string> twoLetter, Lang lang)
    {
        var headerLang = HeaderLanguage(file);
        if (headerLang is null || !twoLetter.TryGetValue(headerLang, out var headerTwo))
        {
            return;   // no header, or a token no culture knows - nothing to compare
        }

        var namePart = NameLanguagePart(remainder, twoLetter);

        string finding;
        if (namePart is null)
        {
            finding = lang.T("TabSubsLangMissing", headerLang);
        }
        else if (!string.Equals(twoLetter[namePart], headerTwo, StringComparison.Ordinal))
        {
            finding = lang.T("TabSubsLangMismatch", headerLang, namePart);
        }
        else
        {
            return;
        }

        // A multi-track index names its languages itself, one per track, and Jellyfin 12.1
        // shows every track with its own (the probe reads them all). No single language fits in
        // the name, so there is nothing to compare. Read in full only here, where a row would
        // come out: the tracks after the first sit behind thousands of timestamp lines. On
        // 2026-09-28 one of 1,919 indexes was such a file (fr, en, es).
        if (HeaderLanguageCount(file) > 1)
        {
            return;
        }

        rows.Add(new Row
        {
            Group = lang.T("TabSubsGroupLang"),
            Series = file.Directory?.Name ?? string.Empty,
            Finding = finding,

            // No number in this finding - it names two languages. 0 keeps the group in
            // its natural order when the column is sorted.
            SortKey = "0",
            JellyfinFolder = file.FullName
        });
    }

    /// <summary>
    /// The language Jellyfin's file-name parser reads from what follows the video's name.
    /// </summary>
    /// <param name="remainder">The subtitle's name after the video's name: empty, or starting with a dot.</param>
    /// <param name="twoLetter">Language tokens to their two-letter form.</param>
    /// <returns>The part naming the language, or null when there is none.</returns>
    /// <remarks>
    /// <para>
    /// <c>ExternalPathParser.ParseFile</c> (v12.1, lines 68-135) walks the dot-separated parts
    /// from the END. A part CONTAINING "default", "foreign" or "forced" is a flag; the first
    /// part that is a language is the language; one EQUAL to "cc", "hi" or "sdh" is the
    /// hearing-impaired flag; anything else is the track's title, and the walk goes on
    /// (NamingOptions, lines 297-318). Reading only the last part, as the scan did until 3.2.0,
    /// called every <c>.de.forced.idx</c> a file without a language - 766 rows on 2026-09-28,
    /// every one of them wrong.
    /// </para>
    /// <para>
    /// "hi" is a flag and Hindi at once: Jellyfin takes it as Hindi and lets the next language
    /// further back replace it. Mirrored here.
    /// </para>
    /// <para>
    /// What counts as a language is this scan's map, not Jellyfin's culture list. The two
    /// differ at the edges - "deutsch" is German here and a title there - and none of the 3,180
    /// subtitles Jellyfin attached on 2026-09-28 has such a part after its video's name.
    /// </para>
    /// </remarks>
    private static string? NameLanguagePart(string remainder, Dictionary<string, string> twoLetter)
    {
        string? language = null;
        var parts = remainder.Split('.');

        // Part 0 is the empty string in front of the leading dot.
        for (var i = parts.Length - 1; i >= 1; i--)
        {
            var part = parts[i];
            if (ForcedAndDefaultFlags.Any(f => part.Contains(f, StringComparison.OrdinalIgnoreCase)))
            {
                continue;
            }

            if (twoLetter.ContainsKey(part)
                && (language is null || string.Equals(twoLetter[language], "hi", StringComparison.Ordinal)))
            {
                language = part;
            }

            // Everything else - the hearing-impaired flags, a title, a second language - leaves
            // the language as it is, and the walk goes on.
        }

        return language;
    }

    private static string? HeaderLanguage(FileInfo file)
    {
        try
        {
            using var reader = new StreamReader(file.FullName);
            for (var i = 0; i < 80; i++)
            {
                var line = reader.ReadLine();
                if (line is null)
                {
                    break;
                }

                var m = IdHeader.Match(line);
                if (m.Success)
                {
                    return m.Groups[1].Value;
                }
            }
        }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }

        return null;
    }

    private static int HeaderLanguageCount(FileInfo file)
    {
        try
        {
            return File.ReadLines(file.FullName).Count(IdHeader.IsMatch);
        }
        catch (IOException)
        {
            return 0;
        }
        catch (UnauthorizedAccessException)
        {
            return 0;
        }
    }

    /// <summary>
    /// Language tokens normalised to their two-letter form.
    /// </summary>
    /// <returns>The map, covering codes and English names.</returns>
    /// <remarks>
    /// So that "de", "deu", "ger" and "german" all compare equal. .NET only knows the ISO
    /// 639-2/T three-letter name (deu), so the twenty languages whose bibliographic form
    /// (639-2/B) differs are added by hand - and "ger" is exactly such a case, which is the
    /// one that matters here. Same idea as Jellyfin's own FindLanguageInfo, which matches
    /// against a collection holding both forms.
    /// </remarks>
    private static Dictionary<string, string> LanguageMap()
    {
        var map = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        foreach (var ci in CultureInfo.GetCultures(CultureTypes.NeutralCultures))
        {
            var two = ci.TwoLetterISOLanguageName;
            if (string.IsNullOrWhiteSpace(two) || two.Length != 2)
            {
                continue;
            }

            map[two] = two;
            if (!string.IsNullOrEmpty(ci.ThreeLetterISOLanguageName))
            {
                map[ci.ThreeLetterISOLanguageName] = two;
            }

            if (!string.IsNullOrEmpty(ci.EnglishName))
            {
                map[ci.EnglishName] = two;
            }
        }

        foreach (var pair in new[]
                 {
                     "ger=de", "fre=fr", "dut=nl", "chi=zh", "cze=cs", "gre=el", "ice=is", "mac=mk",
                     "may=ms", "rum=ro", "slo=sk", "alb=sq", "arm=hy", "baq=eu", "bur=my", "geo=ka",
                     "per=fa", "tib=bo", "wel=cy", "deutsch=de"
                 })
        {
            var t = pair.Split('=');
            map[t[0]] = t[1];
        }

        return map;
    }

    /// <summary>
    /// One traversal of a root, split into directories and files.
    /// </summary>
    /// <param name="root">Where to start.</param>
    /// <returns>Everything under it.</returns>
    /// <remarks>
    /// One pass, because two of them walked every share twice and cost three times as long.
    /// <c>EnumerateFileSystemInfos</c> rather than separate directory and file calls: the
    /// attributes come back with the entry, so telling one from the other costs nothing extra
    /// over SMB.
    /// </remarks>
    internal static (List<DirectoryInfo> Directories, List<FileInfo> Files) Walk(string root)
    {
        var directories = new List<DirectoryInfo>();
        var files = new List<FileInfo>();
        var options = new EnumerationOptions
        {
            RecurseSubdirectories = true,
            IgnoreInaccessible = true,
            AttributesToSkip = FileAttributes.Hidden | FileAttributes.System
        };

        try
        {
            foreach (var entry in new DirectoryInfo(root).EnumerateFileSystemInfos("*", options))
            {
                if (entry is DirectoryInfo dir) { directories.Add(dir); }
                else if (entry is FileInfo file) { files.Add(file); }
            }
        }
        catch (IOException ex)
        {
            Log.Warn("could not walk " + root + ": " + ex.Message);
        }
        catch (UnauthorizedAccessException ex)
        {
            Log.Warn("could not walk " + root + ": " + ex.Message);
        }

        return (directories, files);
    }

    /// <summary>
    /// Labels the three groups and keeps an empty one visible.
    /// </summary>
    /// <param name="rows">The findings.</param>
    /// <param name="lang">The window's texts.</param>
    /// <returns>The rows, ready to bind.</returns>
    private static List<Row> Finish(List<Row> rows, Lang lang)
    {
        var groups = new[] { lang.T("TabSubsGroupFolder"), lang.T("TabSubsGroupUnattached"), lang.T("TabSubsGroupLang") };

        foreach (var group in groups)
        {
            if (!rows.Any(r => string.Equals(r.Group, group, StringComparison.Ordinal)))
            {
                rows.Add(new Row
                {
                    Group = group,
                    Series = lang.T("TabSubsEmpty"),
                    SortKey = "0",
                    IsPlaceholder = true
                });
            }
        }

        var perGroup = groups.ToDictionary(g => g, _ => 0, StringComparer.Ordinal);
        foreach (var row in rows.Where(r => !r.IsPlaceholder))
        {
            if (perGroup.ContainsKey(row.Group))
            {
                perGroup[row.Group]++;
            }
        }

        foreach (var row in rows)
        {
            if (perGroup.TryGetValue(row.Group, out var count))
            {
                // The slot version first: row.Group is still the raw template on this line
                // and is about to stop being one.
                row.GroupFormat = string.Format(CultureInfo.InvariantCulture, row.Group, GroupHeading.CountSlot);
                row.GroupTotal = count;
                row.Group = string.Format(CultureInfo.InvariantCulture, row.Group, count);
            }
        }

        // Sorted, because otherwise the order is whatever the filesystem enumerated - which
        // differs between two runs and between two implementations, and is not an order
        // anyone asked for. JellyfinFolder is the full path and unique per row.
        return rows
            .OrderBy(r => r.Group, StringComparer.CurrentCultureIgnoreCase)
            .ThenBy(r => r.JellyfinFolder, StringComparer.CurrentCultureIgnoreCase)
            .ToList();
    }
}
