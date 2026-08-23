#nullable enable

using System;
using System.Globalization;
using System.Windows.Data;

namespace JfLint.Ui;

/// <summary>
/// Draws a group heading with the count the filter has left in it.
/// </summary>
/// <remarks>
/// <para>
/// Bound to the group itself rather than to its Name, because the two numbers it needs come
/// from different places: how many rows are left is the group's own business, and how many
/// there were is on the rows. A <c>CollectionViewGroup</c> is the only object that has both
/// within reach.
/// </para>
/// <para>
/// The parameter is the grouping level, "1" or "2". One tab groups twice - series, then
/// season - and its two headings count different things.
/// </para>
/// </remarks>
public sealed class GroupHeadingConverter : IValueConverter
{
    /// <summary>Builds the heading.</summary>
    /// <param name="value">The <c>CollectionViewGroup</c> being drawn.</param>
    /// <param name="targetType">Ignored.</param>
    /// <param name="parameter">"1" for the outer grouping, "2" for the inner one.</param>
    /// <param name="culture">Ignored - the count is invariant, like every other number that
    /// travels out of this tool.</param>
    /// <returns>What the heading should say.</returns>
    public object Convert(object? value, Type targetType, object? parameter, CultureInfo culture)
    {
        if (value is not CollectionViewGroup group)
        {
            return value ?? string.Empty;
        }

        var name = group.Name as string ?? group.Name?.ToString() ?? string.Empty;
        var inner = string.Equals(parameter as string, "2", StringComparison.Ordinal);

        // Placeholders hold an empty group open and are not findings, so they count towards
        // neither number. Without this an emptied group would read "1/14" with nothing under
        // it but the "nothing here" row.
        var shown = 0;
        IScanRow? first = null;
        foreach (var item in group.Items)
        {
            if (item is not IScanRow row)
            {
                continue;
            }

            first ??= row;
            if (!row.IsPlaceholder)
            {
                shown++;
            }
        }

        if (first is null)
        {
            return name;
        }

        return GroupHeading.Render(
            inner ? first.Group2Format : first.GroupFormat,
            name,
            shown,
            inner ? first.Group2Total : first.GroupTotal);
    }

    /// <summary>Not supported: a heading is never read back.</summary>
    /// <param name="value">Ignored.</param>
    /// <param name="targetType">Ignored.</param>
    /// <param name="parameter">Ignored.</param>
    /// <param name="culture">Ignored.</param>
    /// <returns>Never returns.</returns>
    /// <exception cref="NotSupportedException">Always.</exception>
    public object ConvertBack(object? value, Type targetType, object? parameter, CultureInfo culture)
        => throw new NotSupportedException();
}
