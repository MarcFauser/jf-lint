#Requires -Version 7.0
<#
    Where do Home and End land in a read-only grid?

    A DataGrid reads them as "first and last CELL of this row" and puts the jump to the top
    and bottom of the table on Ctrl+Home and Ctrl+End. In these grids a row has nothing to
    walk along, so the plain keys moved sideways and stayed where they were.

    The controls are the cases that must stay with WPF, and they matter more than the two
    that changed: a handler that claims every Home and End would break Shift+Home, which
    extends a selection, and would take Ctrl+Home, which already does the right thing.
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

Add-Type -AssemblyName PresentationCore, WindowsBase
Add-Type -Path $dll[0].FullName

$none = [System.Windows.Input.ModifierKeys]::None
$ctrl = [System.Windows.Input.ModifierKeys]::Control
$shift = [System.Windows.Input.ModifierKeys]::Shift
$kHome = [System.Windows.Input.Key]::Home  # NOT $home - that one is read-only in PowerShell
$kEnd = [System.Windows.Input.Key]::End
$kDown = [System.Windows.Input.Key]::Down

$fail = 0
function Check([string]$what, [bool]$ok, [string]$saw)
{
    if ($ok) { '  ok      {0}' -f $what }
    else { '  FAILED  {0} - saw: {1}' -f $what, $saw; $script:fail++ }
}

function Ziel($key, $mods, [int]$count)
{
    $r = [JfLint.Ui.GridKeys]::JumpTarget($key, $mods, $count)
    if ($null -eq $r) { return 'null' }
    return [string]$r
}

Check 'Home goes to the first row'  ((Ziel $kHome $none 42) -eq '0')  (Ziel $kHome $none 42)
Check 'End goes to the last row'    ((Ziel $kEnd $none 42) -eq '41') (Ziel $kEnd $none 42)
Check 'one row: both land on it'    ((Ziel $kHome $none 1) -eq '0' -and (Ziel $kEnd $none 1) -eq '0') (
    '{0}/{1}' -f (Ziel $kHome $none 1), (Ziel $kEnd $none 1))

# THE CONTROLS. Each of these must stay with WPF, and each would be silently swallowed by a
# handler that simply matched on the key.
Check 'Ctrl+Home is left alone'     ((Ziel $kHome $ctrl 42) -eq 'null')  (Ziel $kHome $ctrl 42)
Check 'Ctrl+End is left alone'      ((Ziel $kEnd $ctrl 42) -eq 'null')   (Ziel $kEnd $ctrl 42)
Check 'Shift+Home is left alone'    ((Ziel $kHome $shift 42) -eq 'null') (Ziel $kHome $shift 42)
Check 'Shift+End is left alone'     ((Ziel $kEnd $shift 42) -eq 'null')  (Ziel $kEnd $shift 42)
Check 'another key is left alone'   ((Ziel $kDown $none 42) -eq 'null')  (Ziel $kDown $none 42)

# An empty grid has no row to land on. Without this the End case would return -1 and index
# a list that has nothing in it.
Check 'an empty grid yields nothing' (
    (Ziel $kHome $none 0) -eq 'null' -and (Ziel $kEnd $none 0) -eq 'null'
) ('{0}/{1}' -f (Ziel $kHome $none 0), (Ziel $kEnd $none 0))

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
