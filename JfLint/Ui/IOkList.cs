#nullable enable

using System.Collections.Generic;

namespace JfLint.Ui;

/// <summary>
/// What the window needs from a "checked &amp; OK" list, whatever its rows are.
/// </summary>
/// <remarks>
/// <para>
/// The window used to talk to <see cref="MismatchOkList"/> directly, and the tab table already
/// promised otherwise: "the next tab that wants a checked list is one line rather than a second
/// copy of all of it". It was not, because every method took a <c>MismatchRow</c> and the split
/// filtered with <c>OfType&lt;MismatchRow&gt;()</c>.
/// </para>
/// <para>
/// Rows travel as <c>object</c> through here on purpose. The window does not care what a row is
/// - it binds it to a grid and hands it back - and giving this a type parameter would push that
/// parameter through <c>OkPane</c>, <c>TabPage</c> and every method that touches either, to
/// express something neither of them uses.
/// </para>
/// <para>
/// The KEY is what differs between implementations and is why this is an interface rather than
/// one class with a selector: the mismatch list is filed by an item's own folder path, which is
/// right when every row is one folder. A series at mixed quality has nine of them and one
/// decision, so that list is filed by the series' grouping key instead.
/// </para>
/// </remarks>
public interface IOkList
{
    /// <summary>Gets where the decisions are kept.</summary>
    string Path { get; }

    /// <summary>Gets how many decisions are stored.</summary>
    int Count { get; }

    /// <summary>
    /// Splits a scan's rows into those still to look at and those already judged fine.
    /// </summary>
    /// <param name="rows">What the scan returned.</param>
    /// <param name="missingLabel">The word for a stored entry the scan no longer returns.</param>
    /// <returns>The two lists, and whether the file needs writing back.</returns>
    OkSplit Split(IEnumerable<object> rows, string missingLabel);

    /// <summary>Records a decision for each row.</summary>
    /// <param name="rows">The rows being marked.</param>
    /// <param name="reason">Why they are fine. May be empty.</param>
    /// <returns>How many were recorded.</returns>
    int Mark(IEnumerable<object> rows, string reason);

    /// <summary>Takes the decision back for each row.</summary>
    /// <param name="rows">The rows being unmarked.</param>
    /// <returns>How many were removed.</returns>
    int Unmark(IEnumerable<object> rows);

    /// <summary>Writes the list back.</summary>
    /// <returns>Null when it worked, otherwise what went wrong.</returns>
    string? Save();
}

/// <summary>What a split produced.</summary>
/// <param name="Pending">Rows still to look at.</param>
/// <param name="Ok">Rows judged fine, plus stored entries the scan did not return.</param>
/// <param name="Migrated">Whether a decision was re-keyed and the file needs writing.</param>
public sealed record OkSplit(
    IReadOnlyList<object> Pending, IReadOnlyList<object> Ok, bool Migrated);
