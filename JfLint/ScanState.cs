#nullable enable

using System.Collections.Generic;
using System.Threading;

namespace JfLint;

/// <summary>
/// A note that one part of a scan had to take a slower route than intended.
/// </summary>
/// <param name="Kind">Which question fell back.</param>
/// <param name="Stage">Which stage answered in the end: 2 the plugin's slow route, 3 no plugin.</param>
/// <param name="Reason">What the faster route said, for the log and the warning banner.</param>
/// <remarks>
/// Reported rather than swallowed on purpose. A run that quietly took the slow route looks
/// merely sluggish, when what it actually means is that the plugin is missing or broken -
/// and stage 3 answers a slightly different question, so the rows are not identical either.
/// </remarks>
public sealed record ScanFallback(string Kind, int Stage, string? Reason);

/// <summary>
/// Why a scan deliberately measured nothing this time.
/// </summary>
/// <param name="English">The reason in English, for the log.</param>
/// <param name="Shown">The same in the window's language, shown in place of the grid.</param>
/// <remarks>
/// Not an empty result, and that is the reason it exists. A tab bound with no rows reads as
/// "measured, nothing found" - in its header, in the window title and in the history - and a
/// check that could not ask its question has found nothing only in the sense that it did not
/// look.
/// </remarks>
public sealed record ScanNotMeasured(string English, string Shown);

/// <summary>
/// How far a scan has got, readable from another thread while it runs.
/// </summary>
/// <remarks>
/// The PowerShell version used a <c>[hashtable]::Synchronized</c> for this. Here the three
/// fields are independent, so a lock would only serialise readers against each other:
/// <see cref="Interlocked"/> for the counters and a volatile reference for the phase give
/// the same guarantee without one. Nothing reads two of them as a consistent pair - the
/// progress bar tolerates seeing a new phase with the old count for a moment.
/// </remarks>
public sealed class ScanState
{
    private int _done;
    private int _total = -1;
    private volatile string _phase = string.Empty;

    /// <summary>Gets or sets how many units of work are finished.</summary>
    public int Done
    {
        get => Volatile.Read(ref _done);
        set => Volatile.Write(ref _done, value);
    }

    /// <summary>
    /// Gets or sets how many units there are in total, or -1 while that is not yet known.
    /// </summary>
    public int Total
    {
        get => Volatile.Read(ref _total);
        set => Volatile.Write(ref _total, value);
    }

    /// <summary>Gets or sets what the scan is doing right now, for the status line.</summary>
    public string Phase
    {
        get => _phase;
        set => _phase = value;
    }

    /// <summary>
    /// Gets or sets the routes that had to be given up on, empty when everything went the
    /// fast way.
    /// </summary>
    public IReadOnlyList<ScanFallback> Fallbacks { get; set; } = [];

    /// <summary>
    /// Gets or sets why the scan measured nothing on purpose, or null when it ran.
    /// </summary>
    /// <remarks>
    /// Set by the audio-language check when no language is chosen, or when only HTTP could
    /// answer and the run did not come from its button. The window then leaves the tab unrun
    /// and shows the reason, rather than binding an empty list.
    /// </remarks>
    public ScanNotMeasured? NotMeasured { get; set; }

    /// <summary>Counts one unit of work as finished.</summary>
    /// <returns>The new value.</returns>
    public int Advance() => Interlocked.Increment(ref _done);
}
