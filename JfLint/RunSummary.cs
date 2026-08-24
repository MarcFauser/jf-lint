#nullable enable

using System;
using System.Collections.Generic;
using System.Linq;

namespace JfLint;

/// <summary>
/// How many findings one tab, or one group inside it, held at the end of a run.
/// </summary>
/// <param name="Tab">The tab key, e.g. <c>LocalImage</c>. Stable across languages.</param>
/// <param name="Rank">The group's rank, or null for the tab as a whole.</param>
/// <param name="Label">
/// The group's heading with its count removed, for reading. Null for the tab total.
/// </param>
/// <param name="Count">How many findings, placeholders excluded.</param>
/// <remarks>
/// <see cref="Tab"/> plus <see cref="Rank"/> is the KEY of a series over time;
/// <see cref="Label"/> is decoration and follows the interface language, so a graph must not
/// group by it. That is the whole reason the rank is carried rather than just the heading.
/// </remarks>
public sealed record TabCount(string Tab, int? Rank, string? Label, int Count);

/// <summary>
/// Turns a finished run into the numbers worth keeping.
/// </summary>
/// <remarks>
/// Separate from the storage on purpose: this is arithmetic over rows and can be asserted
/// without a database, a server or a window - which is what the probe next to it does.
/// </remarks>
public static class RunSummary
{
    /// <summary>
    /// Counts the findings per tab and per group.
    /// </summary>
    /// <param name="tabs">Each tab that RAN, with the rows it ended up with.</param>
    /// <returns>One entry per tab, plus one per group where a tab has more than one.</returns>
    /// <remarks>
    /// <para>
    /// Only tabs that ran belong in <paramref name="tabs"/>. A tab behind a button that was
    /// never pressed has no number, and writing 0 for it would be a lie that a graph cannot
    /// tell from a real zero - the difference between "measured, nothing found" and "not
    /// measured" has to survive into the database, and a missing row is how it does.
    /// </para>
    /// <para>
    /// The set of groups comes from ALL rows including placeholders, the counts only from the
    /// real ones. That is exactly what placeholders are for: a group with nothing in it still
    /// has a header, so an empty group is written down as a zero instead of vanishing. A
    /// series that drops from 143 to 0 is the most interesting line a graph can draw, and it
    /// only exists if the zero is recorded.
    /// </para>
    /// </remarks>
    public static IReadOnlyList<TabCount> Build(
        IReadOnlyList<KeyValuePair<string, IReadOnlyList<IScanRow>>> tabs)
    {
        var result = new List<TabCount>();

        foreach (var (tab, rows) in tabs.Select(t => (t.Key, t.Value)))
        {
            result.Add(new TabCount(tab, null, null, rows.Count(r => !r.IsPlaceholder)));

            // Groups by RANK, not by heading. The findings tabs use rank as "which kind of
            // problem"; the missing-episodes tab groups by series instead and leaves every row
            // at rank 0, so it correctly gets a total and nothing else - hundreds of series as
            // sub-categories would be a different feature and a much larger table.
            var ranks = rows.Select(r => r.Rank).Distinct().ToList();
            if (ranks.Count < 2) { continue; }

            foreach (var rank in ranks.OrderBy(r => r))
            {
                var inRank = rows.Where(r => r.Rank == rank).ToList();
                result.Add(new TabCount(
                    tab,
                    rank,
                    Label(inRank),
                    inRank.Count(r => !r.IsPlaceholder)));
            }
        }

        return result;
    }

    /// <summary>The group's heading without its count.</summary>
    /// <param name="rows">The rows of one group.</param>
    /// <returns>Something readable, or null when there is nothing to read.</returns>
    /// <remarks>
    /// <see cref="IScanRow.GroupFormat"/> is the heading with the number left open - the same
    /// string the window redraws under a filter - so removing the slot gives a label that does
    /// not carry a number that will be wrong tomorrow. Falls back to the rendered heading,
    /// which at least says what the group is.
    /// </remarks>
    private static string? Label(IReadOnlyList<IScanRow> rows)
    {
        var row = rows.FirstOrDefault();
        if (row is null) { return null; }

        if (row.GroupFormat is { Length: > 0 } format)
        {
            var text = format.Replace(GroupHeading.CountSlot, string.Empty, StringComparison.Ordinal)
                .Replace("()", string.Empty, StringComparison.Ordinal)
                .Trim();
            if (text.Length > 0) { return text; }
        }

        return string.IsNullOrEmpty(row.Group) ? null : row.Group;
    }
}
