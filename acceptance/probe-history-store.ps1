#Requires -Version 7.0
<#
    Does the history survive a schema that grew after the file was written?

    CREATE TABLE IF NOT EXISTS does NOTHING to a table that already exists, so a column added
    later never reaches a database from an earlier version - and the failure lands on the one
    machine that has data worth keeping, at the INSERT, months after the change. That is the
    case this probe exists for; the rest is round-trip.

    Everything runs against throwaway files in tmp\, never the real jf-lint-history.db.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = [System.IO.Path]::GetDirectoryName($PSScriptRoot)
$dll = @(Get-ChildItem -LiteralPath $root -Recurse -Filter 'jf-lint.dll' -File |
    Where-Object { $_.FullName -notmatch '\\obj\\' } |
    Sort-Object LastWriteTime -Descending)

if ($dll.Count -eq 0) { '  FAILED  no jf-lint.dll - build first'; exit 1 }

$bin = [System.IO.Path]::GetDirectoryName($dll[0].FullName)
$env:PATH = (Join-Path $bin 'runtimes\win-x64\native') + ';' + $env:PATH
foreach ($a in 'SQLitePCLRaw.core.dll', 'SQLitePCLRaw.provider.e_sqlite3.dll',
                'SQLitePCLRaw.batteries_v2.dll', 'Microsoft.Data.Sqlite.dll')
{
    Add-Type -Path (Join-Path $bin $a)
}

Add-Type -Path $dll[0].FullName
[SQLitePCL.Batteries_V2]::Init()

$tmp = Join-Path $root 'tmp'
if (-not (Test-Path -LiteralPath $tmp)) { $null = New-Item -ItemType Directory -Path $tmp }

$fail = 0
function Check([string]$what, [bool]$ok, [string]$saw)
{
    if ($ok) { '  ok      {0}' -f $what }
    else { '  FAILED  {0} - saw: {1}' -f $what, $saw; $script:fail++ }
}

function Neu([string]$name)
{
    $p = Join-Path $tmp $name
    if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force }
    return $p
}

function Q([string]$pfad, [string]$sql)
{
    $con = [Microsoft.Data.Sqlite.SqliteConnection]::new("Data Source=$pfad")
    $con.Open()
    $c = $con.CreateCommand(); $c.CommandText = $sql
    $r = $c.ExecuteReader(); $o = @()
    while ($r.Read()) { $z = [ordered]@{}; for ($i = 0; $i -lt $r.FieldCount; $i++) { $z[$r.GetName($i)] = $r.GetValue($i) }; $o += [pscustomobject]$z }
    $r.Close(); $con.Close()
    return $o
}

function Zaehler([string]$tab, $rank, [string]$label, [int]$n)
{
    return [JfLint.TabCount]::new($tab, $rank, $label, $n)
}

$counts = [System.Collections.Generic.List[JfLint.TabCount]]::new()
$counts.Add((Zaehler 'LocalImage' $null $null 133))
$counts.Add((Zaehler 'LocalImage' 3 'Querformat' 103))

# --- 1. Frische Datei ---
$p1 = Neu 'probe-history-fresh.db'
$store = [JfLint.HistoryStore]::new($p1)
$jetzt = [DateTime]::new(2026, 8, 24, 7, 57, 37, [DateTimeKind]::Utc)
$id = $store.Record('https://example.invalid:8096', 'srv-1', 'Testflix', $jetzt, $true, $counts)
Check 'a fresh file gets a run' ($id -gt 0) ('id={0}' -f $id)

$run = @(Q $p1 "SELECT * FROM runs")
Check 'the timestamp is ISO 8601 in UTC' (
    $run.Count -eq 1 -and $run[0].started_utc -ceq '2026-08-24T07:57:37Z') (
    '{0}' -f $(if ($run.Count) { $run[0].started_utc } else { '-' }))
Check 'the server is named by url AND id' (
    $run[0].server_url -eq 'https://example.invalid:8096' -and $run[0].server_id -eq 'srv-1') (
    '{0} / {1}' -f $run[0].server_url, $run[0].server_id)

$f = @(Q $p1 "SELECT tab, rank, count FROM findings ORDER BY rank IS NULL DESC, rank")
Check 'the tab total has no rank' ($f[0].rank -is [DBNull] -and $f[0].count -eq 133) (
    '{0}/{1}' -f $f[0].rank, $f[0].count)
Check 'the group keeps its rank' ($f[1].rank -eq 3 -and $f[1].count -eq 103) (
    '{0}/{1}' -f $f[1].rank, $f[1].count)

# --- 2. Beide Werte von is_full kommen zurueck ---
$null = $store.Record('https://example.invalid:8096', 'srv-1', 'Testflix', $jetzt, $false, $counts)
$flags = @(Q $p1 "SELECT is_full FROM runs ORDER BY id" | ForEach-Object { [int]$_.is_full })
Check 'is_full round-trips both ways' (($flags -join ',') -eq '1,0') (($flags -join ','))

# --- 3. DIE EIGENTLICHE PRUEFUNG: eine Datei im ALTEN Schema, ohne is_full ---
$p2 = Neu 'probe-history-old.db'
$con = [Microsoft.Data.Sqlite.SqliteConnection]::new("Data Source=$p2")
$con.Open()
$c = $con.CreateCommand()
$c.CommandText = @'
CREATE TABLE runs (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    server_url TEXT NOT NULL, server_id TEXT, server_name TEXT, started_utc TEXT NOT NULL);
CREATE TABLE findings (
    run_id INTEGER NOT NULL, tab TEXT NOT NULL, rank INTEGER, label TEXT, count INTEGER NOT NULL);
INSERT INTO runs (server_url, started_utc) VALUES ('https://old.invalid', '2026-08-01T00:00:00Z');
'@
$null = $c.ExecuteNonQuery()
$con.Close()

# KONTROLLE: die Spalte fehlt wirklich - sonst prueft der naechste Schritt nichts.
$vorher = @(Q $p2 "SELECT name FROM pragma_table_info('runs')" | ForEach-Object { $_.name })
Check 'the old file really lacks is_full' (-not ($vorher -contains 'is_full')) (($vorher -join ','))

$alt = [JfLint.HistoryStore]::new($p2)
$null = $alt.Record('https://old.invalid', $null, $null, $jetzt, $true, $counts)
$nachher = @(Q $p2 "SELECT name FROM pragma_table_info('runs')" | ForEach-Object { $_.name })
Check 'the column is added instead of the insert failing' ($nachher -contains 'is_full') (($nachher -join ','))

$alteZeile = @(Q $p2 "SELECT is_full FROM runs WHERE id = 1")
Check 'a row written before the column counts as a full sweep' ([int]$alteZeile[0].is_full -eq 1) (
    '{0}' -f $alteZeile[0].is_full)

# --- 4. Zweimal wandern schadet nicht ---
$null = $alt.Record('https://old.invalid', $null, $null, $jetzt, $true, $counts)
Check 'migrating twice is harmless' (@(Q $p2 "SELECT id FROM runs").Count -eq 3) (
    '{0} Laeufe' -f @(Q $p2 "SELECT id FROM runs").Count)

# Microsoft.Data.Sqlite POOLT Verbindungen: eine geschlossene bleibt offen und haelt die Datei
# fest, bis der Pool geleert wird. Ohne das scheitert nur das Aufraeumen - aber es scheitert
# JEDES Mal, und eine Probe, die am Ende rot wird, liest sich wie ein echter Fehler.
[Microsoft.Data.Sqlite.SqliteConnection]::ClearAllPools()
foreach ($p in $p1, $p2) { if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force } }

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
