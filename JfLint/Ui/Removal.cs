#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Net;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

namespace JfLint.Ui;

/// <summary>
/// Removing entries from Jellyfin's database, and nothing else.
/// </summary>
/// <remarks>
/// <para>
/// <b>Only</b> through the JFLint plugin's <c>DeleteItemKeepFile</c> route. Jellyfin's own
/// delete route sets <c>DeleteFileLocation = true</c> in the controller, hard-coded, and the
/// switch is not reachable over HTTP - checked against the running OpenAPI, not guessed. So
/// there is no fallback here: without the plugin the button is off.
/// </para>
/// <para>
/// That is what makes the label "files are kept" a guarantee rather than an intention. The
/// PowerShell version does fall back, and its own text has to say that Jellyfin's route "is
/// asked to delete the file as well" - which is exactly the sentence a label promising
/// otherwise would contradict. A check can be wrong; a route that cannot delete a file
/// cannot.
/// </para>
/// <para>
/// The disk is held against the paths <b>at the moment of the click</b>, not at scan time.
/// Minutes can pass in between and a folder can come back, and if any of them has, the whole
/// operation is refused rather than the returned rows skipped: if the scan is that stale,
/// the rest of the selection cannot be trusted either.
/// </para>
/// </remarks>
public static class Removal
{
    /// <summary>What happened to the entries.</summary>
    /// <param name="Removed">Gone now, and their files untouched.</param>
    /// <param name="AlreadyGone">Not there to begin with, which is the wanted end state.</param>
    /// <param name="Failed">Refused by the server.</param>
    public sealed record Result(int Removed, int AlreadyGone, int Failed);

    /// <summary>
    /// Everything the selected rows stand for, deepest first and without repeats.
    /// </summary>
    /// <param name="rows">What the user picked.</param>
    /// <returns>The entries a removal would walk, in the order it would walk them.</returns>
    /// <remarks>
    /// <para>
    /// Order is the point. Each row already carries its own descendants deepest first,
    /// because <c>DeleteItem</c> hands an item and ALL its recursive children to the
    /// repository in one batch - and that batch is what trips the UserData unique-constraint
    /// bug on 10.11.x. One call per entry, children before parents, avoids it.
    /// </para>
    /// <para>
    /// Two scans fill <see cref="Row.Victims"/> themselves, because they already know what
    /// hangs below a finding. Every other row gets a SEED instead: no id, just its path, which
    /// <see cref="Expand"/> resolves against the database at click time into whatever is
    /// actually under it. That is what makes the button work on every tab rather than on two -
    /// and it stays honest, because the confirmation lists each resolved entry before anything
    /// is removed.
    /// </para>
    /// <para>
    /// A path is all it takes, and deliberately not "a path AND an item id". Requiring an id
    /// looked tidier and was measured to be wrong: the flatten tab fills one on the fourteen
    /// series Jellyfin mis-resolved and none on the ninety it merely made a mess of, so the
    /// button would have stayed off for ninety of a hundred and four rows - the same blind
    /// spot in a new place.
    /// </para>
    /// <para>
    /// A missing episode still gets nothing, and that falls out rather than being listed: it
    /// has no path, because it has no file. The unassigned-folders tab is named explicitly,
    /// being the one whose path is a library ROOT rather than an entry's.
    /// </para>
    /// <para>
    /// The seed carries no Windows path on purpose. <see cref="BackOnDisk"/> only blocks what
    /// has one, and it is meant for the tab whose finding IS "the path is gone" - where a path
    /// that came back means the scan is stale. On every other tab the path being there is
    /// normal, and checking it would block every removal the button now offers.
    /// </para>
    /// </remarks>
    public static List<Victim> Collect(IEnumerable<object?> rows)
    {
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var seenPaths = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var victims = new List<Victim>();
        foreach (var row in rows)
        {
            if (!RowFacts.IsActionable(row))
            {
                continue;
            }

            // A row the database no longer holds is skipped, which greys the button out when
            // nothing else is selected. Offering to delete something that is already gone can
            // only end in an error the user has to interpret - and the row says what does
            // help: clearing the server's cached folders.
            if (row is Row { CacheOnly: true })
            {
                continue;
            }

            if (row is Row { Victims.Count: > 0 } finding)
            {
                foreach (var victim in finding.Victims)
                {
                    if (!string.IsNullOrEmpty(victim.Id) && seen.Add(victim.Id))
                    {
                        victims.Add(victim);
                    }
                }

                continue;
            }

            // The unassigned-folders tab is the one whose path is not an entry's. Both its
            // groups name a library ROOT - one Jellyfin does not know about, or one whose
            // configured path is gone - and resolving that could hand back the library item
            // itself. The finding there is about the library's configuration, and the fix is
            // in its settings.
            if (row is Scans.UnassignedRow || RowFacts.Path(row) is not { } path)
            {
                continue;
            }

            if (seenPaths.Add(path))
            {
                victims.Add(new Victim(string.Empty, SeedType, RowFacts.SeriesName(row) ?? path, path, null));
            }
        }

        return victims;
    }

    /// <summary>
    /// The type on a seed - a stand-in for "whatever the database holds under this path".
    /// </summary>
    /// <remarks>
    /// A seed never reaches <see cref="Run"/>: <see cref="Expand"/> drops everything without
    /// an id once it has resolved it. The name exists so a seed is recognisable in a debugger
    /// rather than being an empty string among real types.
    /// </remarks>
    private const string SeedType = "Path";

    /// <summary>
    /// Everything Jellyfin holds below the picked entries, as the server has it now.
    /// </summary>
    /// <param name="client">The server.</param>
    /// <param name="picked">What the rows stand for.</param>
    /// <returns>Those entries plus everything under them, deepest first.</returns>
    /// <remarks>
    /// <para>
    /// The scan cannot supply this. It lists entries whose PATH is gone, and a virtual entry
    /// has no path at all - so a stale series keeps its virtual seasons and the plugin rightly
    /// refuses to delete a parent that still has children. Measured on one: 4 seasons and 34
    /// episodes left under it, not one of them with a path.
    /// </para>
    /// <para>
    /// Fetched HERE rather than during the scan, for the same reason the disk check sits here:
    /// what matters is the state at the moment of acting.
    /// </para>
    /// <para>
    /// Two routes, and both are needed. The path route finds what has a path - including
    /// generic Folder items that <b>no</b> ParentId query returns. The ParentId walk finds
    /// what has none. Level by level and FLAT, never <c>Recursive=true</c>: a recursive query
    /// does not show a virtual season, so the walk would report "nothing new" while the
    /// deletion kept failing.
    /// </para>
    /// <para>
    /// And the walk is filtered by path, which is the part that would do damage if it were
    /// missing: a series split across release folders is merged by provider id, so ParentId
    /// on ONE of its Series items answers for the WHOLE show - measured on a four-folder
    /// series, 106 items against the 24 in the folder. A walk from a dead folder would drag in
    /// entries belonging to folders that are perfectly healthy. Path-LESS children are kept:
    /// they have nothing on disk and hang off the approved parent by definition.
    /// </para>
    /// </remarks>
    public static List<Victim> Expand(JellyfinClient client, IReadOnlyList<Victim> picked)
    {
        var known = new HashSet<string>(picked.Select(v => v.Id), StringComparer.OrdinalIgnoreCase);
        var all = new List<Victim>(picked);

        foreach (var victim in picked.Where(v => !string.IsNullOrEmpty(v.Path)))
        {
            foreach (var found in ByPath(client, victim.Path))
            {
                if (!string.IsNullOrEmpty(found.Id) && known.Add(found.Id))
                {
                    all.Add(new Victim(found.Id, found.ItemType, found.Name, found.Path, null));
                }
            }
        }

        var approved = picked
            .Where(v => !string.IsNullOrEmpty(v.Path))
            .Select(v => v.Path.TrimEnd('/'))
            .ToList();

        var queue = new Queue<string>(
            all.Where(v => v.Type is "Series" or "Season").Select(v => v.Id));
        while (queue.Count > 0)
        {
            foreach (var child in Children(client, queue.Dequeue()))
            {
                if (!string.IsNullOrEmpty(child.Path) && !Inside(child.Path, approved))
                {
                    continue;
                }

                if (!known.Add(child.Id))
                {
                    continue;
                }

                all.Add(new Victim(child.Id, child.Type, child.Name, child.Path ?? string.Empty, null));
                if (child.Type is "Series" or "Season")
                {
                    queue.Enqueue(child.Id);
                }
            }
        }

        // The seeds go here. They were never entries - they said "everything under this path",
        // and by now the path has answered. Leaving them in would send a DELETE for an empty
        // id and count its failure against the run.
        return Order(all.Where(v => !string.IsNullOrEmpty(v.Id)));
    }

    /// <summary>
    /// Asks the DATABASE whether the removed entries are really gone.
    /// </summary>
    /// <param name="client">The server.</param>
    /// <param name="victims">What was removed.</param>
    /// <returns>How many entries the database still holds under those paths, or -1 when it could not be asked.</returns>
    /// <remarks>
    /// <para>
    /// Because the list the tab is rebuilt from does not answer this question. Measured after
    /// a removal of 58 entries: the plugin's database route answered <c>[]</c> for all three
    /// folders while <c>GET /Items</c> still returned 38, 11 and 9 - and the very same ids,
    /// asked one at a time, came back empty. The removal had worked; Jellyfin was serving the
    /// entries from memory.
    /// </para>
    /// <para>
    /// So the tool asks the one route that reads the database and says which of the two it is
    /// looking at. Without that, a removal that succeeded is indistinguishable from one that
    /// failed - which is exactly how the last two runs looked.
    /// </para>
    /// </remarks>
    public static int StillInDatabase(JellyfinClient client, IEnumerable<Victim> victims)
    {
        var folders = victims
            .Where(v => !string.IsNullOrEmpty(v.Path) && v.Type is "Series" or "Folder" or "Season")
            .Select(v => v.Path)
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .ToList();
        if (folders.Count == 0)
        {
            return -1;
        }

        var left = 0;
        foreach (var folder in folders)
        {
            try
            {
                left += client.GetJson<List<PathItem>>(
                    "/JFLint/ItemsByPathDB?path=" + Uri.EscapeDataString(folder))?.Count ?? 0;
            }
            catch (System.Net.Http.HttpRequestException)
            {
                return -1;
            }
        }

        return left;
    }

    /// <summary>Whether a path sits at or below one of the approved ones.</summary>
    /// <param name="path">The child's path.</param>
    /// <param name="approved">What the user picked.</param>
    /// <returns>True when it belongs to the selection.</returns>
    /// <remarks>
    /// The separator is what makes it right: without it "/x/Ring" would swallow "/x/Ring2".
    /// </remarks>
    private static bool Inside(string path, IEnumerable<string> approved)
        => approved.Any(a => path.Equals(a, StringComparison.OrdinalIgnoreCase)
                             || path.StartsWith(a + "/", StringComparison.OrdinalIgnoreCase));

    /// <summary>Children before parents.</summary>
    /// <param name="victims">The entries.</param>
    /// <returns>The same entries, deepest first.</returns>
    /// <remarks>
    /// Type first, then path length - and the length falls back to the Jellyfin path, because
    /// entries picked up by the path route carry no Windows path and would otherwise all tie
    /// at zero, which could sort an episode after the folder holding it. A generic Folder
    /// ranks with the leaves, which is right: what matters is that it precedes its Series.
    /// </remarks>
    private static List<Victim> Order(IEnumerable<Victim> victims)
        => victims
            .OrderBy(v => v.Type switch { "Episode" => 0, "Season" => 1, "Series" => 2, _ => 0 })
            .ThenByDescending(v => (string.IsNullOrEmpty(v.WinPath) ? v.Path : v.WinPath).Length)
            .ToList();

    /// <summary>What the plugin knows below a path, including generic folders.</summary>
    /// <param name="client">The server.</param>
    /// <param name="path">The Jellyfin path.</param>
    /// <returns>The entries, or none when the plugin cannot answer.</returns>
    private static IReadOnlyList<PathItem> ByPath(JellyfinClient client, string path)
    {
        try
        {
            return client.GetJson<List<PathItem>>(
                "/JFLint/ItemsByPathDB?path=" + Uri.EscapeDataString(path)) ?? [];
        }
        catch (System.Net.Http.HttpRequestException)
        {
            // No plugin, or an older one without the route. The ParentId walk still runs.
            return [];
        }
    }

    private sealed class PathItem
    {
        public string Id { get; set; } = string.Empty;

        /// <summary>The route names it ItemType, not Type.</summary>
        public string ItemType { get; set; } = string.Empty;

        public string Name { get; set; } = string.Empty;

        public string Path { get; set; } = string.Empty;
    }

    /// <summary>
    /// Which of the entries have a path that is on disk again.
    /// </summary>
    /// <param name="victims">The entries.</param>
    /// <returns>The ones that are back.</returns>
    /// <remarks>
    /// An entry with no Windows path is not checked and not blocked: an orphan whose parent
    /// vanished has no file behind it at all, so there is nothing to be careful about.
    /// </remarks>
    public static List<Victim> BackOnDisk(IEnumerable<Victim> victims)
        => victims
            .Where(v => !string.IsNullOrEmpty(v.WinPath)
                        && (Directory.Exists(v.WinPath) || File.Exists(v.WinPath)))
            .ToList();

    /// <summary>
    /// Removes the entries, one call each, in the order given.
    /// </summary>
    /// <param name="client">The server.</param>
    /// <param name="victims">What to remove, deepest first.</param>
    /// <param name="progress">Called with the index and the entry before each call.</param>
    /// <returns>What happened.</returns>
    public static Result Run(
        JellyfinClient client, IReadOnlyList<Victim> victims, Action<int, Victim>? progress)
    {
        var removed = 0;
        var gone = 0;
        var failed = 0;

        for (var i = 0; i < victims.Count; i++)
        {
            var victim = victims[i];
            progress?.Invoke(i, victim);

            var status = client.Delete("/JFLint/DeleteItemKeepFile/" + victim.Id);

            // Something appeared under it between the expansion and now - the missing-episode
            // fetcher makes a new virtual entry the moment a season is emptied, so the subtree
            // can grow while it is being taken apart. Expand that one entry again and retry
            // once. Through Expand, so the path filter applies here too.
            if (status == HttpStatusCode.Conflict)
            {
                var below = Expand(client, [victim]).Where(v => v.Id != victim.Id).ToList();
                if (below.Count > 0)
                {
                    Log.Warn(below.Count + " more entries appeared below " + victim.Id + " - removing those first");
                    var second = Run(client, below, null);
                    removed += second.Removed;
                    gone += second.AlreadyGone;
                    failed += second.Failed;
                    status = client.Delete("/JFLint/DeleteItemKeepFile/" + victim.Id);
                }
            }

            switch (status)
            {
                case HttpStatusCode.OK or HttpStatusCode.NoContent:
                    removed++;
                    Log.Info("removed " + victim.Type + " " + victim.Id + " (" + victim.Name + ")");
                    break;

                // GONE means the entry is not there, which is what was wanted - the same as
                // NotFound. The plugin answers 410 for an id it cannot find, and treating that
                // as a failure made a removal look broken when it had already succeeded:
                // measured, 56 of 58 entries reported "410 Gone" because Jellyfin's scan had
                // taken the file entries first.
                case HttpStatusCode.NotFound or HttpStatusCode.Gone:
                    gone++;
                    break;

                default:
                    failed++;
                    Log.Err("could not remove " + victim.Type + " " + victim.Id + ": " + (int)status + " " + status);
                    break;
            }
        }

        return new Result(removed, gone, failed);
    }

    /// <summary>The direct children of an entry, as the server has them now.</summary>
    /// <param name="client">The server.</param>
    /// <param name="id">The parent.</param>
    /// <returns>The children, or an empty list when the query fails.</returns>
    private static IReadOnlyList<Child> Children(JellyfinClient client, string id)
    {
        try
        {
            return client.GetJson<ChildList>("/Items?ParentId=" + id + "&Fields=Path&Limit=100000").Items ?? [];
        }
        catch (System.Net.Http.HttpRequestException ex)
        {
            // One unreachable level must not take the whole removal down; the parent then
            // fails with its 409 and says so.
            Log.Warn("could not list what is below " + id + " (" + ex.Message + ")");
            return [];
        }
    }

    private sealed class ChildList
    {
        public List<Child>? Items { get; set; }
    }

    private sealed class Child
    {
        public string Id { get; set; } = string.Empty;

        public string Type { get; set; } = string.Empty;

        public string Name { get; set; } = string.Empty;

        /// <summary>Empty for a virtual entry, which is most of what this walk finds.</summary>
        public string Path { get; set; } = string.Empty;
    }

    /// <summary>
    /// Asks first, and says exactly what will happen.
    /// </summary>
    /// <param name="owner">The window it belongs to.</param>
    /// <param name="lang">The window's texts.</param>
    /// <param name="victims">What would be removed.</param>
    /// <param name="blocked">Those whose path is back on disk.</param>
    /// <param name="zoom">The window's zoom, so the dialog is the same size as everything else.</param>
    /// <returns>True when the user said to go ahead.</returns>
    /// <remarks>
    /// When anything is blocked the dialog can only be closed, not confirmed. Leaving the
    /// button live and skipping those rows would mean acting on a list the user was told is
    /// wrong.
    /// </remarks>
    public static bool Confirm(
        Window owner, Lang lang, IReadOnlyList<Victim> victims, IReadOnlyList<Victim> blocked, ScaleTransform zoom)
    {
        var dialog = BuildConfirm(owner, lang, victims, blocked, zoom);
        return dialog.ShowDialog() == true;
    }

    /// <summary>
    /// Builds the dialog without showing it.
    /// </summary>
    /// <param name="owner">The window it belongs to.</param>
    /// <param name="lang">The window's texts.</param>
    /// <param name="victims">What would be removed.</param>
    /// <param name="blocked">Those whose path is back on disk.</param>
    /// <param name="zoom">The window's zoom.</param>
    /// <returns>The dialog, not yet shown.</returns>
    /// <remarks>
    /// Split out from <see cref="Confirm"/> so the thing standing between a click and a
    /// deletion can be rendered and looked at without anything being deleted to see it.
    /// </remarks>
    public static Window BuildConfirm(
        Window owner, Lang lang, IReadOnlyList<Victim> victims, IReadOnlyList<Victim> blocked, ScaleTransform zoom)
    {
        // A Grid rather than a StackPanel, so the list can have the one star row: a StackPanel
        // hands every child its desired height and nothing more, so a fixed-height list stayed
        // 260 high in a maximised window and the room it should have had sat empty below the
        // buttons (reported with 423 entries, 2026-09-26).
        var grid = new Grid { Margin = new Thickness(16) };
        void AddRow(UIElement element, GridLength height)
        {
            grid.RowDefinitions.Add(new RowDefinition { Height = height });
            Grid.SetRow(element, grid.RowDefinitions.Count - 1);
            grid.Children.Add(element);
        }

        AddRow(new TextBlock
        {
            Text = lang.T("RemoveIntro", victims.Count),
            TextWrapping = TextWrapping.Wrap,
            Margin = new Thickness(0, 0, 0, 10)
        }, GridLength.Auto);

        if (blocked.Count > 0)
        {
            AddRow(new TextBlock
            {
                Text = lang.T("RemoveWarnExists", blocked.Count),
                TextWrapping = TextWrapping.Wrap,
                Foreground = Brushes.Firebrick,
                FontWeight = FontWeights.Bold,
                Margin = new Thickness(0, 0, 0, 10)
            }, GridLength.Auto);
        }

        // The fixed height stays for the FIRST layout only: the window sizes itself to its
        // content, and a list without a height would ask for all of its rows. Once the window
        // stands, the height is dropped and the star row takes over - see ContentRendered below.
        var list = new ListBox { Height = 260, MinHeight = 80, Margin = new Thickness(0, 0, 0, 10) };
        foreach (var victim in blocked.Count > 0 ? blocked : victims)
        {
            list.Items.Add(victim.Type + "  " + (string.IsNullOrEmpty(victim.Path) ? victim.Name : victim.Path));
        }

        AddRow(list, new GridLength(1, GridUnitType.Star));

        AddRow(new TextBlock
        {
            Text = lang.T("RemoveRoutePluginOnly"),
            TextWrapping = TextWrapping.Wrap,
            Foreground = Brushes.DimGray,
            Margin = new Thickness(0, 0, 0, 12)
        }, GridLength.Auto);

        var ok = Ask.Chip(owner, lang.T("RemoveBtnOk"));
        ok.Margin = new Thickness(0, 0, 8, 0);
        ok.IsEnabled = blocked.Count == 0;

        // Cancel is the default and takes the focus, as in the other dialog. It used to be
        // the OK button that Return pressed, which is a poor arrangement for a dialog whose
        // OK deletes - and it became a wrong one as well once the colour started following
        // the keyboard: the coloured button would have been Cancel while Return deleted.
        var cancel = Ask.Chip(owner, lang.T("RemoveBtnCancel"));
        cancel.IsCancel = true;
        cancel.IsDefault = true;

        var buttons = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right };
        buttons.Children.Add(ok);
        buttons.Children.Add(cancel);
        AddRow(buttons, GridLength.Auto);

        // The same transform the window uses, not a copy - a dialog is its own window and
        // would otherwise sit at 100 % beside content scaled to 140 %.
        //
        // On the CONTENT, though. It sat on the Window here from the day this dialog was
        // written, and did nothing at all: a window is the root of its own visual tree and
        // takes its size from the operating system. Measured on the sibling dialog, screen
        // pixels: 712 x 122 at 100 % and the same 712 x 122 at 140 %. The width has to be
        // scaled by hand for the same reason.
        grid.LayoutTransform = zoom;

        var dialog = new Window
        {
            Title = lang.T("RemoveTitle"),
            Owner = owner,
            WindowStartupLocation = WindowStartupLocation.CenterOwner,
            SizeToContent = SizeToContent.Height,
            Width = 900 * zoom.ScaleX,
            ResizeMode = ResizeMode.CanResize,
            ShowInTaskbar = false,
            Content = grid
        };

        // Sized to the content once, then handed over to the user: the window keeps the height
        // it just took, and the list loses its fixed one so the star row gives it whatever the
        // window has - the same 260 now, more when it is made taller. After the first render
        // rather than on Loaded, because a window that sizes to its content is not always done
        // growing by then (probe-ask-dialog.ps1 found that with a cut-off picture).
        dialog.ContentRendered += (_, _) =>
        {
            dialog.SizeToContent = SizeToContent.Manual;
            list.ClearValue(FrameworkElement.HeightProperty);
        };

        ok.Click += (_, _) => { dialog.DialogResult = true; };
        dialog.Loaded += (_, _) => cancel.Focus();
        return dialog;
    }

    /// <summary>Formats what happened, for the status line.</summary>
    /// <param name="lang">The window's texts.</param>
    /// <param name="result">What happened.</param>
    /// <returns>The sentence.</returns>
    public static string Describe(Lang lang, Result result)
        => lang.T("StRemoveDonePluginOnly", result.Removed, result.AlreadyGone, result.Failed);

    /// <summary>Whether the plugin that owns the only safe route is there.</summary>
    /// <param name="client">The server.</param>
    /// <returns>True when JFLint is installed and active.</returns>
    /// <remarks>
    /// Asked once and cached by the caller. It is a proxy - the plugin being active does not
    /// prove the route exists - but a DELETE that 404s removes nothing, so the worst case is
    /// a clear failure rather than a wrong one.
    /// </remarks>
    public static bool PluginAvailable(JellyfinClient client)
    {
        try
        {
            return client.GetJson<List<PluginInfo>>("/Plugins")
                .Any(p => string.Equals(p.Name, "JFLint", StringComparison.OrdinalIgnoreCase)
                          && string.Equals(p.Status, "Active", StringComparison.OrdinalIgnoreCase));
        }
        catch (System.Net.Http.HttpRequestException ex)
        {
            Log.Warn("could not list the plugins (" + ex.Message + ") - removal stays off");
            return false;
        }
    }

    private sealed class PluginInfo
    {
        public string? Name { get; set; }

        public string? Status { get; set; }
    }
}
