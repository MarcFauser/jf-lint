#Requires -Version 7.0
<#
    Does a double-click open the folder itself, or its parent?

    The complaint: whatever row was double-clicked, Explorer came up one level too high with
    the folder merely highlighted. "/select," does that by design - it opens the CONTAINING
    folder and selects the item in it - and it was used for everything.

    For a file there is no choice: handed a file as a plain argument, Explorer tries to open
    it as a folder and fails. For a folder it is the wrong end of the stick, and every row on
    the findings tabs points at a folder.

    So both branches are asserted, not just the fixed one. A version that dropped "/select,"
    everywhere would pass a check that only looked at folders, and would quietly break every
    row that points at a file.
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

$folder = '\\server\share\Anime Series\1080p\Some.Release.S01.German'
$file = '\\server\share\Anime Series\1080p\Some.Release.S01.German\episode.mkv'

$r = [JfLint.Ui.ExplorerCommand]::Argument($folder, $true)
Check 'a folder opens itself' ($r -eq ('"' + $folder + '"')) $r

# THE OTHER BRANCH, and it is not decoration: without /select, Explorer treats a file as a
# folder and opens nothing at all.
$r = [JfLint.Ui.ExplorerCommand]::Argument($file, $false)
Check 'a file still opens its folder, selected' ($r -eq ('/select,"' + $file + '"')) $r

# Quoted either way. These paths have spaces in them - every one of the user's does.
$r = [JfLint.Ui.ExplorerCommand]::Argument($folder, $true)
Check 'a path with spaces stays quoted' ($r.StartsWith('"') -and $r.EndsWith('"')) $r

$r = [JfLint.Ui.ExplorerCommand]::Argument($file, $false)
Check 'and so does the selected form' ($r.EndsWith('"') -and $r.Contains('/select,"')) $r

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
