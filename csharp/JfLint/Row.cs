#nullable enable

namespace JfLint;

/// <summary>
/// One finding, in the shape every findings tab binds to.
/// </summary>
/// <remarks>
/// <para>
/// The field set is not new - it is the row the PowerShell scans have always produced, and
/// <c>..\tmp\check-scans.ps1</c> asserts exactly these names. Keeping them identical is what
/// lets the existing harness judge a ported check without being rewritten for it.
/// </para>
/// <para>
/// The one thing worth knowing: a row is either a real finding or a placeholder. A group
/// with nothing in it still has to appear - "Errors (0)" is an answer, an absent header is
/// a question - so the scan emits a placeholder row for it, and everything that counts
/// findings has to skip those.
/// </para>
/// </remarks>
public sealed class Row
{
    /// <summary>
    /// Gets or sets which tab this row belongs to, when its scan fills more than one.
    /// Empty means the scan's only tab.
    /// </summary>
    public string TabKey { get; set; } = string.Empty;

    /// <summary>Gets or sets the group header this row sits under.</summary>
    public string Group { get; set; } = string.Empty;

    /// <summary>Gets or sets the left column - the series, or whatever names the row.</summary>
    public string Series { get; set; } = string.Empty;

    /// <summary>Gets or sets the finding itself, in the window's language.</summary>
    public string Finding { get; set; } = string.Empty;

    /// <summary>Gets or sets the sort key within the group. Not shown.</summary>
    public string SortKey { get; set; } = string.Empty;

    /// <summary>Gets or sets a path this row points at, or empty. Double-click opens it.</summary>
    public string JellyfinFolder { get; set; } = string.Empty;

    /// <summary>Gets or sets the primary sort rank, which also orders the groups.</summary>
    public int Sort1 { get; set; }

    /// <summary>
    /// Gets or sets a value indicating whether this row only holds an empty group open.
    /// </summary>
    public bool IsPlaceholder { get; set; }

    /// <summary>
    /// Gets or sets a value indicating whether this row gets the shaded background.
    /// </summary>
    /// <remarks>
    /// It alternates per GROUP, not per row: the copies of one episode then share a
    /// background and what belongs together is visible without reading the numbers. Zebra
    /// striping per row would say the opposite of what is true.
    /// </remarks>
    public bool Shade { get; set; }
}
