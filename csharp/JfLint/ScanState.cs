#nullable enable

using System.Threading;

namespace JfLint;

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

    /// <summary>Counts one unit of work as finished.</summary>
    /// <returns>The new value.</returns>
    public int Advance() => Interlocked.Increment(ref _done);
}
