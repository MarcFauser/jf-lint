#Requires -Version 7.0
<#
    Counts entries the server still answers with but the database no longer holds.

    Two readings of the same library:
      walked - the user-less recursive listing, which Jellyfin answers from its in-memory
               folder tree
      live   - the same ids asked back by id, which is answered from SQL

    The difference is the ghosts. The "live" column is the one that makes the reading worth
    anything: a route that clears too much would show 0 ghosts just as well, and only an
    unchanged live count says nothing real was lost.

    Read-only. Nothing here clears, deletes or refreshes.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$cfg = Get-Content (Join-Path $root 'jf-lint-config.csx') -Raw
$u = ([regex]::Match($cfg, 'ServerUrl\s*=\s*"([^"]+)"')).Groups[1].Value.TrimEnd('/')
$k = ([regex]::Match($cfg, 'ApiKey\s*=\s*"([^"]+)"')).Groups[1].Value
$h = @{ Authorization = 'MediaBrowser Token="' + $k + '"' }

$watch = [System.Diagnostics.Stopwatch]::StartNew()
$walk = (Invoke-WebRequest -Uri ($u +
    '/Items?Recursive=true&IncludeItemTypes=Series,Season,Episode,Movie,Folder&Fields=Path&Limit=200000') `
    -Headers $h -UseBasicParsing).Content | ConvertFrom-Json
$items = @($walk.Items)
'  durchlaufen : {0} Eintraege in {1:N1} s' -f $items.Count, $watch.Elapsed.TotalSeconds

# 150 per request: 33 characters an id, and a URL has a length limit. Asked by id, which
# is answered from the database - the same question the ghosts fail.
$size = 150
$live = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
$batches = [math]::Ceiling($items.Count / $size)
for ($i = 0; $i -lt $items.Count; $i += $size) {
    $slice = $items[$i..([math]::Min($i + $size - 1, $items.Count - 1))]
    $ids = ($slice | ForEach-Object { $_.Id }) -join ','
    $answer = (Invoke-WebRequest -Uri ($u + '/Items?Recursive=true&Limit=' + $size + '&Ids=' + $ids) `
        -Headers $h -UseBasicParsing).Content | ConvertFrom-Json
    foreach ($a in @($answer.Items)) { $null = $live.Add($a.Id) }
    if ((($i / $size) % 40) -eq 0) {
        Write-Host ('    ... {0} von {1} Blöcken' -f [int]($i / $size), $batches)
    }
}

$ghosts = @($items | Where-Object { -not $live.Contains($_.Id) })
$watch.Stop()

''
'  walked : {0}' -f $items.Count
'  live   : {0}' -f $live.Count
'  ghosts : {0}' -f $ghosts.Count
'  gemessen in {0:N1} s' -f $watch.Elapsed.TotalSeconds
''
if ($ghosts.Count -gt 0) {
    '  Die Geister, nach Typ:'
    $ghosts | Group-Object Type | ForEach-Object { '    {0,-8} {1,5}' -f $_.Name, $_.Count }
    '  Beispiele:'
    $ghosts | Select-Object -First 8 | ForEach-Object {
        '    {0,-8} {1}' -f $_.Type, $(if ($_.PSObject.Properties['Path'] -and $_.Path) { $_.Path } else { '(ohne Pfad) ' + $_.Name })
    }
}

# The positive control: this measurement has to be able to find a live entry. If the id
# route answered nothing at all, every row would look like a ghost.
'  Kontrolle: von {0} befragten Ids kamen {1} zurueck ({2:P1})' -f $items.Count, $live.Count,
    $(if ($items.Count) { $live.Count / $items.Count } else { 0 })
