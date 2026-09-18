#nullable enable

using System.Collections.Generic;

namespace JfLint.Ui;

/// <summary>
/// What an entry in a row's context menu is.
/// </summary>
/// <param name="Key">Its name, for wiring it up and enabling it.</param>
/// <param name="LabelKey">Its caption, as a language key.</param>
/// <param name="GestureKey">The shortcut shown on the right, as a language key, or null.</param>
/// <param name="FindingsOnly">
/// Whether the entry needs a findings row to act on. The two log tabs get the menu as well,
/// and an entry that can never do anything there is worse than a missing one - it teaches the
/// reader to ignore a greyed line that means something on every other tab.
/// </param>
public sealed record RowMenuEntry(
    string Key, string LabelKey, string? GestureKey, bool FindingsOnly = false);

/// <summary>
/// The right-click menu every findings grid gets, as a table.
/// </summary>
/// <remarks>
/// <para>
/// A null entry is a separator, the same convention <see cref="Toolbar"/> uses, and for the
/// same reason: the PowerShell version wrote this menu out once per grid in its XAML, twelve
/// times, and kept four hand-written lists of grids beside it. A seventh tab added to one of
/// them silently had no ellipsis, no scaled context menu and no saved column widths, and
/// nothing threw.
/// </para>
/// <para>
/// So the menu is built from here for EVERY findings tab, including the three the PowerShell
/// version never gave one - missing episodes, orphaned extras, unassigned folders. Which
/// diagnosis a row gets is decided by its type in <see cref="Diagnosis"/>, not by which tab
/// it happens to sit on, so those three cost nothing and cannot be forgotten.
/// </para>
/// </remarks>
public static class RowMenu
{
    /// <summary>Gets the entries, top to bottom.</summary>
    /// <remarks>
    /// <para>
    /// The removal entry names the same language key as the toolbar button rather than the
    /// PowerShell tool's shorter "Remove from Jellyfin…". That label carries the guarantee -
    /// files are kept - and the guarantee holds because this build has no fallback to
    /// Jellyfin's own delete route. One string for both places, so the promise cannot drift
    /// between them.
    /// </para>
    /// <para>
    /// <b>Copying the rows is first and is the only entry the log tabs get.</b> It runs
    /// <see cref="System.Windows.Input.ApplicationCommands.Copy"/> against the grid rather
    /// than formatting anything itself, so it IS Ctrl+C and cannot drift away from it. That
    /// key already worked in every grid, the app log included - what was missing was any way
    /// to find it: the app log had no menu at all, and the server log had one whose two
    /// entries are both dead on a log row.
    /// </para>
    /// </remarks>
    public static IReadOnlyList<RowMenuEntry?> Entries { get; } =
    [
        new("CopyRows", "CtxCopyRows", "CtxCopyRowsGesture"),
        null,
        new("CopyDiag", "CtxCopyDiag", "CtxCopyDiagGesture", FindingsOnly: true),
        null,
        new("Remove", "ToolbarRemove", null, FindingsOnly: true)
    ];
}
