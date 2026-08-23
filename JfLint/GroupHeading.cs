#nullable enable

using System;
using System.Globalization;

namespace JfLint;

/// <summary>
/// The count inside a group heading, worked out when the heading is drawn.
/// </summary>
/// <remarks>
/// <para>
/// A scan formats its heading once, at scan time, and the count in it is the count of
/// everything - so with a search running, "Errors (14)" sat above a single row. The number
/// has to be settled later than the sentence it lives in.
/// </para>
/// <para>
/// Which is awkward, because the number is not at the end of the sentence. Half the headings
/// read "Errors ({0})" and the other half "{0} - {1} folders", and translations are free to
/// put it wherever the language wants it. Anything that tried to find the digits again and
/// rewrite them would be guessing at a translated string - and would eventually meet a series
/// called "Numb3rs" or one whose name ends in a year in brackets.
/// </para>
/// <para>
/// So the count is never formatted in at all: the scan asks for its heading with
/// <see cref="CountSlot"/> where the number goes, and the slot is filled here. That works for
/// both shapes and for every language, because the slot is exactly the argument the language
/// file already declares.
/// </para>
/// </remarks>
public static class GroupHeading
{
    /// <summary>
    /// The stand-in a scan passes where its count belongs.
    /// </summary>
    /// <remarks>
    /// U+0001 rather than something like "{0}" or "#": it cannot occur in a library name, a
    /// path, an episode title or a translation, so replacing it can never hit anything else.
    /// A literal "{0}" would have gone back through <c>string.Format</c> a second time and
    /// thrown on the first series with a brace in its name.
    /// </remarks>
    public const string CountSlot = "\u0001";

    /// <summary>
    /// Puts the count into a heading.
    /// </summary>
    /// <param name="format">The heading with its slot still open, or null when the scan does
    /// not count this group.</param>
    /// <param name="fallback">What to show instead - the group key as it stands.</param>
    /// <param name="shown">How many rows the filter left in the group.</param>
    /// <param name="total">How many it holds altogether.</param>
    /// <returns>The heading to draw.</returns>
    /// <remarks>
    /// "14" while everything is showing and "1/14" once something is not, which needs no
    /// knowledge of whether a search is running: if the two numbers agree there is nothing a
    /// second one would add.
    /// </remarks>
    public static string Render(string? format, string fallback, int shown, int total)
    {
        if (string.IsNullOrEmpty(format))
        {
            return fallback;
        }

        var count = shown == total
            ? total.ToString(CultureInfo.InvariantCulture)
            : string.Create(CultureInfo.InvariantCulture, $"{shown}/{total}");

        return format.Replace(CountSlot, count, StringComparison.Ordinal);
    }
}
