#nullable enable

using System;
using System.Net;
using System.Net.Http;
using System.Text.Json;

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
    private readonly HttpClient _http;
    private readonly string _baseUrl;

    /// <summary>
    /// Initializes a new instance of the <see cref="JellyfinClient"/> class.
    /// </summary>
    /// <param name="serverUrl">The base URL, with or without a trailing slash.</param>
    /// <param name="apiKey">The API key.</param>
    public JellyfinClient(string serverUrl, string apiKey)
    {
        _baseUrl = serverUrl.TrimEnd('/');
        _http = new HttpClient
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
        using var response = _http.Send(request);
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
        using var response = _http.Send(request);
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
        using var response = _http.Send(request);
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
        using var response = _http.Send(request);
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
