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
/// <para>
/// Where the walk STARTS matters as much, because the tool runs in three kinds of process:
/// its own exe, a release's single-file exe that unpacks itself into a temp directory, and a
/// PowerShell probe that loads this dll into pwsh. Each start below is the one that is right
/// for one of them, tried in that order:
/// </para>
/// <list type="number">
/// <item>the folder of this assembly - the probe's case. Inside pwsh the process belongs to
/// pwsh, so neither the base directory nor the exe path says anything about this build; the
/// dll does. Before 7.1.1 the probe fell through to the working directory, and a probe run
/// from another tree's directory wrote its test entries into that tree's lists.</item>
/// <item>the folder of the exe - the single-file case. Its assemblies, this one included, sit
/// in the extraction directory, and the zip was unpacked somewhere else.</item>
/// <item>the base directory, and last the working directory, as before.</item>
/// </list>
/// <para>
/// For the ordinary exe the first three are the same folder.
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
        var starts = new[]
        {
            Path.GetDirectoryName(typeof(Paths).Assembly.Location),
            Path.GetDirectoryName(Environment.ProcessPath),
            AppContext.BaseDirectory,
            Environment.CurrentDirectory,
        };
        foreach (var start in starts)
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
            "could not locate the project root - no directory above the assembly, the executable or the working directory holds both jf-lint.cmd and lang\\en.json");
    }
}
