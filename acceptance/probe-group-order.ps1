#Requires -Version 7.0
<#
    Does sorting a grouped table leave the groups where they were?

    The complaint: in the "one folder per episode" tab, clicking a column header moved the
    lower group above the upper one. A grouped view orders its groups by whatever sort is
    applied to it, so the default behaviour re-sorts the groups and not just the rows - and
    those two groups are not interchangeable. The first one is what Jellyfin got wrong.

    This drives the real JfLint.Ui.GridSort against a real DataGrid with real JfLint.Row
    objects. No session, no server, no scan: the whole point of the fix living in a type of
    its own is that it can be checked like this.

    THE FIRST RUN IS THE CONTROL. Without it the second proves nothing, because "the groups
    did not move" also describes a table that cannot sort at all:

      WPF's own sorting   the groups MUST move        (the complaint, reproduced)
      GridSort            the groups MUST stay put

    And both runs assert that the rows below actually changed order - otherwise a sort that
    silently did nothing would pass as a fix.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# NOT Split-Path -LiteralPath .. -Parent: that combination is not a valid parameter set, and
# the error it throws names neither parameter.
$root = [System.IO.Path]::GetDirectoryName($PSScriptRoot)
$dllPath = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'
$dll = @(if (Test-Path -LiteralPath $dllPath) { Get-Item -LiteralPath $dllPath })

if ($dll.Count -eq 0) { '  FAILED  no jf-lint.dll - build first'; exit 1 }

# Refuse to test a stale build: this loads the assembly directly, so the tool's own
# "a source file is newer than this" warning never runs - that one fires when the EXE
# starts, and this never starts it.
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll[0].FullName

$sb = {
    param($dll, $useGridSort)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll

    # The data has to be able to produce the complaint, and that takes some care. A grouped
    # view orders its groups by the FIRST ROW of each that the sort puts forward - so with the
    # alphabetically first series sitting in the FIRST group, an ascending sort leaves the
    # groups where they were and the control passes on a table that never moved. The first
    # attempt here did exactly that.
    #
    # So: the wanted-first group holds the LATE names, the wanted-second group the early ones.
    # Ascending by series then pulls the second group to the top, which is the bug. The group
    # names are also chosen against the alphabet, so that a sort by the heading cannot pass
    # for a fix either.
    $rows = [System.Collections.Generic.List[object]]::new()
    foreach ($r in @(
        @{ G = 'Z first - what Jellyfin got wrong'; Rank = 0; S = 'Yankee'; K = '000002' },
        @{ G = 'Z first - what Jellyfin got wrong'; Rank = 0; S = 'Xray';   K = '000001' },
        @{ G = 'A second - merely untidy';          Rank = 1; S = 'Bravo';  K = '000004' },
        @{ G = 'A second - merely untidy';          Rank = 1; S = 'Alpha';  K = '000003' }))
        {
        $row = [JfLint.Row]::new()
        $row.Group = $r.G
        $row.Rank = $r.Rank
        $row.Series = $r.S
        $row.SortKey = $r.K
        $rows.Add($row)
    }

    $grid = [System.Windows.Controls.DataGrid]::new()
    $grid.AutoGenerateColumns = $false

    # As read-only as the real grids. Otherwise the DataGrid adds a NewItemPlaceholder,
    # which turns up while walking the view and is neither a row nor a group.
    $grid.IsReadOnly = $true
    $grid.CanUserAddRows = $false
    $col = [System.Windows.Controls.DataGridTextColumn]::new()
    $col.Header = 'Series'
    $col.SortMemberPath = 'Series'
    $col.Binding = [System.Windows.Data.Binding]::new('Series')
    $grid.Columns.Add($col)
    $grid.ItemsSource = $rows

    $view = [System.Windows.Data.CollectionViewSource]::GetDefaultView($rows)
    $view.GroupDescriptions.Add([System.Windows.Data.PropertyGroupDescription]::new('Group'))

    # Two traps in three lines here, both of which look like a fault in the code under test:
    #
    #   Groups is null until the view has grouped, and piping $null through ForEach-Object
    #   runs the block once with $_ = $null, which fails on .Name under StrictMode.
    #
    #   The elements are MS.Internal.Data.CollectionViewGroupInternal - an INTERNAL type, so
    #   PowerShell cannot reach its members at all and reports the very same "property 'Name'
    #   cannot be found". Casting to the public base CollectionViewGroup is what makes Name
    #   readable.
    function GroupOrder($v)
    {
        if ($null -eq $v.Groups) { return @() }
        return @(@($v.Groups) | Where-Object { $null -ne $_ } |
            Where-Object { $_ -is [System.Windows.Data.CollectionViewGroup] } |
            ForEach-Object { ([System.Windows.Data.CollectionViewGroup]$_).Name })
    }

    function RowOrder($v)
    {
        return @(@($v) | Where-Object { $_ -is [JfLint.Row] } | ForEach-Object { $_.Series })
    }

    $groupsBefore = GroupOrder $view
    $rowsBefore = RowOrder $view

    if ($useGridSort)
    {
        $null = [JfLint.Ui.GridSort]::Apply($grid, $col)
    }
    else
    {
        # What WPF does on its own for a clicked header.
        $view.SortDescriptions.Clear()
        $view.SortDescriptions.Add(
            [System.ComponentModel.SortDescription]::new('Series', [System.ComponentModel.ListSortDirection]::Ascending))
    }

    [pscustomobject]@{
        GroupsBefore = $groupsBefore
        GroupsAfter = GroupOrder $view
        RowsBefore = $rowsBefore
        RowsAfter = RowOrder $view
    }
}

function Run($useGridSort)
{
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $null = $ps.AddScript($sb.ToString()).AddArgument($dll[0].FullName).AddArgument($useGridSort)
    $out = @($ps.Invoke())
    foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
    $ps.Dispose(); $rs.Close()
    if ($out.Count -eq 0) { return $null }
    $out[-1]
}

$wpf = Run $false
$ours = Run $true

if ($null -eq $wpf -or $null -eq $ours) { '  FAILED  a run produced nothing at all'; exit 1 }

$fail = 0

# The line before the verdict: were there rows to sort in the first place?
foreach ($r in @(@{ N = 'WPF'; R = $wpf }, @{ N = 'GridSort'; R = $ours }))
{
    if (@($r.R.RowsBefore).Count -ne 4 -or @($r.R.GroupsBefore).Count -ne 2)
    {
        '  FAILED  {0}: the table did not hold 4 rows in 2 groups to begin with' -f $r.N
        $fail++
    }
}

'  {0,-10} groups before : {1}' -f 'WPF', ($wpf.GroupsBefore -join '  |  ')
'  {0,-10} groups after  : {1}' -f 'WPF', ($wpf.GroupsAfter -join '  |  ')
'  {0,-10} groups after  : {1}' -f 'GridSort', ($ours.GroupsAfter -join '  |  ')
''

# 1. The control: WPF on its own MUST move the groups, or this probe tests nothing.
if (($wpf.GroupsBefore -join '|') -ne ($wpf.GroupsAfter -join '|'))
{
    '  ok      the complaint reproduces: WPF re-orders the groups'
}
else
{
    '  FAILED  WPF left the groups alone - then there is nothing here to fix'
    $fail++
}

# 2. The fix: the groups stay exactly where the rows put them.
if (($ours.GroupsBefore -join '|') -eq ($ours.GroupsAfter -join '|'))
{
    '  ok      GridSort keeps the group order'
}
else
{
    '  FAILED  GridSort moved the groups too: {0}' -f ($ours.GroupsAfter -join ' | ')
    $fail++
}

# 3. And it still sorts. A fix that quietly stopped sorting would pass check 2.
if (($ours.RowsBefore -join '|') -ne ($ours.RowsAfter -join '|'))
{
    '  ok      the rows below did re-order: {0}' -f ($ours.RowsAfter -join ', ')
}
else
{
    '  FAILED  nothing sorted at all - the rows are in their original order'
    $fail++
}

# 4. Within each group, ascending. Rank first must not disturb the column sort.
$first = @($ours.RowsAfter)[0..1]
$second = @($ours.RowsAfter)[2..3]
if (($first -join '|') -eq 'Xray|Yankee' -and ($second -join '|') -eq 'Alpha|Bravo')
{
    '  ok      sorted within each group, not across them'
}
else
{
    '  FAILED  rows within the groups are wrong: {0}' -f ($ours.RowsAfter -join ', ')
    $fail++
}

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
