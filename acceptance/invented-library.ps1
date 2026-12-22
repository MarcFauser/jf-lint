#Requires -Version 7.0
<#
    An invented Jellyfin server inside the process, so a check can be run end to end on a library
    nobody can tidy away.

    Dot-source this, call Import-InventedLibrary with the dll, then New-InventedSession with the
    invented items. What comes back is a real JfLint.Session whose HttpClient ends in the class
    below instead of on the network: query, deserialization, rule, grouping and order are all the
    shipped code, and no config, key or server is involved.

    Why it exists: a check that waits for a defect in the real library goes red when the user
    repairs it. That happened five times by 2026-12-21, and seven checks that were red for that
    reason hid one that was red for a real one (7.4.0, the thread starvation in the window).

    The server answers /Items the way Jellyfin 12.4 was measured to on 2026-12-22, in the three
    respects a query can get silently wrong:

      * IncludeItemTypes filters
      * Path, ParentId, ProviderIds and Overview come ONLY when Fields names them; every other
        field these checks read comes always. So a scan that stops asking for a field finds
        nothing here, as it would there
      * a query without a user and without collapseBoxSetItems=false loses every film that sits in
        a collection - give an item a BoxSet to have it behave that way

    It is not a second Jellyfin. Anything it has no answer for is a 404 and is kept in Unanswered,
    and a check has to look there: a scan that asks something new must be seen, not fed nothing.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:InventedServerSource = @'
#nullable enable
using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Text.Json.Nodes;
using System.Threading;
using System.Threading.Tasks;
using System.Web;

public sealed class InventedServer : HttpMessageHandler
{
    private static readonly string[] OnlyOnRequest = { "Path", "ParentId", "ProviderIds", "Overview" };

    private readonly string _items;

    public InventedServer(string itemsJson) { _items = itemsJson; }

    // Path without the query -> body. For everything that is not /Items.
    public ConcurrentDictionary<string, string> Routes { get; } = new(StringComparer.OrdinalIgnoreCase);

    // Parent id -> the ids the server lists under it, for /Items?parentId=.
    public ConcurrentDictionary<string, string[]> ListedUnder { get; } = new(StringComparer.Ordinal);

    public ConcurrentQueue<string> Asked { get; } = new();

    public ConcurrentQueue<string> Unanswered { get; } = new();

    protected override HttpResponseMessage Send(HttpRequestMessage request, CancellationToken token)
    {
        var uri = request.RequestUri!;
        Asked.Enqueue(uri.PathAndQuery);

        var body = request.Method != HttpMethod.Get ? null
            : string.Equals(uri.AbsolutePath, "/Items", StringComparison.OrdinalIgnoreCase) ? Items(uri.Query)
            : Routes.TryGetValue(uri.AbsolutePath, out var known) ? known
            : null;

        if (body is null)
        {
            Unanswered.Enqueue(request.Method + " " + uri.PathAndQuery);
            return new HttpResponseMessage(HttpStatusCode.NotFound);
        }

        return new HttpResponseMessage(HttpStatusCode.OK)
        {
            Content = new StringContent(body, Encoding.UTF8, "application/json")
        };
    }

    protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token)
        => Task.FromResult(Send(request, token));

    private string? Items(string query)
    {
        var asked = HttpUtility.ParseQueryString(query);
        var types = (asked["IncludeItemTypes"] ?? string.Empty).Split(',', StringSplitOptions.RemoveEmptyEntries);
        var fields = (asked["Fields"] ?? string.Empty).Split(',', StringSplitOptions.RemoveEmptyEntries);
        var collapses = string.IsNullOrEmpty(asked["userId"])
            && !string.Equals(asked["collapseBoxSetItems"], "false", StringComparison.OrdinalIgnoreCase);

        HashSet<string>? listed = null;
        if (asked["parentId"] is { } parent)
        {
            if (!ListedUnder.TryGetValue(parent, out var ids)) { return null; }
            listed = ids.ToHashSet(StringComparer.Ordinal);
        }

        var answer = new JsonArray();
        foreach (var item in JsonNode.Parse(_items)!.AsArray().Select(n => n!.AsObject()).ToList())
        {
            if (types.Length > 0 && !types.Contains((string?)item["Type"], StringComparer.OrdinalIgnoreCase)) { continue; }
            if (listed is not null && !listed.Contains((string)item["Id"]!)) { continue; }
            if (item.ContainsKey("BoxSet") && collapses) { continue; }

            var row = item.DeepClone().AsObject();
            row.Remove("BoxSet");
            foreach (var field in OnlyOnRequest)
            {
                if (!fields.Contains(field, StringComparer.OrdinalIgnoreCase)) { row.Remove(field); }
            }

            answer.Add(row);
        }

        return new JsonObject { ["TotalRecordCount"] = answer.Count, ["Items"] = answer }.ToJsonString();
    }
}

public sealed class InventedConfig : JfLint.IUserConfig
{
    public JfLint.Config Get() => new() { ServerUrl = "http://invented.example", ApiKey = "none" };

    public IReadOnlyList<JfLint.PathMapping> GetPathMappings() => Array.Empty<JfLint.PathMapping>();
}
'@

# Loads the dll and compiles the server. The WPF assemblies first: the rows and the tab table
# live in the same dll as the window.
function Import-InventedLibrary([string]$Dll)
{
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $Dll
    if (-not ('InventedServer' -as [type]))
    {
        Add-Type -TypeDefinition $script:InventedServerSource -ReferencedAssemblies @(
            $Dll, 'System.Runtime', 'System.Collections', 'System.Collections.Concurrent', 'System.Linq', 'System.Memory',
            'System.Net.Primitives', 'System.Net.Http', 'System.Text.Json', 'System.Threading', 'System.Private.Uri',
            'System.Collections.Specialized', 'System.Web.HttpUtility', 'netstandard')
    }
}

# A folder of its own for a probe that opens the window, holding the dll and the two things that make
# a folder the tool's root (Paths.cs). The window reads and writes its lists beside itself, so with
# this the user's own lists are not merely restored afterwards - they are never opened. Under tmp\
# and overwritten by the next run: the dll stays locked until this process ends.
function New-InventedTool([string]$Dll, [string]$Name)
{
    $repo = Split-Path $PSScriptRoot -Parent
    $folder = Join-Path $repo ('tmp\invented-tool\' + $Name)
    if (Test-Path -LiteralPath $folder) { Remove-Item -LiteralPath $folder -Recurse -Force }
    $null = New-Item -ItemType Directory -Path (Join-Path $folder 'lang') -Force
    Copy-Item -LiteralPath $Dll -Destination $folder
    Copy-Item -LiteralPath (Join-Path $repo 'jf-lint-config.template.csx') -Destination $folder
    Copy-Item -Path (Join-Path $repo 'lang\*.json') -Destination (Join-Path $folder 'lang')
    return Join-Path $folder ([System.IO.Path]::GetFileName($Dll))
}

# Items are hashtables with Jellyfin's own field names; a field that is not set is left out, as the
# server leaves it out. Routes maps a path to an object or an array, ListedUnder a series id to the
# episode ids the server shows for it.
function New-InventedSession([object[]]$Items = @(), [hashtable]$Routes = @{}, [hashtable]$ListedUnder = @{})
{
    $server = [InventedServer]::new((ConvertTo-Json -InputObject $Items -Depth 6 -Compress))
    foreach ($path in $Routes.Keys) { $server.Routes[$path] = ConvertTo-Json -InputObject $Routes[$path] -Depth 6 -Compress }
    foreach ($parent in $ListedUnder.Keys) { $server.ListedUnder[$parent] = [string[]]$ListedUnder[$parent] }

    $hidden = [System.Reflection.BindingFlags]'NonPublic,Instance'
    $user = [InventedConfig]::new()
    $config = $user.Get()
    $client = [JfLint.JellyfinClient]::new($config.ServerUrl, $config.ApiKey)
    $http = [JfLint.JellyfinClient].GetField('_http', $hidden)
    if (-not $http) { throw 'JellyfinClient has no field _http - the invented server cannot be put behind it' }
    $http.SetValue($client, [System.Net.Http.HttpClient]::new($server))

    $ctor = @([JfLint.Session].GetConstructors($hidden))
    if ($ctor.Count -ne 1) { throw 'JfLint.Session does not have exactly one private constructor' }
    $session = $ctor[0].Invoke([object[]]@($user, $config, [JfLint.Lang]::Load('en'), $client, ''))
    return [pscustomobject]@{ Session = $session; Server = $server }
}

# Runs one scan on an invented session and hands back its rows without the placeholders.
function Get-InventedRow($Invented, [string]$Scan, [int]$FirstStage = 1)
{
    $options = [JfLint.ScanOptions]::new()
    $options.FirstStage = $FirstStage
    $rows = $Invented.Session.Run($Scan, [JfLint.ScanState]::new(), $options)
    foreach ($row in $rows) { if (-not $row.IsPlaceholder) { $row } }
}

# Prints what a check expected against what it got, in order, and returns nothing; the verdict goes
# into the script's own counter through -Fail. A row too many is as wrong as a row too few, and the
# order is part of what a tab shows.
function Compare-Invented([string]$What, [string[]]$Want, [string[]]$Got, $Invented, [ref]$Fail)
{
    $Want = @($Want); $Got = @($Got)
    $asked = @($Invented | ForEach-Object { $_.Server.Unanswered } | Select-Object -Unique)
    if (($Want -join "`n") -ceq ($Got -join "`n") -and $asked.Count -eq 0)
    {
        '  ok      {0}: exactly the {1} expected' -f $What, $Want.Count
        return
    }

    $Fail.Value++
    '  FAILED  {0}' -f $What
    foreach ($line in $Want) { if ($line -cnotin $Got) { '          missing    {0}' -f $line } }
    foreach ($line in $Got) { if ($line -cnotin $Want) { '          too many   {0}' -f $line } }
    if ((@($Want | Sort-Object -CaseSensitive) -join "`n") -ceq (@($Got | Sort-Object -CaseSensitive) -join "`n") -and ($Want -join "`n") -cne ($Got -join "`n"))
    {
        '          the right rows in the wrong order:'
        foreach ($line in $Got) { '                     {0}' -f $line }
    }
    foreach ($path in $asked) { '          the invented server had no answer for {0}' -f $path }
}
