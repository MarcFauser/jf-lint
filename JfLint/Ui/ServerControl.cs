#nullable enable

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Net;

namespace JfLint.Ui;

/// <summary>
/// The two things this tool asks of the server itself rather than of the library: who is on
/// it, and a restart.
/// </summary>
/// <remarks>
/// The restart is here because of what a removal leaves behind. Deleting an entry takes it
/// out of the database - measured, the plugin's own database route answers empty afterwards -
/// but Jellyfin keeps serving it from memory in list queries, so the tab shows the same rows
/// again and a removal that worked looks like one that did not. There is no endpoint to clear
/// that: 363 routes on 10.11.11 and not one of them touches a cache. A restart is the blunt
/// instrument that does, and it is the reason the session list sits next to it - restarting a
/// server somebody is watching is the one mistake this button can make.
/// </remarks>
public static class ServerControl
{
    /// <summary>One client connected to the server.</summary>
    /// <param name="User">Whose it is.</param>
    /// <param name="Client">The app.</param>
    /// <param name="Device">The device it runs on.</param>
    /// <param name="NowPlaying">What it is playing, or null.</param>
    /// <param name="Kind">Movie, Episode, and so on - or null when nothing is playing.</param>
    /// <param name="LastActivity">When it was last heard from.</param>
    public sealed record SessionInfo(
        string User,
        string Client,
        string Device,
        string? NowPlaying,
        string? Kind,
        DateTime? LastActivity,
        TimeSpan? Position,
        TimeSpan? Runtime,
        bool Paused)
    {
        /// <summary>Gets whether this session is playing something right now.</summary>
        public bool IsPlaying => !string.IsNullOrEmpty(NowPlaying);

        /// <summary>Gets how far it has got, as <c>00:23:23 / 00:42:58</c>.</summary>
        /// <remarks>
        /// Both come as ticks - hundred-nanosecond units - and both can be missing: a session
        /// that has just started playing turns up with an item and no position at all.
        /// </remarks>
        public string Progress => Position is null || Runtime is null
            ? string.Empty
            : Position.Value.ToString(@"hh\:mm\:ss", CultureInfo.InvariantCulture)
              + " / " + Runtime.Value.ToString(@"hh\:mm\:ss", CultureInfo.InvariantCulture);
    }

    /// <summary>
    /// Everyone the server currently has a session for.
    /// </summary>
    /// <param name="client">The server.</param>
    /// <returns>The sessions, playing ones first.</returns>
    /// <remarks>
    /// A session is not the same as somebody being there: measured on a live server, five
    /// sessions, of which one was playing and three had last been heard from days earlier.
    /// So the caller is given the last activity as well and the count of what is PLAYING is
    /// the number that means something.
    /// </remarks>
    public static IReadOnlyList<SessionInfo> Sessions(JellyfinClient client)
        => client.GetJson<List<SessionDto>>("/Sessions")
            .Select(s => new SessionInfo(
                s.UserName ?? string.Empty,
                s.Client ?? string.Empty,
                s.DeviceName ?? string.Empty,
                Title(s.NowPlayingItem),
                s.NowPlayingItem?.Type,
                s.LastActivityDate,
                Ticks(s.PlayState?.PositionTicks),
                Ticks(s.NowPlayingItem?.RunTimeTicks),
                s.PlayState?.IsPaused ?? false))
            .OrderByDescending(s => s.IsPlaying)
            .ThenByDescending(s => s.LastActivity ?? DateTime.MinValue)
            .ToList();

    /// <summary>What is playing, named the way a person would name it.</summary>
    /// <param name="item">The item, or null.</param>
    /// <returns>The title, or null when nothing is playing.</returns>
    /// <remarks>
    /// An episode's own name is not enough to place it - "Mission: Rache" says nothing
    /// without "SEAL Team S07E08" in front of it. And a session can carry an item with every
    /// field empty, caught here rather than shown as a blank line.
    /// </remarks>
    private static string? Title(NowPlaying? item)
    {
        if (item is null || string.IsNullOrWhiteSpace(item.Name))
        {
            return null;
        }

        if (string.IsNullOrWhiteSpace(item.SeriesName))
        {
            return item.Name;
        }

        var code = item.ParentIndexNumber is { } season && item.IndexNumber is { } episode
            ? string.Create(CultureInfo.InvariantCulture, $" S{season:D2}E{episode:D2}")
            : string.Empty;
        return item.SeriesName + code + ": " + item.Name;
    }

    /// <summary>Hundred-nanosecond units as a span, or null.</summary>
    /// <param name="ticks">What the server sent.</param>
    /// <returns>The span.</returns>
    private static TimeSpan? Ticks(long? ticks)
        => ticks is null or <= 0 ? null : TimeSpan.FromTicks(ticks.Value);

    /// <summary>
    /// Describes the sessions for a person about to restart the server.
    /// </summary>
    /// <param name="lang">The window's texts.</param>
    /// <param name="sessions">Who is on.</param>
    /// <returns>One line per session, playing ones first.</returns>
    public static IReadOnlyList<string> Describe(Lang lang, IReadOnlyList<SessionInfo> sessions)
    {
        if (sessions.Count == 0)
        {
            return [lang.T("RestartNobody")];
        }

        // Padded, because the dialog shows them in a fixed-pitch list and the names are what
        // one scans down. The width is the longest name, so nothing is ever cut.
        var width = sessions.Max(s => s.User.Length);
        return sessions.Select(s => s.IsPlaying
            ? lang.T(
                "RestartPlaying",
                s.User.PadRight(width),
                s.NowPlaying ?? string.Empty,
                s.Progress,
                s.Paused ? lang.T("RestartPaused") : string.Empty)
            : lang.T(
                "RestartIdle",
                s.User.PadRight(width),
                s.Client,
                s.Device,
                Ago(lang, s.LastActivity))).ToList();
    }

    /// <summary>What Jellyfin's own library scan is doing.</summary>
    /// <param name="Running">Whether it is running at all.</param>
    /// <param name="Percent">How far, or -1 when it has not said.</param>
    public sealed record ScanStatus(bool Running, int Percent);

    /// <summary>
    /// Whether a library scan is in progress.
    /// </summary>
    /// <param name="client">The server.</param>
    /// <returns>The state of the <c>RefreshLibrary</c> task.</returns>
    /// <remarks>
    /// It matters to this tool more than it looks: while the scan runs, items are briefly
    /// out of the index, so counts drop and a tab can read as though a finding fixed itself.
    /// The PowerShell tool showed a banner for exactly that reason and the port lost it - the
    /// language files still carried the three keys, unused, which is how it stayed unnoticed.
    /// <para>
    /// <c>CurrentProgressPercentage</c> is a number while the task runs and absent otherwise,
    /// so -1 means "running, no figure yet" rather than zero - a banner reading "0 %" for a
    /// scan that is halfway through would be worse than one with no number at all.
    /// </para>
    /// </remarks>
    public static ScanStatus LibraryScan(JellyfinClient client)
    {
        var task = client.GetJson<List<ScheduledTaskDto>>("/ScheduledTasks")
            .FirstOrDefault(t => string.Equals(t.Key, "RefreshLibrary", StringComparison.Ordinal));
        if (task is null || string.Equals(task.State, "Idle", StringComparison.OrdinalIgnoreCase))
        {
            return new ScanStatus(false, -1);
        }

        return new ScanStatus(true, task.CurrentProgressPercentage is { } p ? (int)p : -1);
    }

    /// <summary>
    /// Tells the plugin to drop Jellyfin's cached folder children.
    /// </summary>
    /// <param name="client">The server.</param>
    /// <returns>The folders it cleared.</returns>
    /// <remarks>
    /// The small instrument for what the restart button does with a sledgehammer. A query
    /// without a user context is answered from an in-memory folder tree, and a row removed
    /// from the database can stay in that tree until the server restarts - measured here on
    /// three of them. The plugin's own delete route clears it as it goes; a LIBRARY SCAN does
    /// not, because it removes rows through Jellyfin's own path, so a scan can leave entries
    /// behind that no longer exist.
    /// <para>
    /// It takes no path and no id on purpose: what it clears is precisely what the database
    /// no longer holds, so there is nothing left to aim with. It returns what it touched, so
    /// a caller can say what happened rather than report a bare number.
    /// </para>
    /// </remarks>
    public static IReadOnlyList<ClearedFolder> ForgetCachedChildren(JellyfinClient client)
        => client.PostJson<List<ClearedFolder>>("/JFLint/ForgetCachedChildren") ?? [];

    /// <summary>One folder whose cached children were dropped.</summary>
    /// <param name="Id">Its id.</param>
    /// <param name="Name">What it is called.</param>
    /// <param name="Path">Where it is.</param>
    /// <remarks>
    /// A name of ours, not the route's. The plugin answers with its ordinary
    /// <c>PathItemDto</c> - <c>Id</c>, <c>ItemType</c>, <c>Name</c>, <c>Path</c> - and this
    /// reads three of those four, ignoring the type because a cleared folder is always a
    /// folder. Written down because the name was passed to another project as if it were the
    /// wire contract, and they went looking for a type that does not exist.
    /// </remarks>
    public sealed record ClearedFolder(string? Id, string? Name, string? Path);

    /// <summary>Asks the server to restart.</summary>
    /// <param name="client">The server.</param>
    /// <returns>The status code, or null when the connection dropped - which is a success.</returns>
    /// <remarks>
    /// A server that restarts does not answer the request that told it to, so a dropped
    /// connection is the expected outcome and not a failure. Treating it as one would have
    /// the tool report an error every single time it works.
    /// </remarks>
    public static HttpStatusCode? Restart(JellyfinClient client)
    {
        try
        {
            return client.Post("/System/Restart");
        }
        catch (System.Net.Http.HttpRequestException)
        {
            return null;
        }
    }

    /// <summary>How long ago something was, in words.</summary>
    /// <param name="lang">The window's texts.</param>
    /// <param name="when">The moment.</param>
    /// <returns>A short phrase.</returns>
    private static string Ago(Lang lang, DateTime? when)
    {
        if (when is null)
        {
            return lang.T("AgoUnknown");
        }

        var span = DateTime.UtcNow - when.Value.ToUniversalTime();
        if (span.TotalMinutes < 90)
        {
            return lang.T("AgoMinutes", (int)Math.Max(0, span.TotalMinutes));
        }

        return span.TotalHours < 48
            ? lang.T("AgoHours", (int)span.TotalHours)
            : lang.T("AgoDays", (int)span.TotalDays);
    }

    private sealed class ScheduledTaskDto
    {
        public string? Key { get; set; }

        public string? State { get; set; }

        public double? CurrentProgressPercentage { get; set; }
    }

    private sealed class SessionDto
    {
        public string? UserName { get; set; }

        public string? Client { get; set; }

        public string? DeviceName { get; set; }

        public DateTime? LastActivityDate { get; set; }

        public NowPlaying? NowPlayingItem { get; set; }

        public PlayStateDto? PlayState { get; set; }
    }

    private sealed class NowPlaying
    {
        public string? Name { get; set; }

        public string? Type { get; set; }

        public string? SeriesName { get; set; }

        public int? ParentIndexNumber { get; set; }

        public int? IndexNumber { get; set; }

        public long? RunTimeTicks { get; set; }
    }

    private sealed class PlayStateDto
    {
        public long? PositionTicks { get; set; }

        public bool IsPaused { get; set; }
    }
}
