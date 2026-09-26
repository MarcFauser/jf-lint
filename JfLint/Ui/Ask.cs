#nullable enable

using System.Collections.Generic;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

namespace JfLint.Ui;

/// <summary>
/// A yes/no question with a list under it, as a proper window.
/// </summary>
/// <remarks>
/// <para>
/// Rather than <see cref="MessageBox"/>, which is a system dialog: it does not take the
/// window's zoom - at 140 % everything else is bigger and it is not - it cannot be styled,
/// and a list of sessions or entries in it is one long wrapped paragraph.
/// </para>
/// <para>
/// The removal has had its own dialog for exactly these reasons; this is the same thing for
/// the smaller questions, so there is one place they all look the same.
/// </para>
/// </remarks>
public static class Ask
{
    /// <summary>
    /// Asks, with Cancel preselected.
    /// </summary>
    /// <param name="owner">The window it belongs to.</param>
    /// <param name="lang">The window's texts.</param>
    /// <param name="zoom">The window's zoom - the same instance, not a copy.</param>
    /// <param name="title">The title bar.</param>
    /// <param name="question">The sentence above the list.</param>
    /// <param name="lines">What the answer would affect, one per line.</param>
    /// <returns>True when the user said to go ahead.</returns>
    /// <remarks>
    /// Cancel is the default button and takes the focus, so a stray Return does nothing. Both
    /// callers are irreversible in the small: one throws away a typed reason, the other
    /// interrupts whoever is watching.
    /// </remarks>
    public static bool YesNo(
        Window owner,
        Lang lang,
        ScaleTransform zoom,
        string title,
        string question,
        IReadOnlyList<string> lines)
    {
        // A Grid rather than a StackPanel, as in the removal dialog: a StackPanel gives every
        // child its desired height and nothing more, so the list could not grow with the window
        // and the room sat empty below the buttons. The list gets the one star row; without a
        // list the question takes it, so the buttons stay at the bottom edge either way.
        var grid = new Grid { Margin = new Thickness(16) };
        void AddRow(UIElement element, GridLength height)
        {
            grid.RowDefinitions.Add(new RowDefinition { Height = height });
            Grid.SetRow(element, grid.RowDefinitions.Count - 1);
            grid.Children.Add(element);
        }

        var star = new GridLength(1, GridUnitType.Star);
        AddRow(new TextBlock
        {
            Text = question,
            TextWrapping = TextWrapping.Wrap,
            Margin = new Thickness(0, 0, 0, 10)
        }, lines.Count > 0 ? GridLength.Auto : star);

        ListBox? list = null;
        if (lines.Count > 0)
        {
            // Fixed pitch, because these lines are columns: a time against a time, a user
            // against a client. In a proportional face they do not line up and the eye has
            // to read every one of them.
            //
            // The cap is for the FIRST layout only, while the window sizes itself to its
            // content - see ContentRendered below.
            list = new ListBox
            {
                MaxHeight = 260,
                Margin = new Thickness(0, 0, 0, 12),
                FontFamily = new FontFamily("Consolas")
            };
            foreach (var line in lines)
            {
                list.Items.Add(line);
            }

            AddRow(list, star);
        }

        var ok = Chip(owner, lang.T("AskBtnOk"));
        ok.Margin = new Thickness(0, 0, 8, 0);
        var cancel = Chip(owner, lang.T("AskBtnCancel"));
        cancel.IsCancel = true;
        cancel.IsDefault = true;

        var buttons = new StackPanel
        {
            Orientation = Orientation.Horizontal,
            HorizontalAlignment = HorizontalAlignment.Right
        };
        buttons.Children.Add(ok);
        buttons.Children.Add(cancel);
        AddRow(buttons, GridLength.Auto);

        // The transform goes on the CONTENT, not on the window. A window is the root of its
        // own visual tree and its size comes from the operating system, so a LayoutTransform
        // there does nothing at all - measured: 712 x 122 on screen at 100 % and the same
        // 712 x 122 at 140 %. On the panel it scales, and the width has to follow by hand,
        // or the text is merely bigger inside a box that stayed the same.
        //
        // Assigned directly, and that matters: the same transform in a Style setter would be
        // frozen the first time the style is applied, and the next zoom would throw.
        grid.LayoutTransform = zoom;

        var dialog = new Window
        {
            Title = title,
            Owner = owner,
            WindowStartupLocation = WindowStartupLocation.CenterOwner,
            SizeToContent = SizeToContent.Height,
            Width = 760 * zoom.ScaleX,
            ResizeMode = ResizeMode.CanResize,
            ShowInTaskbar = false,
            Content = grid
        };

        // Sized to the content once, then handed over to the user: the window keeps the height
        // it just took, and the list loses its cap so the star row gives it whatever the window
        // has. After the first render rather than on Loaded, for the reason given in
        // Removal.BuildConfirm.
        dialog.ContentRendered += (_, _) =>
        {
            dialog.SizeToContent = SizeToContent.Manual;
            list?.ClearValue(FrameworkElement.MaxHeightProperty);
        };

        ok.Click += (_, _) => { dialog.DialogResult = true; };
        dialog.Loaded += (_, _) => cancel.Focus();
        return dialog.ShowDialog() == true;
    }

    /// <summary>
    /// A dialog button in the window's own livery.
    /// </summary>
    /// <param name="owner">The window whose resources hold the style.</param>
    /// <param name="text">Its caption.</param>
    /// <returns>The button.</returns>
    /// <remarks>
    /// Both buttons of a dialog get the same one: it is quiet until it has the keyboard and
    /// coloured while it has it, so the colour says what Return would press rather than which
    /// button somebody thought was the important one.
    /// <para>
    /// The style has to be fetched from the OWNER: a dialog is the root of its own tree, so
    /// resource lookup from inside it never reaches the main window - and there is no
    /// Application-level dictionary to fall back on. Fetched rather than assumed, too: a
    /// missing key returns null and leaves the system button, which is ugly but works.
    /// </para>
    /// </remarks>
    public static Button Chip(Window owner, string text)
        => new()
        {
            Content = text,
            Style = owner.TryFindResource("Jf_Action_Dialog") as Style,
            Padding = new Thickness(16, 5, 16, 5),

            // Wide enough that "OK" and "Cancel" are the same size. Two buttons of different
            // widths read as two different kinds of thing.
            MinWidth = 104
        };
}
