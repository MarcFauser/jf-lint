#nullable enable

using System.Windows.Input;

namespace JfLint.Ui;

/// <summary>
/// Which row a key should jump to in a read-only list.
/// </summary>
/// <remarks>
/// Its own type so the decision can be asserted without a window. There is nothing here but
/// an index, and an index is exactly the sort of thing that ends up one off.
/// </remarks>
public static class GridKeys
{
    /// <summary>
    /// The row Home or End should land on.
    /// </summary>
    /// <param name="key">The key that was pressed.</param>
    /// <param name="modifiers">What was held down with it.</param>
    /// <param name="count">How many rows the grid holds.</param>
    /// <returns>The row index, or null to leave the key to WPF.</returns>
    /// <remarks>
    /// <para>
    /// A DataGrid reads Home and End as "first and last CELL of this row", and puts the jump
    /// to the top and bottom of the table on Ctrl+Home and Ctrl+End. That split is right for a
    /// grid one edits and wrong for one that is a list: these grids are read-only, so there is
    /// nothing inside a row to move along, and the horizontal jump lands on the same row it
    /// started from. The same argument the Tab handling already makes.
    /// </para>
    /// <para>
    /// PLAIN Home and End only. Ctrl+Home and Ctrl+End already do this, and taking them as
    /// well would gain nothing; Shift+Home and Shift+End extend a selection and belong to WPF,
    /// which does that better than a hand-written jump would.
    /// </para>
    /// </remarks>
    public static int? JumpTarget(Key key, ModifierKeys modifiers, int count)
    {
        if (count <= 0 || modifiers != ModifierKeys.None)
        {
            return null;
        }

        return key switch
        {
            Key.Home => 0,
            Key.End => count - 1,
            _ => null
        };
    }
}
