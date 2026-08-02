#nullable enable

using System;
using System.Collections.Generic;
using System.IO;
using System.Text.Json;

namespace JfLint;

/// <summary>
/// The tool's settings, as read from jf-lint-config.json in the project root.
/// </summary>
/// <remarks>
/// <para>
/// JSON rather than the PowerShell version's jf-lint-config.ps1, and the reason is the
/// launcher: stage 1 is a plain exe with no PowerShell anywhere near it, so a config that
/// only PowerShell can read would force the exe to start pwsh just to learn a server URL -
/// half a second, and a dependency on the very thing the exe exists to do without.
/// System.Text.Json is in the runtime, so it costs no NuGet package either.
/// </para>
/// <para>
/// Every setting is declared here even when nobody fills it in, for the same reason the
/// PowerShell version declares them in a C# class: an absent property is not an empty
/// value, and code that reads one has no way to tell the difference. Optional settings are
/// nullable so "not set" stays distinguishable from a legitimate empty string.
/// </para>
/// </remarks>
public sealed class Config
{
    private static readonly JsonSerializerOptions ReadOptions = new()
    {
        PropertyNameCaseInsensitive = true,
        ReadCommentHandling = JsonCommentHandling.Skip,
        AllowTrailingCommas = true
    };

    /// <summary>Gets or sets the Jellyfin base URL, without a trailing slash.</summary>
    public string ServerUrl { get; set; } = string.Empty;

    /// <summary>Gets or sets the API key.</summary>
    public string ApiKey { get; set; } = string.Empty;

    /// <summary>
    /// Gets or sets the user whose view the library is queried through, by name. Null picks
    /// the first administrator.
    /// </summary>
    public string? UserName { get; set; }

    /// <summary>Gets or sets that same user by id, which skips the lookup.</summary>
    public string? UserId { get; set; }

    /// <summary>
    /// Gets or sets the path to Everything.exe. Null hides the search buttons.
    /// </summary>
    public string? EverythingPath { get; set; }

    /// <summary>
    /// Gets or sets the UI language as a two-letter code matching a file in lang\. Null
    /// takes the system's, falling back to English.
    /// </summary>
    public string? Language { get; set; }

    /// <summary>
    /// Gets or sets the media folder names looked for at the root of every share. Null means
    /// the "unassigned folders" tab does not scan.
    /// </summary>
    public string[]? MediaFolders { get; set; }

    /// <summary>
    /// Reads the config from the project root.
    /// </summary>
    /// <returns>The settings.</returns>
    /// <exception cref="FileNotFoundException">There is no config file.</exception>
    /// <exception cref="InvalidOperationException">A required setting is missing.</exception>
    public static Config Load()
    {
        var path = Path.Combine(Paths.Root, "jf-lint-config.json");
        if (!File.Exists(path))
        {
            throw new FileNotFoundException(
                "no jf-lint-config.json - copy jf-lint-config.template.json and fill it in", path);
        }

        var config = JsonSerializer.Deserialize<Config>(File.ReadAllText(path), ReadOptions)
                     ?? throw new InvalidOperationException(path + " is empty");

        // Required settings are checked here rather than where they are first used, because
        // the two can be a whole scan apart: the PowerShell version once ran a full pass and
        // only then died on a setting it needed at the end.
        var missing = new List<string>();
        if (string.IsNullOrWhiteSpace(config.ServerUrl)) { missing.Add(nameof(ServerUrl)); }
        if (string.IsNullOrWhiteSpace(config.ApiKey)) { missing.Add(nameof(ApiKey)); }
        if (missing.Count > 0)
        {
            throw new InvalidOperationException(
                "config incomplete, missing: " + string.Join(", ", missing) + " (" + path + ")");
        }

        config.ServerUrl = config.ServerUrl.TrimEnd('/');
        return config;
    }
}
