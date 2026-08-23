#nullable enable

using System;
using System.Collections.Generic;
using System.Linq;

namespace JfLint.Ui;

/// <summary>
/// Which groups a tab header counts separately.
/// </summary>
/// <remarks>
/// Its own type rather than a method on the window so that it can be exercised without one:
/// a handful of rows in, a list of headings out, no session and no server behind it. The
/// decision is small and entirely wrong-able, which is the case worth having a check for.
/// </remarks>
public static class TabHeader
{
    /// <summary>
    /// Names the groups whose counts belong in the header, in the order they appear.
    /// </summary>
    /// <param name="rows">Everything the tab holds, placeholders included.</param>
    /// <returns>The headings, or an empty list when the tab shows one number.</returns>
    /// <remarks>
    /// <para>
    /// Most tabs group by an ENTITY - a series, an episode, a folder - and there are hundreds
    /// of those, so a number each would be a header nobody could read. A few group by
    /// CATEGORY instead: broken and merely untidy, errors and warnings, still on disk and
    /// gone from the library. Those are worth splitting, because the sum hides the one
    /// distinction the tab exists to draw - "One folder per episode (104)" says nothing about
    /// the fourteen that are actually broken.
    /// </para>
    /// <para>
    /// What separates the two kinds is <see cref="IScanRow.Rank"/>. A scan that ranks its
    /// rows has said its groups are few and have an intended order; a scan that leaves every
    /// row at 0 has said the opposite. So a second distinct rank is the whole condition -
    /// there is no list of tab keys to keep in step, and the next categorical tab is covered
    /// the day it is written.
    /// </para>
    /// <para>
    /// The groups come from the ROWS and not from the ranks, which is not the same thing: the
    /// unassigned-folders scan puts ranks 0 and 1 under one heading and rank 2 under the
    /// other, so counting per rank would print three numbers over two visible groups. The
    /// header has to say what the reader can see.
    /// </para>
    /// <para>
    /// Placeholder rows are kept here and dropped from the counts. An empty group still has
    /// to hold its place, or the positions shift and the reader has to work out which number
    /// went missing.
    /// </para>
    /// </remarks>
    public static IReadOnlyList<string> Split(IReadOnlyList<IScanRow> rows)
    {
        if (rows.Count == 0)
        {
            return [];
        }

        var ranked = false;
        foreach (var row in rows)
        {
            if (row.Rank != rows[0].Rank)
            {
                ranked = true;
                break;
            }
        }

        if (!ranked)
        {
            return [];
        }

        return rows
            .GroupBy(r => r.Group, StringComparer.Ordinal)
            .OrderBy(g => g.Min(r => r.Rank))
            .Select(g => g.Key)
            .ToList();
    }

    /// <summary>
    /// Puts the counted groups together as one line of text.
    /// </summary>
    /// <param name="header">What the tab is called.</param>
    /// <param name="parts">One already-formatted number per group.</param>
    /// <returns>Something like <c>One folder per episode (14 + 90)</c>.</returns>
    /// <remarks>
    /// The window builds the same thing out of Runs, because one of the numbers is coloured
    /// and a string can only have one colour. This exists so the wording can be asserted
    /// without a window, and so both halves cannot drift apart in punctuation.
    /// </remarks>
    public static string Compose(string header, IReadOnlyList<string> parts)
        => string.Concat(header, " (", string.Join(" + ", parts), ")");
}
