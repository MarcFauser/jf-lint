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
        string User, string Client, string Device, string? NowPlaying, string? Kind, DateTime? LastActivity)
    {
        /// <summary>Gets whether this session is playing something right now.</summary>
        public bool IsPlaying => !string.IsNullOrEmpty(NowPlaying);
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
                s.NowPlayingItem?.Name,
                s.NowPlayingItem?.Type,
                s.LastActivityDate))
            .OrderByDescending(s => s.IsPlaying)
            .ThenByDescending(s => s.LastActivity ?? DateTime.MinValue)
            .ToList();

    /// <summary>
    /// Describes the sessions for a person about to restart the server.
    /// </summary>
    /// <param name="lang">The window's texts.</param>
    /// <param name="sessions">Who is on.</param>
    /// <returns>One line per session, playing ones first.</returns>
    public static string Describe(Lang lang, IReadOnlyList<SessionInfo> sessions)
    {
        if (sessions.Count == 0)
        {
            return lang.T("RestartNobody");
        }

        var lines = sessions.Select(s => s.IsPlaying
            ? lang.T("RestartPlaying", s.User, s.NowPlaying ?? string.Empty, s.Kind ?? string.Empty, s.Client)
            : lang.T("RestartIdle", s.User, s.Client, s.Device, Ago(lang, s.LastActivity)));
        return string.Join("\n", lines);
    }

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

    private sealed class SessionDto
    {
        public string? UserName { get; set; }

        public string? Client { get; set; }

        public string? DeviceName { get; set; }

        public DateTime? LastActivityDate { get; set; }

        public NowPlaying? NowPlayingItem { get; set; }
    }

    private sealed class NowPlaying
    {
        public string? Name { get; set; }

        public string? Type { get; set; }
    }
}
