#nullable enable

using System;
using System.Collections.Generic;
using System.Collections.Immutable;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Reflection;
using Microsoft.CodeAnalysis;
using Microsoft.CodeAnalysis.CSharp;

namespace JfLint;

/// <summary>
/// What the local config file has to provide.
/// </summary>
/// <remarks>
/// An interface rather than a pair of statics found by name: the config is compiled
/// separately, so the only thing that can be looked up dynamically is the type. Everything
/// after that goes through this contract, which means a typo in the config is a compiler
/// error naming the line rather than a null coming back from a reflection call.
/// </remarks>
public interface IUserConfig
{
    /// <summary>Builds the settings.</summary>
    /// <returns>The configuration.</returns>
    Config Get();

    /// <summary>
    /// Jellyfin(Linux) to Windows(SMB) folder mappings, so a row can be opened in Explorer.
    /// </summary>
    /// <returns>The mappings, or an empty list to switch the feature off.</returns>
    IReadOnlyList<PathMapping> GetPathMappings();
}

/// <summary>
/// Compiles and runs the user's config file.
/// </summary>
/// <remarks>
/// <para>
/// The file is read as text and compiled at runtime - it is never a source file of this
/// project and the build never sees it. That is the whole point: the config is code, the
/// same way the PowerShell tool's jf-lint-config.ps1 was, and editing it takes effect on the next start
/// without rebuilding the tool. It also makes the extension free, because no build tool is
/// ever handed the file - <c>.csx</c> is a name, not an instruction to anything.
/// </para>
/// <para>
/// This needs a compiler at runtime, and there is none in the .NET runtime itself -
/// measured 2026-08-02: zero <c>Microsoft.CodeAnalysis*.dll</c> under
/// <c>shared\Microsoft.NETCore.App</c>. So Roslyn comes from NuGet, which was only possible
/// once the PowerShell fallback was dropped.
/// </para>
/// </remarks>
public static class ConfigLoader
{
    /// <summary>The config file's name, next to the tool.</summary>
    public const string FileName = "jf-lint-config.csx";

    /// <summary>The file it is copied from, which ships with the tool.</summary>
    public const string TemplateName = "jf-lint-config.template.csx";

    /// <summary>The compiled copy, which is a cache and not a source.</summary>
    public const string CacheName = "jf-lint-config.cache.dll";

    /// <summary>
    /// Reads, compiles and instantiates the config.
    /// </summary>
    /// <returns>The user's implementation.</returns>
    /// <exception cref="FileNotFoundException">There is no config file.</exception>
    /// <exception cref="InvalidOperationException">It does not compile, or defines nothing usable.</exception>
    public static IUserConfig Load()
    {
        var path = Path.Combine(Paths.Root, FileName);
        if (!File.Exists(path))
        {
            throw new FileNotFoundException(
                "no " + FileName + " - copy " + TemplateName + " to it and fill it in", path);
        }

        var cache = Path.Combine(Paths.Root, CacheName);
        if (CacheIsFresh(path, cache))
        {
            return Instantiate(Assembly.LoadFrom(cache));
        }

        return Instantiate(Compile(path, cache));
    }

    private static Assembly Compile(string path, string cache)
    {
        var tree = CSharpSyntaxTree.ParseText(File.ReadAllText(path), path: path);
        var compilation = CSharpCompilation.Create(
            "JfLint.UserConfig",
            new[] { tree },
            References(),
            new CSharpCompilationOptions(OutputKind.DynamicallyLinkedLibrary));

        using var image = new MemoryStream();
        var result = compilation.Emit(image);
        if (!result.Success)
        {
            // Formatted the way csc reports it, so the line is clickable and the message is
            // the one the user would get from a normal build. A config that does not compile
            // has to say WHERE, or it is no better than a runtime null.
            //
            // In English, whatever Windows speaks: this text goes into the log, and the log is
            // always English. Diagnostic.ToString() takes the UI culture - measured with Roslyn
            // 5.6 under de-DE, CS0103 came out as 'Der Name "x" ist im aktuellen Kontext nicht
            // vorhanden.' The invariant culture gets Roslyn's neutral, English text, which is
            // also why the project ships none of Roslyn's translations (SatelliteResourceLanguages).
            var errors = result.Diagnostics
                .Where(d => d.Severity == DiagnosticSeverity.Error)
                .Select(d => "  " + CSharpDiagnosticFormatter.Instance.Format(d, CultureInfo.InvariantCulture));
            throw new InvalidOperationException(
                FileName + " does not compile:" + Environment.NewLine + string.Join(Environment.NewLine, errors));
        }

        var bytes = image.ToArray();
        try
        {
            File.WriteAllBytes(cache, bytes);
        }
        catch (IOException)
        {
            // A second instance holding the file open, or a read-only copy on a stick.
            // Compiling into memory works either way, it just leaves no cache behind.
        }
        catch (UnauthorizedAccessException)
        {
        }

        return Assembly.Load(bytes);
    }

    private static IUserConfig Instantiate(Assembly assembly)
    {
        var type = assembly.GetTypes().FirstOrDefault(t =>
            typeof(IUserConfig).IsAssignableFrom(t) && !t.IsAbstract && !t.IsInterface);
        if (type is null)
        {
            throw new InvalidOperationException(
                FileName + " defines no public class implementing IUserConfig");
        }

        return (IUserConfig)Activator.CreateInstance(type)!;
    }

    /// <summary>
    /// Whether the compiled copy can be used instead of compiling again.
    /// </summary>
    /// <param name="source">The config file.</param>
    /// <param name="cache">The compiled copy.</param>
    /// <returns>True when the cache is newer than both the config and the tool.</returns>
    /// <remarks>
    /// <para>
    /// Worth the twenty lines: measured 2026-08-02, compiling the config on every start
    /// costs ~1.7 s, almost all of it loading and jitting Roslyn's 26 MB rather than the
    /// compile itself. A hit never touches Roslyn at all.
    /// </para>
    /// <para>
    /// Against the TOOL as well as against the config, and that is the part that is easy to
    /// miss: the compiled config holds references into this assembly, so adding a property
    /// to <see cref="Config"/> makes the cache stale without the .csx changing by a byte.
    /// A timestamp comparison against one of the two inputs is not a comparison.
    /// </para>
    /// </remarks>
    private static bool CacheIsFresh(string source, string cache)
    {
        if (!File.Exists(cache))
        {
            return false;
        }

        var stamp = File.GetLastWriteTimeUtc(cache);
        if (stamp < File.GetLastWriteTimeUtc(source))
        {
            return false;
        }

        var tool = typeof(ConfigLoader).Assembly.Location;
        return string.IsNullOrEmpty(tool) || stamp >= File.GetLastWriteTimeUtc(tool);
    }

    /// <summary>
    /// Everything the config file is allowed to reference.
    /// </summary>
    /// <remarks>
    /// From the trusted platform assemblies rather than from
    /// <c>AppDomain.GetAssemblies()</c>, and the difference matters: the latter lists what
    /// is loaded *so far*, so a config using <c>Process</c> or <c>Parallel</c> would fail to
    /// compile only when nothing else had happened to touch those first - a config that
    /// works or not depending on what the tool did earlier. TPA lists everything the app
    /// could load, including this assembly, which is how the config gets at
    /// <see cref="Config"/> and <see cref="IUserConfig"/>.
    /// </remarks>
    private static ImmutableArray<MetadataReference> References()
    {
        var tpa = AppContext.GetData("TRUSTED_PLATFORM_ASSEMBLIES") as string;
        if (string.IsNullOrEmpty(tpa))
        {
            // Empty under a single-file publish, where the assemblies are inside the exe and
            // have no path to reference. Nothing to do but say so plainly.
            throw new InvalidOperationException(
                "no trusted platform assemblies - the config cannot be compiled in a single-file build");
        }

        return tpa.Split(Path.PathSeparator)
            .Where(p => p.EndsWith(".dll", StringComparison.OrdinalIgnoreCase) && File.Exists(p))
            .Select(p => (MetadataReference)MetadataReference.CreateFromFile(p))
            .ToImmutableArray();
    }
}
