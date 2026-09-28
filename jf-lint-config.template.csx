#nullable enable

// jf-lint configuration. Copy this file to jf-lint-config.csx and fill it in. The copy is
// gitignored; this template is not.
//
// It is C# and it is COMPILED WHEN THE TOOL STARTS, not when the tool is built. jf-lint
// reads this file's text and hands it to Roslyn, so:
//
//   * editing it takes effect on the next start - no rebuild, exactly like the .ps1 config
//   * the extension is free, because no build tool is ever handed this file
//   * a mistake in here is an ordinary C# compiler error, with the line number
//
// What that buys is the thing a data format cannot give: the config may CONTAIN CODE.
// GetPathMappings below is the reason it has to - those are not values, it enumerates the
// shares of a NAS and reads a marker file off each one.
//
// WHICH settings exist is declared once, in JfLint/Config.cs. Only values belong
// here. The class has to implement IUserConfig; anything else and jf-lint says so at start
// instead of finding out halfway through a scan.

using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using JfLint;

/// <summary>
/// The local settings. Everything in here is yours to edit.
/// </summary>
public sealed class UserConfig : IUserConfig
{
    /// <summary>Builds the settings.</summary>
    /// <returns>The configuration.</returns>
    public Config Get() => new()
    {
        // ---- required ----
        ServerUrl = "http://192.168.1.10:8096",
        ApiKey = "your-api-key-here",

        // ---- optional: null accepts the default ----

        // Pin the user whose view the library is queried through. Both null picks the first
        // administrator.
        UserName = null,
        UserId = null,

        // Everything.exe, for the search buttons. Null hides them.
        EverythingPath = null,

        // Put in front of every Everything search. Everything reads it as part of the query,
        // so a named filter or a macro goes here - "frfo:" for instance, if that is what the
        // filter is called on this machine. Null sends the term alone, which is what to leave
        // it as unless such a filter exists.
        EverythingPrefix = null,

        // Two letters, matching a file in lang\. Null takes the system's, else English.
        Language = null,

        // Media folder names looked for at the root of every share, for the "unassigned
        // folders" tab. A name that is not present on a share is skipped, so one list covers
        // disks with different contents. Null means that tab does not scan.
        MediaFolders = ["Movies", "Series", "Anime Movies", "Anime Series"],

        // "Name disagrees with the file" lists names with UHD.BluRay over an SDR stream - by
        // scene rules a UHD.BluRay release implies HDR, so it is a lead for a better copy. Not
        // always wrong, because a UHD disc can be SDR itself. Null lists them, false does not.
        ReportUhdWithoutHdr = null,

        // The language the "audio language" tab looks for: "de", "en", or a three-letter code
        // for a language without a two-letter one. Null leaves that tab empty until a language
        // is picked in it - and what is picked there is remembered and wins over this.
        AudioLanguage = null
    };

    /// <summary>
    /// Jellyfin(Linux) to Windows(SMB) folder mappings, so double-clicking a row can open
    /// the folder in Explorer.
    /// </summary>
    /// <returns>The mappings, longest prefix wins at lookup time.</returns>
    /// <remarks>
    /// Return an empty list to switch the feature off. Two shapes below: a fixed list, which
    /// is what most setups want, and the one this file exists for - a NAS that exposes each
    /// data disk as an admin share, with a marker file at each share root holding the disk
    /// name that Jellyfin mounts it under.
    /// </remarks>
    public IReadOnlyList<PathMapping> GetPathMappings()
    {
        // ---- the ordinary case: one entry per share, written out ------------------------
        //
        // JellyfinPath is the path AS JELLYFIN REPORTS IT - copy it out of the server rather
        // than typing what it ought to be. Look at any item's "Path" in the web interface, or
        // at the paths this tool prints. On a Linux server it starts with a slash and the
        // spelling is exact.
        //
        // LocalPath is how this machine reaches the same folder: a UNC share or a drive
        // letter. No trailing slash on either side.
        //
        // Matching is by prefix, longest first, case-insensitively - so a mapping nested
        // inside another one still wins and the order written here does not matter:
        //
        //     /mnt/nas/disk1/Movies  ->  \\nas\Movies      (the more specific one)
        //     /mnt/nas/disk1         ->  \\nas\disk1$      (still covers everything else)
        //
        // A path no mapping covers simply has no local folder: the open and copy buttons say
        // so instead of opening something wrong.
        //
        // return
        // [
        //     new PathMapping { LocalPath = @"\\nas\Movies", JellyfinPath = "/mnt/nas/movies" },
        //     new PathMapping { LocalPath = @"\\nas\Series", JellyfinPath = "/mnt/nas/series" },
        //     new PathMapping { LocalPath = @"\\nas\Anime",  JellyfinPath = "/mnt/nas/anime" },
        //     new PathMapping { LocalPath = @"M:\",          JellyfinPath = "/mnt/local/misc" }
        // ];
        //
        // A Jellyfin running on Windows needs no mappings at all for the paths it already
        // reports as Windows ones: anything starting with a drive letter or \\ is used as it
        // stands, without consulting this list.

        // ---- or built at runtime, which no data format could express --------------------
        const string server = "nas.example.lan";
        const string jellyfinMount = "/mnt/nas";
        const string infoFileName = "drive-info.txt";

        var found = new ConcurrentBag<PathMapping>();

        // Reading a marker file off each share is all waiting on SMB, so they are read at
        // once rather than one after another.
        Parallel.ForEach(
            AdminShares(server),
            new ParallelOptions { MaxDegreeOfParallelism = 32 },
            share =>
            {
                var unc = @"\\" + server + @"\" + share;
                var marker = Path.Combine(unc, infoFileName);
                string name;
                try
                {
                    if (!File.Exists(marker)) { return; }
                    name = File.ReadAllText(marker).Trim();
                }
                catch (IOException)
                {
                    return;   // a share that is down costs its own mapping, not the scan
                }
                catch (UnauthorizedAccessException)
                {
                    return;
                }

                if (name.Length == 0) { return; }

                found.Add(new PathMapping
                {
                    LocalPath = unc,
                    JellyfinPath = jellyfinMount + "/" + name
                });
            });

        return found.OrderBy(m => m.LocalPath, StringComparer.OrdinalIgnoreCase).ToList();
    }

    /// <summary>Lists a server's administrative disk shares.</summary>
    /// <param name="server">The host to ask.</param>
    /// <returns>Share names such as <c>D$</c>.</returns>
    /// <remarks>
    /// Via <c>net view</c>, the same way the PowerShell config does it. The pattern anchors
    /// on the share name at the start of a line, which is why it survives a localised
    /// Windows - the column headings are translated, <c>D$</c> is not.
    /// </remarks>
    private static IEnumerable<string> AdminShares(string server)
    {
        var info = new ProcessStartInfo
        {
            FileName = "net",
            Arguments = @"view \\" + server + " /all",
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            UseShellExecute = false,
            CreateNoWindow = true
        };

        using var process = Process.Start(info);
        if (process is null) { return []; }

        var output = process.StandardOutput.ReadToEnd();
        process.WaitForExit();

        return Regex.Matches(output, @"(?m)^([D-Z]\$)\s")
            .Select(m => m.Groups[1].Value)
            .ToList();
    }
}
