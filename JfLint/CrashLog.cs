#nullable enable

using System;
using System.Globalization;
using System.IO;
using System.Text;

namespace JfLint;

/// <summary>
/// Leaves something behind when the tool dies.
/// </summary>
/// <remarks>
/// <para>
/// Written because it once did not. A window closed during a Ctrl+MouseWheel zoom and there
/// was nothing to look at afterwards: no .NET Runtime event, no Application Error event, and
/// the tool's own log lives in memory and in a tab that goes with it. All Windows had to say
/// was a RADAR_PRE_LEAK_64 record - a memory notice, not a fault - so the cause could not be
/// established at all.
/// </para>
/// <para>
/// A crash nobody can see is a crash nobody can fix. This costs one file and turns the next
/// occurrence into evidence: the exception, its stack, and the log lines leading up to it.
/// </para>
/// <para>
/// It does NOT swallow anything. Both handlers report and then let the process take its
/// course - a tool that carries on after an unhandled exception is a tool whose next answer
/// cannot be trusted.
/// </para>
/// </remarks>
public static class CrashLog
{
    /// <summary>The file, next to the tool.</summary>
    public const string FileName = "jf-lint-crash.log";

    private static readonly object Gate = new();
    private static bool _installed;

    /// <summary>Gets a value indicating whether the window went down on an unhandled exception.</summary>
    /// <remarks>
    /// The same exception then travels out of the dispatcher into <see cref="Program.Main"/>,
    /// where it looks like one that stopped the start.
    /// </remarks>
    public static bool Crashed { get; private set; }

    /// <summary>Gets a value indicating whether a report about it reached the file.</summary>
    public static bool Written { get; private set; }

    /// <summary>
    /// Registers the handlers. Safe to call more than once.
    /// </summary>
    /// <remarks>
    /// Two of them, because they catch different things: the dispatcher one sees exceptions
    /// thrown on the UI thread - which is where a mouse-wheel handler runs - and the AppDomain
    /// one sees everything else, including background tasks. Neither alone is enough.
    /// </remarks>
    public static void Install()
    {
        lock (Gate)
        {
            if (_installed)
            {
                return;
            }

            _installed = true;
        }

        AppDomain.CurrentDomain.UnhandledException += (_, e) =>
            Write("AppDomain.UnhandledException", e.ExceptionObject as Exception);

        AppDomain.CurrentDomain.ProcessExit += (_, _) => Log.Info("process exiting normally");
    }

    /// <summary>
    /// Hooks the WPF dispatcher, once an <see cref="System.Windows.Application"/> exists.
    /// </summary>
    /// <param name="app">The application.</param>
    public static void Install(System.Windows.Application app)
    {
        Install();
        app.DispatcherUnhandledException += (_, e) =>
        {
            Crashed = true;
            Write("DispatcherUnhandledException", e.Exception);

            // Deliberately NOT setting e.Handled. Carrying on after an unhandled exception
            // means the next row the user reads may be wrong and nothing says so.
        };
    }

    /// <summary>
    /// Appends one report.
    /// </summary>
    /// <param name="source">Which handler caught it.</param>
    /// <param name="ex">The exception, if there was one.</param>
    private static void Write(string source, Exception? ex)
    {
        try
        {
            var text = new StringBuilder();
            text.AppendLine(new string('=', 78));
            text.AppendLine(
                DateTimeOffset.Now.ToString("yyyy-MM-dd'T'HH:mm:sszzz", CultureInfo.InvariantCulture)
                + "  " + AppInfo.Title + "  " + source);

            // The memory at the moment of death. The one crash this was written for had a
            // memory notice beside it and no exception, so the number is worth having even
            // when there is a stack to read.
            using (var self = System.Diagnostics.Process.GetCurrentProcess())
            {
                text.AppendLine(string.Create(
                    CultureInfo.InvariantCulture,
                    $"managed {GC.GetTotalMemory(false) / (1024 * 1024)} MB, working set {self.WorkingSet64 / (1024 * 1024)} MB"));
            }

            text.AppendLine(ex?.ToString() ?? "(no exception object)");

            // The log lines leading up to it. What the tool was doing usually says more than
            // the stack does - which scan had finished, which route it fell back to.
            text.AppendLine("--- the last log lines ---");
            var lines = Log.Snapshot();
            for (var i = Math.Max(0, lines.Count - 40); i < lines.Count; i++)
            {
                text.AppendLine("  " + lines[i].When + "  " + lines[i].Level + "  " + lines[i].Text);
            }

            File.AppendAllText(Path.Combine(Paths.Root, FileName), text.ToString(), new UTF8Encoding(false));
            Written = true;
        }
        catch (IOException)
        {
            // Reporting a crash must not be the thing that crashes.
        }
        catch (UnauthorizedAccessException)
        {
        }
    }
}
