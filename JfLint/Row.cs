#nullable enable

using System.Collections.Generic;

namespace JfLint;

/// <summary>
/// One library entry a row stands for, and would remove.
/// </summary>
/// <param name="Id">Its Jellyfin id.</param>
/// <param name="Type">Series, Season, Episode, Movie or Folder.</param>
/// <param name="Name">What it is called.</param>
/// <param name="Path">The path as Jellyfin stores it.</param>
/// <param name="WinPath">The same path translated for this machine, or null if unmapped.</param>
/// <remarks>
/// The <paramref name="WinPath"/> is what gets re-checked against the disk immediately
/// before anything is deleted. The gap between "the scan said it was gone" and "delete it"
/// can be minutes, and a folder can come back in that time.
/// </remarks>
public sealed record Victim(string Id, string Type, string Name, string Path, string? WinPath);

/// <summary>
/// What the window needs from a row, whatever shape the rest of it has.
/// </summary>
/// <remarks>
/// <para>
/// There is more than one kind of row and there was always going to be. The findings tabs
/// all show series/finding/path under one group heading; the missing-episode tab shows an
/// episode code, a title and an air date under TWO - series, then season. Forcing both into
/// one class would mean a class that is the union of every tab's columns, and by the
/// eleventh tab that is twenty properties of which each tab uses four.
/// </para>
/// <para>
/// So each shape is its own small type and they agree on this much: which group or groups
/// the row belongs under, and whether it is a real finding. WPF binds columns by property
/// name at runtime, so nothing else has to be shared.
/// </para>
/// </remarks>
public interface IScanRow
{
    /// <summary>Gets the outermost group heading.</summary>
    string Group { get; }

    /// <summary>Gets the second-level heading, or null when the tab groups once.</summary>
    string? Group2 { get; }

    /// <summary>Gets the order the groups are meant to appear in, lowest first.</summary>
    /// <remarks>
    /// Here rather than only on <see cref="Row"/> because the window needs it while sorting.
    /// A grouped view orders its groups by the sort that is applied to it, so clicking a
    /// column header used to move the second group above the first - errors below warnings,
    /// the harmless folders above the broken ones. The grid now sorts by this first and by
    /// the clicked column second, which keeps the groups where the scan put them and sorts
    /// WITHIN them.
    /// <para>
    /// A tab whose groups have no intended order leaves it at 0 for every row; the sort is
    /// then a no-op and the groups follow the column, which is what one wants there.
    /// </para>
    /// </remarks>
    int Rank { get; }

    /// <summary>
    /// Gets a value indicating whether this row only holds an empty group open.
    /// </summary>
    bool IsPlaceholder { get; }

    /// <summary>
    /// Gets this row's group heading with the count left out, or null when the scan does not
    /// count that group.
    /// </summary>
    /// <remarks>
    /// <para>
    /// <see cref="Group"/> is the finished sentence and stays the grouping key: stable, and
    /// what everything else already matches and searches on. This is the same sentence with
    /// <see cref="GroupHeading.CountSlot"/> where the number goes, so the number can be
    /// settled when the heading is drawn rather than when the scan ran - which is the only
    /// way "Errors (14)" can read "Errors (1/14)" once a search has hidden thirteen of them.
    /// </para>
    /// <para>
    /// Defaulted here rather than declared on every row type. Six types implement this
    /// interface and two of them count their groups; the other four would each carry four
    /// members returning nothing, which is four more places for the next one to be forgotten.
    /// </para>
    /// </remarks>
    string? GroupFormat => null;

    /// <summary>Gets how many rows the group holds before any filter.</summary>
    int GroupTotal => 0;

    /// <summary>Gets the same for the second grouping level, where a tab has one.</summary>
    string? Group2Format => null;

    /// <summary>Gets how many rows that second-level group holds before any filter.</summary>
    int Group2Total => 0;
}

/// <summary>
/// One finding, in the shape every findings tab binds to.
/// </summary>
/// <remarks>
/// <para>
/// The field set is not new - it is the row the PowerShell scans have always produced, and
/// <c>..\tmp\check-scans.ps1</c> asserts exactly these names. Keeping them identical is what
/// lets the existing harness judge a ported check without being rewritten for it.
/// </para>
/// <para>
/// The one thing worth knowing: a row is either a real finding or a placeholder. A group
/// with nothing in it still has to appear - "Errors (0)" is an answer, an absent header is
/// a question - so the scan emits a placeholder row for it, and everything that counts
/// findings has to skip those.
/// </para>
/// </remarks>
public sealed class Row : IScanRow
{
    /// <summary>Gets null: the findings tabs group once.</summary>
    public string? Group2 => null;

    /// <summary>
    /// Gets or sets which tab this row belongs to, when its scan fills more than one.
    /// Empty means the scan's only tab.
    /// </summary>
    public string TabKey { get; set; } = string.Empty;

    /// <summary>Gets or sets the group header this row sits under.</summary>
    public string Group { get; set; } = string.Empty;

    /// <summary>
    /// Gets or sets the same header with the count left out, or null.
    /// </summary>
    /// <remarks>
    /// Set by the scans that count their groups, alongside <see cref="GroupTotal"/>. Left
    /// null by the ones that do not, and then the heading is <see cref="Group"/> unchanged -
    /// so a scan that never learns about this keeps working exactly as it did.
    /// </remarks>
    public string? GroupFormat { get; set; }

    /// <summary>Gets or sets how many rows the group holds before any filter.</summary>
    public int GroupTotal { get; set; }

    /// <summary>Gets or sets the left column - the series, or whatever names the row.</summary>
    public string Series { get; set; } = string.Empty;

    /// <summary>Gets or sets the finding itself, in the window's language.</summary>
    public string Finding { get; set; } = string.Empty;

    /// <summary>Gets or sets the sort key within the group. Not shown.</summary>
    public string SortKey { get; set; } = string.Empty;

    /// <summary>Gets or sets a path this row points at, or empty. Double-click opens it.</summary>
    public string JellyfinFolder { get; set; } = string.Empty;

    /// <summary>
    /// Gets or sets the further paths this row's number counts, beyond <see cref="JellyfinFolder"/>.
    /// </summary>
    /// <remarks>
    /// Empty on every row whose finding is about one folder, which is most of them. A row that
    /// rolls several folders up - one series, several release folders - states their SUM, and a
    /// sum next to a single path is a plausible number about a folder that does not hold that
    /// many. The grid still shows the first; the diagnosis prints all of them, so the reader can
    /// see what the number was added up from.
    /// </remarks>
    public IReadOnlyList<string> MoreFolders { get; set; } = [];

    /// <summary>
    /// Gets or sets what a "checked &amp; OK" decision about this row is filed under.
    /// </summary>
    /// <remarks>
    /// Empty on every tab that has no such list, which is most of them. Where it is set it has
    /// to be STABLE - not the item id, which a rebuilt entry loses, and not the path, which a
    /// series with nine release folders does not have one of.
    /// </remarks>
    public string DecisionKey { get; set; } = string.Empty;

    /// <summary>
    /// Gets or sets a second key to recognise the row by when <see cref="DecisionKey"/> misses.
    /// </summary>
    /// <remarks>
    /// A primary key can change under a stored decision - correcting a wrong provider id does
    /// it, and so does adding a customid, which promotes the grouping key from Tvdb to Custom.
    /// The fallback is checked only after the primary misses, and the entry is then re-keyed to
    /// the current one. It is used only where it is UNAMBIGUOUS in the current findings, so a
    /// name shared by three different series cannot attach one series' decision to another.
    /// </remarks>
    public string FallbackKey { get; set; } = string.Empty;

    /// <summary>Gets or sets why this row was judged fine. Empty until it is marked.</summary>
    public string Reason { get; set; } = string.Empty;

    /// <summary>Gets or sets the day it was marked, <c>yyyy-MM-dd</c>.</summary>
    public string Added { get; set; } = string.Empty;

    /// <summary>
    /// Gets or sets a value indicating whether this row is a stored decision the scan no
    /// longer returns.
    /// </summary>
    public bool IsMissing { get; set; }

    /// <summary>
    /// Gets or sets the coarse rank a tab's rows are ordered by, before <see cref="SortKey"/>.
    /// </summary>
    /// <remarks>
    /// <para>
    /// It is also what the groups are derived from: errors before warnings in the server log,
    /// folders before files in "gone from disk". A scan that has one group leaves it at 0.
    /// </para>
    /// <para>
    /// Called <c>Sort1</c> in the PowerShell version, which named it after its position in a
    /// <c>Sort-Object</c> list - the same habit as <c>Grid4</c> and <c>Split4Top</c>, and it
    /// tells a reader nothing. Renamed here rather than later because the XAML is about to
    /// bind to it.
    /// </para>
    /// </remarks>
    public int Rank { get; set; }

    /// <summary>
    /// Gets or sets a value indicating whether this row only holds an empty group open.
    /// </summary>
    public bool IsPlaceholder { get; set; }

    /// <summary>
    /// Gets or sets a value indicating whether this row gets the shaded background.
    /// </summary>
    /// <remarks>
    /// It alternates per GROUP, not per row: the copies of one episode then share a
    /// background and what belongs together is visible without reading the numbers. Zebra
    /// striping per row would say the opposite of what is true.
    /// </remarks>
    public bool Shade { get; set; }

    /// <summary>
    /// Gets or sets everything this row stands for, deepest first and the row itself last.
    /// </summary>
    /// <remarks>
    /// That order is what a removal needs: children before their parent, one call each.
    /// Deleting the parent in one go takes the children with it in a single batch, which is
    /// the exact case that trips jellyfin/jellyfin#16120 on 10.11.x - and a delete that
    /// failed halfway is what made this check exist in the first place.
    /// </remarks>
    public IReadOnlyList<Victim> Victims { get; set; } = [];

    /// <summary>
    /// Gets or sets a value indicating whether this row exists only in the server's memory.
    /// </summary>
    /// <remarks>
    /// The database no longer holds it; a user-less query still answers with it because
    /// <c>Folder.QueryRecursive</c> reads the in-memory tree. Deleting such a row cannot work -
    /// there is nothing left to delete - and the cure is to make the server drop its cached
    /// children. A flag rather than a substring of the finding text, because the window has to
    /// act on it and matching on a translated sentence is a trap waiting for the first person
    /// who runs the tool in the other language.
    /// </remarks>
    public bool CacheOnly { get; set; }

    /// <summary>Gets or sets the item this row is about, for the Jellyfin link.</summary>
    /// <remarks>
    /// Separate from <see cref="Victims"/> on purpose. That list is what the removal acts on,
    /// so putting an id there to make "open in Jellyfin" work would put a naming finding one
    /// click away from being deleted. A row can be worth looking at without being a candidate
    /// for removal, and this is the field that says so.
    /// </remarks>
    public string ItemId { get; set; } = string.Empty;
}
