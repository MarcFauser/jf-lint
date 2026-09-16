#Requires -Version 7.0
<#
    Does Escape empty a search box - and, more to the point, when does it NOT?

    The wanted half is one line and hard to get wrong. The controls are the reason this file
    exists: a handler that simply matched on the key would swallow Ctrl+Esc, which opens the
    Start menu, and would eat a plain Escape in an empty box - the press a dialog closes on.
    Neither would ever be noticed by the person who asked for the feature.

    "Only while the caret is in the box" is deliberately NOT asserted here. It is not a test
    inside the decision, it is the shape of the wiring: the handler hangs on the TextBox, so a
    key pressed anywhere else never reaches it. There is nothing to measure that a window
    would not simply confirm by construction.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = [System.IO.Path]::GetDirectoryName($PSScriptRoot)
$dll = @(Get-ChildItem -LiteralPath $root -Recurse -Filter 'jf-lint.dll' -File |
    Where-Object { $_.FullName -notmatch '\\obj\\' } |
    Sort-Object LastWriteTime -Descending)

if ($dll.Count -eq 0) { '  FAILED  no jf-lint.dll - build first'; exit 1 }

# Refuse to test a stale build: this loads the assembly directly, so the tool's own
# "a source file is newer than this" warning never runs.
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll[0].FullName

Add-Type -AssemblyName PresentationCore, WindowsBase
Add-Type -Path $dll[0].FullName

$none = [System.Windows.Input.ModifierKeys]::None
$ctrl = [System.Windows.Input.ModifierKeys]::Control
$shift = [System.Windows.Input.ModifierKeys]::Shift
$alt = [System.Windows.Input.ModifierKeys]::Alt
$kEsc = [System.Windows.Input.Key]::Escape
$kA = [System.Windows.Input.Key]::A
$kEnter = [System.Windows.Input.Key]::Enter

$fail = 0
function Check([string]$what, [bool]$ok, [string]$saw)
{
    if ($ok) { '  ok      {0}' -f $what }
    else { '  FAILED  {0} - saw: {1}' -f $what, $saw; $script:fail++ }
}

function Raeumt($key, $mods, $text)
{
    return [string][JfLint.Ui.SearchBox]::ShouldClear($key, $mods, $text)
}

Check 'Escape clears a box with text'  ((Raeumt $kEsc $none 'buck') -eq 'True')  (Raeumt $kEsc $none 'buck')
Check 'one character is text too'      ((Raeumt $kEsc $none 'b') -eq 'True')     (Raeumt $kEsc $none 'b')
Check 'a blank is text too'            ((Raeumt $kEsc $none ' ') -eq 'True')     (Raeumt $kEsc $none ' ')

# THE CONTROLS. Each of these must stay with whoever owns it, and each would be silently
# swallowed by a handler that matched on the key alone.
Check 'an EMPTY box lets Escape pass'  ((Raeumt $kEsc $none '') -eq 'False')     (Raeumt $kEsc $none '')
Check 'so does an unset box'           ((Raeumt $kEsc $none $null) -eq 'False')  (Raeumt $kEsc $none $null)
Check 'Ctrl+Esc stays with the shell'  ((Raeumt $kEsc $ctrl 'buck') -eq 'False') (Raeumt $kEsc $ctrl 'buck')
Check 'Shift+Esc stays with the shell' ((Raeumt $kEsc $shift 'buck') -eq 'False') (Raeumt $kEsc $shift 'buck')
Check 'Alt+Esc stays with the shell'   ((Raeumt $kEsc $alt 'buck') -eq 'False')  (Raeumt $kEsc $alt 'buck')
Check 'a letter is left alone'         ((Raeumt $kA $none 'buck') -eq 'False')   (Raeumt $kA $none 'buck')
Check 'Enter is left alone'            ((Raeumt $kEnter $none 'buck') -eq 'False') (Raeumt $kEnter $none 'buck')

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
