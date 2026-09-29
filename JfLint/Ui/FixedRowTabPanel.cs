#nullable enable

using System;
using System.Collections.Generic;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;

namespace JfLint.Ui;

/// <summary>
/// The tab headers, in rows that stay where they are.
/// </summary>
/// <remarks>
/// <para>
/// WPF's own <see cref="TabPanel"/> moves the row holding the selected tab next to the content,
/// so with 36 tabs in four rows every click reshuffles the strip and the tab one was aiming for
/// next has moved. That is its design - the selected header touches the page it belongs to - and
/// it has no switch. This panel lays out the same rows in the order of the tab table and never
/// moves them; the gradient bar on the selected header says which one is open.
/// </para>
/// <para>
/// Otherwise it keeps what <see cref="TabPanel"/> does, so the strip looks as before: as few rows
/// as fit, the headers evened out between them, every row stretched to the full width once there
/// is more than one, one row height for all rows, and a single column when the strip is docked
/// at the side. The
/// keyboard behaviour is <see cref="TabPanel"/>'s too - Tab enters the strip once, the arrow keys
/// cycle through it.
/// </para>
/// </remarks>
public sealed class FixedRowTabPanel : Panel
{
    static FixedRowTabPanel()
    {
        KeyboardNavigation.TabNavigationProperty.OverrideMetadata(
            typeof(FixedRowTabPanel), new FrameworkPropertyMetadata(KeyboardNavigationMode.Once));
        KeyboardNavigation.DirectionalNavigationProperty.OverrideMetadata(
            typeof(FixedRowTabPanel), new FrameworkPropertyMetadata(KeyboardNavigationMode.Cycle));
    }

    /// <summary>Gets a value indicating whether the strip is docked at the left or right.</summary>
    private bool IsVertical
        => ItemsControl.GetItemsOwner(this) is TabControl { TabStripPlacement: Dock.Left or Dock.Right };

    /// <inheritdoc/>
    protected override Size MeasureOverride(Size availableSize)
    {
        var width = 0.0;
        var height = 0.0;
        foreach (UIElement child in InternalChildren)
        {
            child.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));
            width = Math.Max(width, child.DesiredSize.Width);
            height = Math.Max(height, child.DesiredSize.Height);
        }

        if (IsVertical)
        {
            // One column, every header as wide as the widest - what TabPanel does at the side.
            var total = 0.0;
            foreach (UIElement child in InternalChildren)
            {
                total += child.DesiredSize.Height;
            }

            return new Size(width, total);
        }

        var rows = Rows(availableSize.Width);
        var desiredWidth = rows.Count > 1 ? availableSize.Width : RowWidth(rows.Count == 0 ? [] : rows[0]);
        return new Size(desiredWidth, rows.Count * height);
    }

    /// <inheritdoc/>
    protected override Size ArrangeOverride(Size finalSize)
    {
        if (IsVertical)
        {
            var y = 0.0;
            foreach (UIElement child in InternalChildren)
            {
                child.Arrange(new Rect(0, y, finalSize.Width, child.DesiredSize.Height));
                y += child.DesiredSize.Height;
            }

            return finalSize;
        }

        var rowHeight = 0.0;
        foreach (UIElement child in InternalChildren)
        {
            rowHeight = Math.Max(rowHeight, child.DesiredSize.Height);
        }

        var rows = Rows(finalSize.Width);
        var top = 0.0;
        foreach (var row in rows)
        {
            // Stretched only when the strip wraps, as TabPanel does: a single row stays as wide
            // as its headers, while several rows are made flush on both sides.
            var natural = RowWidth(row);
            var scale = rows.Count > 1 && natural > 0 ? finalSize.Width / natural : 1.0;
            var left = 0.0;
            foreach (var child in row)
            {
                var w = child.DesiredSize.Width * scale;
                child.Arrange(new Rect(left, top, w, rowHeight));
                left += w;
            }

            top += rowHeight;
        }

        return finalSize;
    }

    /// <summary>The headers split into rows, in table order, and evened out between the rows.</summary>
    /// <param name="available">The width there is.</param>
    /// <returns>The rows; a header wider than the strip gets a row of its own.</returns>
    /// <remarks>
    /// <para>
    /// Two steps. Filling rows greedily says how many rows are needed - no split into fewer rows
    /// fits. That split itself is lopsided, though: the first rows full, the last one holding
    /// whatever is left over, and stretched to the full width those few headers become wide bars.
    /// The first version did exactly that, three tabs across the last row.
    /// </para>
    /// <para>
    /// So the same number of rows is filled again, cut where the widest row is as narrow as it can
    /// be - the classic linear partition, and small enough here to solve exactly: 36 headers, four
    /// rows. Every row then needs about the same stretch, which is how TabPanel's strip looked,
    /// only without its rotation.
    /// </para>
    /// </remarks>
    private List<List<UIElement>> Rows(double available)
    {
        var children = new List<UIElement>();
        foreach (UIElement child in InternalChildren)
        {
            children.Add(child);
        }

        var count = 0;
        var used = 0.0;
        foreach (var child in children)
        {
            var w = child.DesiredSize.Width;
            if (count == 0 || used + w > available)
            {
                count++;
                used = 0;
            }

            used += w;
        }

        return Balanced(children, count);
    }

    /// <summary>
    /// Splits the headers, in order, into the given number of rows so that the widest row is as
    /// narrow as possible.
    /// </summary>
    /// <param name="children">The headers, in table order.</param>
    /// <param name="rowCount">How many rows.</param>
    /// <returns>The rows.</returns>
    private static List<List<UIElement>> Balanced(List<UIElement> children, int rowCount)
    {
        var n = children.Count;
        var rows = new List<List<UIElement>>();
        if (n == 0 || rowCount <= 0)
        {
            return rows;
        }

        rowCount = Math.Min(rowCount, n);
        var prefix = new double[n + 1];
        for (var i = 0; i < n; i++)
        {
            prefix[i + 1] = prefix[i] + children[i].DesiredSize.Width;
        }

        // best[r, i]: the narrowest possible widest row when the first i headers fill r rows;
        // cut[r, i]: where the last of those rows starts.
        var best = new double[rowCount + 1, n + 1];
        var cut = new int[rowCount + 1, n + 1];
        for (var i = 1; i <= n; i++)
        {
            best[1, i] = prefix[i];
        }

        for (var r = 2; r <= rowCount; r++)
        {
            for (var i = r; i <= n; i++)
            {
                best[r, i] = double.PositiveInfinity;
                for (var m = r - 1; m < i; m++)
                {
                    var widest = Math.Max(best[r - 1, m], prefix[i] - prefix[m]);
                    if (widest < best[r, i])
                    {
                        best[r, i] = widest;
                        cut[r, i] = m;
                    }
                }
            }
        }

        var ends = new int[rowCount + 1];
        ends[rowCount] = n;
        for (var r = rowCount; r >= 2; r--)
        {
            ends[r - 1] = cut[r, ends[r]];
        }

        for (var r = 1; r <= rowCount; r++)
        {
            rows.Add(children.GetRange(ends[r - 1], ends[r] - ends[r - 1]));
        }

        return rows;
    }

    private static double RowWidth(List<UIElement> row)
    {
        var sum = 0.0;
        foreach (var child in row)
        {
            sum += child.DesiredSize.Width;
        }

        return sum;
    }
}
