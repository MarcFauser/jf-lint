#nullable enable

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using JfLint.Scans;

namespace JfLint;

/// <summary>
/// Everything a scan needs, built once per run.
/// </summary>
/// <remarks>
/// <para>
/// The reason this exists rather than each caller assembling its own: there will be two
/// front-ends - the window and the command line - and the moment each builds its own config,
/// language table and client, they can differ. This project has already paid for that
/// mistake in the PowerShell tool, where four hand-written lists of grids each had to be
/// updated when a tab was added and the seventh tab was silently left out of three of them.
/// </para>
/// <para>
/// It is deliberately NOT solved by having the command line drive the window and press
/// "refresh all". That would run eleven scans to verify one, put a GUI in the way of the
/// acceptance harness, and mean a row difference could come from a binding or the
/// dispatcher rather than from the check. It also would not remove a path, it would add one.
/// A shared table removes it.
/// </para>
/// </remarks>
public sealed class Session : IDisposable
{
    private Session(IUserConfig user, Config config, Lang lang, JellyfinClient client, string userId)
    {
        User = user;
        Config = config;
        Lang = lang;
        Client = client;
        UserId = userId;
    }

    /// <summary>
    /// Gets the user the library is queried through, or empty for no user context.
    /// </summary>
    /// <remarks>
    /// It matters which: without a user context <c>/Items</c> lists one Series item per
    /// FOLDER, so a series spread over several folders appears several times - measured,
    /// 1,596 series items against 520 through a user. Some checks want that view and some
    /// very much do not.
    /// </remarks>
    public string UserId { get; }

    /// <summary>Gets the user's config implementation, for the parts that are code.</summary>
    public IUserConfig User { get; }

    /// <summary>Gets the settings.</summary>
    public Config Config { get; }

    /// <summary>Gets the window's texts.</summary>
    public Lang Lang { get; }

    /// <summary>Gets the server connection.</summary>
    public JellyfinClient Client { get; }

    /// <summary>
    /// Loads the config, the language and opens the connection.
    /// </summary>
    /// <param name="languageOverride">A two-letter code beating the config, or null.</param>
    /// <returns>The session.</returns>
    public static Session Open(string? languageOverride)
    {
        var user = ConfigLoader.Load();
        var config = user.Get();
        config.Validate();
        var lang = Lang.Load(languageOverride ?? config.Language);
        var client = new JellyfinClient(config.ServerUrl, config.ApiKey);
        return new Session(user, config, lang, client, ResolveUser(client, config));
    }

    /// <summary>
    /// Works out which user to query through.
    /// </summary>
    /// <param name="client">The server.</param>
    /// <param name="config">The settings.</param>
    /// <returns>A user id, or empty when none could be found.</returns>
    /// <remarks>
    /// <b>Exactly one</b> user, and that is the whole point of this method. The obvious
    /// PowerShell spelling of it -
    /// <c>(Invoke-RestMethod /Users | Where-Object { $_.Policy.IsAdministrator }).Id</c> -
    /// returns the id of EVERY administrator, glued into one string by member enumeration.
    /// Jellyfin answers that with a 400, and swallowing the error leaves the query running
    /// without a user context, which is a different question with a plausible-looking answer.
    /// The tell is a userId longer than a Guid.
    /// </remarks>
    private static string ResolveUser(JellyfinClient client, Config config)
    {
        if (!string.IsNullOrWhiteSpace(config.UserId))
        {
            return config.UserId.Trim();
        }

        try
        {
            var users = client.GetJson<List<JellyfinUser>>("/Users");
            var match = string.IsNullOrWhiteSpace(config.UserName)
                ? users.FirstOrDefault(u => u.Policy?.IsAdministrator == true)
                : users.FirstOrDefault(u => string.Equals(u.Name, config.UserName.Trim(), StringComparison.OrdinalIgnoreCase));

            if (match is null)
            {
                Log.Warn("no matching user - the library will be queried without a user context");
                return string.Empty;
            }

            return match.Id ?? string.Empty;
        }
        catch (System.Net.Http.HttpRequestException ex)
        {
            Log.Warn("could not list users (" + ex.Message + ") - querying without a user context");
            return string.Empty;
        }
    }

    private sealed class JellyfinUser
    {
        public string? Id { get; set; }

        public string? Name { get; set; }

        public UserPolicy? Policy { get; set; }
    }

    private sealed class UserPolicy
    {
        public bool IsAdministrator { get; set; }
    }

    /// <summary>
    /// Runs one registered scan.
    /// </summary>
    /// <param name="key">Its key in <see cref="ScanRegistry"/>.</param>
    /// <param name="state">Progress, which the caller watches while this runs.</param>
    /// <param name="options">Per-run overrides, or null for the defaults.</param>
    /// <param name="shared">
    /// The sweep's shared library fetch, or null when this scan runs on its own.
    /// </param>
    /// <returns>Its rows.</returns>
    /// <exception cref="ArgumentException">There is no scan by that name.</exception>
    public IReadOnlyList<IScanRow> Run(
        string key, ScanState state, ScanOptions? options = null, Scans.LibrarySnapshot? shared = null)
    {
        if (!ScanRegistry.All.TryGetValue(key, out var scan))
        {
            throw new ArgumentException(
                "no scan '" + key + "' - known: " + string.Join(", ", ScanRegistry.All.Keys), nameof(key));
        }

        var watch = Stopwatch.StartNew();
        var rows = scan.Run(new ScanContext(this, state, options ?? new ScanOptions(), shared));
        watch.Stop();

        // Said out loud, here rather than in each scan. A run that quietly took the slow
        // route looks merely sluggish, when it actually means the plugin is missing or
        // broken - and stage 3 answers a slightly different question, so the rows differ too.
        foreach (var fallback in state.Fallbacks)
        {
            // Through the language file, in English: these two texts were written for this
            // and went unused in the port, which is how the warning ended up saying less on
            // the console than the tool it replaced.
            Log.Warn(Lang.InEnglish.T(
                fallback.Stage == 2 ? "WarnRouteLib" : "WarnRouteSlow",
                fallback.Kind,
                fallback.Reason ?? "no answer"));
        }

        // Before the "finished, 0 rows" line below, which on its own would read as a clean
        // result. The console has no empty tab to show the reason in.
        if (state.NotMeasured is { } skipped)
        {
            var skippedEnglish = "scan '" + key + "' measured nothing: " + skipped.English;
            var skippedShown = "scan '" + key + "' measured nothing: " + skipped.Shown;
            Log.Info(skippedEnglish, string.Equals(skippedEnglish, skippedShown, StringComparison.Ordinal) ? null : skippedShown);
        }

        // The key alone says nothing to someone looking at the window - "noid", "layout" - so
        // the tabs it fills go on the end, several for the scans that feed more than one. In
        // English like the rest of the line, and in the window also as the tab strip names
        // them where that differs - the console keeps English alone. A difference in case
        // alone is none ("Missing episodes" / "Missing Episodes" helps nobody find the tab).
        // None when run from the console for a scan that fills no tab, which only the
        // window's startup check rules out.
        var tabs = Ui.TabRegistry.For(key)
            .Select(t => (English: Lang.InEnglish.T(t.HeaderKey), Here: Lang.T(t.HeaderKey)))
            .ToList();

        string Suffix(bool withHere)
        {
            var names = string.Join(", ", tabs.Select(t =>
                "\"" + t.English + "\""
                + (withHere && !string.Equals(t.English, t.Here, StringComparison.OrdinalIgnoreCase)
                    ? " (" + Lang.Code + ": \"" + t.Here + "\")"
                    : string.Empty)));
            return tabs.Count switch
            {
                0 => string.Empty,
                1 => " - tab " + names,
                _ => " - tabs " + names
            };
        }

        var head = string.Create(
            System.Globalization.CultureInfo.InvariantCulture,
            $"scan '{key}' finished in {watch.Elapsed.TotalSeconds:F1} s, {rows.Count} row(s)");
        var english = head + Suffix(withHere: false);
        var shown = head + Suffix(withHere: true);
        Log.Info(english, string.Equals(english, shown, StringComparison.Ordinal) ? null : shown);
        return rows;
    }

    /// <summary>Closes the connection.</summary>
    public void Dispose() => Client.Dispose();
}

/// <summary>
/// What a scan is handed when it runs.
/// </summary>
/// <param name="Session">The connection, settings and texts.</param>
/// <param name="State">Where to report progress.</param>
/// <param name="Options">Per-run overrides.</param>
/// <param name="Shared">
/// The library fetched once for this sweep, or null when this scan runs on its own.
/// </param>
/// <remarks>
/// <para>
/// <see cref="Shared"/> is null for a single-tab refresh, and that is the design rather than
/// a gap. There is nobody to share the fetch with, so the scan's own narrow query is cheaper
/// than the snapshot's wide one - 33 s against 56 s on the reference library. And pressing
/// Refresh has to mean "ask again": a scan reading a snapshot taken a minute ago would show
/// the answer the button was pressed to replace.
/// </para>
/// </remarks>
public sealed record ScanContext(
    Session Session, ScanState State, ScanOptions Options, Scans.LibrarySnapshot? Shared = null);

/// <summary>
/// Per-run overrides, all with the value the window uses.
/// </summary>
/// <remarks>
/// Typed rather than the PowerShell version's <c>$Extra</c> hashtable. A scan reading
/// <c>$Extra.Dayz</c> gets a StrictMode error at best and a silent null at worst; here a
/// typo does not compile.
/// </remarks>
public sealed record ScanOptions
{
    /// <summary>Gets how far back the server-log scan reads. The tab says "last 7 days".</summary>
    public int LogDays { get; init; } = 7;

    /// <summary>
    /// Gets which stage a three-stage scan starts at: 1 the plugin's direct-database route,
    /// 2 its library route, 3 plain HTTP with no plugin at all.
    /// </summary>
    /// <remarks>
    /// Exists to make the slower stages reachable on a server where the plugin works, and
    /// that is not a convenience. The duplicate tabs were dead from the day the plugin was
    /// installed, for weeks, because the fast route had only ever been checked at the
    /// endpoint - the row code behind it had never run against a real plugin response, and
    /// there was no way to exercise it short of uninstalling the plugin. A branch nobody can
    /// run is a branch nobody has tested.
    /// </remarks>
    public int FirstStage { get; init; } = 1;

    /// <summary>
    /// Gets a value indicating whether season 0 counts as missing too.
    /// </summary>
    /// <remarks>
    /// Off by default. A special a provider lists is very often something that was never
    /// released on its own, so counting them makes almost every series look incomplete.
    /// </remarks>
    public bool IncludeSpecials { get; init; }

    /// <summary>
    /// Gets the language the audio-language check looks for, as the config or the window's
    /// picker names it, or null for none - the tab then stays empty.
    /// </summary>
    public string? AudioLanguage { get; init; }

    /// <summary>
    /// Gets a value indicating whether somebody asked for this run - the tab's button, or the
    /// command line - rather than a refresh starting everything.
    /// </summary>
    /// <remarks>
    /// Only the audio-language check reads it. It starts with the others because the plugin
    /// answers in about a second; without the plugin the answer is two minutes over HTTP, and
    /// those are paid when somebody asks, not on every start.
    /// </remarks>
    public bool ViaButton { get; init; }

    /// <summary>
    /// Gets where the audio-language check keeps its last fetch, or null to keep none.
    /// </summary>
    public Scans.AudioTrackCache? AudioCache { get; init; }

    /// <summary>
    /// Gets a value indicating whether the audio-language check should regroup its last fetch
    /// under a newly picked language instead of asking the server again.
    /// </summary>
    public bool RegroupOnly { get; init; }
}
