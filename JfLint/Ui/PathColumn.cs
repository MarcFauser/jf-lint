#nullable enable

using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

namespace JfLint.Ui;

/// <summary>
/// A path column: the whole path right-aligned, the start cut off by the cell - and faded in over
/// the first few pixels where it is cut, so the edge reads as "continues to the left" rather than
/// as a letter chopped in half.
/// </summary>
/// <remarks>
/// <para>
/// The cutting is the style's (<c>Text_ClipLeft</c>, 6.2.2): a TextBlock wider than its cell is
/// arranged at full width and clipped, and aligned right it is the start that falls off. The fade
/// is the user's idea of 2026-09-29, first from transparent and then, as the user put it, "from
/// 30 % to 100 % so it does not go completely white".
/// </para>
/// <para>
/// The mask sits on a border around the text and not on the cell. The cell draws the selection
/// highlight, and a mask there would fade the highlight's left end as well.
/// </para>
/// <para>
/// Only while something IS cut off. A path that fits stands right-aligned with room to its left,
/// and one that only just fits would otherwise lose the first characters it actually shows. The
/// TextBlock is as wide as its text even when it is clipped, so "cut off" is simply "wider than
/// the border" - and both sizes are watched, because a recycled row gets a new text at the same
/// column width and a dragged column edge a new width with the same text.
/// </para>
/// <para>
/// A subclass of <see cref="DataGridTextColumn"/> rather than a template column on purpose: the
/// column widths are saved per machine by walking <c>Columns.OfType&lt;DataGridTextColumn&gt;()</c>
/// and reading each <see cref="DataGridBoundColumn.Binding"/>, and sorting and copying hang off the
/// same property. A template column has none and would drop out of all three silently.
/// </para>
/// </remarks>
public sealed class PathColumn : DataGridTextColumn
{
    /// <summary>How wide the fade is, in device-independent pixels.</summary>
    private const double FadeWidth = 20.0;

    /// <summary>How visible the text is at the very edge: 30 %, so it never disappears.</summary>
    private const byte FadeStartAlpha = 0x4D;

    private static readonly Brush Fade = CreateFade();

    /// <summary>Wraps the column's TextBlock in the border that carries the fade.</summary>
    /// <param name="cell">The cell being filled.</param>
    /// <param name="dataItem">The row behind it.</param>
    /// <returns>The border, holding the TextBlock the base column built.</returns>
    protected override FrameworkElement GenerateElement(DataGridCell cell, object dataItem)
    {
        var text = base.GenerateElement(cell, dataItem);
        var host = new Border { Child = text };

        void Update(object sender, SizeChangedEventArgs e)
            => host.OpacityMask = text.ActualWidth > host.ActualWidth + 0.5 ? Fade : null;

        text.SizeChanged += Update;
        host.SizeChanged += Update;
        return host;
    }

    private static Brush CreateFade()
    {
        // Absolute, so the fade is FadeWidth wide whatever the column's width; Pad keeps the
        // last stop - fully opaque - for everything to the right of it.
        var brush = new LinearGradientBrush
        {
            MappingMode = BrushMappingMode.Absolute,
            StartPoint = new Point(0, 0),
            EndPoint = new Point(FadeWidth, 0),
            SpreadMethod = GradientSpreadMethod.Pad
        };
        brush.GradientStops.Add(new GradientStop(Color.FromArgb(FadeStartAlpha, 0, 0, 0), 0.0));
        brush.GradientStops.Add(new GradientStop(Colors.Black, 1.0));
        brush.Freeze();
        return brush;
    }
}
