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
    /// Order is the point. Each row already carries its own descendants deepest first,
    /// because <c>DeleteItem</c> hands an item and ALL its recursive children to the
    /// repository in one batch - and that batch is what trips the UserData unique-constraint
    /// bug on 10.11.x. One call per entry, children before parents, avoids it.
    /// </remarks>
    public static List<Victim> Collect(IEnumerable<object?> rows)
    {
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var victims = new List<Victim>();
        foreach (var row in rows)
        {
            if (row is not Row { IsPlaceholder: false } finding)
            {
                continue;
            }

            foreach (var victim in finding.Victims)
            {
                if (!string.IsNullOrEmpty(victim.Id) && seen.Add(victim.Id))
                {
                    victims.Add(victim);
                }
            }
        }

        return victims;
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

            // A parent whose children the scan did not know about. That is the ordinary case
            // rather than an oddity: the rows were collected minutes ago, Jellyfin's own scan
            // has removed the files' entries since, and what is left under the series are the
            // SEASONS and the virtual episodes the missing-episode fetcher keeps making. So
            // ask what is under it now and clear that out first.
            if (status == HttpStatusCode.Conflict)
            {
                var below = ClearBelow(client, victim.Id, ref removed, ref gone, ref failed);
                if (below > 0)
                {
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

    /// <summary>
    /// Removes everything hanging below an entry, deepest first.
    /// </summary>
    /// <param name="client">The server.</param>
    /// <param name="id">The parent.</param>
    /// <param name="removed">Counter for what went.</param>
    /// <param name="gone">Counter for what was not there.</param>
    /// <param name="failed">Counter for what refused.</param>
    /// <returns>How many entries were found below it.</returns>
    /// <remarks>
    /// <para>
    /// Level by level with FLAT queries, never <c>Recursive=true</c>: a recursive query hides
    /// virtual children - measured on a series whose only child was a virtual season, where
    /// recursive answered 0 and the flat query answered 1. A "0 children" that is wrong is
    /// worse here than a slower walk, because it is the answer that made the parent look
    /// undeletable for no reason.
    /// </para>
    /// <para>
    /// And in passes, because emptying a season makes the missing-episode fetcher create new
    /// virtual episodes: the subtree grows while it is being taken apart. Three passes, then
    /// give up - a cap rather than a promise, since the fetcher can always win a race.
    /// </para>
    /// </remarks>
    private static int ClearBelow(
        JellyfinClient client, string id, ref int removed, ref int gone, ref int failed)
    {
        var found = 0;
        for (var pass = 0; pass < 3; pass++)
        {
            var children = Children(client, id);
            if (children.Count == 0)
            {
                break;
            }

            found += children.Count;
            foreach (var child in children)
            {
                // Depth first: a season has episodes under it, and the same conflict would
                // otherwise happen one level down.
                ClearBelow(client, child.Id, ref removed, ref gone, ref failed);

                var status = client.Delete("/JFLint/DeleteItemKeepFile/" + child.Id);
                switch (status)
                {
                    case HttpStatusCode.OK or HttpStatusCode.NoContent:
                        removed++;
                        Log.Info("removed " + child.Type + " " + child.Id + " (" + child.Name + ")");
                        break;

                    case HttpStatusCode.NotFound or HttpStatusCode.Gone:
                        gone++;
                        break;

                    default:
                        failed++;
                        Log.Err("could not remove " + child.Type + " " + child.Id + ": " + (int)status + " " + status);
                        break;
                }
            }
        }

        return found;
    }

    /// <summary>The direct children of an entry, as the server has them now.</summary>
    /// <param name="client">The server.</param>
    /// <param name="id">The parent.</param>
    /// <returns>The children, or an empty list when the query fails.</returns>
    private static IReadOnlyList<Child> Children(JellyfinClient client, string id)
    {
        try
        {
            return client.GetJson<ChildList>("/Items?ParentId=" + id).Items ?? [];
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
        var stack = new StackPanel { Margin = new Thickness(16) };

        stack.Children.Add(new TextBlock
        {
            Text = lang.T("RemoveIntro", victims.Count),
            TextWrapping = TextWrapping.Wrap,
            Margin = new Thickness(0, 0, 0, 10)
        });

        if (blocked.Count > 0)
        {
            stack.Children.Add(new TextBlock
            {
                Text = lang.T("RemoveWarnExists", blocked.Count),
                TextWrapping = TextWrapping.Wrap,
                Foreground = Brushes.Firebrick,
                FontWeight = FontWeights.Bold,
                Margin = new Thickness(0, 0, 0, 10)
            });
        }

        var list = new ListBox { Height = 260, Margin = new Thickness(0, 0, 0, 10) };
        foreach (var victim in blocked.Count > 0 ? blocked : victims)
        {
            list.Items.Add(victim.Type + "  " + (string.IsNullOrEmpty(victim.Path) ? victim.Name : victim.Path));
        }

        stack.Children.Add(list);

        stack.Children.Add(new TextBlock
        {
            Text = lang.T("RemoveRoutePluginOnly"),
            TextWrapping = TextWrapping.Wrap,
            Foreground = Brushes.DimGray,
            Margin = new Thickness(0, 0, 0, 12)
        });

        var ok = new Button
        {
            Content = lang.T("RemoveBtnOk"),
            Padding = new Thickness(16, 4, 16, 4),
            Margin = new Thickness(0, 0, 8, 0),
            IsDefault = true,
            IsEnabled = blocked.Count == 0
        };
        var cancel = new Button
        {
            Content = lang.T("RemoveBtnCancel"),
            Padding = new Thickness(16, 4, 16, 4),
            IsCancel = true
        };

        var buttons = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right };
        buttons.Children.Add(ok);
        buttons.Children.Add(cancel);
        stack.Children.Add(buttons);

        var dialog = new Window
        {
            Title = lang.T("RemoveTitle"),
            Owner = owner,
            WindowStartupLocation = WindowStartupLocation.CenterOwner,
            SizeToContent = SizeToContent.Height,
            Width = 900,
            ResizeMode = ResizeMode.CanResize,
            ShowInTaskbar = false,
            Content = stack,

            // The same transform the window uses, not a copy - a dialog is its own window and
            // would otherwise sit at 100 % beside content scaled to 140 %.
            LayoutTransform = zoom
        };

        ok.Click += (_, _) => { dialog.DialogResult = true; };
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
