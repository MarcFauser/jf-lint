#nullable enable

using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;

namespace JfLint.Ui;

/// <summary>
/// Eases the wheel over its distance instead of jumping there.
/// </summary>
/// <remarks>
/// <para>
/// Setting <c>ScrollUnit</c> to <c>Pixel</c> removed the row snapping, and that was the larger
/// half: with the default <c>Item</c> the scroll viewer counts rows, so there is no position
/// between two rows to draw. What it did not do is animate — WPF applies the new offset in one
/// step, while Explorer and Firefox ease each notch over roughly a tenth of a second. This adds
/// the easing, and it only makes sense on top of pixel scrolling: easing towards a target that
/// can only be a whole row would still land in row-sized steps.
/// </para>
/// <para>
/// The distance per notch is deliberately unchanged. Windows says how far a notch goes —
/// <see cref="SystemParameters.WheelScrollLines"/> lines, and a line is the 16 px WPF uses in
/// pixel mode — and that is what the animation targets. Only the motion is new; a wheel that
/// suddenly travelled further would be a second change hiding inside this one.
/// </para>
/// <para>
/// Notches accumulate rather than restart. Turning the wheel twice quickly adds both distances
/// to the same target, which is what makes fast scrolling feel like it picks up speed instead
/// of stuttering back to walking pace on every notch. That accumulation is the whole reason
/// this is not three lines of <c>BeginAnimation</c>.
/// </para>
/// </remarks>
public static class SmoothScroll
{
    /// <summary>How long one notch takes. Short enough not to feel laggy, long enough to read as motion.</summary>
    private static readonly Duration Ease = new(TimeSpan.FromMilliseconds(180));

    /// <summary>
    /// One WPF scroll line in pixels.
    /// </summary>
    /// <remarks>
    /// Not a guess: measured on this window, <c>ScrollViewer.LineDown</c> moves exactly 16 px
    /// under <c>ScrollUnit=Pixel</c>. It is a WPF constant rather than a system metric, so it
    /// belongs here as a number with its origin written down rather than as a lookup that
    /// would answer a different question.
    /// </remarks>
    private const double LinePixels = 16.0;

    /// <summary>Turns the easing on for an element and everything scrollable inside it.</summary>
    public static readonly DependencyProperty EnabledProperty = DependencyProperty.RegisterAttached(
        "Enabled", typeof(bool), typeof(SmoothScroll), new PropertyMetadata(false, OnEnabledChanged));

    /// <summary>The animated value. Its callback is what actually scrolls.</summary>
    private static readonly DependencyProperty OffsetProperty = DependencyProperty.RegisterAttached(
        "Offset", typeof(double), typeof(SmoothScroll), new PropertyMetadata(0.0, OnOffsetChanged));

    /// <summary>Where the current animation is heading, so a second notch can add to it.</summary>
    private static readonly DependencyProperty TargetProperty = DependencyProperty.RegisterAttached(
        "Target", typeof(double), typeof(SmoothScroll), new PropertyMetadata(double.NaN));

    /// <summary>
    /// The offset this class last applied.
    /// </summary>
    /// <remarks>
    /// The guard against fighting with everything else that scrolls. Dragging the scrollbar,
    /// the keyboard, and <c>ScrollIntoView</c> all move the viewer without going through here;
    /// if the offset is no longer where this class last put it, the running target is stale and
    /// the next notch has to start from where the user actually is. Without this, one wheel
    /// notch after a scrollbar drag would yank the view back to wherever the animation had been
    /// heading.
    /// </remarks>
    private static readonly DependencyProperty AppliedProperty = DependencyProperty.RegisterAttached(
        "Applied", typeof(double), typeof(SmoothScroll), new PropertyMetadata(double.NaN));

    /// <summary>Reads <see cref="EnabledProperty"/>.</summary>
    /// <param name="element">The element to ask.</param>
    /// <returns>Whether easing is on.</returns>
    public static bool GetEnabled(DependencyObject element)
    {
        ArgumentNullException.ThrowIfNull(element);
        return (bool)element.GetValue(EnabledProperty);
    }

    /// <summary>Writes <see cref="EnabledProperty"/>.</summary>
    /// <param name="element">The element to set.</param>
    /// <param name="value">Whether easing is on.</param>
    public static void SetEnabled(DependencyObject element, bool value)
    {
        ArgumentNullException.ThrowIfNull(element);
        element.SetValue(EnabledProperty, value);
    }

    private static void OnEnabledChanged(DependencyObject d, DependencyPropertyChangedEventArgs e)
    {
        if (d is not UIElement element)
        {
            return;
        }

        element.PreviewMouseWheel -= OnWheel;
        if (e.NewValue is true)
        {
            element.PreviewMouseWheel += OnWheel;
        }
    }

    private static void OnOffsetChanged(DependencyObject d, DependencyPropertyChangedEventArgs e)
    {
        if (d is not ScrollViewer viewer)
        {
            return;
        }

        var value = (double)e.NewValue;
        viewer.ScrollToVerticalOffset(value);
        viewer.SetValue(AppliedProperty, value);
    }

    private static void OnWheel(object sender, MouseWheelEventArgs e)
    {
        if (sender is not DependencyObject start)
        {
            return;
        }

        // Shift+wheel is horizontal scrolling and is left alone; this class only knows about
        // the vertical axis, and handling the event would silently kill the other one.
        if ((Keyboard.Modifiers & ModifierKeys.Shift) != 0)
        {
            return;
        }

        var viewer = FindViewer(start);

        // Nothing to scroll: do NOT handle it, so the wheel reaches whatever is behind this
        // element. A table shorter than its viewport that swallowed the wheel would make the
        // page around it feel broken.
        if (viewer is null || viewer.ScrollableHeight <= 0)
        {
            return;
        }

        var lines = SystemParameters.WheelScrollLines;
        var distance = lines < 0 ? viewer.ViewportHeight : lines * LinePixels;
        var step = -Math.Sign(e.Delta) * distance * (Math.Abs(e.Delta) / 120.0);

        // Where to count from: the running target while this class is still in charge of the
        // offset, otherwise wherever the viewer actually is now.
        var applied = (double)viewer.GetValue(AppliedProperty);
        var target = (double)viewer.GetValue(TargetProperty);
        var owned = !double.IsNaN(applied) && Math.Abs(viewer.VerticalOffset - applied) < 1.0;
        var from = owned && !double.IsNaN(target) ? target : viewer.VerticalOffset;

        var to = Math.Clamp(from + step, 0.0, viewer.ScrollableHeight);
        viewer.SetValue(TargetProperty, to);

        var animation = new DoubleAnimation
        {
            From = viewer.VerticalOffset,
            To = to,
            Duration = Ease,
            EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut },
            FillBehavior = FillBehavior.HoldEnd
        };

        viewer.BeginAnimation(OffsetProperty, animation);
        e.Handled = true;
    }

    /// <summary>Finds the scroll viewer inside a control.</summary>
    /// <param name="node">Where to start looking.</param>
    /// <returns>The first scroll viewer found, or null.</returns>
    /// <remarks>
    /// Breadth first on purpose: a <c>DataGrid</c> holds its own scroll viewer near the top of
    /// its template, and a depth-first walk would sooner reach a viewer inside some cell.
    /// </remarks>
    private static ScrollViewer? FindViewer(DependencyObject node)
    {
        var queue = new System.Collections.Generic.Queue<DependencyObject>();
        queue.Enqueue(node);

        while (queue.Count > 0)
        {
            var current = queue.Dequeue();
            if (current is ScrollViewer viewer)
            {
                return viewer;
            }

            var count = VisualTreeHelper.GetChildrenCount(current);
            for (var i = 0; i < count; i++)
            {
                queue.Enqueue(VisualTreeHelper.GetChild(current, i));
            }
        }

        return null;
    }
}
