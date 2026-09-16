#nullable enable

using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;

namespace JfLint.Ui;

/// <summary>
/// The one thing the search box template needs that a <see cref="TextBox"/> does not have.
/// </summary>
/// <remarks>
/// A trigger can only watch a dependency property, and the two obvious places were taken:
/// <c>Tag</c> carries the cue text, and <c>BorderBrush</c> is what the trigger has to change.
/// So the state gets a property of its own, and the template draws the red edge from it.
/// </remarks>
public static class SearchBox
{
    /// <summary>
    /// Identifies the attached property that says a pattern is not valid.
    /// </summary>
    public static readonly DependencyProperty IsInvalidProperty =
        DependencyProperty.RegisterAttached(
            "IsInvalid", typeof(bool), typeof(SearchBox), new PropertyMetadata(false));

    /// <summary>Marks a box as holding something that could not be understood.</summary>
    /// <param name="element">The box.</param>
    /// <param name="value">True while the pattern is broken.</param>
    public static void SetIsInvalid(DependencyObject element, bool value)
        => element.SetValue(IsInvalidProperty, value);

    /// <summary>Whether the box holds something that could not be understood.</summary>
    /// <param name="element">The box.</param>
    /// <returns>True while the pattern is broken.</returns>
    public static bool GetIsInvalid(DependencyObject element)
        => (bool)element.GetValue(IsInvalidProperty);

    /// <summary>
    /// Whether a key press should empty the box.
    /// </summary>
    /// <param name="key">The key that was pressed.</param>
    /// <param name="modifiers">What was held down with it.</param>
    /// <param name="text">What the box holds right now.</param>
    /// <returns>True to clear it and keep the key; false to let the key go on.</returns>
    /// <remarks>
    /// <para>
    /// Its own function so the decision can be asserted without a window, the same reason
    /// <see cref="GridKeys.JumpTarget"/> has one. "Only while the caret is in the box" is not
    /// checked here at all - the handler hangs on the box, so a key pressed anywhere else
    /// never reaches this.
    /// </para>
    /// <para>
    /// PLAIN Escape only. <c>Ctrl+Esc</c> opens the Start menu and <c>Shift+Esc</c> is the
    /// task manager in some shells; swallowing either to empty a text box would take a system
    /// shortcut away from the desktop.
    /// </para>
    /// <para>
    /// An EMPTY box says no, and that is the half worth keeping. Escape is the key a dialog
    /// closes on, so a box with nothing to clear must let it through rather than consume it -
    /// otherwise the first modal window put in front of one of these inherits a dead key.
    /// </para>
    /// </remarks>
    public static bool ShouldClear(Key key, ModifierKeys modifiers, string? text)
        => key == Key.Escape
           && modifiers == ModifierKeys.None
           && !string.IsNullOrEmpty(text);
}
