#nullable enable

using System.ComponentModel;
using System.Windows.Controls;

namespace JfLint.Ui;

/// <summary>
/// Sorting for a grouped table, where the groups are not interchangeable.
/// </summary>
/// <remarks>
/// Its own type rather than a method on the window so that it can be exercised without one:
/// a grid, a handful of rows and an assertion about the order, with no session, no server and
/// no scan behind it.
/// </remarks>
public static class GridSort
{
    /// <summary>
    /// Sorts by a column while keeping the groups in the order the scan produced.
    /// </summary>
    /// <param name="grid">The table.</param>
    /// <param name="column">The column whose header was clicked.</param>
    /// <returns>The direction applied, or null when the caller should let WPF sort.</returns>
    /// <remarks>
    /// <para>
    /// A grouped view puts its groups in whatever order the sort produces. By default that
    /// means a column click re-orders the groups too - the harmless folders above the ones
    /// Jellyfin got wrong, warnings above errors - and those are not interchangeable: the
    /// first group is the one that needs doing.
    /// </para>
    /// <para>
    /// So <see cref="IScanRow.Rank"/> goes in as the first sort key and the clicked column as
    /// the second. Where every row carries rank 0 the first key does nothing and the groups
    /// follow the column, which is right for a tab that groups by series - those have no
    /// order of their own.
    /// </para>
    /// </remarks>
    public static ListSortDirection? Apply(DataGrid grid, DataGridColumn column)
    {
        if (grid.Items.GroupDescriptions is null || grid.Items.GroupDescriptions.Count == 0)
        {
            return null;   // ungrouped: WPF's own sorting is exactly right there
        }

        var path = column.SortMemberPath;
        if (string.IsNullOrEmpty(path))
        {
            return null;
        }

        var direction = column.SortDirection == ListSortDirection.Ascending
            ? ListSortDirection.Descending
            : ListSortDirection.Ascending;

        using (grid.Items.DeferRefresh())
        {
            grid.Items.SortDescriptions.Clear();
            grid.Items.SortDescriptions.Add(
                new SortDescription(nameof(IScanRow.Rank), ListSortDirection.Ascending));
            grid.Items.SortDescriptions.Add(new SortDescription(path, direction));
        }

        // Taking the event over means the arrow is ours to set as well.
        foreach (var other in grid.Columns)
        {
            other.SortDirection = null;
        }

        column.SortDirection = direction;
        return direction;
    }
}
