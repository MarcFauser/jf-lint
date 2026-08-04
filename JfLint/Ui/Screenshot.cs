#nullable enable

using System;
using System.IO;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace JfLint.Ui;

/// <summary>
/// Renders the window to a PNG without anyone looking at it.
/// </summary>
/// <remarks>
/// <para>
/// Not a convenience. Reasoning about WPF layout blind gives wrong answers here reliably,
/// and even reading <c>ActualWidth</c> after a Measure/Arrange does: star column widths need
/// a pumped dispatcher and realized rows, so a plain offscreen measurement reports numbers
/// that are simply not what the window shows. The rendered image is the only thing that has
/// ever been right.
/// </para>
/// <para>
/// It is also the only way this window can be checked at all without a person in front of
/// it. That is the point: a grouped DataGrid whose columns all collapsed to 20 px looks
/// perfectly fine in the source.
/// </para>
/// </remarks>
public static class Screenshot
{
    /// <summary>
    /// Renders an element to a PNG file.
    /// </summary>
    /// <param name="element">What to draw.</param>
    /// <param name="path">Where to write it.</param>
    /// <param name="scale">
    /// How much to magnify. 1 for a look at the layout; 6 or so when the question is where
    /// glyphs sit inside their line, because a 2 px shift is not resolvable at 1.
    /// </param>
    public static void Save(FrameworkElement element, string path, int scale = 1)
    {
        // The layout has to have happened, and "have I called Measure" is not the same
        // question as "has the dispatcher run the layout pass".
        element.UpdateLayout();
        Pump();

        var width = (int)Math.Ceiling(element.ActualWidth * scale);
        var height = (int)Math.Ceiling(element.ActualHeight * scale);
        if (width <= 0 || height <= 0)
        {
            throw new InvalidOperationException(
                "nothing to render - the element has no size yet, which means the layout pass has not run");
        }

        var bitmap = new RenderTargetBitmap(width, height, 96 * scale, 96 * scale, PixelFormats.Pbgra32);
        bitmap.Render(element);

        var encoder = new PngBitmapEncoder();
        encoder.Frames.Add(BitmapFrame.Create(bitmap));

        Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(path)) ?? ".");
        using var file = File.Create(path);
        encoder.Save(file);
    }

    /// <summary>
    /// Lets the dispatcher finish everything it has queued.
    /// </summary>
    /// <remarks>
    /// A frame pushed, then popped from a Background-priority callback: by the time that
    /// callback runs, everything of higher priority - which is all of layout and rendering -
    /// has already happened.
    /// </remarks>
    private static void Pump()
    {
        var frame = new DispatcherFrame();
        Dispatcher.CurrentDispatcher.BeginInvoke(
            DispatcherPriority.Background,
            new Action(() => frame.Continue = false));
        Dispatcher.PushFrame(frame);
    }
}
