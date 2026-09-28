#nullable enable

using System;
using System.Collections.Generic;
using System.Net.Http;

namespace JfLint.Scans;

/// <summary>
/// Asks the JFLint plugin a question, fast route first.
/// </summary>
/// <remarks>
/// <para>
/// Every query the plugin answers exists twice: <c>XDB</c> straight off the database, and
/// <c>X</c> the same answer through <c>ILibraryManager</c>. The point is that each is the
/// other's cross-check - <c>JellyfinDbContext</c> is not a promised plugin contract and the
/// schema may change between major versions, so if the fast one stops working the tool keeps
/// going on the slow one and says so.
/// </para>
/// <para>
/// A 401 or 403 is <b>not</b> a fallback reason. A rejected key must not quietly turn into
/// the slowest route: the answer would then be wrong rather than merely late, and nothing
/// downstream can tell those apart.
/// </para>
/// </remarks>
public static class PluginRoute
{
    /// <summary>
    /// Fetches one kind of finding, dropping a stage at a time.
    /// </summary>
    /// <typeparam name="T">What the route returns.</typeparam>
    /// <param name="client">The server.</param>
    /// <param name="kind">The route's base name, without the <c>DB</c> suffix.</param>
    /// <param name="firstStage">Where to start: 1 the database route, 2 the library one, 3 skip both.</param>
    /// <param name="fallbacks">Where to note a route that had to be given up on.</param>
    /// <param name="query">A query string including its <c>?</c>, appended to both halves.</param>
    /// <returns>The rows, or null when the plugin answered neither.</returns>
    /// <remarks>
    /// The query goes to <b>both</b> halves, and that is the point of passing it at all rather
    /// than letting each route use its own default. A knob the caller leaves unset is a knob
    /// the plugin may turn later, and then stage 1 and stage 3 answer different questions while
    /// both look healthy - the same shape of divergence as a filter the fallback does not have.
    /// </remarks>
    public static List<T>? Fetch<T>(
        JellyfinClient client, string kind, int firstStage, List<ScanFallback> fallbacks,
        string query = "")
    {
        if (firstStage >= 3)
        {
            fallbacks.Add(new ScanFallback(kind, 3, "asked to start at stage 3"));
            return null;
        }

        string? reason = null;
        var routes = firstStage >= 2 ? new[] { kind } : [kind + "DB", kind];
        foreach (var route in routes)
        {
            try
            {
                var rows = client.GetJson<List<T>>("/JFLint/" + route + query);
                if (!string.Equals(route, kind + "DB", StringComparison.Ordinal))
                {
                    fallbacks.Add(new ScanFallback(kind, 2, reason));
                }

                return rows;
            }
            catch (HttpRequestException ex)
            {
                if (JellyfinClient.IsAuthFailure(ex))
                {
                    throw;
                }

                reason = ex.StatusCode is null
                    ? ex.GetType().Name
                    : "HTTP " + (int)ex.StatusCode.Value;
            }
        }

        fallbacks.Add(new ScanFallback(kind, 3, reason));
        return null;
    }

    /// <summary>
    /// Fetches from a route that exists only as the database half.
    /// </summary>
    /// <typeparam name="T">What the route returns.</typeparam>
    /// <param name="client">The server.</param>
    /// <param name="kind">The route's base name, without the <c>DB</c> suffix.</param>
    /// <param name="firstStage">Where to start: 1 the database route, anything else skip it.</param>
    /// <param name="fallbacks">Where to note a route that had to be given up on.</param>
    /// <param name="query">A query string including its <c>?</c>, or empty.</param>
    /// <returns>The rows, or null when the route did not answer.</returns>
    /// <remarks>
    /// <para>
    /// <see cref="Fetch{T}"/> is the rule and this is the exception, so the reason belongs here
    /// rather than in a commit nobody reads. <c>MediaInfo</c> has no <c>ILibraryManager</c> twin,
    /// and the plugin measured why on 2026-09-01: <c>MediaStreamQuery.ItemId</c> is a
    /// non-nullable <c>Guid</c> and is filtered unconditionally, so streams can only be asked for
    /// one item at a time. A library-side half would have to make 28,000 calls and would be
    /// SLOWER than the query it is meant to insure - and an insurance that costs more than the
    /// damage is not one.
    /// </para>
    /// <para>
    /// The second reason is the one that matters more, and it argues against ever adding the
    /// twin: both halves would end in the same <c>MediaStream.GetVideoColorRange()</c>. A green
    /// comparison between them would say nothing about whether the HDR values are right, only
    /// that two transports read one derivation. The real cross-check is the tool's own
    /// <c>Fields=MediaStreams</c> query below - HTTP and DTO serialisation against a database
    /// join - which is why that stage stays even though the fast route is 100x quicker.
    /// </para>
    /// </remarks>
    public static List<T>? FetchSingle<T>(
        JellyfinClient client, string kind, int firstStage, List<ScanFallback> fallbacks, string query = "")
    {
        if (firstStage >= 2)
        {
            fallbacks.Add(new ScanFallback(kind, 3, "asked to skip the plugin"));
            return null;
        }

        try
        {
            return client.GetJson<List<T>>("/JFLint/" + kind + "DB" + query);
        }
        catch (HttpRequestException ex)
        {
            if (JellyfinClient.IsAuthFailure(ex))
            {
                throw;
            }

            fallbacks.Add(new ScanFallback(
                kind, 3, ex.StatusCode is null ? ex.GetType().Name : "HTTP " + (int)ex.StatusCode.Value));
            return null;
        }
    }

    /// <summary>
    /// Whether a link points at something rather than at nothing.
    /// </summary>
    /// <param name="value">The id to judge.</param>
    /// <returns>True when it is set.</returns>
    /// <remarks>
    /// An unset link is simply <b>absent</b> over HTTP, but at the database layer it is
    /// <c>Guid.Empty</c> - <c>BaseItemRepository.Map()</c> normalises ParentId to null and
    /// assigns SeriesId/SeasonId raw from non-nullable Guids. Both spellings of empty are
    /// rejected here, dashed and not, so the same predicate holds whichever source answered.
    /// </remarks>
    public static bool IsSet(string? value)
        => !string.IsNullOrEmpty(value)
           && !string.Equals(value, "00000000-0000-0000-0000-000000000000", StringComparison.Ordinal)
           && !string.Equals(value, "00000000000000000000000000000000", StringComparison.Ordinal);
}
