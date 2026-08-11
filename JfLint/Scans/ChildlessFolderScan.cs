#nullable enable

using System;
using System.Collections.Generic;
using System.Linq;

namespace JfLint.Scans;

/// <summary>
/// Folders a library shows that hold nothing at all.
/// </summary>
/// <remarks>
/// <para>
/// A release folder whose video was deleted does not disappear. Anything still lying in it -
/// a <c>checksum.blake2s</c> of a few hundred bytes is the usual case - keeps it a folder on
/// disk, and Jellyfin therefore keeps a <b>Folder</b> item for it with no children. It sits in
/// the library looking like content and is not.
/// </para>
/// <para>
/// Measured on 2026-08-10: 96 of them, 95 holding nothing but the checksum file and one a
/// 9.7 GB release that was never extracted. Both are worth seeing and the check finds them
/// with the same question, which is the reason it asks about children rather than about
/// files: the fault is "the library shows an entry that is empty", and what made it empty
/// differs.
/// </para>
/// <para>
/// Only folders <b>directly under a library</b> count. That is a correctness decision, not a
/// performance one: there are 4,543 Folder items server-wide, and the ones deeper in are
/// resolution folders, per-episode release folders and <c>Subs</c> directories. A subtitle
/// folder holds no library items by design, so a check over all of them would report
/// thousands of folders that are exactly as they should be.
/// </para>
/// <para>
/// No plugin route in front of it, on purpose. <see cref="PluginRoute.Fetch{T}"/> on a route
/// that does not exist records a stage-3 fallback, so every run would raise the warning
/// banner and claim the plugin was broken. When the route arrives this becomes stage 3, the
/// same way the two before it did.
/// </para>
/// </remarks>
public static class ChildlessFolderScan
{
    /// <summary>
    /// Lists the folders a library shows that have nothing inside them.
    /// </summary>
    /// <param name="context">The session, progress and options.</param>
    /// <returns>One row per folder, grouped by library.</returns>
    public static IReadOnlyList<IScanRow> Run(ScanContext context)
    {
        var client = context.Session.Client;
        var lang = context.Session.Lang;
        var state = context.State;

        var libraries = client.GetJson<List<Library>>("/Library/VirtualFolders");
        state.Total = libraries.Count;
        state.Done = 0;

        var rows = new List<Row>();
        foreach (var library in libraries)
        {
            state.Phase = lang.T("TabChildlessPhase", library.Name ?? string.Empty);
            rows.AddRange(InLibrary(context, library, lang));
            state.Advance();
        }

        return Finish(rows, lang);
    }

    /// <summary>
    /// The childless folders of one library.
    /// </summary>
    /// <param name="context">The session.</param>
    /// <param name="library">The library to look at.</param>
    /// <param name="lang">The window's texts.</param>
    /// <returns>Its findings, empty when the library has no folders at the top at all.</returns>
    /// <remarks>
    /// <para>
    /// Two queries rather than one per folder. Asking <c>ParentId=&lt;folder&gt;</c> for each
    /// candidate is the obvious way and it is 124 round trips; fetching the library once with
    /// <c>Fields=ParentId</c> and walking the parent chain answers all of them at once.
    /// </para>
    /// <para>
    /// The condition is <b>nothing below it but folders</b>, not "no children". Those are not
    /// the same, and the difference is a real finding rather than a nicety: one release folder
    /// whose film is gone still holds a <c>Tonspur</c> subfolder, so it has a child and shows
    /// nothing all the same. Counting children says 95, counting what is playable says 96 -
    /// and 96 is what looking at the disk found. The rule needs no list of media types either:
    /// if everything underneath is a folder, there is nothing to play.
    /// </para>
    /// <para>
    /// It cannot be done with <c>Fields=ChildCount</c>. The server does not return that field
    /// for folders - 0 of 4,543 rows carried it - so a filter on it would compare against a
    /// missing value and pass everything, which looks like a perfect measurement and tests
    /// nothing. The same trap as with seasons in <see cref="PerEpisodeFolderScan"/>.
    /// </para>
    /// <para>
    /// The second query only runs when the first found folders. Series libraries have none at
    /// the top, so they cost one small request instead of pulling thirty thousand episodes.
    /// </para>
    /// </remarks>
    private static IEnumerable<Row> InLibrary(ScanContext context, Library library, Lang lang)
    {
        if (string.IsNullOrEmpty(library.ItemId))
        {
            yield break;
        }

        var client = context.Session.Client;
        var top = client.GetJson<ItemsResponse>(
            "/Items?ParentId=" + library.ItemId
            + "&Fields=Path&EnableImages=false&Limit=20000").Items;

        var folders = top
            .Where(i => string.Equals(i.Type, "Folder", StringComparison.Ordinal)
                        && !string.IsNullOrEmpty(i.Id))
            .ToList();
        if (folders.Count == 0)
        {
            yield break;
        }

        var below = client.GetJson<ItemsResponse>(
            "/Items?ParentId=" + library.ItemId
            + "&Recursive=true&Fields=ParentId&EnableImages=false"
            + "&EnableUserData=false&Limit=200000").Items;

        var parentOf = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        foreach (var item in below.Where(i => !string.IsNullOrEmpty(i.Id)
                                              && !string.IsNullOrEmpty(i.ParentId)))
        {
            parentOf[item.Id!] = item.ParentId!;
        }

        // Everything that is not a folder marks its whole line of ancestors as holding
        // something. Walking up from each of those is cheaper than walking down from every
        // candidate, and the depth cap is there because a cycle in the data would otherwise
        // hang the scan rather than report it.
        var holdsSomething = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var item in below.Where(i => !string.Equals(i.Type, "Folder", StringComparison.Ordinal)))
        {
            var id = item.ParentId;
            for (var depth = 0; depth < 64 && !string.IsNullOrEmpty(id); depth++)
            {
                if (!holdsSomething.Add(id!))
                {
                    break;
                }

                id = parentOf.TryGetValue(id!, out var up) ? up : null;
            }
        }

        foreach (var folder in folders.Where(f => !holdsSomething.Contains(f.Id!)))
        {
            yield return new Row
            {
                // The folder itself, so the row opens in Jellyfin. Not a Victim: removing the
                // library entry would change nothing, the folder is still on the disk and the
                // next scan brings it straight back. The fix is on the disk, and a row that
                // cannot be fixed by deleting must not offer to delete.
                ItemId = folder.Id ?? string.Empty,
                Series = folder.Name ?? string.Empty,
                Finding = lang.T("TabChildlessFinding"),
                JellyfinFolder = folder.Path ?? string.Empty,
                Group = lang.T("TabChildlessGroup", library.Name ?? string.Empty),
                SortKey = folder.Name ?? string.Empty
            };
        }
    }

    /// <summary>
    /// Orders the rows and keeps an empty result from showing as nothing at all.
    /// </summary>
    /// <param name="rows">What was found.</param>
    /// <param name="lang">The window's texts.</param>
    /// <returns>The rows to show.</returns>
    /// <remarks>
    /// It returns <c>List&lt;Row&gt;</c> rather than <c>List&lt;IScanRow&gt;</c>, and that is
    /// not a formality. <c>--out</c> serialises each element by its DECLARED type, so a list
    /// declared as the interface writes the three properties the interface has and drops the
    /// finding, the path and the id - which looks like a scan that found nothing worth saying.
    /// Covariance carries the concrete list back through the <c>IReadOnlyList&lt;IScanRow&gt;</c>
    /// the caller wants, so nothing else has to change. The tabs that already do it the other
    /// way get away with it because their checks read the rows in-process.
    /// </remarks>
    private static List<Row> Finish(List<Row> rows, Lang lang)
    {
        var ordered = rows
            .OrderBy(r => r.Group, StringComparer.CurrentCultureIgnoreCase)
            .ThenBy(r => r.SortKey, StringComparer.CurrentCultureIgnoreCase)
            .ToList();

        if (ordered.Count == 0)
        {
            ordered.Add(new Row
            {
                Group = lang.T("TabChildlessGroupEmpty"),
                Finding = lang.T("TabChildlessEmpty"),
                IsPlaceholder = true
            });
        }

        return ordered;
    }

    /// <summary>One library, as <c>/Library/VirtualFolders</c> reports it.</summary>
    private sealed class Library
    {
        public string? Name { get; set; }

        public string? ItemId { get; set; }
    }

    private sealed class ItemsResponse
    {
        public List<Item> Items { get; set; } = [];
    }

    private sealed class Item
    {
        public string? Id { get; set; }

        public string? Name { get; set; }

        public string? Type { get; set; }

        public string? Path { get; set; }

        public string? ParentId { get; set; }
    }
}
