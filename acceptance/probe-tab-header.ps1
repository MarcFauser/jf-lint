#Requires -Version 7.0
<#
    Does the tab header split into one number per group, and only where that makes sense?

    "One folder per episode (104)" was the complaint: it adds fourteen broken series to
    ninety untidy ones and reports the sum, which is the one number the tab is not about.
    It should read (14 + 90), and while something is being searched (1/14 + 0/90).

    Four things can go wrong here, and three of them look fine from the outside:

      the ENTITY case      a tab grouped by series has hundreds of groups. Splitting it
                           would print hundreds of numbers - so it must NOT split, and that
                           is the control: without it, "it split" proves nothing.
      groups vs RANKS      the unassigned-folders scan puts ranks 0 and 1 under one heading
                           and rank 2 under the other. Counting per rank prints three numbers
                           over two visible groups.
      the ORDER            the wanted-first group is deliberately named last in the alphabet,
                           so a sort by heading cannot pass for a sort by rank.
      placeholders         an empty group is held open by a placeholder row. It has to keep
                           its position and count zero, not one.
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

function New-Row([string]$group, [int]$rank, [string]$series, [bool]$placeholder = $false)
{
    $r = [JfLint.Row]::new()
    $r.Group = $group
    $r.Rank = $rank
    $r.Series = $series
    $r.IsPlaceholder = $placeholder
    return $r
}

# NOTE the leading comma on the return, and NOTHING at the call sites. Returning a plain
# @() does not survive the return - the pipeline unrolls it and an EMPTY result arrives as
# $null, so the first check here, the one that expects nothing, dies on .Count. The comma
# survives exactly one unroll and is the fix; wrapping at the caller as WELL just puts the
# array inside another array, and then every check sees one element called Object[].
function Split-Of($rows)
{
    $list = [System.Collections.Generic.List[JfLint.IScanRow]]::new()
    foreach ($r in $rows) { $list.Add($r) }
    return , @([JfLint.Ui.TabHeader]::Split($list))
}

$fail = 0
function Check([string]$what, [bool]$ok, [string]$saw)
{
    if ($ok) { '  ok      {0}' -f $what }
    else { '  FAILED  {0} - saw: {1}' -f $what, $saw; $script:fail++ }
}

# ---------------------------------------------------------------- the control
# Grouped by series, every row at rank 0. This MUST come back empty, or every findings
# tab in the tool grows a header of three hundred numbers.
$entity = @(
    New-Row 'Chicago Fire' 0 'Chicago Fire'
    New-Row 'Chicago Fire' 0 'Chicago Fire'
    New-Row 'Akte X' 0 'Akte X'
    New-Row 'Doctor Who' 0 'Doctor Who')
$got = Split-Of $entity
Check 'a tab grouped by series does not split' ($got.Count -eq 0) ($got -join ' | ')

# ------------------------------------------------------------- the flatten tab
# Two ranks, two groups, and the wanted-first group is named LAST in the alphabet so
# that ordering by heading would be visibly wrong.
$flatten = @(
    New-Row 'Z broken (2)' 0 'Queen Millennia'
    New-Row 'Z broken (2)' 0 'EDENS ZERO'
    New-Row 'A untidy (3)' 1 'Chicago Fire'
    New-Row 'A untidy (3)' 1 'Akte X'
    New-Row 'A untidy (3)' 1 'Doctor Who')
$got = Split-Of $flatten
Check 'two ranks split, worst group first' (($got -join '|') -eq 'Z broken (2)|A untidy (3)') ($got -join ' | ')

# --------------------------------------------------- three ranks, but TWO groups
# What the unassigned-folders scan produces: ranks 0 and 1 share a heading.
$unassigned = @(
    New-Row 'On disk, in no library' 0 'one'
    New-Row 'On disk, in no library' 1 'two'
    New-Row 'Configured in Jellyfin, no longer there' 2 'three')
$got = Split-Of $unassigned
Check 'three ranks over two groups give TWO numbers' ($got.Count -eq 2) ('{0}: {1}' -f $got.Count, ($got -join ' | '))

# ------------------------------------------------------------- an empty group
# The placeholder holds the group open. It must still be named, so the position of the
# other number does not move.
$empty = @(
    New-Row 'Z broken (0)' 0 '' $true
    New-Row 'A untidy (2)' 1 'Chicago Fire'
    New-Row 'A untidy (2)' 1 'Akte X')
$got = Split-Of $empty
Check 'an empty group keeps its place' (($got -join '|') -eq 'Z broken (0)|A untidy (2)') ($got -join ' | ')

# ------------------------------------------------------------------ the wording
$line = [JfLint.Ui.TabHeader]::Compose('One folder per episode', [string[]]@('14', '90'))
Check 'reads "One folder per episode (14 + 90)"' ($line -eq 'One folder per episode (14 + 90)') $line

$line = [JfLint.Ui.TabHeader]::Compose('One folder per episode', [string[]]@('1/14', '0/90'))
Check 'and "(1/14 + 0/90)" while searching' ($line -eq 'One folder per episode (1/14 + 0/90)') $line

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
