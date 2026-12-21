#Requires -Version 7.0
<#
    The shared fetch asks without a user. Does it still see every movie?

    On Jellyfin 12 a query without a user runs into Folder.CollapseBoxSetItems, whose no-user
    branch (v12.1, line 1303) never reads EnableGroupingMoviesIntoCollections - so 203
    collections come back IN PLACE OF their 676 member films. The snapshot passes
    collapseBoxSetItems=false to stop that. This is the check that the flag is still there and
    still works.

    Why it is worth its own probe rather than a comment: the failure is silent and looks like
    success. Every row the snapshot hands out is a real row; there are simply 676 fewer movies
    than the library has, plus 203 collection folders that no scan expects. A movie check
    reading that would report real-looking findings about a set that is a fifth too small.

    THE NEGATIVE CONTROL IS THE POINT. The same user-less query WITHOUT the flag is issued
    here on purpose and must DISAGREE with the user's view. Without that line, "the snapshot
    matches the user's view" would also be green on a server that has no collections at all -
    the comparison would be untestable and permanently, uselessly true.

    Compared as a HASH over id, path and name, not as a count: this is a change to where rows
    come from, which is exactly where a set shifts without the count moving.

    Read-only. Costs about a minute, nearly all of it the one shared fetch.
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

function Get-Prop($o, [string]$n) { if ($null -eq $o) { return $null }; $p = $o.PSObject.Properties[$n]; if ($p) { return $p.Value }; return $null }
function Hash($keys)
{
    $t = (@($keys | Sort-Object) -join "`n")
    $b = [System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($t))
    return [System.Convert]::ToHexString($b).Substring(0, 16)
}
function MovieKeys([string]$query)
{
    # Der + gehoert ans ZEILENENDE - am Zeilenanfang ist der Ausdruck davor schon zu Ende.
    $url = "$srv/Items?Recursive=true&IncludeItemTypes=Movie&Fields=Path" +
    "&EnableImages=false&EnableUserData=false&Limit=200000&" + $query
    $rows = @((Invoke-RestMethod -Headers $head -Uri $url).Items)
    return @($rows | ForEach-Object { '{0}|{1}|{2}' -f $_.Id, (Get-Prop $_ 'Path'), (Get-Prop $_ 'Name') })
}

# --- was die Momentaufnahme selbst liefert ------------------------------------------------
$sb = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll

    $s = [JfLint.Session]::Open('en')
    $snap = [JfLint.Scans.LibrarySnapshot]::new($s.Client)
    $w = [System.Diagnostics.Stopwatch]::StartNew()
    $alle = @($snap.All())
    $w.Stop()

    $typen = @{}
    foreach ($r in $alle)
    {
        $t = if ($r.Type) { $r.Type } else { '(ohne Typ)' }
        if (-not $typen.ContainsKey($t)) { $typen[$t] = 0 }
        $typen[$t]++
    }

    return [pscustomobject]@{
        UserId    = $s.UserId
        Sekunden  = $w.Elapsed.TotalSeconds
        Gesamt    = $alle.Count
        Typen     = $typen
        Sammlung  = @($alle | Where-Object { $_.Path -and $_.Path.Contains('[boxset]') }).Count
        FilmKeys  = @($alle | Where-Object { $_.Type -eq 'Movie' } | ForEach-Object { '{0}|{1}|{2}' -f $_.Id, $_.Path, $_.Name })
    }
}

$rs = [runspacefactory]::CreateRunspace(); $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
$ps = [powershell]::Create(); $ps.Runspace = $rs
$null = $ps.AddScript($sb.ToString()).AddArgument($dll)
$out = @($ps.Invoke())
foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
$ps.Dispose(); $rs.Close()
if ($out.Count -eq 0) { '  FAILED  the probe returned nothing'; exit 1 }
$r = $out[-1]

$fail = 0
function Check([string]$was, [bool]$ok, [string]$gesehen)
{
    if ($ok) { '  ok      {0}' -f $was } else { '  FAILED  {0} - saw: {1}' -f $was, $gesehen; $script:fail++ }
}

'  shared fetch {0,6:N1} s, {1} row(s)' -f $r.Sekunden, $r.Gesamt
foreach ($t in ($r.Typen.Keys | Sort-Object)) { '      {0,-10} {1,6}' -f $t, $r.Typen[$t] }
''

# Ohne Zeilen ist jeder Vergleich darunter leer und gruen.
Check 'the snapshot returned rows at all' ($r.Gesamt -gt 0) "$($r.Gesamt)"
foreach ($t in 'Series', 'Season', 'Episode', 'Movie')
{
    Check ("it still carries " + $t) ($r.Typen.ContainsKey($t) -and $r.Typen[$t] -gt 0) 'none of that type'
}
Check 'no collection folder is mixed in with the movies' ($r.Sammlung -eq 0) "$($r.Sammlung) row(s) with [boxset] in the path"

$ausSicht = MovieKeys ('userId=' + $r.UserId)
$ohneFlag = MovieKeys ''

'  movies: snapshot {0}   user view {1}   user-less WITHOUT the flag {2}' -f $r.FilmKeys.Count, $ausSicht.Count, $ohneFlag.Count
'          {0}          {1}            {2}' -f (Hash $r.FilmKeys), (Hash $ausSicht), (Hash $ohneFlag)

Check 'the user view is not empty either' ($ausSicht.Count -gt 0) "$($ausSicht.Count)"
Check 'snapshot movies == the user view, by hash' ((Hash $r.FilmKeys) -eq (Hash $ausSicht)) 'hashes differ'

# Die Gegenkontrolle: ohne den Schalter MUSS es abweichen. Ist sie gruen, war die Zeile
# darueber eine Aussage ueber eine Bibliothek ohne Sammlungen und nicht ueber den Schalter.
Check 'and WITHOUT the flag it disagrees - so the line above can fail' ((Hash $ohneFlag) -ne (Hash $ausSicht)) 'identical: this server has nothing for the flag to fix, the check above proves nothing today'

$nurSicht = @($ausSicht | Where-Object { $_ -notin $r.FilmKeys })
foreach ($x in @($nurSicht | Select-Object -First 4)) { '            missing from the snapshot: {0}' -f $x }

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
