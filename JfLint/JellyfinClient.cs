#nullable enable

using System;
using System.Diagnostics;
using System.Globalization;
using System.Net;
using System.Net.Http;
using System.Net.Sockets;
using System.Text.Json;
using System.Threading.Tasks;

namespace JfLint;

/// <summary>
/// Reads from the Jellyfin API. Reads only - nothing here changes anything on the server.
/// </summary>
/// <remarks>
/// <para>
/// One <see cref="HttpClient"/> for the whole run rather than one per call: a fresh client
/// per request opens a fresh connection and leaves the socket in TIME_WAIT, which a scan
/// making a few hundred calls notices.
/// </para>
/// <para>
/// The calls are synchronous, via <see cref="HttpClient.Send(HttpRequestMessage)"/> rather
/// than <c>.Result</c> on the async ones. Scans run on their own threads and have nothing
/// else to do while a request is in flight, and blocking on an async call is how one gets a
/// deadlock the day someone runs it on the UI thread.
/// </para>
/// </remarks>
public sealed class JellyfinClient : IDisposable
{
    /// <summary>
    /// Append to every user-less query that includes movies, or it silently returns box sets
    /// instead of their member films.
    /// </summary>
    /// <remarks>
    /// <para>
    /// On Jellyfin 12 a query without a user runs into <c>Folder.CollapseBoxSetItems</c>, whose
    /// no-user branch never reads the server setting that is supposed to govern this:
    /// </para>
    /// <code>
    /// // v12.1, Folder.cs line 1303 - reached ONLY when there is no user
    /// return (queryHasMovies || queryHasSeries) &amp;&amp; AllowBoxSetCollapsing(query);
    ///
    /// // line 1291 - and "has movies" is true for an UNTYPED query as well
    /// bool queryHasMovies = query.IncludeItemTypes.Length == 0
    ///                       || query.IncludeItemTypes.Contains(BaseItemKind.Movie);
    /// </code>
    /// <para>
    /// <c>EnableGroupingMoviesIntoCollections</c> is off on this server, and the code never gets
    /// there. Measured 2026-09-18: <c>IncludeItemTypes=Movie</c> without a user returns 1,872
    /// rows - 1,669 films plus 203 collection folders standing in for the 676 that are missing.
    /// With this flag: 2,345 films, no collection folders, and hash-identical to the user's view
    /// over id, type, path and name.
    /// </para>
    /// <para>
    /// <b>It is a constant rather than ten literals because the reason belongs in one place</b> -
    /// and it is spelled out at sites where it is redundant today, because whether a query is
    /// affected depends on what else it happens to carry. <c>AllowBoxSetCollapsing</c> has 34
    /// conditions, 27 of them reachable as query parameters (<c>isPlayed</c>, <c>genres</c>,
    /// <c>years</c>, <c>tags</c>, …), and <c>ItemsController</c> line 457 switches the collapse
    /// off by itself for <c>ids</c> and <c>searchTerm</c>. A query that carries one of those is
    /// accidentally safe, and removing that filter later would lose 676 films for a reason
    /// nobody would connect to the edit.
    /// </para>
    /// <para>
    /// <b>What this does NOT replace is the user.</b> Series and season merging is a different
    /// mechanism - <c>EnableGroupByPresentationUniqueKey</c> returns false when there is no user -
    /// and the flag leaves it alone: 1,668 series rows with it and without it. Where a scan
    /// passes a user today, it keeps doing so.
    /// </para>
    /// </remarks>
    public const string NoBoxSetCollapse = "&collapseBoxSetItems=false";

    /// <summary>
    /// How long a TCP connection may take to come up before the attempt is abandoned.
    /// </summary>
    /// <remarks>
    /// Separate from <see cref="HttpClient.Timeout"/> on purpose, because the two bound
    /// different things: connecting either works quickly or not at all, while transferring
    /// thirty megabytes of server log may legitimately take minutes.
    /// <para>
    /// Without this the overall timeout is the only bound there is, and a request to a host
    /// that is simply not answering sits in connect for the whole ten minutes. Measured
    /// 2026-08-24 with the server unreachable: an instance twelve minutes old still had FIVE
    /// sockets in SynSent, and the tool looked hung. With ConnectTimeout the abort tracks the
    /// setting to the tenth of a second - 1 s gave 1.1, 4 s gave 4.0.
    /// </para>
    /// </remarks>
    /// <remarks>
    /// Five seconds and not more, because this number IS the startup delay when the server is
    /// away: the user lookup happens before the window is shown, so the window waits out one
    /// budget. Measured 2026-08-24 with the server down, best of three runs each: 8 s put the
    /// window on screen after 9.2, 5 s after 6.2. Before any of this it was over twenty,
    /// because the only bound was the operating system's own retransmission. A healthy connect
    /// is milliseconds; five seconds is already far past the point where something is wrong.
    /// <para>
    /// Three runs and not one, and that is not ceremony: the first start after a build came in
    /// at 8.2 s and the next three at 6.2, 6.3, 6.2. A single cold measurement would have put
    /// two seconds of jitting and disk into this number.
    /// </para>
    /// <para>
    /// And the counter-measurement, because a budget is only safe if the healthy case is far
    /// inside it: with the server back, three TCP connects to it took 9, 7 and 3 ms. Five
    /// seconds is some five hundred times that. Until this was measured the number rested on
    /// "a connect is milliseconds", which is a belief and not a figure.
    /// </para>
    /// </remarks>
    private static readonly TimeSpan ConnectBudget = TimeSpan.FromSeconds(5);

    private readonly HttpClient _http;
    private readonly string _baseUrl;

    private volatile bool _unreachable;

    /// <summary>
    /// Initializes a new instance of the <see cref="JellyfinClient"/> class.
    /// </summary>
    /// <param name="serverUrl">The base URL, with or without a trailing slash.</param>
    /// <param name="apiKey">The API key.</param>
    public JellyfinClient(string serverUrl, string apiKey)
    {
        _baseUrl = serverUrl.TrimEnd('/');
        _http = new HttpClient(new SocketsHttpHandler { ConnectTimeout = ConnectBudget })
        {
            // The server log is about 30 MB over HTTP. The default 100 s is enough today
            // and would not be on a slow link, and a timeout here reads as "the server is
            // broken" rather than as "this one call is big".
            Timeout = TimeSpan.FromMinutes(10)
        };

        // TryAddWithoutValidation because the scheme carries a quoted parameter, which the
        // strict parser behind the typed AuthenticationHeaderValue rejects.
        _http.DefaultRequestHeaders.TryAddWithoutValidation(
            "Authorization", "MediaBrowser Token=\"" + apiKey + "\"");
    }

    /// <summary>
    /// Lets the next request try again after the server was found unreachable.
    /// </summary>
    /// <remarks>
    /// Called when the user asks for something - a full refresh or a tab's own button - and
    /// nowhere else. One press is one attempt: within a sweep the first failed connection
    /// stands for the rest, and pressing Refresh is how one says "try again".
    /// </remarks>
    public void AllowRetry() => _unreachable = false;

    /// <summary>
    /// Sends a request, and stops asking once the server has proved it is not there.
    /// </summary>
    /// <param name="request">The request.</param>
    /// <returns>The response.</returns>
    /// <remarks>
    /// A refused or unanswered connection is not bad luck on one call, it is a statement about
    /// the server - and without remembering it, every check pays the connect budget again.
    /// Measured 2026-08-24 with the server down: fifteen checks, several of them retrying
    /// through three stages, kept the window busy for over twelve minutes and left sockets in
    /// SynSent the whole time. The tool has nothing useful to do in those minutes.
    /// </remarks>
    private HttpResponseMessage Send(HttpRequestMessage request)
    {
        if (_unreachable)
        {
            throw new HttpRequestException(
                "not asking again: " + _baseUrl + " did not answer earlier in this run");
        }

        var watch = Stopwatch.StartNew();
        try
        {
            return _http.Send(request);
        }
        catch (Exception ex) when (IsConnectFailure(ex, watch.Elapsed))
        {
            _unreachable = true;

            // Rethrown AS an HttpRequestException, and that is not decoration. Every caller
            // here already handles that type - Session.Open catches it to carry on without a
            // user context - and a ConnectTimeout arrives as a TaskCanceledException instead,
            // which none of them catch. Measured on the way in: with the budget set and this
            // translation missing, Session.Open stopped surviving an unreachable server and
            // the window never opened at all. The contract the callers were written against
            // is repaired in one place rather than by widening fifteen catch clauses.
            //
            // The message says what happened, too. "The operation was canceled" is what a bare
            // ConnectTimeout says, and it names neither the server nor the reason.
            throw new HttpRequestException(
                "could not reach " + _baseUrl + " within "
                + ConnectBudget.TotalSeconds.ToString("F0", CultureInfo.InvariantCulture) + " s",
                ex);
        }
    }

    /// <summary>
    /// Whether a failure was the connection itself rather than the answer.
    /// </summary>
    /// <param name="ex">What was thrown.</param>
    /// <param name="elapsed">How long the attempt took.</param>
    /// <returns>True when the server could not be reached at all.</returns>
    /// <remarks>
    /// Measured 2026-08-24: an elapsed ConnectTimeout arrives as a
    /// <see cref="TaskCanceledException"/> wrapping a <see cref="TimeoutException"/> - and so
    /// does the OVERALL timeout, which is why the two are told apart by the CLOCK and not by
    /// the message. Ten minutes of downloading and eight seconds of never connecting are not
    /// near each other, so twice the budget is a wide enough line and needs no string match
    /// against a framework message that may be reworded.
    /// </remarks>
    private static bool IsConnectFailure(Exception ex, TimeSpan elapsed)
    {
        if (ex is HttpRequestException { InnerException: SocketException })
        {
            return true;
        }

        return ex is TaskCanceledException { InnerException: TimeoutException }
               && elapsed < ConnectBudget + ConnectBudget;
    }

    /// <summary>Fetches a path and deserialises the JSON body.</summary>
    /// <typeparam name="T">What to read it as.</typeparam>
    /// <param name="path">Path and query, starting with a slash.</param>
    /// <returns>The deserialised body.</returns>
    public T GetJson<T>(string path)
    {
        var body = GetString(path);
        return JsonSerializer.Deserialize<T>(body, JsonOptions.Read)
               ?? throw new InvalidOperationException("empty body from " + path);
    }

    /// <summary>Fetches a path and returns the body verbatim.</summary>
    /// <param name="path">Path and query, starting with a slash.</param>
    /// <returns>The body.</returns>
    /// <exception cref="HttpRequestException">
    /// The server answered with anything but success. A rejected key in particular is an
    /// error and never a reason to quietly carry on: the answer would be wrong rather than
    /// slow, and nothing downstream can tell those apart.
    /// </exception>
    public string GetString(string path)
    {
        using var request = new HttpRequestMessage(HttpMethod.Get, _baseUrl + path);
        using var response = Send(request);
        if (!response.IsSuccessStatusCode)
        {
            throw new HttpRequestException(
                "GET " + path + " -> " + (int)response.StatusCode + " " + response.StatusCode,
                null,
                response.StatusCode);
        }

        return response.Content.ReadAsStringAsync().GetAwaiter().GetResult();
    }

    /// <summary>
    /// Sends a DELETE and says whether it was accepted.
    /// </summary>
    /// <param name="path">Path and query, starting with a slash.</param>
    /// <returns>The status code the server answered with.</returns>
    /// <remarks>
    /// The one method here that changes anything, and it returns the code rather than
    /// throwing on failure: a 404 means the entry was already gone, which is the wanted end
    /// state and not an error, and a caller removing twenty entries has to be able to tell
    /// that apart from a refusal without unwinding.
    /// </remarks>
    public HttpStatusCode Delete(string path)
    {
        using var request = new HttpRequestMessage(HttpMethod.Delete, _baseUrl + path);
        using var response = Send(request);
        return response.StatusCode;
    }

    /// <summary>
    /// Sends a POST with no body and says whether it was accepted.
    /// </summary>
    /// <param name="path">Path and query, starting with a slash.</param>
    /// <returns>The status code the server answered with.</returns>
    /// <remarks>
    /// Like <see cref="Delete"/>, it hands back the code instead of throwing: the one caller
    /// asks the server to restart itself, and "the connection dropped" is then the ordinary
    /// outcome rather than a fault.
    /// </remarks>
    public HttpStatusCode Post(string path)
    {
        using var request = new HttpRequestMessage(HttpMethod.Post, _baseUrl + path);
        using var response = Send(request);
        return response.StatusCode;
    }

    /// <summary>
    /// Sends a POST with no body and reads the answer.
    /// </summary>
    /// <typeparam name="T">What to read it as.</typeparam>
    /// <param name="path">Path and query, starting with a slash.</param>
    /// <returns>The deserialised body.</returns>
    /// <exception cref="HttpRequestException">The server answered with anything but success.</exception>
    /// <remarks>
    /// This one throws, unlike <see cref="Post(string)"/>: its caller wants the answer, so a
    /// refusal is a failure rather than one of two ordinary outcomes.
    /// </remarks>
    public T? PostJson<T>(string path)
    {
        using var request = new HttpRequestMessage(HttpMethod.Post, _baseUrl + path);
        using var response = Send(request);
        if (!response.IsSuccessStatusCode)
        {
            throw new HttpRequestException(
                "POST " + path + " -> " + (int)response.StatusCode + " " + response.StatusCode,
                null,
                response.StatusCode);
        }

        var body = response.Content.ReadAsStringAsync().GetAwaiter().GetResult();
        return JsonSerializer.Deserialize<T>(body, JsonOptions.Read);
    }

    /// <summary>Releases the underlying client.</summary>
    public void Dispose() => _http.Dispose();

    /// <summary>
    /// Says whether an exception is the server refusing the key rather than a transport
    /// fault, which is the difference between "fix the config" and "try the other route".
    /// </summary>
    /// <param name="ex">The exception to look at.</param>
    /// <returns>True for 401 and 403.</returns>
    public static bool IsAuthFailure(HttpRequestException ex)
        => ex.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden;
}

/// <summary>
/// The JSON settings used for everything read off the server.
/// </summary>
/// <remarks>
/// Case-insensitive because Jellyfin answers in PascalCase and these types are written the
/// same way, so the match is exact today - but the API has shipped camelCase for some
/// routes before, and a silently unbound property reads as null rather than as an error.
/// </remarks>
public static class JsonOptions
{
    /// <summary>Gets the settings for reading server responses.</summary>
    public static JsonSerializerOptions Read { get; } = new()
    {
        PropertyNameCaseInsensitive = true
    };

    /// <summary>Gets the settings for writing the tool's own files.</summary>
    public static JsonSerializerOptions Write { get; } = new()
    {
        WriteIndented = true
    };
}
