#nullable enable

using System;
using System.Globalization;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Data;
using System.Windows.Media;

namespace JfLint.Ui;

/// <summary>
/// A cell that drops the START of its text when it does not fit, keeping the end.
/// </summary>
/// <remarks>
/// <para>
/// WPF trims at the END and offers no other direction. For a path that is the wrong end: the
/// beginning is the same on every row of a library - <c>/_jellyfin.example/library-mnt/
/// nas-example/Disk 1 - 18 TB/</c> - and everything that tells one row from another is behind
/// it.
/// </para>
/// <para>
/// The usual trick, <c>FlowDirection="RightToLeft"</c>, was rendered and rejected. It moves
/// the ellipsis to the left but still shows the BEGINNING, because it reverses the reading
/// direction and not the choice of what to keep - and it drags the leading slash to the far
/// end, so the cell read "_jellyfin.example/library-mnt/nas-e…/". Paths are mostly
/// punctuation, which is exactly what bidirectional reordering rearranges.
/// </para>
/// <para>
/// So the text is cut here instead, against the width the cell actually got, which is what
/// makes it follow a dragged column edge. Binary search rather than a character at a time:
/// a path is around 160 characters, which is eight measurements instead of a hundred and
/// sixty, for every visible cell every time a column edge moves.
/// </para>
/// <para>
/// The cell is right-aligned, which follows from the cut being on the left rather than being a
/// separate decision - see the constructor for the measurement. It does mean a value short
/// enough to fit whole also sits against the right edge, with the slack on its left. That is
/// the consistent choice: every row in the column then ends in the same place, which is the
/// only place worth comparing them at. Paths here run to about 160 characters, so a cell wide
/// enough to hold one entire is the rare case rather than the one to design for.
/// </para>
/// </remarks>
public sealed class HeadTrimText : TextBlock
{
    /// <summary>The whole text, of which the end is shown.</summary>
    public static readonly DependencyProperty FullTextProperty = DependencyProperty.Register(
        nameof(FullText),
        typeof(string),
        typeof(HeadTrimText),
        new FrameworkPropertyMetadata(string.Empty, OnFullTextChanged));

    private const string Ellipsis = "…";

    private double _fittedFor = double.NaN;
    private string _fittedFrom = string.Empty;

    /// <summary>Initialises a new instance of the <see cref="HeadTrimText"/> class.</summary>
    /// <remarks>
    /// The width comes from the size-changed event and not from a MeasureOverride, because
    /// <see cref="TextBlock"/> seals that method - it is not a design choice, it is the only
    /// door there is. It works because the cell stretches the text horizontally: the element
    /// is as wide as the column whatever it holds, so shortening the text cannot shrink it
    /// and there is no loop between the two.
    /// </remarks>
    public HeadTrimText()
    {
        // Not decoration, and not merely a safety net for a measurement that is a hair off.
        // A TextBlock WITHOUT trimming asks for the width of its whole text, and a child that
        // wants more than its slot is arranged at the size it wants and clipped - so the
        // render size would be the width of the TEXT and not of the column, and this would
        // fit against a number that is its own output. With trimming the desired width is
        // capped at the slot, so the render size is the column, whatever the text does.
        TextTrimming = TextTrimming.CharacterEllipsis;

        // Right, because the cut is on the left. Fit below keeps the longest SUFFIX that fits,
        // which is a whole number of characters and therefore almost never exactly the width of
        // the cell - and left-aligned, that leftover lands on the RIGHT, against the end of the
        // path this column exists to show. Drag the edge and the end of the text crawls right
        // and snaps back each time another character earns its place.
        //
        // Measured on rendered pixels across 21 widths from 380 to 420, the distance from the
        // last inked column to the cell's right edge:
        //
        //   left-aligned  : 0 to 6 px, a different value at almost every step
        //   right-aligned : 0.0 px at every one of the 21
        //
        // The leftover does not go away - it moves to the far side of the ellipsis, where there
        // is nothing to read. Reported by the user, who guessed the cause from the symptom.
        TextAlignment = TextAlignment.Right;

        SizeChanged += (_, e) => Fit(e.NewSize.Width);
    }

    /// <summary>Gets or sets the whole text. <see cref="TextBlock.Text"/> shows what fits.</summary>
    public string FullText
    {
        get => (string)GetValue(FullTextProperty);
        set => SetValue(FullTextProperty, value);
    }

    /// <summary>Recomputes the visible text for the width already in force.</summary>
    /// <remarks>
    /// A recycled row container gets a new value at an unchanged width, so no size-changed
    /// event follows and this is the only thing that redraws it. Without it the cell would
    /// keep the previous row's cut.
    /// </remarks>
    public void Refit() => Fit(ActualWidth);

    private static void OnFullTextChanged(DependencyObject d, DependencyPropertyChangedEventArgs e)
    {
        if (d is HeadTrimText self)
        {
            self._fittedFor = double.NaN;
            self._fittedFrom = string.Empty;
            self.Refit();
        }
    }

    private void Fit(double outerWidth)
    {
        var full = FullText ?? string.Empty;
        var width = outerWidth - Padding.Left - Padding.Right;

        if (double.IsNaN(width) || double.IsInfinity(width) || width <= 0)
        {
            // No width to fit to - a column being measured for its content, or a cell that is
            // not laid out yet. Showing everything is the honest answer; the next pass with a
            // real width trims it.
            SetText(full);
            return;
        }

        // Same text, same width: the answer cannot have changed.
        if (width.Equals(_fittedFor) && string.Equals(full, _fittedFrom, StringComparison.Ordinal))
        {
            return;
        }

        _fittedFor = width;
        _fittedFrom = full;

        if (full.Length == 0 || Measure(full) <= width)
        {
            SetText(full);
            return;
        }

        // The longest SUFFIX that still fits with an ellipsis in front. lo always fits, hi
        // never does, so the loop ends on the boundary between them.
        var lo = 0;
        var hi = full.Length;
        while (lo < hi)
        {
            var mid = (lo + hi + 1) / 2;
            if (Measure(Ellipsis + full[^mid..]) <= width)
            {
                lo = mid;
            }
            else
            {
                hi = mid - 1;
            }
        }

        SetText(lo == 0 ? Ellipsis : Ellipsis + full[^lo..]);
    }

    private void SetText(string value)
    {
        if (!string.Equals(Text, value, StringComparison.Ordinal))
        {
            Text = value;
        }
    }

    private double Measure(string value)
        => new FormattedText(
            value,
            CultureInfo.CurrentUICulture,
            FlowDirection.LeftToRight,
            new Typeface(FontFamily, FontStyle, FontWeight, FontStretch),
            FontSize,
            Brushes.Black,
            VisualTreeHelper.GetDpi(this).PixelsPerDip).WidthIncludingTrailingWhitespace;
}

/// <summary>
/// A text column whose cells drop the START of the text rather than the end.
/// </summary>
/// <remarks>
/// A subclass of <see cref="DataGridTextColumn"/> and not a template column, on purpose. The
/// column widths are saved and restored per machine by walking
/// <c>Columns.OfType&lt;DataGridTextColumn&gt;()</c> and reading each column's
/// <see cref="DataGridBoundColumn.Binding"/> - a template column has no Binding and would have
/// dropped silently out of that walk, so the path columns, and only those, would have
/// forgotten their width. Sorting hangs off the same property.
/// </remarks>
public sealed class HeadTrimColumn : DataGridTextColumn
{
    /// <summary>Builds the cell.</summary>
    /// <param name="cell">The cell being filled.</param>
    /// <param name="dataItem">The row behind it.</param>
    /// <returns>A <see cref="HeadTrimText"/> in place of the usual TextBlock.</returns>
    protected override FrameworkElement GenerateElement(DataGridCell cell, object dataItem)
    {
        var text = new HeadTrimText();

        if (ElementStyle is not null)
        {
            text.Style = ElementStyle;
        }

        if (Binding is not null)
        {
            BindingOperations.SetBinding(text, HeadTrimText.FullTextProperty, Binding);

            // The shared style points the tooltip at Text, which here is the CUT text - it
            // would hover the very thing that is already on screen and hide the part that is
            // not. A local value beats a style setter, so this wins without touching the style.
            text.SetBinding(
                FrameworkElement.ToolTipProperty,
                new Binding(nameof(HeadTrimText.FullText)) { Source = text });
        }

        return text;
    }
}
