#nullable enable

using System;
using System.Collections.Generic;
using System.Linq;

namespace JfLint;

/// <summary>
/// Turning a path as Jellyfin stores it into one this machine can reach.
/// </summary>
/// <remarks>
/// Not a window concern, which is why it does not live in one: the diagnosis needs it, the
/// removal needs it to re-check the disk, and the command line needs it without a window
/// existing at all. One implementation, or the three drift.
/// </remarks>
public sealed class PathMap(IReadOnlyList<PathMapping> mappings)
{
    private readonly IReadOnlyList<PathMapping> _mappings =
        mappings.OrderByDescending(m => m.JellyfinPath.Length).ToList();

    /// <summary>Gets a map that maps nothing, for when the config gave none.</summary>
    public static PathMap Empty { get; } = new([]);

    /// <summary>
    /// Translates a stored path.
    /// </summary>
    /// <param name="jellyfinPath">The path as Jellyfin stores it.</param>
    /// <returns>The Windows path, or null when no mapping covers it.</returns>
    /// <remarks>
    /// A path that is already a Windows one - the unassigned tab has those, because it walks
    /// the disk rather than asking the server - is handed back unchanged rather than run
    /// through a mapping that would not match it anyway.
    /// </remarks>
    public string? ToWindows(string? jellyfinPath)
    {
        if (string.IsNullOrEmpty(jellyfinPath))
        {
            return null;
        }

        if (IsWindows(jellyfinPath))
        {
            return jellyfinPath;
        }

        // Longest prefix first, so a mapping nested inside another one still wins. The order
        // is fixed once in the constructor rather than per call: this runs per row.
        foreach (var m in _mappings)
        {
            if (jellyfinPath.StartsWith(m.JellyfinPath, StringComparison.OrdinalIgnoreCase))
            {
                return (m.LocalPath + jellyfinPath[m.JellyfinPath.Length..])
                    .Replace('/', '\\').TrimEnd('\\');
            }
        }

        return null;
    }

    /// <summary>Whether a path is already one this machine could open.</summary>
    /// <param name="path">The path.</param>
    /// <returns>True for a UNC share or a drive letter.</returns>
    public static bool IsWindows(string path)
        => path.StartsWith(@"\\", StringComparison.Ordinal) || (path.Length > 2 && path[1] == ':');
}
