#Requires -Version 7.0
<#
    The "already removed" label on the gone-from-disk tab.

    A run against the live server marks every finding it has, which proves nothing on its
    own - a check that marks everything looks identical to one that works. So the private
    method is called directly with TWO rows: one whose folder the database has forgotten,
    and one that certainly still exists. The second must come back UNmarked.

    Read-only: it asks the plugin's database route and nothing else.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net10.0-windows\jf-lint.dll'

# Refuse to test a stale build, and - the one that bites here - a config cache older than it.
# Session.Open would then compile the .csx with Roslyn inside a PowerShell that already holds a
# different Microsoft.CodeAnalysis, and die with a version message that names neither.
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

$sb = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll

    $session = [JfLint.Session]::Open('en')
    $state = [JfLint.ScanState]::new()
    # @() around the WHOLE pipeline, not just the call: a Where-Object that keeps one row
    # hands back that row, and none hands back $null - and .Count on either is a StrictMode
    # error rather than 1 or 0. The tab is down to two rows, so this became reachable.
    $rows = @($session.Run('stale', $state) | Where-Object { -not $_.IsPlaceholder })

    $marked = @($rows | Where-Object { $_.Finding -like '*ALREADY REMOVED*' })

    [pscustomobject]@{
        Rows = $rows.Count
        Marked = $marked.Count
        Url = $session.Config.ServerUrl
        Key = $session.Config.ApiKey
    }
}

# The scan's own DTOs are private, so the control row is built here instead - the method
# under test only reads Finding and JellyfinFolder.
$sb2 = {
    param($dll, $alivePath, $ghostPath)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll

    $session = [JfLint.Session]::Open('en')

    $rows = [System.Collections.Generic.List[JfLint.Row]]::new()
    $ghost = [JfLint.Row]::new(); $ghost.Series = 'ghost'; $ghost.Finding = 'gone'
    $ghost.JellyfinFolder = $ghostPath
    $alive = [JfLint.Row]::new(); $alive.Series = 'alive'; $alive.Finding = 'gone'
    $alive.JellyfinFolder = $alivePath
    $rows.Add($ghost); $rows.Add($alive)

    $method = [JfLint.Scans.StalePathScan].GetMethod(
        'MarkCacheOnly', [System.Reflection.BindingFlags]'NonPublic,Static')
    $null = $method.Invoke($null, @($session.Client, $rows, $session.Lang))

    [pscustomobject]@{ Ghost = $ghost.Finding; Alive = $alive.Finding }
}

function Run($block, $arguments) {
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $null = $ps.AddScript($block.ToString())
    foreach ($a in $arguments) { $null = $ps.AddArgument($a) }
    $out = @($ps.Invoke())
    foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
    $ps.Dispose(); $rs.Close()
    $out[-1]
}

$live = Run $sb @($dll)

# A series the library really has, for the control row.
$h = @{ Authorization = 'MediaBrowser Token="' + $live.Key + '"' }
$alive = @((Invoke-RestMethod (
    $live.Url.TrimEnd('/') + '/Items?Recursive=true&IncludeItemTypes=Series&Fields=Path&Limit=1') -Headers $h).Items)[0]

# Any folder that is certainly not in the database - a path that never existed does as
# well as a removed one, and it needs no server state to be true.
$ghostPath = '/does/not/exist/' + [guid]::NewGuid().ToString('N')
$check = Run $sb2 @($dll, $alive.Path, $ghostPath)

'  rows in the tab             : {0}' -f $live.Rows
'  of those marked             : {0}' -f $live.Marked
''
'  unknown path is marked      : {0}' -f $(if ($check.Ghost -like '*ALREADY REMOVED*') { 'OK' } else { '!! ' + $check.Ghost })
'  live series NOT marked      : {0}' -f $(if ($check.Alive -notlike '*ALREADY REMOVED*') { 'OK  (' + $alive.Name + ')' } else { '!! it is marked too - the check does not tell them apart' })
