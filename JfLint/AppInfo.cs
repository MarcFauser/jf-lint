#nullable enable

using System;
using System.Reflection;

namespace JfLint;

/// <summary>
/// What this build calls itself.
/// </summary>
/// <remarks>
/// <para>
/// One place, so it cannot drift from what the window shows - the same rule the PowerShell
/// version states in its own header: <c>$script:Version</c> is declared once and the title
/// is built from it.
/// </para>
/// <para>
/// The number itself lives in <c>JfLint.csproj</c> and arrives here through the assembly, so
/// there is nothing to keep in step by hand. It continues the PowerShell tool's numbering
/// rather than restarting at 1.0: it is the same tool, in the same repository, with the same
/// CHANGELOG - a rewrite of the implementation, not a different product.
/// </para>
/// </remarks>
public static class AppInfo
{
    /// <summary>Gets the product name, as it appears in the window title.</summary>
    public const string Name = "Jellyfin Lint";

    /// <summary>
    /// Gets the version, without the build metadata a CI system may append.
    /// </summary>
    /// <remarks>
    /// The informational version rather than <c>AssemblyVersion</c>: the latter is always
    /// four parts, so 1.5.0 would show as "1.5.0.0". Anything after a '+' is source-control
    /// metadata that SourceLink adds and no user wants in a title bar.
    /// </remarks>
    public static string Version { get; } = Read();

    /// <summary>Gets the name and version together, for a title or a log line.</summary>
    public static string Title => Name + " v" + Version;

    private static string Read()
    {
        var informational = typeof(AppInfo).Assembly
            .GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion;
        if (string.IsNullOrEmpty(informational))
        {
            return typeof(AppInfo).Assembly.GetName().Version?.ToString(3) ?? "0.0.0";
        }

        var plus = informational.IndexOf('+', StringComparison.Ordinal);
        return plus < 0 ? informational : informational[..plus];
    }
}
