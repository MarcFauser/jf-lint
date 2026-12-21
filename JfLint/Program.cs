#nullable enable

using System;
using System.Linq;
using System.Threading;

namespace JfLint;

/// <summary>
/// The entry point.
/// </summary>
/// <remarks>
/// There used to be a second, public way in - the pwsh fallback compiled these sources with
/// <c>Add-Type</c> and called a <c>Run</c> that moved itself onto an STA thread first,
/// because PowerShell's apartment is not reliably STA and <c>new DataGrid()</c> throws in
/// its constructor off one. With that route gone there is one caller, and it is the runtime
/// honouring <c>[STAThread]</c>.
/// </remarks>
public static class Program
{
    /// <summary>The window's language once the config is read, for a message after that.</summary>
    private static string? _language;

    /// <summary>
    /// The exe entry point. WPF needs STA, hence the attribute.
    /// </summary>
    /// <param name="args">Command line arguments.</param>
    /// <returns>0 on success, 1 if something threw.</returns>
    [STAThread]
    public static int Main(string[] args)
    {
        try
        {
            UseUtf8OnTheConsole();
            CrashLog.Install();
            Log.Info(AppInfo.Title + " starting on an " + Thread.CurrentThread.GetApartmentState() + " thread");
            Log.Info("arguments: " + (args.Length == 0 ? "(none)" : string.Join(" ", args)));

            // Stop rather than carry on. What the check is about IS the assembly everything
            // after this line runs on, so continuing means running the wrong build - and the
            // first thing that notices is the config cache, which was compiled against the
            // version that is not here. That came out as a ReflectionTypeLoadException with
            // the useful sentence scrolled off above it, and read as "the tool won't start".
            if (SourcesAreNewer() is { } stale)
            {
                var outdated = "this build is out of date - " + stale + " is newer. Run build.cmd, then start again.";
                Log.Err(outdated);
                if (SomebodyIsLooking(args))
                {
                    Ui.FailureDialog.Show(outdated, Argument(args, "--lang"));
                }

                return 2;
            }

            // An untested crash handler is not a crash handler. This throws on the UI thread,
            // which is where a mouse-wheel handler runs and where the one crash this was
            // written for happened, so the report can be checked rather than hoped for.
            if (args.Contains("--crashtest", StringComparer.OrdinalIgnoreCase))
            {
                return CrashTest();
            }

            if (args.Contains("--selftest", StringComparer.OrdinalIgnoreCase))
            {
                return SelfTest();
            }

            var scan = Argument(args, "--scan");
            return scan is null ? ShowWindow(args) : RunScan(scan, args);
        }
        catch (Exception ex)
        {
            Log.Err(ex.GetType().Name + ": " + ex.Message);
            if (SomebodyIsLooking(args))
            {
                Ui.FailureDialog.Show(ex, _language ?? Argument(args, "--lang"));
            }

            return 1;
        }
    }

    /// <summary>
    /// Whether this start was meant to put a window on the screen.
    /// </summary>
    /// <param name="args">The command line.</param>
    /// <returns>False for everything a script runs.</returns>
    /// <remarks>
    /// Then a failure needs a window too: jf-lint.exe has no console to say it on. A script has
    /// nobody to press OK, so <c>--scan</c>, <c>--selftest</c> and <c>--screenshot</c> must end by
    /// themselves, whatever happens. <c>--crashtest</c> is not one of them - it exists to show
    /// what a crash looks like, and this is part of it.
    /// </remarks>
    private static bool SomebodyIsLooking(string[] args)
        => Argument(args, "--scan") is null
            && Argument(args, "--screenshot") is null
            && !args.Contains("--selftest", StringComparer.OrdinalIgnoreCase);

    /// <summary>
    /// Opens the window, which is the normal way in.
    /// </summary>
    /// <param name="args">The command line, for the language override.</param>
    /// <returns>0 when the window closed normally.</returns>
    /// <remarks>
    /// The <see cref="System.Windows.Application"/> is built here rather than declared in an
    /// App.xaml: an ApplicationDefinition generates its own entry point, and this assembly
    /// already has one that does the apartment and the argument handling.
    /// </remarks>
    private static int ShowWindow(string[] args)
    {
        var session = Session.Open(Argument(args, "--lang"));
        _language = session.Lang.Code;
        Log.Info("server " + session.Config.ServerUrl + ", language " + session.Lang.Code);

        var app = new System.Windows.Application { ShutdownMode = System.Windows.ShutdownMode.OnMainWindowClose };
        CrashLog.Install(app);
        var window = new Ui.MainWindow(session);

        // --skip-slow-tabs: open the window without the four checks that dominate a run.
        // The tabs are still there and still empty rather than missing, and an empty tab that
        // never ran is left OUT of the history rather than written as a zero.
        if (args.Contains("--skip-slow-tabs", StringComparer.OrdinalIgnoreCase))
        {
            window.SkipSlowScans = true;
            Log.Info("--skip-slow-tabs: " + string.Join(
                ", ",
                Ui.TabRegistry.All.Where(t => t.Slow).Select(t => t.ScanKey!).Distinct(StringComparer.OrdinalIgnoreCase))
                + " will not run");
        }

        app.MainWindow = window;

        var shots = Argument(args, "--screenshot");
        if (shots is not null)
        {
            // Far off the desktop rather than hidden: a window that was never shown has no
            // layout, and an element with no size renders as nothing at all.
            window.Left = -10000;
            window.Top = -10000;

            // ...and because of that, this window must not save itself. It would write
            // -10000,-10000 over the position the user arranged.
            window.MaySaveState = false;
            window.AllScansFinished += () => window.Dispatcher.InvokeAsync(
                () =>
                {
                    foreach (var key in Ui.MainWindow.TabKeys)
                    {
                        window.SelectTab(key);
                        var file = shots + "-" + key + ".png";
                        Ui.Screenshot.Save(window, file);
                        Log.Info("wrote " + file);
                    }

                    // The removal confirmation too. It is the only thing between a click and
                    // entries leaving the database, so it has to be looked at - and looking
                    // must not cost a deletion. Built, rendered, closed; never confirmed.
                    if (window.PreviewRemovalDialog(shots + "-RemoveDialog.png"))
                    {
                        Log.Info("wrote " + shots + "-RemoveDialog.png");
                    }

                    app.Shutdown();
                },
                System.Windows.Threading.DispatcherPriority.Background);
        }

        window.Show();
        return app.Run();
    }

    /// <summary>
    /// Runs one ported check from the command line and optionally writes its rows out.
    /// </summary>
    /// <remarks>
    /// This exists for scripts, not for the window: the rows go to a file so a check or a probe
    /// can read them without loading the assembly. It was built for the comparisons that held
    /// every ported check against the PowerShell tool's rows from the same server - the only
    /// thing that said a check was ported - until that tool was removed on 2026-09-23.
    /// </remarks>
    /// <param name="scan">Which check to run.</param>
    /// <param name="args">The full command line, for the check's own options.</param>
    /// <returns>0 if the check ran.</returns>
    private static int RunScan(string scan, string[] args)
    {
        using var session = Session.Open(Argument(args, "--lang"));
        Log.Info("server " + session.Config.ServerUrl + ", language " + session.Lang.Code);

        var state = new ScanState();
        System.Collections.Generic.IReadOnlyList<IScanRow> rows;

        if (string.Equals(scan, "paths", StringComparison.OrdinalIgnoreCase))
        {
            // The one thing here that is NOT a registered check: it lists what the config's
            // own code found, which is how one sees whether the share discovery still works
            // after a disk is added or a NAS renamed. It fills no tab, so it does not belong
            // in the table that the window's tabs are matched against.
            rows = session.User.GetPathMappings()
                .Select(m => new Row { Series = m.LocalPath, Finding = m.JellyfinPath })
                .ToList();
            state.Total = rows.Count;
            state.Done = rows.Count;
            Log.Info("the config's own code found " + rows.Count + " path mapping(s)");
        }
        else
        {
            var options = new ScanOptions
            {
                LogDays = int.Parse(
                    Argument(args, "--days") ?? "7",
                    System.Globalization.CultureInfo.InvariantCulture),
                FirstStage = int.Parse(
                    Argument(args, "--stage") ?? "1",
                    System.Globalization.CultureInfo.InvariantCulture),

                // A run from the console is somebody asking, like the tab's button: the
                // audio-language check may take the slow route here, and --stage 3 forces it.
                AudioLanguage = Argument(args, "--audio-language") ?? session.Config.AudioLanguage,
                ViaButton = true
            };
            rows = session.Run(scan, state, options);
        }

        // The diagnosis instead of the rows. It reads the disk and asks the server per row, so
        // it is capped: the point is to be able to LOOK at the text, and twenty blocks say
        // everything two thousand would.
        if (args.Contains("--diag", StringComparer.OrdinalIgnoreCase))
        {
            var context = new Ui.DiagnosisContext(
                session.Client,
                session.Config.ServerUrl,
                session.Client.GetJson<ServerIdentity>("/System/Info").Id ?? string.Empty,
                new PathMap(session.User.GetPathMappings()).ToWindows);

            var wanted = int.Parse(
                Argument(args, "--diag-rows") ?? "20", System.Globalization.CultureInfo.InvariantCulture);
            var picked = rows.Where(r => !r.IsPlaceholder).Take(wanted).ToList();

            // Every tab the scan fills: from the console there is no selected tab to name.
            var result = Ui.Diagnosis.Build(picked, context, Ui.Diagnosis.TabLine(Ui.TabRegistry.For(scan), session.Lang));
            Console.WriteLine(result is null ? "(no diagnosis for any of those rows)" : result.Text);
            Log.Info("diagnosed " + (result?.Count ?? 0) + " of " + picked.Count + " row(s)");
            return 0;
        }

        var outPath = Argument(args, "--out");
        if (outPath is not null)
        {
            // UTF-8 without a BOM: the reader on the other side is PowerShell's
            // ConvertFrom-Json, and a BOM is exactly the kind of thing that makes a
            // comparison fail for a reason that has nothing to do with the rows.
            // Every ROW is passed as object, not just the list. System.Text.Json writes the
            // DECLARED type, and declaring the list as object only settles the list: its
            // elements are still declared IScanRow, so each row came out as the three
            // properties the interface has - no finding, no path, no id - which reads as a
            // scan that found nothing worth saying. It bit the three newest tabs, whose
            // checks read rows in-process and so never looked at this file. Casting each
            // element makes the runtime type decide, whatever list a scan hands back.
            System.IO.File.WriteAllText(
                outPath,
                System.Text.Json.JsonSerializer.Serialize(
                    rows.Select(r => (object)r).ToList(), JsonOptions.Write),
                new System.Text.UTF8Encoding(false));
            Log.Info("wrote " + outPath);
        }

        return 0;
    }

    /// <summary>
    /// Makes the console able to print what the library is actually called.
    /// </summary>
    /// <remarks>
    /// <para>
    /// .NET on Windows writes the console in the machine's code page, and a character that
    /// code page has no room for is silently replaced with a question mark - by the encoder,
    /// before anything reaches the terminal. Measured: a Telugu original title came out as
    /// <c>???????</c> with **not one byte above 0x7F** in the redirected stream, in a terminal
    /// that renders it perfectly when PowerShell prints the same string.
    /// </para>
    /// <para>
    /// It is not a display quirk, it is data leaving the program wrong, and this library is
    /// full of titles no Windows code page covers. The written outputs were never affected -
    /// the row JSON asks for UTF-8 explicitly - which is exactly why no comparison ever
    /// caught it.
    /// </para>
    /// <para>
    /// Without a console attached the setter throws, and that is the one case caught here: a
    /// windowed start has nothing to configure and nothing to fail about.
    /// </para>
    /// </remarks>
    private static void UseUtf8OnTheConsole()
    {
        try
        {
            Console.OutputEncoding = new System.Text.UTF8Encoding(false);
        }
        catch (System.IO.IOException)
        {
        }
    }

    /// <summary>
    /// Throws on the dispatcher, on purpose, so the crash report can be verified.
    /// </summary>
    /// <returns>Never returns normally.</returns>
    /// <remarks>
    /// On the UI thread rather than on this one, because that is where the crash it was
    /// written for happened - a Ctrl+MouseWheel handler - and because the two handlers catch
    /// different threads. Testing the easy one would prove the wrong half.
    /// </remarks>
    private static int CrashTest()
    {
        Log.Warn("--crashtest: throwing on the dispatcher on purpose");
        var app = new System.Windows.Application { ShutdownMode = System.Windows.ShutdownMode.OnExplicitShutdown };
        CrashLog.Install(app);

        // A timer tick, NOT Dispatcher.InvokeAsync. InvokeAsync captures the exception into
        // the DispatcherOperation it returns, exactly as a Task does, so it never becomes
        // unhandled and DispatcherUnhandledException never fires - the first version of this
        // test sat there for five minutes proving nothing. A timer tick is a plain dispatcher
        // callback with nobody holding the result, which is what a mouse-wheel handler is.
        var timer = new System.Windows.Threading.DispatcherTimer
        {
            Interval = TimeSpan.FromMilliseconds(50)
        };
        timer.Tick += (_, _) =>
        {
            timer.Stop();
            throw new InvalidOperationException(
                "deliberate crash from --crashtest, to prove " + CrashLog.FileName + " gets written");
        };
        timer.Start();
        return app.Run();
    }

    /// <summary>
    /// Writes one run into a throwaway history database beside the tool and reads it back.
    /// </summary>
    /// <returns>0 when the run came back as written; anything wrong throws.</returns>
    /// <remarks>
    /// <para>
    /// For the release workflow, which starts every zip before publishing it. Everything else a
    /// start needs is reached by <c>--scan</c> with a server that does not exist - the config is
    /// compiled, the folder found, the runtime chosen - but the history is only written by the
    /// window after a scan, so SQLite and its native e_sqlite3.dll would go out untested. This
    /// runs exactly that code, <see cref="HistoryStore.Record"/>, on a file of its own.
    /// </para>
    /// <para>
    /// Beside the real history on purpose: that folder is where the tool has to be able to write
    /// it. No config, no server, no window.
    /// </para>
    /// </remarks>
    private static int SelfTest()
    {
        var path = System.IO.Path.Combine(Paths.Root, "jf-lint-selftest-" + Guid.NewGuid().ToString("N") + ".db");
        try
        {
            var runId = new HistoryStore(path).Record(
                "http://selftest.invalid", null, "selftest", DateTime.UtcNow, true, [new TabCount("selftest", null, null, 42)]);

            using var db = new Microsoft.Data.Sqlite.SqliteConnection("Data Source=" + path);
            db.Open();
            using var cmd = db.CreateCommand();
            cmd.CommandText = "SELECT sqlite_version(), (SELECT count FROM findings WHERE run_id = $run AND tab = 'selftest')";
            cmd.Parameters.AddWithValue("$run", runId);
            using var reader = cmd.ExecuteReader();
            if (!reader.Read() || reader.IsDBNull(1) || reader.GetInt64(1) != 42)
            {
                throw new InvalidOperationException("selftest: the history database did not return the run it was given");
            }

            Log.Info("selftest: history database OK - SQLite " + reader.GetString(0) + ", run " + runId + " written and read back");
            return 0;
        }
        catch (Exception ex) when (ex is not InvalidOperationException)
        {
            // Rethrown with the root cause in the message. Without e_sqlite3.dll the first thing
            // to fail is SqliteConnection's type initialiser, and its own message says only that
            // - the DllNotFoundException naming the file is two levels further in.
            var root = ex.GetBaseException();
            throw new InvalidOperationException(
                "selftest: the history database failed - " + root.GetType().Name + ": " + root.Message, ex);
        }
        finally
        {
            // Only when the file exists: then SQLite worked, and its pool, which keeps the file
            // open where Windows will not delete it, can be cleared. Without the native library
            // the pool cannot even be touched - it would throw again and bury the cause above.
            if (System.IO.File.Exists(path))
            {
                Microsoft.Data.Sqlite.SqliteConnection.ClearAllPools();
                System.IO.File.Delete(path);
            }
        }
    }

    private sealed class ServerIdentity
    {
        public string? Id { get; set; }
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
    /// The first source file that is newer than this assembly, or null.
    /// </summary>
    /// <returns>Its file name, or null when the build is current or cannot be judged.</returns>
    /// <remarks>
    /// <para>
    /// The launcher runs the exe directly rather than building first, and the reason is
    /// measured: an incremental <c>dotnet build</c> that finds nothing to do still costs
    /// ~1.7 s, against ~0.3 s for starting the exe. Paying that on every launch to guard
    /// against a case that only arises while editing is the wrong trade.
    /// </para>
    /// <para>
    /// So the check lives here, where it is a few file times and free. It does not rebuild:
    /// rebuilding from inside a running process would mean restarting it, and a tool that
    /// relaunches itself is worse than one that says "you forgot to build". A missing source
    /// directory is the normal case for a deployed copy and is not worth a word.
    /// </para>
    /// <para>
    /// It used to WARN and carry on, which was the wrong half of the choice. The rule is
    /// which OBJECT is being judged: where the answer is the assembly the checker itself is
    /// about to run on, it has to stop, because everything after it is a verdict about the
    /// wrong build. Warning is right where only one section of a run is affected and the
    /// rest still measures something true.
    /// </para>
    /// </remarks>
    private static string? SourcesAreNewer()
    {
        try
        {
            var exe = Environment.ProcessPath;
            if (string.IsNullOrEmpty(exe))
            {
                return null;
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
                return null;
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
                    return System.IO.Path.GetFileName(file);
                }
            }
        }
        catch (System.IO.IOException)
        {
            // Not being ABLE to judge is not the same as being stale: an unreadable source
            // directory must not stop a tool that would otherwise run.
        }
        catch (UnauthorizedAccessException)
        {
        }

        return null;
    }
}
