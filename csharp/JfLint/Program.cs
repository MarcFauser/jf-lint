#nullable enable

using System;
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

            // TODO: config, scans, window. Ported check by check, each one measured
            // against the existing tmp\check-*.ps1 harness before the next.
            Log.Warn("nothing ported yet - this is the scaffold");
            Log.Info("tab header would read: " + Log.Header("Tool log") + ", coloured for " + Log.Worst());
            return 0;
        }
        catch (Exception ex)
        {
            Log.Err(ex.GetType().Name + ": " + ex.Message);
            return 1;
        }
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
            var exe = System.Reflection.Assembly.GetExecutingAssembly().Location;
            if (string.IsNullOrEmpty(exe))
            {
                return;   // compiled in memory by Add-Type - there is nothing to be stale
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
