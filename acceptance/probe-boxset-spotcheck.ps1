#Requires -Version 7.0
<#
    The branch that was actually changed: plain HTTP, with no plugin at all.

    Four of the ten scans that needed NoBoxSetCollapse normally answer from a plugin route and
    only fall back to HTTP. The edit therefore landed in a branch that does not run here day to
    day - and ScanOptions.FirstStage exists precisely because "a branch nobody can run is a
    branch nobody has tested". FirstStage = 3 forces it.

    That gives a cross-check no single run can: the plugin computes the same finding INSIDE the
    server, over InternalItemsQuery, which never passes through Folder.QueryRecursive and so was
    never subject to the collapse. If the corrected HTTP branch now agrees with it row for row,
    two independent implementations agree - and the agreement is evidence in both directions:
    the fallback is fixed, and the route did not need fixing.

    Compared as a SET of rows rather than a count, because a count is the weaker claim and this
    is a change to which items reach the check at all.

    WHY "stale" IS NOT HERE, although it was the tab this probe was first written for: the
    prediction that collection folders would surface there is wrong, and the source says so.
    StalePathScan.Translate leaves a path no mapping covers null and never checks it - "Jellyfin's
    own data directory ... calling them gone would be a false alarm". The 203 collection folders
    live exactly there. That tab guarded itself long before this change.

    Read-only. A few minutes, most of it the forced HTTP walk over the whole library.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

# Server and key from the tool's own config; the PowerShell tool and its config are gone.
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
Add-Type -Path $dll
$cfg = [JfLint.Session]::Open('en').Config
$head = @{ Authorization = 'MediaBrowser Token="' + $cfg.ApiKey + '"' }
$srv = $cfg.ServerUrl.TrimEnd('/')

$fail = 0
function Check([string]$was, [bool]$ok, [string]$gesehen)
{
    if ($ok) { '  ok      {0}' -f $was } else { '  FAILED  {0} - saw: {1}' -f $was, $gesehen; $script:fail++ }
}

# --- Positivkontrolle ZUERST: gibt es die Zeilen, die nicht durchkommen duerfen? -----------
$ohneSchalter = @((Invoke-RestMethod -Headers $head -Uri (
            "$srv/Items?Recursive=true&IncludeItemTypes=Movie&Fields=Path&EnableImages=false&Limit=200000")).Items)
$sammlungen = @($ohneSchalter | Where-Object {
        $p = $_.PSObject.Properties['Path']; $p -and $p.Value -and $p.Value.Contains('[boxset]') })
'  un-flagged movie query: {0} rows, {1} of them collection folders' -f $ohneSchalter.Count, $sammlungen.Count
Check 'the un-flagged query really does carry collection folders' ($sammlungen.Count -gt 0) "$($sammlungen.Count) - nothing for a scan to get wrong, so the checks below would prove nothing"

$sb = {
    param($dll, $keys)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll

    $s = [JfLint.Session]::Open('en')
    function Lauf($s, [string]$key, [int]$stage)
    {
        # init-Eigenschaften lassen sich nicht zuweisen - der Hashtable-Cast benutzt denselben
        # Weg wie ein Objektinitialisierer und ist hier die einzige Form, die traegt.
        $o = [JfLint.ScanOptions]@{ FirstStage = $stage }
        $w = [System.Diagnostics.Stopwatch]::StartNew()
        $rows = @($s.Run($key, [JfLint.ScanState]::new(), $o, $null) | Where-Object { -not $_.IsPlaceholder })
        $w.Stop()
        # Die ganze Zeile als Schluessel: welche Spalte den Pfad traegt, ist je Tab verschieden,
        # und eine geratene Spalte findet zuverlaessig nichts.
        $keys2 = @($rows | ForEach-Object {
                ($_.PSObject.Properties | Where-Object { $_.Value -is [string] } |
                ForEach-Object { $_.Value }) -join ' | '
            })
        return [pscustomobject]@{
            Key = $key; Stage = $stage; Sekunden = $w.Elapsed.TotalSeconds
            Zeilen = $rows.Count
            Schluessel = $keys2
            Boxset = @($keys2 | Where-Object { $_ -and $_.Contains('[boxset]') }).Count
        }
    }

    $out = @()
    foreach ($k in $keys)
    {
        $out += Lauf $s $k 1
        $out += Lauf $s $k 3
    }
    return $out
}

$rs = [runspacefactory]::CreateRunspace(); $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
$ps = [powershell]::Create(); $ps.Runspace = $rs
$null = $ps.AddScript($sb.ToString()).AddArgument($dll).AddArgument(@('episodemovie', 'filetitle'))
$out = @($ps.Invoke())
foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
$ps.Dispose(); $rs.Close()
if ($out.Count -eq 0) { '  FAILED  the probe returned nothing'; exit 1 }

''
foreach ($r in $out)
{
    '  {0,-14} stage {1}  {2,6:N1} s  {3,5} row(s)  {4} with a collection path' -f $r.Key, $r.Stage, $r.Sekunden, $r.Zeilen, $r.Boxset
}
''

# Die Kontrolle, dass der Mengenvergleich ueberhaupt Zeilen sieht, gehoert GLOBAL und nicht je
# Scan: ein Tab, der nichts findet, ist eine gesunde Mediathek und kein Messfehler. Je Scan
# gefordert, wuerde diese Prueferei rot, sobald der Nutzer aufraeumt - genau die Sorte
# Zusicherung, die man sich abgewoehnt, statt sie zu lesen.
$gesamt = (@($out | ForEach-Object { $_.Zeilen }) | Measure-Object -Sum).Sum
Check 'the row comparison sees rows at all (across the probe)' ($gesamt -gt 0) "$gesamt"

foreach ($k in (@($out | ForEach-Object { $_.Key }) | Sort-Object -Unique))
{
    $route = @($out | Where-Object { $_.Key -eq $k -and $_.Stage -eq 1 })[0]
    $http = @($out | Where-Object { $_.Key -eq $k -and $_.Stage -eq 3 })[0]

    Check ('{0}: no collection folder on the plugin route' -f $k) ($route.Boxset -eq 0) "$($route.Boxset)"
    Check ('{0}: no collection folder over plain HTTP' -f $k) ($http.Boxset -eq 0) "$($http.Boxset)"

    $nurRoute = @(@($route.Schluessel) | Where-Object { $_ -notin @($http.Schluessel) })
    $nurHttp = @(@($http.Schluessel) | Where-Object { $_ -notin @($route.Schluessel) })
    Check ('{0}: route and corrected HTTP branch agree row for row' -f $k) (($nurRoute.Count -eq 0) -and ($nurHttp.Count -eq 0)) ('only-route {0}, only-http {1}' -f $nurRoute.Count, $nurHttp.Count)
    foreach ($x in @(@($nurRoute) + @($nurHttp) | Select-Object -First 4)) { '             {0}' -f $x }
}

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
