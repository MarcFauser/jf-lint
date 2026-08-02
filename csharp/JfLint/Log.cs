#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;

namespace JfLint;

/// <summary>
/// One written line, kept so the window can show what the console already got.
/// </summary>
/// <param name="WhenUtc">When it was written.</param>
/// <param name="Level">How bad it is.</param>
/// <param name="Text">The message, always English.</param>
public sealed record LogEntry(DateTime WhenUtc, LogLevel Level, string Text);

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
/// </remarks>
public static class Log
{
    private static readonly object Gate = new();
    private static readonly List<LogEntry> Entries = new();
    private static StreamWriter? _file;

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

    /// <summary>
    /// Gets or sets a value indicating whether machine-readable JSON lines are written
    /// instead of the human format. Off by default; a caller that pipes the output
    /// somewhere turns it on.
    /// </summary>
    public static bool AsJson { get; set; }

    /// <summary>
    /// Also append every line to a file. The console stays authoritative; this is for the
    /// runs nobody is watching.
    /// </summary>
    /// <param name="path">Where to append.</param>
    public static void ToFile(string path)
    {
        lock (Gate)
        {
            _file?.Dispose();
            _file = new StreamWriter(path, append: true, Encoding.UTF8) { AutoFlush = true };
        }
    }

    /// <summary>Writes an informational line.</summary>
    /// <param name="text">The message.</param>
    public static void Info(string text) => Write(LogLevel.Info, text);

    /// <summary>Writes a warning: the result is correct, the route was not the good one.</summary>
    /// <param name="text">The message.</param>
    public static void Warn(string text) => Write(LogLevel.Warn, text);

    /// <summary>Writes an error: something asked for did not happen.</summary>
    /// <param name="text">The message.</param>
    public static void Err(string text) => Write(LogLevel.Err, text);

    private static void Write(LogLevel level, string text)
    {
        var tag = level switch
        {
            LogLevel.Warn => "warn",
            LogLevel.Err => "err ",
            _ => "info"
        };

        var line = AsJson
            ? string.Create(
                CultureInfo.InvariantCulture,
                $$"""{"ts":"{{DateTime.UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", CultureInfo.InvariantCulture)}}","level":"{{tag.Trim()}}","msg":{{Quote(text)}}}""")
            : "[jf-lint " + tag + "] " + text;

        LogEntry entry;
        lock (Gate)
        {
            entry = new LogEntry(DateTime.UtcNow, level, text);
            Entries.Add(entry);
            if (level == LogLevel.Warn) { WarnCount++; }
            else if (level == LogLevel.Err) { ErrCount++; }

            _file?.WriteLine(line);

            // No console when started hidden or redirected somewhere without one - the
            // text still matters more than the ink, and the colour must be put back even
            // if writing throws.
            var previous = TryGetColour();
            try
            {
                if (previous is not null && !AsJson)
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
    /// The tab header, as "Tool log (412/3/1)" - lines, warnings, errors.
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

    // Small and local rather than dragging in a serializer for one field.
    private static string Quote(string text)
    {
        var sb = new StringBuilder(text.Length + 2).Append('"');
        foreach (var c in text)
        {
            switch (c)
            {
                case '"': sb.Append("\\\""); break;
                case '\\': sb.Append("\\\\"); break;
                case '\n': sb.Append("\\n"); break;
                case '\r': sb.Append("\\r"); break;
                case '\t': sb.Append("\\t"); break;
                default:
                    if (c < ' ') { sb.Append("\\u").Append(((int)c).ToString("x4", CultureInfo.InvariantCulture)); }
                    else { sb.Append(c); }

                    break;
            }
        }

        return sb.Append('"').ToString();
    }
}
