#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;

namespace JfLint;

/// <summary>
/// One written line, kept so the window can show what the console already got.
/// </summary>
/// <param name="WhenUtc">When it was written.</param>
/// <param name="Level">How bad it is.</param>
/// <param name="Text">The message, always English - exactly what the console got.</param>
/// <param name="Shown">
/// The same message for the window when it adds names in the window's language, else null.
/// </param>
public sealed record LogEntry(DateTime WhenUtc, LogLevel Level, string Text, string? Shown = null)
{
    /// <summary>
    /// Gets what the app-log tab shows: <see cref="Shown"/> where there is one, else the
    /// English text.
    /// </summary>
    public string Message => Shown ?? Text;

    /// <summary>
    /// Gets the time of day for the window, in local time.
    /// </summary>
    /// <remarks>
    /// Stored as UTC and shown as local: the stored value has to be comparable and the shown
    /// one has to match the clock on the wall. Invariant format, so a pasted line reads the
    /// same for everyone.
    /// </remarks>
    public string When => WhenUtc.ToLocalTime().ToString("HH:mm:ss", CultureInfo.InvariantCulture);
}

/// <summary>
/// The level a line is written at.
/// </summary>
public enum LogLevel
{
    /// <summary>What the tool did, and what it found.</summary>
    Info,

    /// <summary>The answer is right, the way there was not.</summary>
    Warn,

    /// <summary>Something the user asked for did not happen.</summary>
    Err
}

/// <summary>
/// The console log, and optionally a file beside it.
/// </summary>
/// <remarks>
/// <para>
/// Hand-rolled rather than Serilog or Microsoft.Extensions.Logging, and not because those
/// are bad: <c>Add-Type</c> cannot restore NuGet packages, so a dependency here would
/// break the one route that exists for machines without an SDK. The whole requirement is
/// three levels and a console, which is about thirty lines.
/// </para>
/// <para>
/// The tag is padded to a fixed width so <c>[jf-lint warn]</c> and <c>[jf-lint err ]</c>
/// line up under <c>[jf-lint info]</c> and a search for "jf-lint warn" finds all of them
/// and nothing else. Always English, whatever the window is showing: a pasted log has to
/// read the same for everyone.
/// </para>
/// <para>
/// The window may show a line with more on it: names in its own language next to the
/// English ones, so a reader can find the tab a line talks about (<see cref="LogEntry.Shown"/>).
/// Added, never instead - the English name stays, and the console and the crash log keep
/// the English text alone.
/// </para>
/// </remarks>
public static class Log
{
    private static readonly object Gate = new();
    private static readonly List<LogEntry> Entries = new();

    /// <summary>
    /// Raised after a line has been written, so a window can show it.
    /// </summary>
    /// <remarks>
    /// A plain event and a plain <see cref="List{T}"/> rather than an
    /// <c>ObservableCollection</c>: scans run on background threads, and an
    /// ObservableCollection raising CollectionChanged off the UI thread throws. Marshalling
    /// is the window's job because only the window knows its dispatcher - this class has to
    /// work before there is one, and in the console-only case there never is.
    /// </remarks>
    public static event Action<LogEntry>? Written;

    /// <summary>Gets how many lines have been written in total.</summary>
    public static int Count { get { lock (Gate) { return Entries.Count; } } }

    /// <summary>Gets how many warnings have been written.</summary>
    public static int WarnCount { get; private set; }

    /// <summary>Gets how many errors have been written.</summary>
    public static int ErrCount { get; private set; }

    /// <summary>
    /// Gets a snapshot of everything written so far, for a grid to bind to on open.
    /// </summary>
    /// <returns>A copy, so the caller cannot be tripped by a scan writing while it reads.</returns>
    public static IReadOnlyList<LogEntry> Snapshot()
    {
        lock (Gate)
        {
            return Entries.ToArray();
        }
    }

    /// <summary>Writes an informational line.</summary>
    /// <param name="text">The message, in English, for the console and the window.</param>
    /// <param name="shown">
    /// What the window shows instead, when it adds something in the window's language; null
    /// when it would say the same.
    /// </param>
    public static void Info(string text, string? shown = null) => Write(LogLevel.Info, text, shown);

    /// <summary>Writes a warning: the result is correct, the route was not the good one.</summary>
    /// <param name="text">The message.</param>
    public static void Warn(string text) => Write(LogLevel.Warn, text);

    /// <summary>Writes an error: something asked for did not happen.</summary>
    /// <param name="text">The message.</param>
    public static void Err(string text) => Write(LogLevel.Err, text);

    private static void Write(LogLevel level, string text, string? shown = null)
    {
        var tag = level switch
        {
            LogLevel.Warn => "warn",
            LogLevel.Err => "err ",
            _ => "info"
        };

        var line = "[jf-lint " + tag + "] " + text;

        LogEntry entry;
        lock (Gate)
        {
            entry = new LogEntry(DateTime.UtcNow, level, text, shown);
            Entries.Add(entry);
            if (level == LogLevel.Warn) { WarnCount++; }
            else if (level == LogLevel.Err) { ErrCount++; }

            // No console when started hidden or redirected somewhere without one - the
            // text still matters more than the ink, and the colour must be put back even
            // if writing throws.
            var previous = TryGetColour();
            try
            {
                if (previous is not null)
                {
                    Console.ForegroundColor = level switch
                    {
                        LogLevel.Warn => ConsoleColor.Yellow,
                        LogLevel.Err => ConsoleColor.Red,
                        _ => previous.Value
                    };
                }

                Console.WriteLine(line);
            }
            catch (IOException)
            {
                // No console attached. The file copy, if any, already has the line.
            }
            finally
            {
                if (previous is not null)
                {
                    try { Console.ForegroundColor = previous.Value; }
                    catch (IOException) { /* same reason as above */ }
                }
            }
        }

        // Outside the lock: a subscriber marshalling onto the UI thread would otherwise
        // hold this one while the dispatcher waits, and a scan writing a line at the same
        // moment would deadlock against it.
        Written?.Invoke(entry);
    }

    /// <summary>
    /// The tab header, as "App log (412/3/1)" - lines, warnings, errors.
    /// </summary>
    /// <param name="label">The translated word for the tab.</param>
    /// <returns>The header text.</returns>
    /// <remarks>
    /// All three numbers are always shown, zeros included: the position then always means
    /// the same thing, where "(412/3)" would leave the reader guessing whether the 3 is
    /// warnings or errors.
    /// </remarks>
    public static string Header(string label)
    {
        lock (Gate)
        {
            return string.Create(
                CultureInfo.InvariantCulture,
                $"{label} ({Entries.Count}/{WarnCount}/{ErrCount})");
        }
    }

    /// <summary>
    /// Gets the worst level written so far, which is what the tab header is coloured by.
    /// </summary>
    /// <returns>Err if anything failed, else Warn if anything was degraded, else Info.</returns>
    /// <remarks>
    /// Red beats orange: once something did not happen, that is the message, however many
    /// warnings stand next to it.
    /// </remarks>
    public static LogLevel Worst()
    {
        if (ErrCount > 0) { return LogLevel.Err; }
        return WarnCount > 0 ? LogLevel.Warn : LogLevel.Info;
    }

    private static ConsoleColor? TryGetColour()
    {
        try { return Console.ForegroundColor; }
        catch (IOException) { return null; }
    }
}
