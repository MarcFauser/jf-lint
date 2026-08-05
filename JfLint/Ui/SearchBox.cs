#nullable enable

using System.Windows;
using System.Windows.Controls;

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
}
