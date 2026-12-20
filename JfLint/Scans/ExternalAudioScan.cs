#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;

namespace JfLint.Scans;

/// <summary>
/// External audio tracks Jellyfin never offers: in a subfolder, or next to a video they do not
/// belong to.
/// </summary>
/// <remarks>
/// <para>
/// Asked for on 2026-09-29, after eleven VECTOR releases and one EFQ release turned out to keep
/// their compatibility tracks in a subfolder ("compatiblity audio", "Tonspur") - found by hand
/// while looking at <i>Gladiator II</i>, and not by any tab. Jellyfin 12.1 looks for external
/// audio exactly where it looks for external subtitles (<c>AudioResolver</c> is a
/// <c>MediaInfoResolver</c>): the video's own folder and its metadata path, not recursively
/// (<c>GetExternalFiles</c>, lines 204-271), and a file belongs to the video when its name starts
/// with the video's name followed by a dot or nothing. A track in a subfolder therefore does not
/// exist for Jellyfin - and in a movie library the subfolder costs more than the track: it keeps
/// the release folder from being recognised as a movie at all. The "Movie folder not recognised"
/// tab shows that half from the server's side.
/// </para>
/// <para>
/// Same walk as the subtitle tab, which is why it sits behind a button too: about 13,000
/// directories over SMB. The two could share one traversal and deliberately do not - a subtitle
/// run would then pay for an audio answer nobody asked for, and the other way round.
/// </para>
/// <para>
/// Left out on purpose: <c>theme-music</c> folders, where audio belongs (theme songs), a file
/// named <c>theme</c> next to the video (the <c>Filename</c> rule for theme songs, NamingOptions
/// line 596), dot folders, and anything an empty <c>.ignore</c> hides - that last one is the
/// user's way of saying "leave it", see <see cref="JellyfinFolderRules.HasEmptyIgnore"/>.
/// </para>
/// </remarks>
public static class ExternalAudioScan
{
    private const int RankFolder = 0;
    private const int RankUnattached = 1;

    /// <summary>
    /// What Jellyfin 12.1 takes for an audio file: <c>NamingOptions.AudioFileExtensions</c>,
    /// all 81, as the external-audio search uses them.
    /// </summary>
    internal static readonly HashSet<string> AudioExtensions = new(StringComparer.OrdinalIgnoreCase)
    {
        ".669", ".3gp", ".aa", ".aac", ".aax", ".ac3", ".act", ".adp", ".adplug", ".adx", ".afc",
        ".amf", ".aif", ".aifc", ".aiff", ".alac", ".amr", ".ape", ".ast", ".au", ".awb", ".cda",
        ".cue", ".dmf", ".dsf", ".dsm", ".dsp", ".dts", ".dvf", ".eac3", ".ec3", ".far", ".flac",
        ".gdm", ".gsm", ".gym", ".hps", ".imf", ".it", ".m15", ".m4a", ".m4b", ".mac", ".med",
        ".mka", ".mmf", ".mod", ".mogg", ".mp2", ".mp3", ".mpa", ".mpc", ".mpp", ".mp+", ".msv",
        ".nmf", ".nsf", ".nsv", ".oga", ".ogg", ".okt", ".opus", ".pls", ".ra", ".rf64", ".rm",
        ".s3m", ".sfx", ".shn", ".sid", ".stm", ".strm", ".ult", ".uni", ".vox", ".wav", ".wma",
        ".wv", ".xm", ".xsp", ".ymf"
    };

    /// <summary>Walks the library roots and reports the two audio problems.</summary>
    /// <param name="context">The session, progress and the config's mappings.</param>
    /// <returns>The findings, in two groups.</returns>
    public static IReadOnlyList<IScanRow> Run(ScanContext context)
    {
        var lang = context.Session.Lang;
        var state = context.State;

        var roots = SubtitleScan.LibraryRoots(context);
        if (roots is null)
        {
            state.Total = 1;
            state.Done = 1;
            return [];
        }

        state.Total = Math.Max(roots.Count, 1);
        state.Done = 0;

        var perRoot = new System.Collections.Concurrent.ConcurrentBag<List<Row>>();
        System.Threading.Tasks.Parallel.ForEach(
            roots,
            new System.Threading.Tasks.ParallelOptions { MaxDegreeOfParallelism = 8 },
            root =>
            {
                state.Phase = lang.T("TabExtAudioScanRunning", Path.GetFileName(root));
                perRoot.Add(InspectRoot(root, lang));
                state.Advance();
            });

        state.Phase = string.Empty;
        return Finish(perRoot.SelectMany(r => r).ToList(), lang);
    }

    /// <summary>Walks one root and runs both checks over it.</summary>
    /// <param name="root">The directory to walk.</param>
    /// <param name="lang">The texts.</param>
    /// <returns>The findings under it, not yet grouped.</returns>
    /// <remarks>Internal for the acceptance check, which points it at a tree made up in <c>tmp\</c>.</remarks>
    internal static List<Row> InspectRoot(string root, Lang lang)
    {
        var entries = SubtitleScan.Walk(root);
        var filesByFolder = entries.Files
            .GroupBy(f => f.DirectoryName ?? string.Empty, StringComparer.OrdinalIgnoreCase)
            .ToDictionary(g => g.Key, g => g.ToList(), StringComparer.OrdinalIgnoreCase);
        return Inspect(entries.Directories, filesByFolder, lang);
    }

    /// <summary>The two checks over one walked root.</summary>
    /// <param name="directories">Every directory under the root.</param>
    /// <param name="filesByFolder">Its files by folder, so nothing here lists the disk again.</param>
    /// <param name="lang">The texts.</param>
    /// <returns>The findings of this root.</returns>
    /// <remarks>
    /// The only disk access left in here is the <c>.ignore</c> lookup, and only for a folder that
    /// would otherwise give a row.
    /// </remarks>
    private static List<Row> Inspect(
        List<DirectoryInfo> directories, Dictionary<string, List<FileInfo>> filesByFolder, Lang lang)
    {
        var rows = new List<Row>();

        foreach (var dir in directories)
        {
            if (string.Equals(dir.Name, JellyfinFolderRules.ThemeMusicFolder, StringComparison.OrdinalIgnoreCase)
                || dir.Name.StartsWith('.', StringComparison.Ordinal))
            {
                continue;
            }

            var audio = (filesByFolder.GetValueOrDefault(dir.FullName) ?? []).Count(f => AudioExtensions.Contains(f.Extension));
            if (audio == 0)
            {
                continue;
            }

            var siblings = dir.Parent is null ? [] : filesByFolder.GetValueOrDefault(dir.Parent.FullName) ?? [];
            var videos = siblings.Count(f => SubtitleScan.VideoExtensions.Contains(f.Extension));
            if (videos == 0 || JellyfinFolderRules.HasEmptyIgnore(dir.FullName))
            {
                continue;
            }

            rows.Add(new Row
            {
                Series = dir.Parent?.Name ?? string.Empty,
                Finding = lang.T("TabExtAudioFolder", audio, dir.Name, videos),
                SortKey = (audio + videos).ToString(CultureInfo.InvariantCulture),
                JellyfinFolder = dir.FullName,
                Rank = RankFolder
            });
        }

        foreach (var (folder, files) in filesByFolder)
        {
            var name = Path.GetFileName(folder);
            if (JellyfinFolderRules.ExtrasFolderNames.Contains(name) || name.StartsWith('.', StringComparison.Ordinal))
            {
                continue;
            }

            var videos = files
                .Where(f => SubtitleScan.VideoExtensions.Contains(f.Extension))
                .Select(f => Path.GetFileNameWithoutExtension(f.Name))
                .ToList();
            if (videos.Count == 0)
            {
                continue;
            }

            var loose = files
                .Where(f => AudioExtensions.Contains(f.Extension))
                .Where(f => !string.Equals(Path.GetFileNameWithoutExtension(f.Name), "theme", StringComparison.OrdinalIgnoreCase))
                .Where(f => !videos.Any(v => SubtitleScan.BelongsTo(Path.GetFileNameWithoutExtension(f.Name), v)))
                .ToList();
            if (loose.Count == 0 || JellyfinFolderRules.HasEmptyIgnore(folder))
            {
                continue;
            }

            foreach (var file in loose)
            {
                rows.Add(new Row
                {
                    Series = name,
                    Finding = lang.T("TabExtAudioNoVideo"),
                    SortKey = "0",
                    JellyfinFolder = file.FullName,
                    Rank = RankUnattached
                });
            }
        }

        return rows;
    }

    /// <summary>Headings, placeholders and order.</summary>
    /// <param name="rows">The findings.</param>
    /// <param name="lang">The texts.</param>
    /// <returns>The rows, ready for the grid.</returns>
    private static List<IScanRow> Finish(List<Row> rows, Lang lang)
    {
        string[] formats =
        [
            lang.T("TabExtAudioGroupFolder", GroupHeading.CountSlot),
            lang.T("TabExtAudioGroupUnattached", GroupHeading.CountSlot)
        ];

        for (var rank = 0; rank < formats.Length; rank++)
        {
            var total = rows.Count(r => r.Rank == rank);
            if (total == 0)
            {
                rows.Add(new Row { Series = lang.T("TabExtAudioEmpty"), SortKey = "0", Rank = rank, IsPlaceholder = true });
            }

            foreach (var row in rows.Where(r => r.Rank == rank))
            {
                row.GroupFormat = formats[rank];
                row.GroupTotal = total;
                row.Group = GroupHeading.Render(formats[rank], formats[rank], total, total);
            }
        }

        // The full path is unique per row and makes two runs come out in the same order, whatever
        // order the eight parallel walks finished in.
        return rows
            .OrderBy(r => r.Rank)
            .ThenBy(r => r.JellyfinFolder, StringComparer.CurrentCultureIgnoreCase)
            .Cast<IScanRow>()
            .ToList();
    }
}
