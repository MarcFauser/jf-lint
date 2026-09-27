#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;

namespace JfLint.Scans;

/// <summary>
/// Two things about subtitles that only the disk can answer.
/// </summary>
/// <remarks>
/// <para>
/// Both come out of ONE traversal per library root - about 13,000 directories over SMB, a
/// minute and a half all told, which is why this sits behind a button rather than running at
/// startup. It was three times that before two fixes worth remembering: the roots were walked
/// twice, once for directories and once for <c>*.idx</c>, and every idx header was read even
/// inside a Subs folder, where a missing language tag is normal - that produced 6,141 rows
/// saying nothing.
/// </para>
/// <para>
/// The two checks are unrelated except in what they cost. One is about subtitles Jellyfin
/// cannot see at all; the other about subtitles that name two different languages depending
/// on who is reading.
/// </para>
/// </remarks>
public static class SubtitleScan
{
    private static readonly HashSet<string> VideoExtensions = new(StringComparer.OrdinalIgnoreCase)
    {
        ".mkv", ".mp4", ".avi", ".m4v", ".ts", ".m2ts", ".mts", ".mov", ".wmv", ".webm",
        ".mpg", ".mpeg", ".iso"
    };

    private static readonly HashSet<string> SubExtensions = new(StringComparer.OrdinalIgnoreCase)
    {
        ".srt", ".idx", ".sub", ".ass", ".ssa", ".ssf", ".smi", ".vtt", ".sup"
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
    /// Walks the library roots and reports both subtitle problems.
    /// </summary>
    /// <param name="context">The session, progress and the config's mappings.</param>
    /// <returns>The findings, in two groups.</returns>
    public static IReadOnlyList<IScanRow> Run(ScanContext context)
    {
        var lang = context.Session.Lang;
        var state = context.State;

        var mappings = context.Session.User.GetPathMappings()
            .Where(m => !string.IsNullOrEmpty(m.LocalPath))
            .ToList();
        var baseNames = (context.Session.Config.MediaFolders ?? [])
            .Where(n => !string.IsNullOrWhiteSpace(n))
            .ToList();

        if (mappings.Count == 0 || baseNames.Count == 0)
        {
            state.Total = 1;
            state.Done = 1;
            return [];
        }

        var roots = (from m in mappings
                     from b in baseNames
                     let p = Path.Combine(m.LocalPath, b)
                     where Directory.Exists(p)
                     select p).ToList();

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
                AddLanguageRows(mine, entries.Files, twoLetter, lang);

                perRoot.Add(mine);
                state.Advance();
            });

        state.Phase = string.Empty;
        return Finish(perRoot.SelectMany(r => r).ToList(), lang);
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
    /// VobSub files whose header and file name name different languages.
    /// </summary>
    /// <param name="rows">Where to add the findings.</param>
    /// <param name="files">Every file under the root.</param>
    /// <param name="twoLetter">Language tokens to their two-letter form.</param>
    /// <param name="lang">The window's texts.</param>
    /// <remarks>
    /// <para>
    /// Different consumers read different sources: ffmpeg takes the <c>id:</c> header, a
    /// player that only looks at names takes the file name. Jellyfin 12.1 takes both, in that
    /// order - the probed header first, the name only when the header gives none
    /// (<c>MediaInfoResolver.MergeMetadata</c>, line 431; 10.11 ignored the header). A file
    /// where they disagree shows a different language depending on which player is used, and
    /// nothing warns about it.
    /// </para>
    /// <para>
    /// Only for files NEXT TO the video. What sits in a Subs folder is already reported by the
    /// other check, and a language tag in the name is not customary there anyway - including
    /// them produced 6,141 rows saying nothing, all of them called "Subs".
    /// </para>
    /// </remarks>
    private static void AddLanguageRows(
        List<Row> rows, List<FileInfo> files, Dictionary<string, string> twoLetter, Lang lang)
    {
        foreach (var file in files)
        {
            if (!string.Equals(file.Extension, ".idx", StringComparison.OrdinalIgnoreCase)
                || (file.Directory is not null && SubFolderNames.Contains(file.Directory.Name)))
            {
                continue;
            }

            var headerLang = HeaderLanguage(file);
            if (headerLang is null || !twoLetter.TryGetValue(headerLang, out var headerTwo))
            {
                continue;   // no header, or a token no culture knows - nothing to compare
            }

            var namePart = NameLanguagePart(Path.GetFileNameWithoutExtension(file.Name), twoLetter);

            string? finding = null;
            if (namePart is null || !twoLetter.TryGetValue(namePart, out var nameTwo))
            {
                finding = lang.T("TabSubsLangMissing", headerLang);
            }
            else if (!string.Equals(nameTwo, headerTwo, StringComparison.Ordinal))
            {
                finding = lang.T("TabSubsLangMismatch", headerLang, namePart);
            }

            if (finding is null)
            {
                continue;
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
    }

    /// <summary>
    /// The part of a subtitle's name that Jellyfin's file-name parser reads as its language.
    /// </summary>
    /// <param name="nameWithoutExtension">The file name without its extension.</param>
    /// <param name="twoLetter">Language tokens to their two-letter form.</param>
    /// <returns>That part, or null when the name has no part left to read.</returns>
    /// <remarks>
    /// <para>
    /// Jellyfin's <c>ExternalPathParser.ParseFile</c> (v12.1, lines 68-135) walks the
    /// dot-separated parts from the END and sets the flags aside before it looks for a
    /// language: a part CONTAINING "default", "foreign" or "forced" is a flag, and so is one
    /// EQUAL to "cc", "hi" or "sdh" (NamingOptions, lines 302-318). Reading only the last
    /// part called every <c>.de.forced.idx</c> a file without a language - 766 of 783 rows
    /// on 2026-09-28, every one of them wrong.
    /// </para>
    /// <para>
    /// "hi" is a flag and Hindi at once. Jellyfin takes it as Hindi, and as the flag as soon
    /// as another language follows further back - mirrored here.
    /// </para>
    /// <para>
    /// This stops at the first part that is not a flag, where Jellyfin walks on through title
    /// parts. It has to: Jellyfin only ever parses what comes after the video's own name, and
    /// this scan does not know which video a file belongs to. Walking on would reach the
    /// "German" in the release name and call a file without a language German. The same can
    /// still happen one step in: <c>movie.german.forced.idx</c> next to <c>movie.german.mkv</c>
    /// reads as German here and as no language in Jellyfin. The old last-part rule had that
    /// blind spot for <c>movie.german.idx</c> already. The 766 files it concerned on
    /// 2026-09-28 are not of that shape: each sits next to a video named without its
    /// <c>.de.forced</c> or <c>.en.forced</c>, so the language part is the file's own.
    /// </para>
    /// </remarks>
    private static string? NameLanguagePart(string nameWithoutExtension, Dictionary<string, string> twoLetter)
    {
        var parts = nameWithoutExtension.Split('.');
        var slots = new List<string>();

        // Part 0 is where the video's own name starts and never a language slot - the same
        // reason the single-part case always had no language.
        for (var i = parts.Length - 1; i >= 1 && slots.Count < 2; i--)
        {
            var part = parts[i];
            if (ForcedAndDefaultFlags.Any(f => part.Contains(f, StringComparison.OrdinalIgnoreCase))
                || part.Equals("cc", StringComparison.OrdinalIgnoreCase)
                || part.Equals("sdh", StringComparison.OrdinalIgnoreCase))
            {
                continue;
            }

            slots.Add(part);
        }

        if (slots.Count == 0)
        {
            return null;
        }

        if (slots[0].Equals("hi", StringComparison.OrdinalIgnoreCase) && slots.Count > 1 && twoLetter.ContainsKey(slots[1]))
        {
            return slots[1];
        }

        return slots[0];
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
    private static (List<DirectoryInfo> Directories, List<FileInfo> Files) Walk(string root)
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
    /// Labels the two groups and keeps an empty one visible.
    /// </summary>
    /// <param name="rows">The findings.</param>
    /// <param name="lang">The window's texts.</param>
    /// <returns>The rows, ready to bind.</returns>
    private static List<Row> Finish(List<Row> rows, Lang lang)
    {
        var groups = new[] { lang.T("TabSubsGroupFolder"), lang.T("TabSubsGroupLang") };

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
