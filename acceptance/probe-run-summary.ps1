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

Add-Type -AssemblyName PresentationCore, WindowsBase
Add-Type -Path $dll[0].FullName

$slot = [JfLint.GroupHeading]::CountSlot

function Zeile([int]$rank, [string]$gruppe, [bool]$platzhalter)
{
    $r = [JfLint.Row]::new()
    $r.Rank = $rank
    $r.Group = $gruppe
    $r.GroupFormat = $gruppe -replace '\(\d+\)', "($slot)"
    $r.IsPlaceholder = $platzhalter
    return $r
}

function Baue($paare)
{
    $liste = [System.Collections.Generic.List[System.Collections.Generic.KeyValuePair[string, System.Collections.Generic.IReadOnlyList[JfLint.IScanRow]]]]::new()
    foreach ($p in $paare)
    {
        $rows = [System.Collections.Generic.List[JfLint.IScanRow]]::new()
        foreach ($z in $p.Rows) { $rows.Add($z) }
        $liste.Add([System.Collections.Generic.KeyValuePair[string, System.Collections.Generic.IReadOnlyList[JfLint.IScanRow]]]::new($p.Tab, $rows))
    }
    return [JfLint.RunSummary]::Build($liste)
}

$fail = 0
function Check([string]$what, [bool]$ok, [string]$saw)
{
    if ($ok) { '  ok      {0}' -f $what }
    else { '  FAILED  {0} - saw: {1}' -f $what, $saw; $script:fail++ }
}

# --- Fall 1: vier Gruppen, zwei davon leer (der echte Poster-Tab von heute Nacht) ---
$poster = @(
    (Zeile 0 'Zu klein (0)'   $true),
    (Zeile 1 'Lokal (0)'      $true),
    (Zeile 2 'Kein Poster (2)' $false), (Zeile 2 'Kein Poster (2)' $false),
    (Zeile 3 'Quer (3)' $false), (Zeile 3 'Quer (3)' $false), (Zeile 3 'Quer (3)' $false)
)
$r = @(Baue @(@{ Tab = 'LocalImage'; Rows = $poster }))

$total = @($r | Where-Object { $null -eq $_.Rank })
Check 'the tab total ignores placeholders' ($total.Count -eq 1 -and $total[0].Count -eq 5) (
    '{0} Zeile(n), Count={1}' -f $total.Count, $(if ($total.Count) { $total[0].Count } else { '-' }))

$gruppen = @($r | Where-Object { $null -ne $_.Rank } | Sort-Object Rank)
Check 'all four groups are written, empty ones too' ($gruppen.Count -eq 4) ('{0}' -f $gruppen.Count)
Check 'an empty group is a ZERO, not a gap' (
    $gruppen[0].Count -eq 0 -and $gruppen[1].Count -eq 0) (
    '{0}/{1}' -f $gruppen[0].Count, $gruppen[1].Count)
Check 'the filled groups keep their counts' (
    $gruppen[2].Count -eq 2 -and $gruppen[3].Count -eq 3) (
    '{0}/{1}' -f $gruppen[2].Count, $gruppen[3].Count)
Check 'the label has no number in it' (
    $gruppen[3].Label -notmatch '\d' -and $gruppen[3].Label -eq 'Quer') $gruppen[3].Label

# --- Fall 2: ein einziger Rang -> nur die Gesamtzahl, keine Untergruppe ---
# Das ist der Missing-Tab: er gruppiert nach SERIE, alle Zeilen liegen auf Rang 0.
$missing = @((Zeile 0 'Serie A' $false), (Zeile 0 'Serie B' $false), (Zeile 0 'Serie C' $false))
$r2 = @(Baue @(@{ Tab = 'Missing'; Rows = $missing }))
Check 'one rank yields the total alone' (
    $r2.Count -eq 1 -and $null -eq $r2[0].Rank -and $r2[0].Count -eq 3) (
    '{0} Zeile(n)' -f $r2.Count)

# --- Fall 3: mehrere Tabs bleiben getrennt ---
$r3 = @(Baue @(
    @{ Tab = 'LocalImage'; Rows = $poster },
    @{ Tab = 'Missing'; Rows = $missing }))
Check 'two tabs stay apart' (
    @($r3 | Where-Object { $_.Tab -eq 'LocalImage' }).Count -eq 5 -and
    @($r3 | Where-Object { $_.Tab -eq 'Missing' }).Count -eq 1) (
    '{0} gesamt' -f $r3.Count)

# --- DIE KONTROLLE: ein leerer Tab, der GELAUFEN ist, ergibt eine Null und kein Nichts ---
# Ohne sie wuerde ein Tab ohne Funde in der Grafik einfach fehlen, was aussieht wie
# "nicht gemessen" und genau die Aussage ist, die nicht verlorengehen darf.
$r4 = @(Baue @(@{ Tab = 'Stale'; Rows = @() }))
Check 'a tab that ran and found nothing is a zero' (
    $r4.Count -eq 1 -and $r4[0].Count -eq 0) ('{0} Zeile(n)' -f $r4.Count)

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
