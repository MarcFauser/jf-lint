#Requires -Version 7.0
<#
    Does a group heading count what the filter left, and leave everything else alone?

    "Errors (14)" sat above a single row while a search was running, because the count was
    formatted when the scan ran. It has to be settled when the heading is drawn.

    The number is NOT at the end of the sentence - half the headings read "Errors ({0})" and
    the other half "{0} - {1} folders" - so nothing here may go looking for digits in a
    finished string. The scan hands over the sentence with a slot still open and the slot is
    filled late; these checks are what keeps that promise honest.

    Two halves:

      Render      the pure decision, on its own
      the view    a real grouped CollectionView with a real filter, through the real
                  converter - because "shown" comes from the group and "total" from the rows,
                  and only a live group has both

    The controls are the cases that must NOT change: a scan that hands over no format at all,
    and a heading whose text contains digits and brackets of its own.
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

$sb = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll

    $slot = [JfLint.GroupHeading]::CountSlot
    $out = [System.Collections.Generic.List[string]]::new()

    function Say($out, [string]$what, [bool]$ok, [string]$saw)
    {
        if ($ok) { $out.Add('  ok      ' + $what) }
        else { $out.Add(('  FAILED  {0} - saw: {1}' -f $what, $saw)) }
    }

    # ------------------------------------------------------------------ Render
    $trailing = 'Errors (' + $slot + ')'
    $midway = 'Chicago Fire - ' + $slot + ' folders'

    $r = [JfLint.GroupHeading]::Render($trailing, 'fallback', 14, 14)
    Say $out 'nothing filtered shows the total alone' ($r -eq 'Errors (14)') $r

    $r = [JfLint.GroupHeading]::Render($trailing, 'fallback', 1, 14)
    Say $out 'a filter shows shown/total' ($r -eq 'Errors (1/14)') $r

    $r = [JfLint.GroupHeading]::Render($midway, 'fallback', 1, 8)
    Say $out 'and does the same mid-sentence' ($r -eq 'Chicago Fire - 1/8 folders') $r

    # THE CONTROL. A scan that does not count its groups hands over no format, and its
    # heading has to survive untouched - including one that already looks like a count.
    $r = [JfLint.GroupHeading]::Render($null, 'Doctor Who (2005) - 3 folders', 1, 3)
    Say $out 'no format leaves the heading alone' ($r -eq 'Doctor Who (2005) - 3 folders') $r

    $r = [JfLint.GroupHeading]::Render('', 'Numb3rs', 1, 3)
    Say $out 'and an empty one does too' ($r -eq 'Numb3rs') $r

    # ---------------------------------------------------------------- the view
    # Four real rows in one group, one of them a placeholder, and a filter that keeps one.
    $rows = [System.Collections.Generic.List[object]]::new()
    foreach ($r in @(
        @{ S = 'Queen Millennia'; P = $false },
        @{ S = 'EDENS ZERO'; P = $false },
        @{ S = 'Death Parade'; P = $false },
        @{ S = ''; P = $true })) {
        $row = [JfLint.Row]::new()
        $row.Group = 'To be flattened (3)'
        $row.GroupFormat = 'To be flattened (' + $slot + ')'
        $row.GroupTotal = 3
        $row.Series = $r.S
        $row.IsPlaceholder = $r.P
        $rows.Add($row)
    }

    $view = [System.Windows.Data.CollectionViewSource]::GetDefaultView($rows)
    $view.GroupDescriptions.Add([System.Windows.Data.PropertyGroupDescription]::new('Group'))
    $conv = [JfLint.Ui.GroupHeadingConverter]::new()
    $inv = [System.Globalization.CultureInfo]::InvariantCulture

    $group = @($view.Groups)[0]
    $r = $conv.Convert($group, [string], '1', $inv)
    Say $out 'unfiltered, the placeholder does not count' ($r -eq 'To be flattened (3)') $r

    # Keep one finding. The placeholder stays, the way the window's own filter keeps it.
    $view.Filter = [Predicate[object]]{ param($x) $x.IsPlaceholder -or $x.Series -eq 'EDENS ZERO' }
    $group = @($view.Groups)[0]
    $r = $conv.Convert($group, [string], '1', $inv)
    Say $out 'filtered, the heading counts what is left' ($r -eq 'To be flattened (1/3)') $r

    # And the control for THAT: with the filter dropped it has to go back, or "it changed"
    # would only mean the filter broke the group.
    $view.Filter = $null
    $group = @($view.Groups)[0]
    $r = $conv.Convert($group, [string], '1', $inv)
    Say $out 'and goes back when the filter is dropped' ($r -eq 'To be flattened (3)') $r

    # ------------------------------------------------- two levels, missing episodes
    # Series above, season below. The SEASON heading counts its rows. The SERIES heading
    # says "3 / 24 missing" - missing out of the episodes the series has, a different
    # figure - and is handed over with no format, so it has to survive the same filter
    # untouched. That pair is the point of this block.
    $two = [System.Collections.Generic.List[object]]::new()
    foreach ($e in @('S02E01', 'S02E02', 'S02E03')) {
        $two.Add([JfLint.Scans.MissingRow]::new(
            'Chicago Fire   3 / 24 missing',
            'Season 2   3 missing',
            'Chicago Fire', 'sid', 'seid', 2, 1, $e, 'title', '2020-01-01', 3, 24))
    }

    foreach ($row in $two) {
        $row.Group2Format = 'Season 2   ' + $slot + ' missing'
        $row.Group2Total = 3
    }

    $twoView = [System.Windows.Data.CollectionViewSource]::GetDefaultView($two)
    $twoView.GroupDescriptions.Add([System.Windows.Data.PropertyGroupDescription]::new('Group'))
    $twoView.GroupDescriptions.Add([System.Windows.Data.PropertyGroupDescription]::new('Group2'))
    $twoView.Filter = [Predicate[object]]{ param($x) $x.Code -eq 'S02E02' }

    $outer = @($twoView.Groups)[0]
    $inner = @($outer.Items)[0]

    $r = $conv.Convert($inner, [string], '2', $inv)
    Say $out 'the season heading counts what is left' ($r -eq 'Season 2   1/3 missing') $r

    $r = $conv.Convert($outer, [string], '1', $inv)
    Say $out 'the series heading above it is left alone' ($r -eq 'Chicago Fire   3 / 24 missing') $r

    # No leading comma. The comma is for surviving ONE unroll, and there is none to survive
    # here: the runspace hands its pipeline output straight to Invoke(), so a wrapped array
    # arrives as a single object and every count taken of it reads 1.
    return $out.ToArray()
}

$rs = [runspacefactory]::CreateRunspace()
$rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
$ps = [powershell]::Create(); $ps.Runspace = $rs
$null = $ps.AddScript($sb.ToString()).AddArgument($dll[0].FullName)
$lines = @($ps.Invoke())
foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
$ps.Dispose(); $rs.Close()

if ($lines.Count -eq 0) { '  FAILED  the run produced nothing'; exit 1 }
$lines | ForEach-Object { $_ }

# The line before the verdict: were all the checks even reached?
if ($lines.Count -lt 10) { '  FAILED  only {0} of 10 checks ran' -f $lines.Count; exit 1 }

''
$bad = @($lines | Where-Object { $_ -match 'FAILED' })
if ($bad.Count -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $bad.Count; exit 1 }
