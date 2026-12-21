#Requires -Version 7.0
<#
    The "folders holding nothing" tab.

    One stage only - there is no plugin route for it yet - so what has to be checked is not
    that two stages agree but that the rule itself is the right one.

    THE RULE IS JUDGED ON AN INVENTED LIBRARY, the live rows only reported - since 2026-12-21,
    the same cut check-filetitle and check-flatten made on 2026-09-02. Until then the positive
    control was the real library: about 96 rows and two folders by name. Both named folders were
    fixed (Transformers deleted on 2026-09-30, Captain Marvel's film unpacked), and the check went
    red for the one reason a check must never go red. Worse, the library no longer holds the case
    the rule exists for - a folder with only a Tonspur subfolder left - so switched to "no
    children" on purpose, the scan passed with the same 94 rows. An invented folder cannot be
    tidied away. ChildlessFolderScan.HoldingNothing is the rule, apart from the queries for this.

    On the live rows, only what can go red on a fault and never by tidying:

      1. it does NOT report a folder that holds films  (the control that can fail)
      2. no row offers to delete anything              (safety, and easy to break later)
      3. every row links to its item

    Why this one drives the EXE rather than loading the dll into a runspace like its
    neighbours: [JfLint.Session]::Open compiles the .csx config with Roslyn, and PowerShell 7.6
    has already loaded a Microsoft.CodeAnalysis of its own, so the load fails with "the located
    assembly's manifest definition does not match the assembly reference". That is not specific
    to this check - the same three lines fail for every acceptance script that starts a session
    - but a check that cannot run is worth nothing, and --scan/--out is the same code path
    without the conflict. The invented library needs no session at all: the rule is a function
    of two lists, so the dll is loaded and that one method called.

    Read-only. The scan took 1.9 s on 2026-12-21 (Jellyfin 12.4 on NVMe). In August 2026 this
    said "about nine minutes", on a different server setup; the two are not a comparison.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'

# Refuse to test a stale build. jf-lint.cmd would rebuild by itself, but then the check would
# be judging code that appeared after it started rather than the build it was pointed at.
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

$out = Join-Path $root 'tmp\check-childless.json'
if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Force }

$w = [System.Diagnostics.Stopwatch]::StartNew()
# Kept rather than sent to Out-Null. When the scan fails, this text IS the diagnosis - the tool
# names the server and says it could not be reached - and discarding it left the check
# reporting a symptom with the cause gone. Measured 2026-08-24 with the server down: six lines
# of log, of which the only content was "the scan wrote no output at all". Nothing in there
# said why, so the failure was indistinguishable from a broken scan.
$scanSaid = & (Join-Path $root 'jf-lint.cmd') --scan childless --out $out 2>&1 | Out-String
$w.Stop()

if (-not (Test-Path -LiteralPath $out))
{
    '  FAILED  the scan wrote no output at all'
    foreach ($line in @($scanSaid -split "`r?`n" | Where-Object { $_.Trim().Length -gt 0 }))
    {
        '          {0}' -f $line.Trim()
    }
    exit 1
}

# Read the raw text and convert it here rather than trusting a helper: @(Invoke-...) style
# wrapping is what once turned an empty result into a count of one.
$rows = @(ConvertFrom-Json ([System.IO.File]::ReadAllText($out)))
$real = @($rows | Where-Object { -not $_.IsPlaceholder })

'  {0} rows in {1:N1} s' -f $real.Count, $w.Elapsed.TotalSeconds
foreach ($g in (@($real | ForEach-Object { $_.Group }) | Group-Object | Sort-Object Count -Descending))
{
    '    {0,-16} {1,4}' -f $g.Name, $g.Count
}
''

$fail = 0
$names = @($real | ForEach-Object { $_.Series })

# Reported, not judged. Measured against the DISK twice: 96 folders on 2026-08-10, and on
# 2026-12-21, walking every folder under the 27 Movies paths, 94 with no video file below them,
# each holding nothing but checksum.blake2s - the same 94 folders the scan listed, name for name.
'  live    {0} folder(s) reported (94 on 2026-12-21, the same 94 the disk showed)' -f $real.Count
''

# 1. The control that can fail. This folder holds films (20 in August 2026, 27 video files on
#    the disk on 2026-12-21), so a check that listed every folder, or one that only looked one
#    level down, would report it. It cannot go red by tidying - an emptied collection would be
#    a correct row, and nobody empties a collection to tidy it.
$wrong = @($names | Where-Object { $_ -like 'Bud.Spencer*' })
if ($wrong.Count -eq 0) { '  ok      the Bud Spencer collection folder is not reported' }
else { '  FAILED  reported a folder that holds films: {0}' -f $wrong[0]; $fail++ }

# 2. Safety. The fix for these is on the disk; removing the library entry changes nothing and
#    the next scan brings it straight back. A row that cannot be fixed by deleting must not
#    offer to delete - Victims is what the removal acts on.
$victims = @($real | Where-Object { @($_.Victims).Count -gt 0 }).Count
if ($victims -eq 0) { '  ok      no row offers to delete anything' }
else { '  FAILED  {0} row(s) carry victims' -f $victims; $fail++ }

# 3. And the link has to point somewhere, which is the other half of the same decision.
$noId = @($real | Where-Object { [string]::IsNullOrEmpty($_.ItemId) }).Count
if ($noId -eq 0) { '  ok      every row links to its item' }
else { '  FAILED  {0} row(s) have no item id' -f $noId; $fail++ }

''
'--- the rule on an invented library ---'
# Six folders directly under a library, and below them what Jellyfin's recursive query returns:
# every item with its parent, the six candidates included. Exactly two may come back, in order.
# Each case says which wrong rule it catches; each was seen to fail against it on 2026-12-21.
$synthetic = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -Path $dll

    $scan = [JfLint.Scans.ChildlessFolderScan]
    $rule = $scan.GetMethod('HoldingNothing', [System.Reflection.BindingFlags]'NonPublic,Static')
    $itemType = $scan.GetNestedType('Item', [System.Reflection.BindingFlags]'NonPublic')
    if (-not $rule -or -not $itemType) { throw 'ChildlessFolderScan.HoldingNothing or its Item type not found' }

    # The open generic by NAME, as in check-flatten: a type literal would need its backtick
    # escaped, and this scriptblock travels as text.
    $listType = [System.Type]::GetType('System.Collections.Generic.List`1').MakeGenericType($itemType)
    $folders = [Activator]::CreateInstance($listType)
    $below = [Activator]::CreateInstance($listType)
    $props = @{}
    foreach ($p in 'Id', 'Name', 'Type', 'ParentId') { $props[$p] = $itemType.GetProperty($p) }

    # id, name, type, parent, candidate (a folder directly under the library)
    $tree = @(
        # Nothing below it: reported.
        @('empty', 'Leer.2001.Release', 'Folder', 'lib', $true),
        # Only a folder below it: reported. A rule of "no children" misses it.
        @('audio', 'Nur.Tonspur.2002.Release', 'Folder', 'lib', $true),
        @('audio1', 'Tonspur', 'Folder', 'audio', $false),
        # A film directly below it.
        @('film', 'Ein.Film.2003.Release', 'Folder', 'lib', $true),
        @('film1', 'Ein Film', 'Movie', 'film', $false),
        # A film two levels down. A rule that looks one level down reports it.
        @('box', 'Sammlung.2004', 'Folder', 'lib', $true),
        @('box1', 'Teil 1', 'Folder', 'box', $false),
        @('box11', 'Erster Film', 'Movie', 'box1', $false),
        # A video four levels down.
        @('deep', 'Tief.2005', 'Folder', 'lib', $true),
        @('deep1', 'a', 'Folder', 'deep', $false),
        @('deep2', 'b', 'Folder', 'deep1', $false),
        @('deep3', 'c', 'Folder', 'deep2', $false),
        @('deep4', 'Ein Video', 'Video', 'deep3', $false),
        # An episode below a season folder.
        @('ep', 'Serie.2006', 'Folder', 'lib', $true),
        @('ep1', 'Staffel 1', 'Folder', 'ep', $false),
        @('ep11', 'Folge 1', 'Episode', 'ep1', $false))
    foreach ($t in $tree)
    {
        $item = [Activator]::CreateInstance($itemType, $true)
        $props['Id'].SetValue($item, $t[0]); $props['Name'].SetValue($item, $t[1])
        $props['Type'].SetValue($item, $t[2]); $props['ParentId'].SetValue($item, $t[3])
        $null = $below.Add($item)
        if ($t[4]) { $null = $folders.Add($item) }
    }

    foreach ($f in @($rule.Invoke($null, @($folders, $below)))) { [string]$props['Id'].GetValue($f) }
}

$rs = [runspacefactory]::CreateRunspace()
$rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
$ps = [powershell]::Create(); $ps.Runspace = $rs
$null = $ps.AddScript($synthetic.ToString()).AddArgument($dll)
$got = @($ps.Invoke() | ForEach-Object { [string]$_ })
$errors = @($ps.Streams.Error)
$ps.Dispose(); $rs.Close()
foreach ($e in $errors) { "  ERROR: $e" }

$want = @('empty', 'audio')
'    reported: {0}' -f $(if ($got.Count) { $got -join ', ' } else { '(none)' })
if ($errors.Count -eq 0 -and ($got -join ',') -ceq ($want -join ','))
{
    '  ok      the invented library gives exactly {0}' -f ($want -join ' and ')
}
else
{
    '  FAILED  the invented library: expected {0}, got {1}' -f ($want -join ', '), $(if ($got.Count) { $got -join ', ' } else { 'nothing' })
    $fail++
}

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
