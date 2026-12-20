#nullable enable

using System;
using System.IO;

namespace JfLint;

/// <summary>
/// Where the tool's own files live.
/// </summary>
/// <remarks>
/// The exe does not sit next to the tool's own files - while developing it is four levels
/// down in <c>JfLint\bin\Debug\net11.0-windows</c>. So the root is found by walking up until
/// a directory holds both <c>lang\en.json</c> and <c>jf-lint.cmd</c>.
/// <para>
/// The PAIR is what makes it unambiguous: a directory holding only one of the two is not the
/// root. It mattered while the retired PowerShell tool sat in <c>powershell\</c> with a
/// <c>jf-lint.cmd</c> of its own and no <c>lang\</c> beside it; that folder was removed on
/// 2026-09-23, and the rule stays because it costs nothing.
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
        foreach (var start in new[] { AppContext.BaseDirectory, Environment.CurrentDirectory })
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
}
