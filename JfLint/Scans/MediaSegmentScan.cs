#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Threading.Tasks;

namespace JfLint.Scans;

/// <summary>
/// One media segment that cannot be right, measured against the file it belongs to.
/// </summary>
/// <param name="Group">The finished heading for the kind of fault.</param>
/// <param name="Rank">Which heading comes first; worst on top.</param>
/// <param name="Kind">Intro, Outro, Preview, Recap or Commercial.</param>
/// <param name="Title">Series and episode, or the movie name.</param>
/// <param name="Start">Where the segment starts, as seconds.</param>
/// <param name="End">Where it ends, as seconds.</param>
/// <param name="Runtime">How long the file actually is, as seconds.</param>
/// <param name="Over">How far past the end it reaches, as seconds, or an empty cell.</param>
/// <param name="File">The file name alone.</param>
/// <param name="Path">The full path as Jellyfin stores it.</param>
/// <param name="ItemId">The item the segment hangs off.</param>
public sealed record SegmentRow(
    string Group,
    int Rank,
    string Kind,
    string Title,
    string Start,
    string End,
    string Runtime,
    string Over,
    string File,
    string Path,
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
/// Media segments that fall outside the runtime of the file they describe.
/// </summary>
/// <remarks>
/// <para>
/// Segments come from a community database, and the timings there belong to whichever cut of
/// an episode that contributor had. Where that is not the cut on this disk, the numbers land
/// somewhere the file does not go. Measured on this library the day the check was written:
/// of 235 segments on 157 episodes, 18 were wrong, and they came in two shapes.
/// </para>
/// <para>
/// The loud one is a <c>Preview</c> that runs from 0,0 s to the last second of the episode -
/// four of fourteen previews did. A client offering "skip preview" would skip the whole
/// episode. The quiet one is an outro reaching past the end of the file, by 53 s up to 884 s;
/// that one costs nothing to play but says the match is to a different release.
/// </para>
/// <para>
/// This is arithmetic on two numbers the server already holds, so it asks no provider and
/// works whether or not a segment plugin is installed. What it costs is one request per item
/// - <c>/MediaSegments/{id}</c> is the only route there is, no query returns them in bulk -
/// which is the same shape as the local-image check and parallelises the same way.
/// </para>
/// </remarks>
public static class MediaSegmentScan
{
    /// <summary>One second in ticks.</summary>
    private const double TicksPerSecond = 10_000_000.0;

    /// <summary>
    /// How far past the end a segment may reach before it counts as wrong, in seconds.
    /// </summary>
    /// <remarks>
    /// An outro that runs to the very last frame is correct, and the stored tick counts of the
    /// segment and of the file come from different measurements of the same thing, so they
    /// disagree in the last decimal. Measured here: two segments overshot by under a second
    /// and eleven by more than thirty. There is nothing in between by accident - the gap is
    /// what tells rounding apart from a different cut - but the threshold is deliberately
    /// generous, because a false finding on a correct outro would be the more expensive error:
    /// it would teach its reader to ignore the tab.
    /// </remarks>
    private const double OvershootToleranceSeconds = 2.0;

    /// <summary>
    /// How much of the item a single segment may cover before it is a fault in itself.
    /// </summary>
    private const double WholeItemShare = 0.9;

    /// <summary>
    /// How far two segments may reach into each other before it counts as a collision, in seconds.
    /// </summary>
    /// <remarks>
    /// An outro that begins exactly where a preview ends shares a boundary, not a second, and
    /// that arithmetic lands on zero rather than on a small positive number. The tolerance is
    /// here for the case where two sources rounded the same boundary differently, and it is
    /// deliberately small: unlike the overshoot above, a collision of a few seconds is already
    /// enough for a player to pick the wrong one.
    /// </remarks>
    private const double OverlapToleranceSeconds = 0.5;

    /// <summary>
    /// Lists every segment that contradicts the runtime of its own file.
    /// </summary>
    /// <param name="context">The session, progress and options.</param>
    /// <returns>One row per bad segment.</returns>
    public static IReadOnlyList<IScanRow> Run(ScanContext context)
    {
        var client = context.Session.Client;
        var lang = context.Session.Lang;
        var state = context.State;

        var items = client.GetJson<ItemsResponse>(
                "/Items?Recursive=true&IncludeItemTypes=Episode,Movie&IsMissing=false"
                + "&Fields=RunTimeTicks,Path,SeriesName,ParentIndexNumber,IndexNumber"
                + "&EnableImages=false&Limit=100000"
                + JellyfinClient.NoBoxSetCollapse)
            .Items
            .Where(i => !string.IsNullOrEmpty(i.Id))
            .ToList();

        state.Phase = lang.T("TabSegmentsPhase");
        state.Total = Math.Max(items.Count, 1);
        state.Done = 0;

        // One slot per item, written by exactly one task each - the shape the local-image and
        // stale-path checks already use, and it keeps the row order stable between runs.
        var found = new List<SegmentRow>?[items.Count];
        var noRuntime = 0;

        Parallel.ForEach(
            Enumerable.Range(0, items.Count),
            new ParallelOptions { MaxDegreeOfParallelism = 16 },
            index =>
            {
                var item = items[index];

                // An item with no runtime cannot be judged. Counting them is not bookkeeping:
                // without the number, "nothing found" and "nothing could be looked at" read
                // exactly alike, and the second one is not an all-clear.
                if (item.RunTimeTicks is null || item.RunTimeTicks.Value <= 0)
                {
                    System.Threading.Interlocked.Increment(ref noRuntime);
                    state.Advance();
                    return;
                }

                found[index] = Judge(client, item);
                state.Advance();
            });

        // Said out loud rather than returned: an item without a runtime was not judged, and
        // a tab that stays empty because nothing COULD be looked at reads exactly like a tab
        // that is empty because everything is fine.
        if (noRuntime > 0)
        {
            Log.Warn(lang.T("TabSegmentsNoRuntime", noRuntime));
        }

        var rows = found.Where(r => r is not null).SelectMany(r => r!).ToList();

        // Until here Group holds the language KEY, not the sentence: a parallel task sees only
        // its own item and cannot know how many others land in its group, so the count is
        // settled once, here, where the whole list exists.
        var perGroup = rows.GroupBy(r => r.Group, StringComparer.Ordinal)
            .ToDictionary(g => g.Key, g => g.Count(), StringComparer.Ordinal);

        return rows
            .OrderBy(r => r.Rank)
            .ThenByDescending(r => ParseSeconds(r.Over))
            .Select(r => r with
            {
                Group = lang.T(r.Group, perGroup[r.Group]),
                GroupFormat = lang.T(r.Group, GroupHeading.CountSlot),
                GroupTotal = perGroup[r.Group]
            })
            .Cast<IScanRow>()
            .ToList();
    }

    /// <summary>Asks one item for its segments and weighs each against the runtime.</summary>
    /// <param name="client">The server.</param>
    /// <param name="item">The episode or movie.</param>
    /// <returns>Its bad segments, or null when it has none.</returns>
    /// <remarks>
    /// Returns rows whose <see cref="SegmentRow.Group"/> is still a language KEY. Naming the
    /// group needs the count, and the count needs every item's answer - see the caller.
    /// </remarks>
    private static List<SegmentRow>? Judge(JellyfinClient client, Item item)
    {
        SegmentsResponse segments;
        try
        {
            segments = client.GetJson<SegmentsResponse>("/MediaSegments/" + item.Id);
        }
        catch (Exception ex) when (ex is not OutOfMemoryException)
        {
            // One item that cannot be asked is not a reason to lose the rest. It also is not
            // a finding: a request that failed says nothing about the segments behind it.
            Log.Warn("MediaSegmentScan: " + item.Id + " - " + ex.Message);
            return null;
        }

        if (segments.Items.Count == 0)
        {
            return null;
        }

        var runtimeTicks = item.RunTimeTicks!.Value;
        var runtime = runtimeTicks / TicksPerSecond;
        var title = Describe(item);
        var file = string.IsNullOrEmpty(item.Path) ? string.Empty : System.IO.Path.GetFileName(item.Path);

        var bad = new List<SegmentRow>();

        // Segments that survive the per-segment checks below, for the overlap pass afterwards.
        var sane = new List<(string Kind, double Start, double End)>();

        foreach (var s in segments.Items)
        {
            var start = s.StartTicks / TicksPerSecond;
            var end = s.EndTicks / TicksPerSecond;

            string? groupKey;
            int rank;
            double over;

            if (end <= start)
            {
                groupKey = "TabSegmentsGroupDegenerate";
                rank = 4;
                over = 0;
            }
            else if (end - start >= WholeItemShare * runtime)
            {
                // The one that actually costs the viewer something: a client honouring this
                // segment skips the item.
                groupKey = "TabSegmentsGroupWholeItem";
                rank = 0;
                over = 0;
            }
            else if (end > runtime + OvershootToleranceSeconds)
            {
                groupKey = "TabSegmentsGroupBeyondEnd";
                rank = 3;
                over = end - runtime;

                // Still a real boundary, so it takes part in the overlap pass: reaching past
                // the end and colliding with a neighbour are two different facts.
                sane.Add((s.Type ?? string.Empty, start, end));
            }
            else
            {
                sane.Add((s.Type ?? string.Empty, start, end));
                continue;
            }

            bad.Add(new SegmentRow(
                Group: groupKey,
                Rank: rank,
                Kind: s.Type ?? string.Empty,
                Title: title,
                Start: Seconds(start),
                End: Seconds(end),
                Runtime: Seconds(runtime),
                Over: over > 0 ? Seconds(over) : string.Empty,
                File: file,
                Path: item.Path ?? string.Empty,
                ItemId: item.Id));
        }

        AddOverlaps(sane, title, file, runtime, item, bad);

        return bad.Count == 0 ? null : bad;
    }

    /// <summary>Reports every pair of segments on one item whose times collide.</summary>
    /// <param name="sane">The item's segments, minus the ones already reported as whole-item or inverted.</param>
    /// <param name="title">How the item should read on the tab.</param>
    /// <param name="file">The file name alone.</param>
    /// <param name="runtime">The item's length in seconds, for the row's context column.</param>
    /// <param name="item">The item, for id and path.</param>
    /// <param name="bad">The list to append to.</param>
    /// <remarks>
    /// <para>
    /// Two segments covering the same second leave a client without a defined answer: which
    /// one it honours, and what "skip" then means, is up to the player. That is a different
    /// fault from the ones above - both segments can be perfectly plausible on their own.
    /// </para>
    /// <para>
    /// A segment already reported as covering the whole item is deliberately left out.
    /// It overlaps everything else on that item by construction, so including it would
    /// restate an existing finding once per neighbour. Measured on this library before the
    /// check was written: of 7 colliding pairs, 6 had a whole-item Preview on one side and
    /// exactly one was independent. Reporting all 7 would have been six parts noise.
    /// </para>
    /// </remarks>
    private static void AddOverlaps(
        List<(string Kind, double Start, double End)> sane,
        string title,
        string file,
        double runtime,
        Item item,
        List<SegmentRow> bad)
    {
        if (sane.Count < 2)
        {
            return;
        }

        sane.Sort((a, b) => a.Start.CompareTo(b.Start));

        for (var i = 0; i < sane.Count - 1; i++)
        {
            for (var k = i + 1; k < sane.Count; k++)
            {
                var a = sane[i];
                var b = sane[k];

                // Sorted by start, so once one starts after this one ends, so do all the rest.
                if (b.Start >= a.End)
                {
                    break;
                }

                var overlap = Math.Min(a.End, b.End) - Math.Max(a.Start, b.Start);
                if (overlap <= OverlapToleranceSeconds)
                {
                    continue;
                }

                // Same type is the interesting case and a different fault from the rest: two
                // entries both calling themselves Intro are two SOURCES disagreeing about
                // where the intro is - 0-45 s against 0-55 s - rather than one boundary being
                // off. Two different types touching is a classification or rounding question.
                //
                // WHICH sources cannot be said here: MediaSegmentDto carries an id, a type and
                // the two boundaries, and no provider. So the tab can report that two sources
                // disagree, not who they were.
                var sameType = string.Equals(a.Kind, b.Kind, StringComparison.OrdinalIgnoreCase);

                bad.Add(new SegmentRow(
                    Group: sameType ? "TabSegmentsGroupRivalSources" : "TabSegmentsGroupOverlap",
                    Rank: sameType ? 1 : 2,
                    Kind: a.Kind + " / " + b.Kind,
                    Title: title,
                    Start: Seconds(Math.Max(a.Start, b.Start)),
                    End: Seconds(Math.Min(a.End, b.End)),
                    Runtime: Seconds(runtime),
                    Over: Seconds(overlap),
                    File: file,
                    Path: item.Path ?? string.Empty,
                    ItemId: item.Id));
            }
        }
    }

    /// <summary>Names an item the way its tab should read.</summary>
    /// <param name="item">The episode or movie.</param>
    /// <returns>"Series S01E02 - Title" for an episode, the name alone for a movie.</returns>
    private static string Describe(Item item)
    {
        if (string.IsNullOrEmpty(item.SeriesName))
        {
            return item.Name ?? string.Empty;
        }

        var code = item.ParentIndexNumber is null || item.IndexNumber is null
            ? string.Empty
            : string.Create(
                CultureInfo.InvariantCulture,
                $" S{item.ParentIndexNumber.Value:D2}E{item.IndexNumber.Value:D2}");

        return item.SeriesName + code + " - " + (item.Name ?? string.Empty);
    }

    /// <summary>Formats a number of seconds the same way everywhere on this tab.</summary>
    /// <param name="value">The seconds.</param>
    /// <returns>The text, invariant so it sorts and parses back the same.</returns>
    /// <remarks>
    /// Invariant on purpose: the cell is read back by <see cref="ParseSeconds"/> to order the
    /// worst overshoot first, and a decimal comma would turn 884.0 into 8840 on the way back.
    /// </remarks>
    private static string Seconds(double value)
        => value.ToString("F1", CultureInfo.InvariantCulture);

    /// <summary>Reads a cell written by <see cref="Seconds"/> back to a number.</summary>
    /// <param name="value">The cell, possibly empty.</param>
    /// <returns>The seconds, or 0 for an empty cell.</returns>
    private static double ParseSeconds(string value)
        => double.TryParse(value, NumberStyles.Float, CultureInfo.InvariantCulture, out var d) ? d : 0;

    private sealed class ItemsResponse
    {
        public List<Item> Items { get; set; } = [];
    }

    private sealed class Item
    {
        public string Id { get; set; } = string.Empty;

        public string? Name { get; set; }

        public string? Path { get; set; }

        public string? SeriesName { get; set; }

        public long? RunTimeTicks { get; set; }

        public int? ParentIndexNumber { get; set; }

        public int? IndexNumber { get; set; }
    }

    private sealed class SegmentsResponse
    {
        public List<Segment> Items { get; set; } = [];
    }

    private sealed class Segment
    {
        public string? Type { get; set; }

        public long StartTicks { get; set; }

        public long EndTicks { get; set; }
    }
}
