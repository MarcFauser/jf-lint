#Requires -Version 7.0
<#
    What gets written into the history of a run, and what must NOT.

    The interesting cases are the ones a graph would quietly lie about:

      * placeholders are not findings. They exist so an empty group keeps its header, and
        counting them would inflate every tab that has an empty group
      * an EMPTY group still has to appear, with a zero. A series that falls from 143 to 0 is
        the most interesting line a graph can draw, and it only exists if the zero is written.
        That is why the group list comes from ALL rows and the counts only from the real ones
      * a tab with one rank gets a total and nothing else - the missing-episode tab groups by
        SERIES, and writing hundreds of them as sub-categories would be a different feature
      * the label is the heading with the count taken out. A label carrying "(30)" would be
        wrong the next day and would split one series into a new one on every run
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

$slot = [JfLint.GroupHeading]::CountSlot

function MakeRow([int]$rank, [string]$group, [bool]$placeholder)
{
    $r = [JfLint.Row]::new()
    $r.Rank = $rank
    $r.Group = $group
    $r.GroupFormat = $group -replace '\(\d+\)', "($slot)"
    $r.IsPlaceholder = $placeholder
    return $r
}

function Summarise($pairs)
{
    $list = [System.Collections.Generic.List[System.Collections.Generic.KeyValuePair[string, System.Collections.Generic.IReadOnlyList[JfLint.IScanRow]]]]::new()
    foreach ($p in $pairs)
    {
        $rows = [System.Collections.Generic.List[JfLint.IScanRow]]::new()
        foreach ($item in $p.Rows) { $rows.Add($item) }
        $list.Add([System.Collections.Generic.KeyValuePair[string, System.Collections.Generic.IReadOnlyList[JfLint.IScanRow]]]::new($p.Tab, $rows))
    }
    return [JfLint.RunSummary]::Build($list)
}

$fail = 0
function Check([string]$what, [bool]$ok, [string]$saw)
{
    if ($ok) { '  ok      {0}' -f $what }
    else { '  FAILED  {0} - saw: {1}' -f $what, $saw; $script:fail++ }
}

# --- case 1: four groups, two of them empty (the real poster tab from that night) ---
$poster = @(
    (MakeRow 0 'Too small (0)'  $true),
    (MakeRow 1 'Local (0)'      $true),
    (MakeRow 2 'No poster (2)' $false), (MakeRow 2 'No poster (2)' $false),
    (MakeRow 3 'Landscape (3)' $false), (MakeRow 3 'Landscape (3)' $false), (MakeRow 3 'Landscape (3)' $false)
)
$r = @(Summarise @(@{ Tab = 'LocalImage'; Rows = $poster }))

$total = @($r | Where-Object { $null -eq $_.Rank })
Check 'the tab total ignores placeholders' ($total.Count -eq 1 -and $total[0].Count -eq 5) (
    '{0} row(s), Count={1}' -f $total.Count, $(if ($total.Count) { $total[0].Count } else { '-' }))

$groups = @($r | Where-Object { $null -ne $_.Rank } | Sort-Object Rank)
Check 'all four groups are written, empty ones too' ($groups.Count -eq 4) ('{0}' -f $groups.Count)
Check 'an empty group is a ZERO, not a gap' (
    $groups[0].Count -eq 0 -and $groups[1].Count -eq 0) (
    '{0}/{1}' -f $groups[0].Count, $groups[1].Count)
Check 'the filled groups keep their counts' (
    $groups[2].Count -eq 2 -and $groups[3].Count -eq 3) (
    '{0}/{1}' -f $groups[2].Count, $groups[3].Count)
Check 'the label has no number in it' (
    $groups[3].Label -notmatch '\d' -and $groups[3].Label -eq 'Landscape') $groups[3].Label

# --- case 2: a single rank -> the total alone, no sub-group ---
# That is the missing tab: it groups by SERIES, so every row sits on rank 0.
$missing = @((MakeRow 0 'Series A' $false), (MakeRow 0 'Series B' $false), (MakeRow 0 'Series C' $false))
$r2 = @(Summarise @(@{ Tab = 'Missing'; Rows = $missing }))
Check 'one rank yields the total alone' (
    $r2.Count -eq 1 -and $null -eq $r2[0].Rank -and $r2[0].Count -eq 3) (
    '{0} row(s)' -f $r2.Count)

# --- case 3: several tabs stay apart ---
$r3 = @(Summarise @(
    @{ Tab = 'LocalImage'; Rows = $poster },
    @{ Tab = 'Missing'; Rows = $missing }))
Check 'two tabs stay apart' (
    @($r3 | Where-Object { $_.Tab -eq 'LocalImage' }).Count -eq 5 -and
    @($r3 | Where-Object { $_.Tab -eq 'Missing' }).Count -eq 1) (
    '{0} in total' -f $r3.Count)

# --- THE CONTROL: a tab that RAN and found nothing is a zero, not an absence ---
# Without it a tab with no findings would simply be missing from the graph, which reads as
# "not measured" - and that is exactly the statement that must not be lost.
$r4 = @(Summarise @(@{ Tab = 'Stale'; Rows = @() }))
Check 'a tab that ran and found nothing is a zero' (
    $r4.Count -eq 1 -and $r4[0].Count -eq 0) ('{0} row(s)' -f $r4.Count)

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
