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
/// a directory holds both <c>lang\en.json</c> and <c>jf-lint-config.template.csx</c>.
/// <para>
/// The PAIR is what makes it unambiguous: a directory holding only one of the two is not the
/// root. Both files are in the working copy and in every release zip. Until 7.3.0 the second
/// one was <c>jf-lint.cmd</c>, which the release zips no longer carry: their command line is
/// <c>jf-lint-cli.exe</c>.
/// </para>
/// <para>
/// The walk starts at the folder of THIS assembly, jf-lint.dll, and nowhere else. That one
/// start is right in every kind of process the code runs in:
/// </para>
/// <list type="bullet">
/// <item>a release: jf-lint.dll sits beside jf-lint.exe at the top of the unpacked zip, so the
/// walk ends where it starts. Only the framework and the packages live in bin\.</item>
/// <item>a development build: the dll is in <c>JfLint\bin\Debug\net11.0-windows</c>, four
/// levels below the root.</item>
/// <item>a PowerShell probe that loads the dll into pwsh: the process belongs to pwsh, so its
/// exe path and base directory say nothing about this build - the dll does, and the probe
/// gets the tree it is testing.</item>
/// </list>
/// <para>
/// Until 7.1.3 the exe path, the base directory and the working directory were tried as
/// well. They existed for two layouts that are gone - a single-file release that unpacked its
/// dll into a temp folder, and probes that fell through to whatever directory they were run
/// from - and a fallback start can only ever find a root that belongs to something else.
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
        var start = Path.GetDirectoryName(typeof(Paths).Assembly.Location);
        if (string.IsNullOrEmpty(start))
        {
            throw new DirectoryNotFoundException(
                "jf-lint.dll was not loaded from a file, so there is no folder to find the project root from");
        }

        var dir = new DirectoryInfo(start);
        for (var i = 0; i < 10 && dir is not null; i++)
        {
            if (File.Exists(Path.Combine(dir.FullName, "jf-lint-config.template.csx"))
                && File.Exists(Path.Combine(dir.FullName, "lang", "en.json")))
            {
                return dir.FullName;
            }

            dir = dir.Parent;
        }

        throw new DirectoryNotFoundException(
            "could not locate the project root - neither " + start + " nor any of the nine folders above it holds both jf-lint-config.template.csx and lang\\en.json");
    }
}
