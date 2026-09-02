#Requires -Version 7.0
<#
    Which rows can "Remove from Jellyfin (files are kept)" act on?

    It used to be two tabs, because only two scans fill Row.Victims and Collect looked at
    nothing else. Every other row - including a series whose episodes each sit in a folder of
    their own - had the button greyed out.

    Now a row without victims of its own gets a SEED: no id, just its path, which Expand
    resolves against the database at click time. So the checks here are about WHICH rows get
    one, and the interesting half is the rows that must NOT:

      a placeholder            holds an empty group open, stands for nothing
      a cache-only row         the database no longer has it; deleting it can only error
      a missing episode        no path, because there is no file
      an unassigned folder     no item id: the finding is about the library's CONFIGURATION,
                               and a path route pointed at a library root resolves to the
                               library itself

    Without those, "the button is enabled" would only mean "the gate is open", not that it is
    open on the right rows.

    The seed must also carry NO Windows path. BackOnDisk blocks anything that has one, which
    is right for the tab whose finding is "the path is gone" and would block every removal on
    every other tab, where the path being there is the normal case.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = [System.IO.Path]::GetDirectoryName($PSScriptRoot)
$dll = @(Get-ChildItem -LiteralPath $root -Recurse -Filter 'jf-lint.dll' -File |
    Where-Object { $_.FullName -notmatch '\\obj\\' } |
    Sort-Object LastWriteTime -Descending)

if ($dll.Count -eq 0) { '  FAILED  no jf-lint.dll - build first'; exit 1 }

# Refuse to test a stale build: this loads the assembly directly, so the tool's own
# "a source file is newer than this" warning never runs - that one fires when the EXE
# starts, and this never starts it.
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll[0].FullName

Add-Type -Path $dll[0].FullName

$fail = 0
function Check([string]$what, [bool]$ok, [string]$saw)
{
    if ($ok) { '  ok      {0}' -f $what }
    else { '  FAILED  {0} - saw: {1}' -f $what, $saw; $script:fail++ }
}

function Collect($rows)
{
    $list = [System.Collections.Generic.List[object]]::new()
    foreach ($r in $rows) { $list.Add($r) }
    return , @([JfLint.Ui.Removal]::Collect($list))
}

$path = '/mnt/lib/Anime Series/1080p/Die.Koenigin.der.tausend.Jahre.S01.German'

# ------------------------------------------------------- a row that carries its own victims
$withVictims = [JfLint.Row]::new()
$withVictims.Series = 'Gone'
$withVictims.JellyfinFolder = $path
$withVictims.ItemId = 'aaa'
$withVictims.Victims = [JfLint.Victim[]]@(
    [JfLint.Victim]::new('id-1', 'Series', 'Gone', $path, '\\server\share\Gone'))

$got = Collect @($withVictims)
Check 'a row with victims still hands over exactly those' (
    $got.Count -eq 1 -and $got[0].Id -eq 'id-1' -and $got[0].WinPath -eq '\\server\share\Gone'
) ('{0}: {1}' -f $got.Count, ($got | ForEach-Object { $_.Id }))

# ------------------------------------------------------------------ the flatten-tab row
$flatten = [JfLint.Row]::new()
$flatten.Series = 'Queen Millennia'
$flatten.Finding = '42 episode folders instead of files'
$flatten.JellyfinFolder = $path
$flatten.ItemId = 'season-id'

$got = Collect @($flatten)
Check 'a row without victims gets a path seed' ($got.Count -eq 1 -and $got[0].Path -eq $path) (
    '{0}: {1}' -f $got.Count, ($got | ForEach-Object { $_.Path }))
Check 'the seed carries no id - Expand fills that in' ($got.Count -eq 1 -and $got[0].Id -eq '') (
    ($got | ForEach-Object { '"' + $_.Id + '"' }) -join ',')
# The one that would otherwise block every removal on this tab: the folder IS on disk.
Check 'and no Windows path, so BackOnDisk cannot block it' (
    $got.Count -eq 1 -and [string]::IsNullOrEmpty($got[0].WinPath)
) (($got | ForEach-Object { '"' + $_.WinPath + '"' }) -join ',')

# ------------------------------------------------------------------- the rows that must not
$placeholder = [JfLint.Row]::new()
$placeholder.IsPlaceholder = $true
$placeholder.JellyfinFolder = $path
$placeholder.ItemId = 'x'
$got = Collect @($placeholder)
Check 'a placeholder gets nothing' ($got.Count -eq 0) ('{0}' -f $got.Count)

$cacheOnly = [JfLint.Row]::new()
$cacheOnly.CacheOnly = $true
$cacheOnly.JellyfinFolder = $path
$cacheOnly.ItemId = 'x'
$got = Collect @($cacheOnly)
Check 'a cache-only row gets nothing' ($got.Count -eq 0) ('{0}' -f $got.Count)

# No path: there is no file behind a missing episode.
$fehlend = [JfLint.Scans.MissingRow]::new(
    'Chicago Fire', 'Season 2', 'Chicago Fire', 'sid', 'season-id', 2, 1, 'S02E01', 'title', '2020-01-01', 3, 24)
$got = Collect @($fehlend)
Check 'a missing episode gets nothing - it has no path' ($got.Count -eq 0) ('{0}' -f $got.Count)

# Named explicitly: its path is a library ROOT, not an entry's.
$unzugeordnet = [JfLint.Scans.UnassignedRow]::new(
    'On disk, in no library', 'base', 'M:', '\\server\share\Foo', $path, '3', '0', 0, $false)
$got = Collect @($unzugeordnet)
Check 'an unassigned folder gets nothing - its path is a library root' ($got.Count -eq 0) ('{0}' -f $got.Count)

# The row that made "a path AND an id" the wrong gate. The flatten scan fills an id on the
# fourteen series Jellyfin mis-resolved and on none of the ninety it merely made a mess of,
# so requiring one would have left the button off for ninety of a hundred and four rows.
$ohneId = [JfLint.Row]::new()
$ohneId.Series = 'Chicago Fire'
$ohneId.Finding = '252 episode folders instead of files'
$ohneId.JellyfinFolder = '/mnt/lib/Series/Chicago.Fire.S01.German'
$got = Collect @($ohneId)
Check 'a row with a path but no item id is still removable' (
    $got.Count -eq 1 -and $got[0].Path -eq '/mnt/lib/Series/Chicago.Fire.S01.German'
) ('{0}' -f $got.Count)

# ------------------------------------------------------------------------ two rows, one path
$second = [JfLint.Row]::new()
$second.Series = 'Queen Millennia'
$second.JellyfinFolder = $path
$second.ItemId = 'other-id'
$got = Collect @($flatten, $second)
Check 'two rows on one path seed it once' ($got.Count -eq 1) ('{0}' -f $got.Count)

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
