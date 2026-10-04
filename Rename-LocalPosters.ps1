#Requires -Version 7.0
<#
.SYNOPSIS
    Puts an underscore in front of every local poster listed by the "Wrong posters" tab (until
    7.0.2 "Poster from the media folder"), so Jellyfin stops preferring it over the one the
    provider has.

.DESCRIPTION
    Jellyfin picks a local image over a downloaded one, and it finds a local image by NAME.
    Read from MediaBrowser.LocalMetadata/Images/LocalImageProvider.cs on release-10.11.z,
    there are exactly two ways in:

      1. a file named like the video, without its extension - this WINS and ends the search
      2. one of "poster", "folder", "cover", "default", plus "movie" (films) or "show"
         (series), optionally with a "<moviename>-" prefix in a mixed folder

    An arbitrary image in the folder is NOT picked up. So a leading underscore defeats both:
    "_cover" is in no list, and "_release-name" is not the video's name any more.

    An underscore in FRONT rather than a suffix, and that is not cosmetic. The user's own
    covers already use "_c", "_l" and "_r" for centre, left and right views, so appending
    "_c" would collide with a naming scheme that means something.

    Nothing is deleted. Every rename goes into a journal BEFORE the first file is touched,
    and -Undo puts them all back. The server is never contacted: this script only moves
    names on disk, and the refresh that makes Jellyfin fetch a real poster is a separate,
    deliberate step - see NOTES.

.PARAMETER FromScan
    The JSON written by: jf-lint.exe --scan localimage --out <file>
    Only its local-poster rows are used (rank 0 and 1); "no poster at all" is skipped,
    since there is nothing there to rename.

.PARAMETER PathMap
    The JSON written by: jf-lint.exe --scan paths --out <file>
    Maps the server's paths to the shares this machine can reach.

.PARAMETER Apply
    Actually rename. Without it this is a dry run and prints what it would do - which is
    the default on purpose, because the list comes from a scan that may be minutes old.

.PARAMETER Undo
    Path to a journal from an earlier -Apply run. Renames every file back and verifies the
    size, then leaves the journal alone.

.NOTES
    After -Apply, Jellyfin still believes it has a poster: the database keeps the old path
    until something looks. The second step is one call per item,

        POST /Items/{id}/Refresh?imageRefreshMode=FullRefresh&metadataRefreshMode=None

    and the journal carries the item ids for exactly that. replaceAllImages can stay false:
    measured, the gentle setting downloads what is MISSING, and after the rename nothing is
    there. Whether Jellyfin notices the missing file within that same refresh has not been
    measured - if a first pass changes nothing, that is the thing to test before assuming
    the flag is at fault.
#>
[CmdletBinding(DefaultParameterSetName = 'Rename')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Rename')] [string] $FromScan,
    [Parameter(Mandatory, ParameterSetName = 'Rename')] [string] $PathMap,
    [Parameter(ParameterSetName = 'Rename')] [switch] $Apply,
    [Parameter(Mandatory, ParameterSetName = 'Undo')] [string] $Undo
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-Json([string] $Path)
{
    if (-not (Test-Path -LiteralPath $Path)) { throw "not found: $Path" }
    return @([System.IO.File]::ReadAllText($Path) | ConvertFrom-Json)
}

if ($PSCmdlet.ParameterSetName -eq 'Undo')
{
    $journal = Get-Json $Undo
    $back = 0
    $missing = 0
    foreach ($entry in $journal)
    {
        if (-not (Test-Path -LiteralPath $entry.To)) { $missing++; continue }
        if (Test-Path -LiteralPath $entry.From) { throw "the original is back already: $($entry.From)" }
        Move-Item -LiteralPath $entry.To -Destination $entry.From
        if ((Get-Item -LiteralPath $entry.From).Length -ne $entry.Bytes)
        {
            throw "size changed on the way back: $($entry.From)"
        }

        $back++
    }

    '  {0} renamed back, {1} were not there' -f $back, $missing
    return
}

$rows = Get-Json $FromScan
$maps = Get-Json $PathMap

# The scan writes Series/Finding/JellyfinFolder; for a local-poster row JellyfinFolder is
# the IMAGE path, which is the thing being renamed. Rank 2 is "no poster at all".
$wanted = @($rows | Where-Object { -not $_.IsPlaceholder -and $_.Rank -le 1 })
'  {0} row(s) in the scan, {1} with a local poster' -f $rows.Count, $wanted.Count

function ConvertTo-WindowsPath([string] $ServerPath)
{
    foreach ($m in $maps)
    {
        # The paths scan puts the share in Series and the server path in Finding.
        if ($ServerPath.StartsWith($m.Finding, [StringComparison]::Ordinal))
        {
            return $m.Series + ($ServerPath.Substring($m.Finding.Length) -replace '/', '\')
        }
    }

    return $null
}

$plan = New-Object System.Collections.Generic.List[object]
$problems = New-Object System.Collections.Generic.List[string]

foreach ($row in $wanted)
{
    $windows = ConvertTo-WindowsPath $row.JellyfinFolder
    if (-not $windows) { $problems.Add("no share for $($row.JellyfinFolder)"); continue }

    $name = [System.IO.Path]::GetFileName($windows)
    if ($name.StartsWith('_', [StringComparison]::Ordinal))
    {
        # Already done in an earlier run. Not a problem, just nothing to do.
        continue
    }

    $target = Join-Path ([System.IO.Path]::GetDirectoryName($windows)) ('_' + $name)

    # Both checked HERE rather than during the run: a plan that is half valid must not be
    # half executed, or the journal describes something that did not happen.
    if (-not (Test-Path -LiteralPath $windows)) { $problems.Add("gone: $windows"); continue }
    if (Test-Path -LiteralPath $target) { $problems.Add("target exists: $target"); continue }

    $plan.Add([pscustomobject]@{
        ItemId = $row.ItemId
        Name = $row.Series
        From = $windows
        To = $target
        Bytes = (Get-Item -LiteralPath $windows).Length
    })
}

'  {0} to rename, {1} problem(s)' -f $plan.Count, $problems.Count
foreach ($p in $problems | Select-Object -First 20) { "    $p" }

if ($problems.Count -gt 0)
{
    throw "refusing to touch anything while $($problems.Count) row(s) do not add up - see above"
}

if (-not $Apply)
{
    ''
    '  DRY RUN - nothing was changed. Add -Apply to do it.'
    foreach ($p in $plan | Select-Object -First 15)
    {
        '    {0,-38} {1}  ->  {2}' -f
            $p.Name.Substring(0, [Math]::Min(38, $p.Name.Length)),
            [System.IO.Path]::GetFileName($p.From),
            [System.IO.Path]::GetFileName($p.To)
    }

    if ($plan.Count -gt 15) { '    … and {0} more' -f ($plan.Count - 15) }
    return
}

# The journal goes to disk BEFORE the first rename. A journal written afterwards describes
# a state that may never have been reached.
$stamp = [DateTime]::Now.ToString("yyyy-MM-dd'T'HHmmss", [System.Globalization.CultureInfo]::InvariantCulture)
$tmp = Join-Path $PSScriptRoot 'tmp'
if (-not (Test-Path -LiteralPath $tmp)) { $null = New-Item -ItemType Directory -Path $tmp }
$journalPath = Join-Path $tmp "rename-local-posters-$stamp.json"
[System.IO.File]::WriteAllText(
    $journalPath,
    ($plan | ConvertTo-Json -Depth 4),
    [System.Text.UTF8Encoding]::new($false))
'  journal: {0}' -f $journalPath

$done = 0
foreach ($p in $plan)
{
    Move-Item -LiteralPath $p.From -Destination $p.To
    if ((Get-Item -LiteralPath $p.To).Length -ne $p.Bytes) { throw "size changed: $($p.To)" }
    $done++
    if ($done % 50 -eq 0) { '  {0}/{1}' -f $done, $plan.Count }
}

'  {0} renamed. Nothing deleted; -Undo "{1}" puts them back.' -f $done, $journalPath
''
'  Next: refresh those {0} items so Jellyfin fetches a real poster.' -f $done
'  The journal carries their ItemIds.'
