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
        MediaFolders = ["Movies", "Series", "Anime Movies", "Anime Series"]
    };

    /// <summary>
    /// Jellyfin(Linux) to Windows(SMB) folder mappings, so double-clicking a row can open
    /// the folder in Explorer.
    /// </summary>
    /// <returns>The mappings, longest prefix wins at lookup time.</returns>
    /// <remarks>
    /// Return an empty list to switch the feature off. The example below is the shape this
    /// file exists for: the NAS exposes each data disk as an admin share, a marker file at
    /// each share root holds the disk name, and that name is the folder Jellyfin mounts it
    /// under.
    /// </remarks>
    public IReadOnlyList<PathMapping> GetPathMappings()
    {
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
