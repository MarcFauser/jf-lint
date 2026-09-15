#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;

namespace JfLint.Scans;

/// <summary>
/// One foreign key of Jellyfin's own database, and how many of its rows point at nothing.
/// </summary>
/// <param name="Group">The finished heading for the state this relation is in.</param>
/// <param name="Rank">Which heading comes first; the damage on top.</param>
/// <param name="Table">The child table.</param>
/// <param name="Column">The child column that carries the reference.</param>
/// <param name="Parent">The table it points at.</param>
/// <param name="Rows">How many rows violate it, or a dash when nothing was checked.</param>
/// <param name="TableRows">How many rows the child table holds at all, or a dash when unknown.</param>
/// <param name="Keys">How many foreign keys the child table declares.</param>
/// <param name="Violations">The same count as a number, for ordering only.</param>
public sealed record OrphanRow(
    string Group,
    int Rank,
    string Table,
    string Column,
    string Parent,
    string Rows,
    string TableRows,
    string Keys,
    int Violations) : IScanRow
{
    /// <summary>Gets null: this tab groups once, by the state of the relation.</summary>
    public string? Group2 => null;

    /// <summary>Gets false: this tab has no placeholders.</summary>
    public bool IsPlaceholder => false;

    /// <summary>Gets the heading with its count left open, for redrawing under a filter.</summary>
    public string? GroupFormat { get; init; }

    /// <summary>Gets how many rows the group holds before any filter.</summary>
    public int GroupTotal { get; init; }
}

/// <summary>
/// Rows that survived the item they belong to.
/// </summary>
/// <remarks>
/// <para>
/// SQLite only enforces a foreign key when the connection asks it to, and the default is off.
/// Every table rebuild therefore runs with enforcement disabled - SQLite cannot alter a
/// constraint in place, so changing one means copying the table - and anything orphaned inside
/// such a window survives permanently: switching enforcement back on does NOT re-validate what
/// is already stored. The mechanism is measured. WHICH event on this database took such a
/// window is not, and this tab does not claim one.
/// </para>
/// <para>
/// Measured on this server the day the tab was written: 202,806 orphaned rows across ten
/// relations, and behind them 10,997 distinct missing items beside the 165,075 that still
/// exist. That second number is the one worth reading. The union of the per-table item sets
/// came out 0.15 % above its largest member and at 24 % of their sum, so the sets are nested
/// rather than merely overlapping: every table lost the SAME items, and the row counts are
/// simply how many children an item normally has - 80,986 people mappings and 418 keyframes
/// for one population.
/// </para>
/// <para>
/// The shape of the loss is sharper still. <c>AncestorIds</c> declares two foreign keys, both
/// to <c>BaseItems</c>, and only one of them is violated: <c>ItemId</c> 23,313 times,
/// <c>ParentItemId</c> not once across 251,970 rows. Together with <c>BaseItems.ParentId</c>
/// and <c>BaseItems.OwnerId</c> at zero, that says nothing which vanished had a surviving
/// descendant and nothing which vanished was itself an ancestor. What was lost were LEAVES,
/// hanging under seasons and series that are all still there.
/// </para>
/// <para>
/// A ZERO IS NOT ALWAYS AN ALL-CLEAR, and the tab is built around that. There are three ways to
/// arrive at one and only the first is good news: the relation was checked over a populated
/// table and is intact; the table declares a foreign key but holds NO ROWS, so the check could
/// not have failed; or the table declares no foreign key at all and was never examined, in
/// which case it may hold any number of dangling ids and this route will never say so. Each
/// gets its own group. On this server <c>AncestorIds.ParentItemId</c> is the first kind - a
/// real finding over 251,970 rows - while <c>BaseItemMetadataFields</c>,
/// <c>BaseItemTrailerTypes</c> and <c>AccessSchedules</c> are the second, and reading their
/// zeros as health would be reading an empty table as a clean one. That third one is the reason
/// the group is worth having rather than a footnote: it points at <c>Users</c> rather than at
/// <c>BaseItems</c>, so anyone predicting which relations would come out hollow by thinking
/// about the missing items would have missed it. The state is a property of the TABLE, not of
/// the damage.
/// </para>
/// <para>
/// The hollow case needs <c>TableRows</c>, which plugin 11.27/12.27 added. Against an older
/// plugin the field is simply ABSENT, and it is deliberately read as nullable rather than
/// defaulted to zero: a missing field silently becoming 0 would mark every relation hollow and
/// look like a spectacular finding. Unknown renders as a dash and the relation stays in the
/// plain clean group, which is the honest fallback - the tool does not know, and says so.
/// </para>
/// <para>
/// There is no library half, and unlike <c>MediaInfo</c> the reason is not cost: these rows are
/// DEFINED by their parent being absent, so <c>ILibraryManager</c> has no item to return for
/// any of them. A second transport could not disagree with the first because it could not reach
/// the question. That is an exemption with a reason that can be written down, which is the
/// standard this tool already applies to the one other single-route check.
/// </para>
/// </remarks>
public static class OrphanRowScan
{
    /// <summary>Rows point at an item that is gone.</summary>
    private const int RankViolations = 0;

    /// <summary>The relation was checked over a populated table and is intact.</summary>
    private const int RankClean = 1;

    /// <summary>A foreign key is declared but the table is empty, so the check could not fail.</summary>
    private const int RankHollow = 2;

    /// <summary>No foreign key is declared, so nothing was checked.</summary>
    private const int RankNotChecked = 3;

    /// <summary>
    /// Lists every foreign key of the database and the state it is in.
    /// </summary>
    /// <param name="context">The session, progress and options.</param>
    /// <returns>One row per foreign key, the damaged ones first.</returns>
    public static IReadOnlyList<IScanRow> Run(ScanContext context)
    {
        var lang = context.Session.Lang;
        var state = context.State;

        // Database half only - see the class remarks for why the other one cannot exist here.
        var fallbacks = new List<ScanFallback>();
        var found = PluginRoute.FetchSingle<OrphanFinding>(
            context.Session.Client, "OrphanRows", context.Options.FirstStage, fallbacks);
        state.Fallbacks = fallbacks;

        // Null is not an empty result, and on this tab the difference is the whole point: a
        // route that could not answer must not render as a database without orphans.
        if (found is null)
        {
            return [];
        }

        state.Total = Math.Max(found.Count, 1);
        state.Done = 0;

        // The cell for a relation nobody checked. Deliberately not "0" - that is the claim the
        // tab exists to avoid making.
        var notChecked = lang.T("TabOrphansNotChecked");

        var rows = new List<OrphanRow>(found.Count);

        foreach (var f in found)
        {
            state.Advance();

            var rank = RankOf(f.RowCount, f.TableRows);

            rows.Add(new OrphanRow(
                Group: GroupKeyOf(rank),
                Rank: rank,
                Table: f.Table ?? string.Empty,
                Column: f.Column ?? string.Empty,
                Parent: f.Parent ?? string.Empty,
                Rows: f.RowCount?.ToString(CultureInfo.InvariantCulture) ?? notChecked,
                TableRows: f.TableRows?.ToString(CultureInfo.InvariantCulture) ?? notChecked,
                Keys: f.DeclaredForeignKeys.ToString(CultureInfo.InvariantCulture),
                Violations: f.RowCount ?? 0));
        }

        // Until here Group holds the language KEY: the heading carries the count, and the count
        // is only known once every relation has been seen.
        var perGroup = rows.GroupBy(r => r.Group, StringComparer.Ordinal)
            .ToDictionary(g => g.Key, g => g.Count(), StringComparer.Ordinal);

        return rows
            .OrderBy(r => r.Rank)
            .ThenByDescending(r => r.Violations)
            .ThenBy(r => r.Table, StringComparer.Ordinal)
            .ThenBy(r => r.Column, StringComparer.Ordinal)
            .Select(r => r with
            {
                Group = lang.T(r.Group, perGroup[r.Group]),
                GroupFormat = lang.T(r.Group, GroupHeading.CountSlot),
                GroupTotal = perGroup[r.Group]
            })
            .Cast<IScanRow>()
            .ToList();
    }

    /// <summary>Sorts a relation into one of the four states.</summary>
    /// <param name="rowCount">What the route reported: null when nothing was checked.</param>
    /// <param name="tableRows">The table's size, or null against a plugin that does not send it.</param>
    /// <returns>The rank of the group it belongs in.</returns>
    /// <remarks>
    /// An unknown table size falls through to the plain clean group rather than to hollow. Both
    /// wrong answers are possible here and they do not cost the same: calling a populated table
    /// hollow would retract a genuine finding, while missing a hollow one leaves a zero that
    /// merely says less than it seems to.
    /// </remarks>
    private static int RankOf(int? rowCount, int? tableRows)
    {
        if (rowCount is null)
        {
            return RankNotChecked;
        }

        if (rowCount.Value > 0)
        {
            return RankViolations;
        }

        return tableRows == 0 ? RankHollow : RankClean;
    }

    /// <summary>Names the heading for a rank.</summary>
    /// <param name="rank">Which state the relation is in.</param>
    /// <returns>The language key, still to be filled with a count.</returns>
    private static string GroupKeyOf(int rank) => rank switch
    {
        RankViolations => "TabOrphansGroupViolations",
        RankClean => "TabOrphansGroupClean",
        RankHollow => "TabOrphansGroupHollow",
        _ => "TabOrphansGroupNotChecked"
    };

    /// <summary>One row of <c>/JFLint/OrphanRowsDB</c>.</summary>
    private sealed class OrphanFinding
    {
        public string? Table { get; set; }

        public string? Column { get; set; }

        public string? Parent { get; set; }

        /// <summary>Gets or sets the violations; null means the relation was not checkable.</summary>
        public int? RowCount { get; set; }

        /// <summary>Gets or sets the table's size; null against a plugin older than 11.27/12.27.</summary>
        public int? TableRows { get; set; }

        public int DeclaredForeignKeys { get; set; }
    }
}
