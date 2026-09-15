#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;

namespace JfLint.Scans;

/// <summary>
/// One image whose database rows disagree with what a single image should look like.
/// </summary>
/// <param name="Group">The finished heading for the kind of fault.</param>
/// <param name="Rank">Which heading comes first; worst on top.</param>
/// <param name="Title">The item the image belongs to.</param>
/// <param name="ItemType">Movie, Series, Person and so on.</param>
/// <param name="ImageType">Primary, Backdrop, Logo, …</param>
/// <param name="Rows">How many database rows this one image has.</param>
/// <param name="File">The path as the server reports it, expanded.</param>
/// <param name="ItemId">The item the image hangs off.</param>
public sealed record ImageRow(
    string Group,
    int Rank,
    string Title,
    string ItemType,
    string ImageType,
    string Rows,
    string File,
    string ItemId) : IScanRow
{
    /// <summary>Gets null: this tab groups once, by the kind of fault.</summary>
    public string? Group2 => null;

    /// <summary>Gets false: this tab has no placeholders.</summary>
    public bool IsPlaceholder => false;

    /// <summary>Gets the heading with its count left open, for redrawing under a filter.</summary>
    public string? GroupFormat { get; init; }

    /// <summary>Gets how many rows the group holds before any filter.</summary>
    public int GroupTotal { get; init; }
}

/// <summary>
/// Image rows that are duplicated, dimensionless, or missing their blurhash.
/// </summary>
/// <remarks>
/// <para>
/// All three come out of one plugin route, because all three are questions about the
/// <c>BaseItemImageInfos</c> table rather than about a file. The duplicate check is the reason
/// the route exists: <c>BaseItemDto.ImageTags</c> is a dictionary keyed by image type, so over
/// HTTP a row that exists 65,536 times looks exactly like one that exists once. Measured on
/// this library the day the tab was written: 1 duplicate, 1 image without dimensions, 70
/// without a blurhash.
/// </para>
/// <para>
/// Why duplicates are worth a tab at all: in jellyfin/jellyfin#17192 one movie had 262,144 rows
/// for four real images, and cleaning them up made that user's library scan fast again. Nothing
/// on the read path folds them - <c>BaseItemMapper</c> does a plain <c>Select</c> over the
/// entity's images and every row carries its own primary key - so they accumulate silently and
/// cost on every save.
/// </para>
/// <para>
/// A FINDING IS ONE PER IMAGE, NOT ONE PER ROW. <see cref="ImageRow.Rows"/> says how many rows
/// the finding covers, so the sum of that column within a group is the row count and the number
/// of rows on screen is not. Setting a <c>COUNT(*)</c> over the table beside the number of
/// findings and reading the difference as missing rows is the natural mistake - it cost this
/// author an afternoon.
/// </para>
/// <para>
/// One blind spot, shared by both halves of the route and worth knowing before the tab is read
/// as complete: an image row whose <c>ItemId</c> names an item that no longer exists is
/// invisible to both. The foreign key cascades, but SQLite only enforces it when the connection
/// says so, and a table rebuild runs with enforcement off - so orphans survive such a window
/// permanently. Measured on this server: 11,920 of 130,837 rows, 9.1 %, six of which would
/// otherwise have appeared here.
/// </para>
/// </remarks>
public static class ImageScan
{
    /// <summary>
    /// What each kind is called on the tab, and how severe it is.
    /// </summary>
    /// <remarks>
    /// The wire values are <c>const string</c> = <c>nameof(...)</c> in the plugin, so the name
    /// IS the value and there is no integer mapping that could be renumbered underneath these
    /// keys. Duplicated ranks first because it is the one that grows without bound and slows
    /// every save; a missing blurhash costs one decode per scan and nothing else.
    /// </remarks>
    private static readonly Dictionary<string, (string Key, int Rank)> Kinds =
        new(StringComparer.Ordinal)
        {
            ["ImageRowDuplicated"] = ("TabImagesGroupDuplicated", 0),
            ["ImageWithoutDimensions"] = ("TabImagesGroupNoDimensions", 1),
            ["ImageWithoutBlurhash"] = ("TabImagesGroupNoBlurhash", 2)
        };

    /// <summary>
    /// Lists every image whose rows are duplicated or incomplete.
    /// </summary>
    /// <param name="context">The session, progress and options.</param>
    /// <returns>One row per image per fault, worst group first.</returns>
    public static IReadOnlyList<IScanRow> Run(ScanContext context)
    {
        var lang = context.Session.Lang;
        var state = context.State;

        // The usual three stages. Both halves exist here, unlike MediaInfo: images are reachable
        // in bulk and nothing on the read path collapses duplicate rows, so the library half is
        // a real cross-check rather than a slower transport of the same query. Measured on this
        // library: 1.4 s for the database half against 14.6 s for the library one, identical row
        // for row on ItemId|ImageType|Path|Kind.
        var fallbacks = new List<ScanFallback>();
        var found = PluginRoute.Fetch<ImageFinding>(
            context.Session.Client, "ImageInfo", context.Options.FirstStage, fallbacks);
        state.Fallbacks = fallbacks;

        // Null is not an empty result. A route that could not answer must not render as a clean
        // bill of health - the fallback list above is what the tab shows instead, and it is the
        // whole reason this check does not need an "unavailable" flag of its own.
        if (found is null)
        {
            return [];
        }

        state.Total = Math.Max(found.Count, 1);
        state.Done = 0;

        var rows = new List<ImageRow>(found.Count);

        foreach (var f in found)
        {
            state.Advance();

            // A kind this build does not know is reported rather than dropped. The plugin can
            // add one without asking, and a silently ignored finding is worse than an ugly one:
            // it would make the tab look complete while hiding a category.
            if (!Kinds.TryGetValue(f.Kind ?? string.Empty, out var kind))
            {
                kind = ("TabImagesGroupOther", 3);
                Log.Warn("ImageScan: unknown kind \"" + (f.Kind ?? "(null)") + "\"");
            }

            rows.Add(new ImageRow(
                Group: kind.Key,
                Rank: kind.Rank,
                Title: f.ItemName ?? string.Empty,
                ItemType: f.ItemType ?? string.Empty,
                ImageType: f.ImageType ?? string.Empty,
                Rows: f.RowCount.ToString(CultureInfo.InvariantCulture),
                File: f.Path ?? string.Empty,
                ItemId: f.ItemId ?? string.Empty));
        }

        // Until here Group holds the language KEY: the heading carries the count, and the count
        // is only known once every finding has been seen.
        var perGroup = rows.GroupBy(r => r.Group, StringComparer.Ordinal)
            .ToDictionary(g => g.Key, g => g.Count(), StringComparer.Ordinal);

        return rows
            .OrderBy(r => r.Rank)
            .ThenByDescending(r => ParseRows(r.Rows))
            .ThenBy(r => r.Title, StringComparer.CurrentCultureIgnoreCase)
            .Select(r => r with
            {
                Group = lang.T(r.Group, perGroup[r.Group]),
                GroupFormat = lang.T(r.Group, GroupHeading.CountSlot),
                GroupTotal = perGroup[r.Group]
            })
            .Cast<IScanRow>()
            .ToList();
    }

    /// <summary>Reads the row count back for ordering.</summary>
    /// <param name="value">The cell.</param>
    /// <returns>The number, or 0 when it cannot be read.</returns>
    private static int ParseRows(string value)
        => int.TryParse(value, NumberStyles.Integer, CultureInfo.InvariantCulture, out var n) ? n : 0;

    /// <summary>One row of <c>/JFLint/ImageInfo</c> and <c>/JFLint/ImageInfoDB</c>.</summary>
    private sealed class ImageFinding
    {
        public string? ItemId { get; set; }

        public string? ItemName { get; set; }

        public string? ItemType { get; set; }

        public string? ImageType { get; set; }

        public string? Path { get; set; }

        public int RowCount { get; set; }

        public string? Kind { get; set; }
    }
}
