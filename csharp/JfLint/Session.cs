#nullable enable

using System;
using System.Collections.Generic;
using System.Diagnostics;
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
    private Session(IUserConfig user, Config config, Lang lang, JellyfinClient client)
    {
        User = user;
        Config = config;
        Lang = lang;
        Client = client;
    }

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
        return new Session(user, config, lang, new JellyfinClient(config.ServerUrl, config.ApiKey));
    }

    /// <summary>
    /// Runs one registered scan.
    /// </summary>
    /// <param name="key">Its key in <see cref="ScanRegistry"/>.</param>
    /// <param name="state">Progress, which the caller watches while this runs.</param>
    /// <param name="options">Per-run overrides, or null for the defaults.</param>
    /// <returns>Its rows.</returns>
    /// <exception cref="ArgumentException">There is no scan by that name.</exception>
    public IReadOnlyList<Row> Run(string key, ScanState state, ScanOptions? options = null)
    {
        if (!ScanRegistry.All.TryGetValue(key, out var scan))
        {
            throw new ArgumentException(
                "no scan '" + key + "' - known: " + string.Join(", ", ScanRegistry.All.Keys), nameof(key));
        }

        var watch = Stopwatch.StartNew();
        var rows = scan.Run(new ScanContext(this, state, options ?? new ScanOptions()));
        watch.Stop();

        // Said out loud, here rather than in each scan. A run that quietly took the slow
        // route looks merely sluggish, when it actually means the plugin is missing or
        // broken - and stage 3 answers a slightly different question, so the rows differ too.
        foreach (var fallback in state.Fallbacks)
        {
            Log.Warn(string.Create(
                System.Globalization.CultureInfo.InvariantCulture,
                $"{fallback.Kind}: fell back to stage {fallback.Stage} ({fallback.Reason ?? "no reason given"})"));
        }

        Log.Info(string.Create(
            System.Globalization.CultureInfo.InvariantCulture,
            $"scan '{key}' finished in {watch.Elapsed.TotalSeconds:F1} s, {rows.Count} row(s)"));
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
public sealed record ScanContext(Session Session, ScanState State, ScanOptions Options);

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
}
