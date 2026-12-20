#nullable enable

using System;
using System.Collections.Generic;
using System.IO;

namespace JfLint.Scans;

/// <summary>
/// Which directories Jellyfin 12.1 reads as extras, and which it leaves out of a library.
/// </summary>
/// <remarks>
/// <para>
/// Shared by the two checks that ask it of a folder on disk: the external-audio walk and the
/// movie-folder diagnosis. Everything here is read from the v12.1 sources on 2026-09-29 and
/// 2026-09-30; each list names its place.
/// </para>
/// <para>
/// What is NOT here: the ignore patterns that match files rather than folders
/// (<c>**/sample.???</c>, <c>**/thumbs.db</c>, ...), and the RULES inside a non-empty
/// <c>.ignore</c>. Jellyfin evaluates those with a gitignore library; a copy of that here would
/// be a second implementation that drifts. A folder under such a file is therefore NOT counted as
/// hidden, so its row stays visible rather than disappearing on a guess.
/// </para>
/// </remarks>
internal static class JellyfinFolderRules
{
    /// <summary>
    /// The folder names Jellyfin reads as extras: <c>NamingOptions.VideoExtraRules</c>, the
    /// <c>DirectoryName</c> entries (v12.1, lines 497-578). <c>MovieResolver.FindMovie</c> passes
    /// over exactly these (<c>AllExtrasTypesFolderNames</c>, line 427).
    /// </summary>
    internal static readonly HashSet<string> ExtrasFolderNames = new(StringComparer.OrdinalIgnoreCase)
    {
        "trailers", "backdrops", "theme-music", "behind the scenes", "deleted scenes", "interviews",
        "scenes", "samples", "shorts", "featurettes", "extras", "extra", "other", "clips"
    };

    /// <summary>The one extras folder that holds audio by design: theme songs.</summary>
    internal const string ThemeMusicFolder = "theme-music";

    // IgnorePatterns (v12.1, lines 49-98), the patterns that match a directory ITSELF - each has
    // a bare "**/name" beside its "**/name/**". Matched case-insensitively (GlobOptions, line 125).
    // "**/sample/*" and "**/minta/*" are not here on purpose: they match what is INSIDE such a
    // folder, not the folder, so for FindMovie a "Sample" folder is an ordinary subfolder.
    private static readonly HashSet<string> IgnoredFolderNames = new(StringComparer.OrdinalIgnoreCase)
    {
        "metadata", "ps3_update", "ps3_vprm", "extrafanart", "extrathumbs", "lost+found", "subs",
        "TempRec", "TempSBE", "eaDir", "@eaDir", "#recycle", "@Recycle", "$RECYCLE.BIN",
        "System Volume Information"
    };

    /// <summary>Whether Jellyfin's built-in ignore list leaves a folder of this name out.</summary>
    /// <param name="name">The folder's name.</param>
    /// <returns>True for a dot folder (<c>**/.*</c>, line 103) and for the names above.</returns>
    internal static bool IsIgnoredName(string name)
        => name.StartsWith('.', StringComparison.Ordinal) || IgnoredFolderNames.Contains(name);

    /// <summary>
    /// Whether an empty <c>.ignore</c> hides this directory from Jellyfin.
    /// </summary>
    /// <param name="directory">The directory, as a path this machine can open.</param>
    /// <returns>True when the NEAREST <c>.ignore</c>, here or above, is blank.</returns>
    /// <remarks>
    /// <c>DotIgnoreIgnoreRule</c> (v12.1): for a directory it starts IN that directory and walks
    /// up to the first <c>.ignore</c> it finds (<c>FindIgnoreFileCached</c>, lines 147-216), and
    /// only that one decides. Empty or whitespace means "ignore everything" (lines 82-86 and
    /// 248-284). A file with rules is not evaluated here - see the class remarks.
    /// <para>
    /// The two exceptions are the contract of asking the file system: a share that is down or a
    /// path that is gone is an <c>IOException</c>, a denied one an
    /// <c>UnauthorizedAccessException</c>. Either way the answer is "not known to be hidden".
    /// </para>
    /// </remarks>
    internal static bool HasEmptyIgnore(string directory)
    {
        try
        {
            for (var dir = new DirectoryInfo(directory); dir is not null; dir = dir.Parent)
            {
                var file = new FileInfo(Path.Join(dir.FullName, ".ignore"));
                if (file.Exists)
                {
                    return file.Length == 0 || string.IsNullOrWhiteSpace(File.ReadAllText(file.FullName));
                }
            }
        }
        catch (IOException)
        {
            return false;
        }
        catch (UnauthorizedAccessException)
        {
            return false;
        }

        return false;
    }
}
