#Requires -Version 7.0
<#
    The language files: does every key the tool asks for exist, and do the two files agree?

    Rescued from the PowerShell tool's own tests, which is why it looks in two places. Its
    original two checks were about jf-lint.ps1 - the {{Key}} placeholders in its XAML string
    and its $Lang.Xxx lookups - and both die with that file. The other two are about the
    lang\*.json files themselves and hold for whatever reads them.

    So the PowerShell half runs only while jf-lint.ps1 is still there, and the C# half asks
    the built assembly rather than grepping it: the tab headers, column headings, toolbar
    captions and menu labels are string literals in TABLES, not inside a Lang.T(...) call, so
    a regex over the sources finds the 80 literal lookups and misses every one of those.

    Why it matters that this is checked at all: Lang.T answers a key it does not know with
    "{{Key}}". That is deliberate and much better than a blank - but it is only visible if
    somebody opens the tab it is on.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$en = Get-Content (Join-Path $root 'lang\en.json') -Raw | ConvertFrom-Json
$de = Get-Content (Join-Path $root 'lang\de.json') -Raw | ConvertFrom-Json
$enKeys = @($en.PSObject.Properties.Name)
$deKeys = @($de.PSObject.Properties.Name)
'  en.json parses, {0} keys' -f $enKeys.Count
'  de.json parses, {0} keys' -f $deKeys.Count

# ---- the two files against each other ------------------------------------------------

$orphanDe = @($deKeys | Where-Object { $_ -notin $enKeys })
if ($orphanDe) { '  !! in de.json but not en.json (unreachable - English is the fallback): {0}' -f ($orphanDe -join ', ') }
else { '  no de-only keys  OK' }

$onlyEn = @($enKeys | Where-Object { $_ -notin $deKeys -and $_ -ne '_comment' })
if ($onlyEn) { '  untranslated (falls back to English): {0}' -f ($onlyEn -join ', ') }
else { '  de.json is complete  OK' }

# ---- what the C# build asks for ------------------------------------------------------

$dll = Join-Path $root 'JfLint\bin\Debug\net10.0-windows\jf-lint.dll'
if (-not (Test-Path -LiteralPath $dll)) { throw "not built: $dll" }

# Refuse to test a stale build: this loads the assembly directly, so the tool's own
# "a source file is newer than this" warning never runs - that one fires when the EXE
# starts, and this never starts it.
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

# The literals, from the sources. Covers Lang.T("Foo") and lang.T("Foo", ...) alike.
$fromSource = [System.Collections.Generic.List[string]]::new()
foreach ($f in (Get-ChildItem (Join-Path $root 'JfLint') -Recurse -Filter '*.cs' |
                Where-Object { $_.FullName -notmatch '\\(obj|bin)\\' }))
{
    foreach ($m in [regex]::Matches([System.IO.File]::ReadAllText($f.FullName), '\bT\("(\w+)"'))
    {
        $fromSource.Add($m.Groups[1].Value)
    }
}

# The tables, from the assembly. These hold their keys as plain strings, so no regex over
# the sources can tell them apart from any other string literal.
$sb = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll

    $keys = [System.Collections.Generic.List[string]]::new()
    foreach ($tab in [JfLint.Ui.TabRegistry]::All)
    {
        $keys.Add($tab.HeaderKey)
        $keys.Add($tab.HintKey)
        foreach ($col in $tab.Columns) { $keys.Add($col.HeaderKey) }

        # The lower list of a tab that has one. Added 2026-09-02 with the second such tab, and
        # it was overdue: the columns of the FIRST one had never been checked here, so a typo
        # in one of its five headers would have shown as a blank column heading and nothing
        # else. The pane's own seven keys join them for the reason OkPaneTexts exists - they
        # used to be built as prefix + suffix, which no regex over the sources can see.
        foreach ($col in ($tab.OkColumns ?? @())) { $keys.Add($col.HeaderKey) }
        if ($tab.OkTexts)
        {
            foreach ($p in $tab.OkTexts.PSObject.Properties) { $keys.Add($p.Value) }
        }
    }
    # EVERY static list on Toolbar, found by reflection rather than named here. The right-hand
    # group was split off when the view controls moved to the far end, and a loop that named
    # only Buttons kept walking only Buttons - the total fell from 151 to 149 and nothing said
    # so. Naming the tables here reproduces, inside the check, exactly the failure the tables
    # exist to prevent; asking the type means a third group is covered the day it appears.
    foreach ($prop in [JfLint.Ui.Toolbar].GetProperties())
    {
        foreach ($b in $prop.GetValue($null)) { if ($b) { $keys.Add($b.LabelKey); $keys.Add($b.TipKey) } }
    }
    foreach ($e in [JfLint.Ui.RowMenu]::Entries) { if ($e) { $keys.Add($e.LabelKey); if ($e.GestureKey) { $keys.Add($e.GestureKey) } } }
    $keys.ToArray()
}

# STA: the assembly is a WPF one, and loading it outside STA has bitten this project before.
$rs = [runspacefactory]::CreateRunspace()
$rs.ApartmentState = 'STA'
$rs.ThreadOptions = 'ReuseThread'
$rs.Open()
$ps = [powershell]::Create()
$ps.Runspace = $rs
$null = $ps.AddScript($sb.ToString()).AddArgument($dll)
$fromTables = @($ps.Invoke())
foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
$ps.Dispose()
$rs.Close()

$used = @($fromSource + $fromTables | Sort-Object -Unique)
'  {0} distinct keys asked for by the C# build ({1} literal, {2} from the tables)' -f `
    $used.Count, @($fromSource | Sort-Object -Unique).Count, @($fromTables | Sort-Object -Unique).Count

# The positive control. Both halves have silently found nothing before - the row-menu probe
# reported "0 tabs without a menu" while locating zero grids - so this asserts that the
# measurement CAN fail before believing that it did not.
if ($fromTables.Count -eq 0) { throw 'no keys came back from the tables - the probe is broken, not the build' }
if ($fromSource.Count -eq 0) { throw 'no literal Lang.T keys found in the sources - the pattern is wrong' }
if (('ThisKeyDoesNotExist' -in $enKeys)) { throw 'the control key exists - pick another' }
$control = @('ThisKeyDoesNotExist' | Where-Object { $_ -notin $enKeys })
if ($control.Count -ne 1) { throw 'the missing-key test does not detect a missing key' }

$missing = @($used | Where-Object { $_ -notin $enKeys })
if ($missing) { '  !! asked for but not in en.json: {0}' -f ($missing -join ', ') }
else { '  every key the C# asks for resolves in en.json  OK' }

# Keys that exist and nothing asks for. Not an error - the PowerShell tool still uses many
# of them - but the list is what says which ones can go with it.
$unused = @($enKeys | Where-Object { $_ -notin $used -and $_ -ne '_comment' })
'  {0} key(s) in en.json that the C# does not ask for (yet)' -f $unused.Count

# ---- and the PowerShell tool, while it is still here ---------------------------------

$psTool = Join-Path $root 'powershell\jf-lint.ps1'
if (-not (Test-Path -LiteralPath $psTool))
{
    '  jf-lint.ps1 is gone - the placeholder and $Lang.* checks retired with it'
    return
}

$script = Get-Content $psTool -Raw
$placeholders = @([regex]::Matches($script, '\{\{(\w+)\}\}') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)

# The lookahead excludes METHOD calls. $Lang is a hashtable, so $Lang.ContainsKey($k) matches
# a bare \$Lang\.(\w+) and was reported as a missing key by every run of the original version
# of this script. A check that always prints one false "MISSING" line teaches its reader to
# skip that line, which is worse than not checking.
#
# The \b is not decoration. Without it the engine simply BACKTRACKS until the lookahead is
# happy: \w+ gives back the "y" and matches "ContainsKe", which is not followed by "(" - so
# the same false positive comes back one character shorter, and the shorter name is the only
# sign that anything is wrong.
$lookups = @([regex]::Matches($script, '\$Lang\.(\w+)\b(?!\s*\()') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
'  jf-lint.ps1: {0} XAML placeholders, {1} $Lang.* lookups' -f $placeholders.Count, $lookups.Count

$missingPs = @(($placeholders + $lookups) | Sort-Object -Unique | Where-Object { $_ -notin $enKeys })
if ($missingPs) { '  !! asked for by jf-lint.ps1 but not in en.json: {0}' -f ($missingPs -join ', ') }
else { '  every key jf-lint.ps1 asks for resolves in en.json  OK' }
