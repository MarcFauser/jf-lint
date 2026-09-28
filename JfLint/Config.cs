#nullable enable

using System;
using System.Collections.Generic;

namespace JfLint;

/// <summary>
/// Which settings exist, and of what type. The values live in ..\jf-lint-config.cs.
/// </summary>
/// <remarks>
/// <para>
/// The same split the PowerShell version had, for the same reason: jf-lint-types.ps1
/// declared, jf-lint-config.ps1 held the values. Declaring every setting - including the
/// optional ones nobody fills in - is the point, because an omitted property does not
/// exist, and code reading one that does not exist cannot tell that from an empty value.
/// </para>
/// <para>
/// Optional settings are nullable so "not set" stays distinguishable from a legitimate
/// empty string. That is the C# equivalent of using <c>int?</c> rather than <c>int</c> over
/// there, and it matters for the same reason.
/// </para>
/// </remarks>
public sealed class Config
{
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
    /// Gets or sets text put in front of every Everything search. Null sends the term alone.
    /// </summary>
    /// <remarks>
    /// Everything reads it as part of the query, so a named filter or a macro belongs here -
    /// the PowerShell tool had <c>frfo:</c> hard-coded, which scoped its searches to one
    /// filter. That is one person's filter under one person's name, so it is a setting rather
    /// than a default: without it the search is exactly the term, which is what someone who
    /// has no such filter wants.
    /// </remarks>
    public string? EverythingPrefix { get; set; }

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
    /// Gets or sets whether "Name disagrees with the file" lists names carrying
    /// <c>UHD.BluRay</c> over an SDR stream. Null means yes; false switches the group off.
    /// </summary>
    /// <remarks>
    /// A setting rather than a fixed rule because such a name is not always wrong: a UHD disc
    /// can itself be SDR, and then the release is right - <em>Parasite</em> (2019) is one, its
    /// scene NFO says the German Mediabook discs carry the SDR master. The group is a search
    /// list for a better copy, and someone who does not hunt for those has no use for it.
    /// </remarks>
    public bool? ReportUhdWithoutHdr { get; set; }

    /// <summary>
    /// Gets or sets the language the "audio language" tab looks for: <c>de</c>, <c>en</c>, or a
    /// three-letter code for a language without a two-letter one. Null leaves the tab empty.
    /// </summary>
    /// <remarks>
    /// Only the starting value. The tab has a picker of its own, and what is picked there is
    /// remembered in the window state and wins over this - including "none".
    /// </remarks>
    public string? AudioLanguage { get; set; }

    /// <summary>
    /// Throws unless every required setting is filled in.
    /// </summary>
    /// <exception cref="InvalidOperationException">Something required is missing.</exception>
    /// <remarks>
    /// Checked at start rather than where each setting is first used, because the two can be
    /// a whole scan apart: the PowerShell version once ran a complete pass and only then
    /// died on a setting it needed at the very end - no report, and indistinguishable from
    /// the silent failure it exists to catch.
    /// </remarks>
    public void Validate()
    {
        var missing = new List<string>();
        if (string.IsNullOrWhiteSpace(ServerUrl)) { missing.Add(nameof(ServerUrl)); }
        if (string.IsNullOrWhiteSpace(ApiKey)) { missing.Add(nameof(ApiKey)); }
        if (missing.Count > 0)
        {
            throw new InvalidOperationException(
                ConfigLoader.FileName + " is incomplete, missing: " + string.Join(", ", missing));
        }
    }
}

/// <summary>
/// One Jellyfin(Linux) to Windows(SMB) folder mapping, so a row can be opened in Explorer.
/// </summary>
public sealed class PathMapping
{
    /// <summary>Gets or sets the Windows-reachable path, UNC or drive letter.</summary>
    public string LocalPath { get; set; } = string.Empty;

    /// <summary>Gets or sets the path prefix Jellyfin reports for the same folder.</summary>
    public string JellyfinPath { get; set; } = string.Empty;
}
