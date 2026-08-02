#nullable enable

using System;
using System.Linq;
using System.Threading;

namespace JfLint;

/// <summary>
/// The entry point, and the one place that knows about apartments.
/// </summary>
/// <remarks>
/// <see cref="Run"/> is public and static on purpose: the exe calls <see cref="Main"/>,
/// and the pwsh fallback compiles these same sources with <c>Add-Type</c> and calls
/// <see cref="Run"/> directly. One code path, two ways in.
/// </remarks>
public static class Program
{
    /// <summary>
    /// The exe entry point.
    /// </summary>
    /// <param name="args">Command line arguments.</param>
    /// <returns>0 on success.</returns>
    [STAThread]
    public static int Main(string[] args) => Run(args);

    /// <summary>
    /// Runs the tool, moving onto an STA thread if the caller is not on one already.
    /// </summary>
    /// <param name="args">Command line arguments.</param>
    /// <returns>0 on success, 1 if something threw.</returns>
    /// <remarks>
    /// WPF needs STA. The exe gets it from <c>[STAThread]</c>, but a file-based
    /// <c>dotnet run</c> generates a <c>Main</c> without the attribute and PowerShell's
    /// apartment is not reliably STA either - measured, in both cases <c>new DataGrid()</c>
    /// throws in its constructor. So the check lives here rather than at each caller.
    /// </remarks>
    public static int Run(string[] args)
    {
        if (Thread.CurrentThread.GetApartmentState() == ApartmentState.STA)
        {
            return Start(args);
        }

        var result = 1;
        var thread = new Thread(() => result = Start(args));
        thread.SetApartmentState(ApartmentState.STA);
        thread.Start();
        thread.Join();
        return result;
    }

    private static int Start(string[] args)
    {
        try
        {
            Log.Info("jf-lint starting on an " + Thread.CurrentThread.GetApartmentState() + " thread");
            Log.Info("arguments: " + (args.Length == 0 ? "(none)" : string.Join(" ", args)));
            WarnIfSourcesAreNewer();

            var scan = Argument(args, "--scan");
            if (scan is null)
            {
                // TODO: the window. Until it exists, --scan is the only way in, and it is
                // how every ported check is measured against the PowerShell one.
                Log.Warn("no window yet - run with --scan <name> to drive a ported check");
                return 0;
            }

            return RunScan(scan, args);
        }
        catch (Exception ex)
        {
            Log.Err(ex.GetType().Name + ": " + ex.Message);
            return 1;
        }
    }

    /// <summary>
    /// Runs one ported check from the command line and optionally writes its rows out.
    /// </summary>
    /// <remarks>
    /// This exists for the acceptance harness, not for the finished tool: the rows go to a
    /// file so <c>..\tmp\check-csharp-*.ps1</c> can hold them against what the PowerShell
    /// scriptblock produces from the same server. Comparing the two is the only thing that
    /// says a check is ported - reading the C# and deciding it looks equivalent is what
    /// produced most of the bugs this rewrite is meant to remove.
    /// </remarks>
    /// <param name="scan">Which check to run.</param>
    /// <param name="args">The full command line, for the check's own options.</param>
    /// <returns>0 if the check ran.</returns>
    private static int RunScan(string scan, string[] args)
    {
        var user = ConfigLoader.Load();
        var config = user.Get();
        config.Validate();
        var lang = Lang.Load(Argument(args, "--lang") ?? config.Language);
        Log.Info("server " + config.ServerUrl + ", language " + lang.Code);

        var state = new ScanState();
        using var client = new JellyfinClient(config.ServerUrl, config.ApiKey);

        var watch = System.Diagnostics.Stopwatch.StartNew();
        System.Collections.Generic.IReadOnlyList<Row> rows;
        switch (scan)
        {
            case "log":
                var days = int.Parse(
                    Argument(args, "--days") ?? "7",
                    System.Globalization.CultureInfo.InvariantCulture);
                rows = Scans.ServerLogScan.Run(client, state, lang, days);
                break;

            // A diagnostic rather than a check: it lists what the config's own code found,
            // which is the only way to see whether the share discovery still works after a
            // disk is added or a NAS renamed. It is here because it needs no more than the
            // machinery a scan already has.
            case "paths":
                rows = user.GetPathMappings()
                    .Select(m => new Row { Series = m.LocalPath, Finding = m.JellyfinPath })
                    .ToList();
                state.Total = rows.Count;
                state.Done = rows.Count;
                break;

            default:
                Log.Err("unknown scan '" + scan + "'");
                return 1;
        }

        watch.Stop();
        Log.Info(string.Create(
            System.Globalization.CultureInfo.InvariantCulture,
            $"scan '{scan}' finished in {watch.Elapsed.TotalSeconds:F1} s, {rows.Count} row(s), state {state.Done}/{state.Total}"));

        var outPath = Argument(args, "--out");
        if (outPath is not null)
        {
            // UTF-8 without a BOM: the reader on the other side is PowerShell's
            // ConvertFrom-Json, and a BOM is exactly the kind of thing that makes a
            // comparison fail for a reason that has nothing to do with the rows.
            System.IO.File.WriteAllText(
                outPath,
                System.Text.Json.JsonSerializer.Serialize(rows, JsonOptions.Write),
                new System.Text.UTF8Encoding(false));
            Log.Info("wrote " + outPath);
        }

        return 0;
    }

    /// <summary>Reads the value after a <c>--name</c> switch.</summary>
    /// <param name="args">The command line.</param>
    /// <param name="name">The switch, including its dashes.</param>
    /// <returns>The value, or null if the switch is absent or last.</returns>
    private static string? Argument(string[] args, string name)
    {
        for (var i = 0; i < args.Length - 1; i++)
        {
            if (string.Equals(args[i], name, StringComparison.OrdinalIgnoreCase))
            {
                return args[i + 1];
            }
        }

        return null;
    }

    /// <summary>
    /// Says so when a source file is newer than this assembly.
    /// </summary>
    /// <remarks>
    /// <para>
    /// The launcher runs the exe directly rather than building first, and the reason is
    /// measured: an incremental <c>dotnet build</c> that finds nothing to do still costs
    /// 2.3-2.5 s, against 94 ms for starting the exe. Paying that on every launch to
    /// guard against a case that only arises while editing is the wrong trade.
    /// </para>
    /// <para>
    /// So the check moves here, where it is three file times and free, and it only
    /// <b>reports</b>: rebuilding from inside a running process would mean restarting
    /// it, and a tool that relaunches itself is worse than one that says "you forgot to
    /// build". A missing source directory is the normal case for a deployed copy and is
    /// not worth a word.
    /// </para>
    /// </remarks>
    private static void WarnIfSourcesAreNewer()
    {
        try
        {
            var exe = Environment.ProcessPath;
            if (string.IsNullOrEmpty(exe))
            {
                return;
            }

            var sources = AppContext.BaseDirectory;
            for (var i = 0; i < 4 && sources is not null; i++)
            {
                var candidate = System.IO.Path.Combine(sources, "JfLint.csproj");
                if (System.IO.File.Exists(candidate))
                {
                    break;
                }

                sources = System.IO.Directory.GetParent(sources)?.FullName;
            }

            if (sources is null || !System.IO.File.Exists(System.IO.Path.Combine(sources, "JfLint.csproj")))
            {
                return;
            }

            var built = System.IO.File.GetLastWriteTimeUtc(exe);

            // jf-lint-config.csx is deliberately NOT in here. It is not a source of this
            // project - it is compiled when the tool starts, so an edit is picked up on the
            // next run and there is nothing to be stale about.
            foreach (var file in System.IO.Directory.EnumerateFiles(sources, "*.cs", System.IO.SearchOption.AllDirectories))
            {
                // The SDK writes .cs files into obj\ on every build, so including them
                // would report "your sources are newer" after every single build.
                if (file.Contains("\\obj\\", StringComparison.Ordinal)
                    || file.Contains("\\bin\\", StringComparison.Ordinal))
                {
                    continue;
                }

                if (System.IO.File.GetLastWriteTimeUtc(file) > built)
                {
                    Log.Warn("source is newer than this build: " + System.IO.Path.GetFileName(file) + " - run build.cmd");
                    return;
                }
            }
        }
        catch (System.IO.IOException)
        {
            // Reporting staleness must never be the thing that stops the tool.
        }
        catch (UnauthorizedAccessException)
        {
        }
    }
}
