#nullable enable

using System;
using System.IO;
using System.Reflection;

namespace JfLint;

/// <summary>
/// Where the tool's own files live.
/// </summary>
/// <remarks>
/// <para>
/// The project root cannot be derived from one fixed place, because the same code runs
/// from three different directories: the exe sits five levels down in
/// <c>JfLint\bin\Debug\net10.0-windows</c>, the Add-Type cache one level down in
/// <c>csharp\</c>, and an in-memory compile has no location at all - there
/// <c>AppContext.BaseDirectory</c> is PowerShell's install directory, which is nowhere
/// near the project.
/// </para>
/// <para>
/// So the root is found by walking up from every candidate until a directory holds both
/// <c>lang\en.json</c> and <c>jf-lint.cmd</c>. Both together are unambiguous: <c>csharp\</c>
/// has the cmd but no lang folder, and nothing else has either.
/// </para>
/// </remarks>
public static class Paths
{
    private static readonly Lazy<string> RootValue = new(FindRoot);

    /// <summary>
    /// Gets the project root - the directory holding lang\, the config and the two launchers.
    /// </summary>
    public static string Root => RootValue.Value;

    /// <summary>
    /// Gets the directory holding the language files.
    /// </summary>
    public static string LangDir => Path.Combine(Root, "lang");

    private static string FindRoot()
    {
        foreach (var start in new[]
                 {
                     DirectoryOf(Assembly.GetExecutingAssembly().Location),
                     AppContext.BaseDirectory,
                     Environment.CurrentDirectory
                 })
        {
            if (string.IsNullOrEmpty(start))
            {
                continue;
            }

            var dir = new DirectoryInfo(start);
            for (var i = 0; i < 10 && dir is not null; i++)
            {
                if (File.Exists(Path.Combine(dir.FullName, "jf-lint.cmd"))
                    && File.Exists(Path.Combine(dir.FullName, "lang", "en.json")))
                {
                    return dir.FullName;
                }

                dir = dir.Parent;
            }
        }

        throw new DirectoryNotFoundException(
            "could not locate the project root - no directory above the executable holds both jf-lint.cmd and lang\\en.json");
    }

    private static string DirectoryOf(string? file)
        => string.IsNullOrEmpty(file) ? string.Empty : Path.GetDirectoryName(file) ?? string.Empty;
}
