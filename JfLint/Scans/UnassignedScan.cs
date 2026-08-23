#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;

namespace JfLint.Scans;

/// <summary>
/// A media folder on disk that no library watches, or a library path that is not there.
/// </summary>
/// <param name="Group">Which of the two categories, with its count.</param>
/// <param name="Level">Whether it is a base folder or a quality folder below one.</param>
/// <param name="Drive">The disk it sits on.</param>
/// <param name="Folder">The Windows path.</param>
/// <param name="JellyfinFolder">The path to type into the library settings.</param>
/// <param name="SubFolders">How many folders are in it.</param>
/// <param name="Videos">How many videos are in it, one level down.</param>
/// <param name="Rank">0 base, 1 quality, 2 the library path that is gone.</param>
public sealed record UnassignedRow(
    string Group,
    string Level,
    string Drive,
    string Folder,
    string JellyfinFolder,
    string SubFolders,
    string Videos,
    int Rank,
    bool IsPlaceholder) : IScanRow
{
    /// <summary>Gets null: this tab groups once.</summary>
    public string? Group2 => null;

    /// <summary>Gets the heading with its count left open, for redrawing under a filter.</summary>
    /// <remarks>
    /// An init-only property rather than another positional parameter: it is set once in
    /// <c>Finish</c> through a <c>with</c> expression, and adding it to the constructor would
    /// mean touching every place a row is built to pass a value none of them know yet.
    /// </remarks>
    public string? GroupFormat { get; init; }

    /// <summary>Gets how many rows the group holds before any filter.</summary>
    public int GroupTotal { get; init; }
}

/// <summary>
/// Folders full of media that Jellyfin does not know about, and library paths that are gone.
/// </summary>
/// <remarks>
/// The two halves are opposite mistakes with the same cause - somebody moved something. A
/// folder nobody watches is media that will never appear; a library path that is not there
/// is a library that will never fill.
/// </remarks>
public static class UnassignedScan
{
    private static readonly Regex VideoFile = new(
        @"\.(mkv|mp4|avi|m4v|ts|m2ts|mts|vob|mov|wmv|flv|webm|mpg|mpeg|iso)$",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);

    /// <summary>
    /// Lists the folders nobody watches and the library paths that have gone.
    /// </summary>
    /// <param name="context">The session, progress and the config's mappings.</param>
    /// <returns>The findings, in two groups.</returns>
    public static IReadOnlyList<IScanRow> Run(ScanContext context)
    {
        var lang = context.Session.Lang;
        var state = context.State;

        var mappings = context.Session.User.GetPathMappings()
            .Where(m => !string.IsNullOrEmpty(m.JellyfinPath) && !string.IsNullOrEmpty(m.LocalPath))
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

        var rows = new List<UnassignedRow>();
        var libraryPaths = CollectLibraryPaths(context, mappings, rows, lang);

        state.Total = Math.Max(mappings.Count * baseNames.Count, 1);
        state.Done = 0;

        foreach (var map in mappings)
        {
            var drive = map.JellyfinPath.Split('/', '\\').LastOrDefault() ?? string.Empty;
            foreach (var name in baseNames)
            {
                state.Advance();

                var basePath = Path.Combine(map.LocalPath, name).TrimEnd('\\');
                if (!Directory.Exists(basePath))
                {
                    continue;
                }

                // The whole folder is a library already - nothing to report.
                if (libraryPaths.Contains(basePath))
                {
                    continue;
                }

                var coveredBelow = libraryPaths.Any(
                    p => p.StartsWith(basePath + "\\", StringComparison.OrdinalIgnoreCase));

                if (!coveredBelow)
                {
                    var counts = CountContents(basePath);
                    rows.Add(Row(lang.T("LevelBase"), drive, basePath, map, counts, 0));
                    continue;
                }

                // Partly covered: report the sub-folders - the quality levels - nobody watches.
                foreach (var sub in Children(basePath))
                {
                    var subPath = sub.TrimEnd('\\');
                    if (libraryPaths.Contains(subPath))
                    {
                        continue;
                    }

                    if (libraryPaths.Any(p => p.StartsWith(subPath + "\\", StringComparison.OrdinalIgnoreCase)))
                    {
                        continue;
                    }

                    rows.Add(Row(lang.T("LevelQuality"), drive, subPath, map, CountContents(subPath), 1));
                }
            }
        }

        return Finish(rows, lang);
    }

    /// <summary>
    /// Every path a library watches, translated to Windows - and the ones that are gone.
    /// </summary>
    /// <param name="context">The session.</param>
    /// <param name="mappings">The path mappings.</param>
    /// <param name="rows">Where to add a finding for a location that is not there.</param>
    /// <param name="lang">The window's texts.</param>
    /// <returns>The set of watched paths, for the comparison above.</returns>
    /// <remarks>
    /// A location no mapping covers is NOT checked at all. Jellyfin's own data directory and
    /// mounts outside the shares are unreachable from here, and reporting them as gone would
    /// be a false alarm rather than a finding.
    /// </remarks>
    private static HashSet<string> CollectLibraryPaths(
        ScanContext context, List<PathMapping> mappings, List<UnassignedRow> rows, Lang lang)
    {
        var paths = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        List<VirtualFolder> libraries;
        try
        {
            libraries = context.Session.Client.GetJson<List<VirtualFolder>>("/Library/VirtualFolders");
        }
        catch (System.Net.Http.HttpRequestException ex)
        {
            if (JellyfinClient.IsAuthFailure(ex))
            {
                throw;
            }

            Log.Warn("could not list the libraries (" + ex.Message + ") - every folder will look unwatched");
            return paths;
        }

        foreach (var library in libraries)
        {
            foreach (var location in library.Locations)
            {
                // Longest prefix wins, same rule as everywhere else a path is translated.
                var map = mappings
                    .Where(m => location.StartsWith(m.JellyfinPath, StringComparison.OrdinalIgnoreCase))
                    .OrderByDescending(m => m.JellyfinPath.Length)
                    .FirstOrDefault();
                if (map is null)
                {
                    continue;
                }

                var winPath = (map.LocalPath + location[map.JellyfinPath.Length..])
                    .Replace('/', '\\').TrimEnd('\\');
                paths.Add(winPath);

                if (!Directory.Exists(winPath))
                {
                    rows.Add(new UnassignedRow(
                        Group: string.Empty,
                        Level: library.Name ?? string.Empty,
                        Drive: map.JellyfinPath.Split('/', '\\').LastOrDefault() ?? string.Empty,

                        // The Jellyfin path verbatim: that is the string standing in the
                        // library settings and the only one findable there. The Windows path
                        // is for Explorer, and neither replaces the other.
                        Folder: winPath,
                        JellyfinFolder: location,
                        SubFolders: string.Empty,
                        Videos: string.Empty,
                        Rank: 2,
                        IsPlaceholder: false));
                }
            }
        }

        return paths;
    }

    private static UnassignedRow Row(
        string level, string drive, string winPath, PathMapping map, (int Folders, int Videos) counts, int rank)
        => new(
            Group: string.Empty,
            Level: level,
            Drive: drive,
            Folder: winPath,
            JellyfinFolder: ToJellyfinPath(winPath, map),
            SubFolders: counts.Folders.ToString(CultureInfo.InvariantCulture),
            Videos: counts.Videos.ToString(CultureInfo.InvariantCulture),
            Rank: rank,
            IsPlaceholder: false);

    /// <summary>Turns a Windows path back into the one to type into the library settings.</summary>
    /// <param name="winPath">The folder.</param>
    /// <param name="map">The mapping it came through.</param>
    /// <returns>The Jellyfin path.</returns>
    private static string ToJellyfinPath(string winPath, PathMapping map)
        => (map.JellyfinPath.TrimEnd('/') + "/"
            + winPath[map.LocalPath.TrimEnd('\\').Length..].TrimStart('\\')).Replace('\\', '/');

    /// <summary>
    /// How much is in a folder: sub-folders, and videos one level down.
    /// </summary>
    /// <param name="path">The folder.</param>
    /// <returns>The two counts.</returns>
    /// <remarks>
    /// One level, not a full walk. It is enough to tell "there is media in here" from "empty
    /// shell", and walking a whole disk over SMB to be surer would cost minutes per folder.
    /// </remarks>
    private static (int Folders, int Videos) CountContents(string path)
    {
        var folders = 0;
        var videos = 0;
        try
        {
            foreach (var entry in Directory.EnumerateFileSystemEntries(path))
            {
                if (Directory.Exists(entry))
                {
                    folders++;
                    try
                    {
                        videos += Directory.EnumerateFiles(entry).Count(f => VideoFile.IsMatch(Path.GetFileName(f)));
                    }
                    catch (IOException) { }
                    catch (UnauthorizedAccessException) { }
                }
                else if (VideoFile.IsMatch(Path.GetFileName(entry)))
                {
                    videos++;
                }
            }
        }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }

        return (folders, videos);
    }

    private static IEnumerable<string> Children(string path)
    {
        try
        {
            return Directory.EnumerateDirectories(path).ToList();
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

    /// <summary>
    /// Labels the two categories and keeps an empty one visible.
    /// </summary>
    /// <param name="rows">The findings.</param>
    /// <param name="lang">The window's texts.</param>
    /// <returns>The sorted rows.</returns>
    private static List<UnassignedRow> Finish(List<UnassignedRow> rows, Lang lang)
    {
        var onDisk = rows.Count(r => r.Rank < 2);
        var gone = rows.Count(r => r.Rank == 2);
        var onDiskTitle = string.Create(CultureInfo.InvariantCulture, $"{lang.T("TabOrphanGroupDisk")} ({onDisk})");
        var goneTitle = string.Create(CultureInfo.InvariantCulture, $"{lang.T("TabOrphanGroupLib")} ({gone})");

        // The same two headings with the count still open, so a search can redraw them as
        // "(1/12)" - see GroupHeading. Built the same way as the titles above and not by
        // picking the digits back out of them.
        var onDiskFormat = lang.T("TabOrphanGroupDisk") + " (" + GroupHeading.CountSlot + ")";
        var goneFormat = lang.T("TabOrphanGroupLib") + " (" + GroupHeading.CountSlot + ")";

        var labelled = rows.Select(r => r with
        {
            Group = r.Rank < 2 ? onDiskTitle : goneTitle,
            GroupFormat = r.Rank < 2 ? onDiskFormat : goneFormat,
            GroupTotal = r.Rank < 2 ? onDisk : gone
        }).ToList();

        if (onDisk == 0)
        {
            labelled.Add(Placeholder(onDiskTitle, 0, lang) with { GroupFormat = onDiskFormat });
        }

        if (gone == 0)
        {
            labelled.Add(Placeholder(goneTitle, 2, lang) with { GroupFormat = goneFormat });
        }

        return labelled
            .OrderBy(r => r.Rank)
            .ThenBy(r => r.Drive, StringComparer.CurrentCultureIgnoreCase)
            .ThenBy(r => r.Folder, StringComparer.CurrentCultureIgnoreCase)
            .ToList();
    }

    private static UnassignedRow Placeholder(string group, int rank, Lang lang) => new(
        Group: group,
        Level: string.Empty,
        Drive: string.Empty,
        Folder: lang.T("TabOrphanEmpty"),
        JellyfinFolder: string.Empty,
        SubFolders: string.Empty,
        Videos: string.Empty,
        Rank: rank,
        IsPlaceholder: true);

    private sealed class VirtualFolder
    {
        public string? Name { get; set; }

        public List<string> Locations { get; set; } = [];
    }
}
