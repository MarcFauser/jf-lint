#Requires -Version 7.0
<#
    Every user-less /Items query that includes movies must carry NoBoxSetCollapse.

    On Jellyfin 12 such a query silently returns box sets INSTEAD of their member films -
    measured 2026-09-18: 1,872 rows (1,669 films + 203 collection folders) where the library
    has 2,345 films. Folder.cs line 1303 is reached only when there is no user and never reads
    EnableGroupingMoviesIntoCollections; line 1291 makes "includes movies" true for an UNTYPED
    query as well.

    This is a source check, not a library check, and deliberately so: the defect is invisible
    in a result set. Every row that comes back is a real row, there are simply 676 films fewer
    and 203 folders that no scan expects. Nothing downstream can notice.

    THE SYNTHETIC VECTORS ARE THE POINT, not decoration. A source scan that finds nothing looks
    exactly like a source scan whose classifier is broken - so the same classifier that judges
    the real files is first fed invented queries, some of which MUST come out at risk and some
    of which MUST NOT. Without that, "0 findings" is a statement about this script.

    Three exemptions, each measured rather than reasoned:

      Ids=                        ItemsController line 457 switches the collapse off itself.
                                  Checked: a collection member comes back from Ids= with no
                                  user and no flag.
      ParentId= without Recursive 1,991 rows with and without the flag - identical.
      dynamic IncludeItemTypes    the type is a variable; the call sites decide. Asserted
                                  below rather than trusted.

    Reads source only. No server, no network. Under a second.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture
$global:LASTEXITCODE = 0

$root = Split-Path $PSScriptRoot -Parent
$src = Join-Path $root 'JfLint'

$fail = 0
function Check([string]$was, [bool]$ok, [string]$gesehen) {
    if ($ok) { '  ok      {0}' -f $was } else { '  FAILED  {0} - saw: {1}' -f $was, $gesehen; $script:fail++ }
}

# --- der Pruefling: EINE Funktion, die synthetische wie echte Abfragen beurteilt -----------
function Test-Query([string]$span) {
    $hatBenutzer = $span.Contains('userId')
    $hatSchalter = $span.Contains('NoBoxSetCollapse') -or $span.Contains('collapseBoxSetItems')
    $rekursiv = $span.Contains('Recursive=true')

    $form =
    if ($span -match '/Items\?Ids=') { 'ids' }
    elseif ($span -match '/Items\?ParentId=' -and -not $rekursiv) { 'parent-flat' }
    # PowerShell builds a dynamic type by INTERPOLATION ($type), C# by concatenation (" +).
    # Same exemption, same obligation to check the call sites - only the spelling differs.
    elseif ($span -match 'IncludeItemTypes=" \+' -or $span -match "IncludeItemTypes=' \+" -or
            $span -match 'IncludeItemTypes=\$') { 'dynamic' }
    elseif ($span -match 'IncludeItemTypes=([A-Za-z,]+)') { 'typed' }
    else { 'untyped' }

    $nenntFilm = $false
    if ($form -eq 'typed') {
        $t = [regex]::Match($span, 'IncludeItemTypes=([A-Za-z,]+)').Groups[1].Value
        $nenntFilm = ($t -split ',') -contains 'Movie'
    }

    # Betroffen ist, was Filme einschliesst - und ungetypt schliesst sie ein (Zeile 1291).
    $betrifftFilme = ($form -eq 'untyped') -or ($form -eq 'typed' -and $nenntFilm) -or ($form -eq 'parent-flat')
    $befreit = $form -in 'ids', 'parent-flat', 'dynamic'

    return [pscustomobject]@{
        Form     = $form
        Filme    = $betrifftFilme
        Benutzer = $hatBenutzer
        Schalter = $hatSchalter
        Riskant  = $betrifftFilme -and -not $befreit -and -not $hatBenutzer -and -not $hatSchalter
    }
}

'--- 1) Kann die Pruefung ueberhaupt anschlagen? Erfundene Abfragen durch denselben Pruefling'
$vektoren = @(
    @{ n = 'typed Movie, bare'; q = 'client.GetJson<R>("/Items?Recursive=true&IncludeItemTypes=Movie&Fields=Path&Limit=9").Items;'; r = $true }
    @{ n = 'untyped recursive, bare'; q = 'client.GetJson<R>("/Items?Recursive=true&Fields=Path&Limit=9").Items;'; r = $true }
    @{ n = 'typed Movie among others'; q = 'client.GetJson<R>("/Items?Recursive=true&IncludeItemTypes=Series,Movie&Fields=Path").Items;'; r = $true }
    @{ n = 'typed Movie WITH the flag'; q = 'client.GetJson<R>("/Items?Recursive=true&IncludeItemTypes=Movie" + JellyfinClient.NoBoxSetCollapse).Items;'; r = $false }
    @{ n = 'typed Movie WITH a user'; q = 'client.GetJson<R>("/Items?Recursive=true&IncludeItemTypes=Movie&userId=" + u).Items;'; r = $false }
    @{ n = 'Episode only'; q = 'client.GetJson<R>("/Items?Recursive=true&IncludeItemTypes=Episode&Fields=Path").Items;'; r = $false }
    @{ n = 'Ids= (controller line 457)'; q = 'client.GetJson<R>("/Items?Ids=" + id + "&Fields=Path").Items;'; r = $false }
    @{ n = 'ParentId flat (measured equal)'; q = 'client.GetJson<R>("/Items?ParentId=" + id + "&Fields=Path").Items;'; r = $false }
    @{ n = 'ParentId RECURSIVE, bare'; q = 'client.GetJson<R>("/Items?ParentId=" + id + "&Recursive=true&Fields=Path").Items;'; r = $true }

    # The PowerShell half writes the same four shapes with different punctuation. Without these
    # the classifier is only proven on C# syntax, and section 4 below would be judging queries
    # it has never been shown to understand.
    @{ n = 'PS typed Movie, bare'; q = '$items = @((Invoke-RestMethod -Uri "$ServerUrl/Items?Recursive=true&IncludeItemTypes=Series,Movie&Fields=Path" -Headers $headers).Items)'; r = $true }
    @{ n = 'PS typed Movie WITH the flag'; q = '$items = @((Invoke-RestMethod -Uri "$ServerUrl/Items?Recursive=true&IncludeItemTypes=Series,Movie&Fields=Path&collapseBoxSetItems=false" -Headers $headers).Items)'; r = $false }
    @{ n = 'PS typed Movie WITH a user'; q = '$r = Invoke-RestMethod -Uri "$ServerUrl/Items?Recursive=true&IncludeItemTypes=Movie&Limit=9&userId=$UserId" -Headers $headers'; r = $false }
    @{ n = 'PS untyped recursive, bare'; q = '$r = Invoke-RestMethod -Uri "$ServerUrl/Items?Recursive=true&Fields=Path&Limit=9" -Headers $headers'; r = $true }
    @{ n = 'PS interpolated type (dynamic)'; q = '$q = "$ServerUrl/Items?Recursive=true&IncludeItemTypes=$type&Fields=Path"'; r = $false }
    @{ n = 'PS Episode only'; q = '$r = Invoke-RestMethod -Uri "$ServerUrl/Items?Recursive=true&IncludeItemTypes=Episode&Fields=Path" -Headers $headers'; r = $false }
)
foreach ($v in $vektoren) {
    $u = Test-Query $v.q
    Check ('vector: ' + $v.n) ($u.Riskant -eq $v.r) ('Riskant={0}, erwartet {1}, Form={2}' -f $u.Riskant, $v.r, $u.Form)
}

''
'--- 2) Die Ausnahme "dynamischer Typ" ist behauptet - hier wird sie geprueft'
# Ein Helfer, der IncludeItemTypes aus einem Parameter baut, laesst sich an der Abfrage nicht
# beurteilen - die Aufrufstellen entscheiden. Die Ausnahme traegt nur, wenn JEDE Stelle, die
# Movie uebergibt, auch einen Benutzer oder den Schalter mitgibt.
#
# Die Dateiliste wird ABGELEITET und nicht gepflegt: eine vierte dynamische Stelle waere sonst
# ab dem Tag ihrer Entstehung stillschweigend befreit.
$dynDateien = @(Get-ChildItem -LiteralPath $src -Recurse -Filter *.cs |
        Where-Object { [System.IO.File]::ReadAllText($_.FullName) -match 'IncludeItemTypes=" \+' })
'  {0} Datei(en) mit dynamischem Typ: {1}' -f $dynDateien.Count, (@($dynDateien | ForEach-Object { $_.Name }) -join ', ')
Check 'dynamic-type sites were located at all' ($dynDateien.Count -gt 0) '0 - the exemption below checks nothing'

foreach ($d in $dynDateien) {
    $t = [System.IO.File]::ReadAllText($d.FullName)
    $rufe = @([regex]::Matches($t, '\b\w+\(client,\s*"([A-Za-z,]+)"\s*(,([^)]*))?\)'))
    $liste = @($rufe | ForEach-Object { '{0}({1})' -f $_.Groups[1].Value, ($_.Groups[3].Value.Trim()) })
    '      {0,-22} {1}' -f $d.Name, (($liste | Sort-Object -Unique) -join '  ')

    # Eine Datei ohne auffindbare Aufrufstelle ist der gefaehrliche Fall: die Ausnahme greift,
    # und niemand hat sie geprueft.
    Check ('call sites found in ' + $d.Name) ($rufe.Count -gt 0) '0 - cannot judge this exemption'

    foreach ($r in $rufe) {
        $typen = @($r.Groups[1].Value -split ',')
        if ($typen -notcontains 'Movie') { continue }
        $rest = $r.Groups[3].Value
        $abgesichert = $rest -and $rest.Trim() -ne 'null' -and
        ($rest -match 'User' -or $rest -match 'user' -or $rest -match 'NoBoxSetCollapse')
        Check ('{0}: a Movie call site is guarded' -f $d.Name) ([bool]$abgesichert) ('{0}({1})' -f $r.Groups[1].Value, $rest.Trim())
    }
}

''
'--- 3) Der echte Bestand'
$dateien = @(Get-ChildItem -LiteralPath $src -Recurse -Filter *.cs)
$funde = @()
foreach ($f in $dateien) {
    # Doc-Kommentare raus: dort stehen Abfragen als PROSA und wuerden mitgezaehlt.
    $zeilen = @([System.IO.File]::ReadAllLines($f.FullName) |
            ForEach-Object { if ($_.TrimStart().StartsWith('///')) { '' } else { $_ } })
    $t = $zeilen -join "`n"

    foreach ($m in [regex]::Matches($t, '"/Items\?')) {
        $ende = $t.IndexOf(';', $m.Index)
        if ($ende -lt 0) { $ende = [Math]::Min($t.Length, $m.Index + 500) }
        $span = $t.Substring($m.Index, $ende - $m.Index)
        $u = Test-Query $span
        $funde += [pscustomobject]@{
            Datei   = $f.Name
            Zeile   = @([regex]::Matches($t.Substring(0, $m.Index), "`n")).Count + 1
            Urteil  = $u
            Flach   = ($span -replace '\s+', ' ')
        }
    }
}

'  {0} /Items-Abfragen in {1} Quelldateien' -f $funde.Count, $dateien.Count
foreach ($g in ($funde | Group-Object { $_.Urteil.Form } | Sort-Object Name)) {
    '      {0,-12} {1,3}' -f $g.Name, $g.Count
}

$riskant = @($funde | Where-Object { $_.Urteil.Riskant })
''
Check 'queries were found at all' ($funde.Count -gt 0) "$($funde.Count)"
Check 'the source itself has a query carrying the flag' (@($funde | Where-Object { $_.Urteil.Schalter }).Count -gt 0) 'none does - the scan cannot see the flag'
Check 'the source itself has a query carrying a user' (@($funde | Where-Object { $_.Urteil.Benutzer }).Count -gt 0) 'none does - the scan cannot see a user'
Check 'no user-less movie query is missing the flag' ($riskant.Count -eq 0) ("{0} query/queries" -f $riskant.Count)

foreach ($x in $riskant) {
    ''
    '      {0}:{1}   Form={2}' -f $x.Datei, $x.Zeile, $x.Urteil.Form
    '      {0}' -f $x.Flach
}

''
'--- 4) Die PowerShell-Haelfte, die dieselben Abnahmen als Vergleich benutzen'
# Sie ist kein Altbestand: sechs Abnahmeskripte ziehen ihren Vergleichsteil per Regex aus
# dieser Datei. Wird nur die C#-Seite bewacht, driftet die andere still - und genau das ist
# passiert. 05e9efc hat am 2026-09-10 drei C#-Scans umgestellt und keine PowerShell-Zeile;
# aufgefallen ist es am 2026-09-20, weil von fuenf betroffenen Stellen nur EINE eine
# Abweichung erzeugte, die eine Abnahme ueberhaupt sehen konnte. Die anderen vier waren
# gruen, weil diese Mediathek den Unterschied zufaellig nicht enthielt.
$ps1 = Join-Path $root 'powershell\jf-lint.ps1'
Check 'the PowerShell half is where it is expected' (Test-Path -LiteralPath $ps1) $ps1

if (Test-Path -LiteralPath $ps1)
{
    $zeilenPs = [System.IO.File]::ReadAllLines($ps1)

    # Die Spanne endet NICHT nach fester Zeilenzahl. Ein zu weites Fenster faengt das 'userId'
    # der NACHBARanweisung ein und spricht die Abfrage faelschlich frei - die gefaehrliche
    # Richtung, weil sie still ist. Mitgenommen wird nur, was nachweislich zur selben
    # Anweisung gehoert: eine Fortsetzung (Zeile endet auf '+') oder ein '+=' auf DIESELBE
    # Variable.
    function Get-PsSpan([string[]]$zeilen, [int]$start)
    {
        $span = $zeilen[$start]
        $m = [regex]::Match($zeilen[$start], '\$(\w+)\s*=')
        $var = if ($m.Success) { $m.Groups[1].Value } else { $null }

        $j = $start
        while ($j -lt $zeilen.Count - 1 -and ($j - $start) -lt 5)
        {
            $fortsetzung = $zeilen[$j].TrimEnd().EndsWith('+')
            $anbau = $var -and $zeilen[$j + 1] -match ('\$' + [regex]::Escape($var) + '\s*\+=')
            if (-not $fortsetzung -and -not $anbau) { break }
            $j++
            $span += "`n" + $zeilen[$j]
        }
        return $span
    }

    $psFunde = @()
    for ($i = 0; $i -lt $zeilenPs.Count; $i++)
    {
        # Kommentarzeilen raus: dort stehen Abfragen als Prosa, so wie '///' auf der C#-Seite.
        if ($zeilenPs[$i].TrimStart().StartsWith('#')) { continue }
        if ($zeilenPs[$i] -notmatch '/Items\?') { continue }

        $span = Get-PsSpan $zeilenPs $i
        $psFunde += [pscustomobject]@{
            Zeile  = $i + 1
            Urteil = Test-Query $span
            Flach  = ($span -replace '\s+', ' ')
        }
    }

    '  {0} /Items-Abfragen in powershell\jf-lint.ps1' -f $psFunde.Count
    foreach ($g in ($psFunde | Group-Object { $_.Urteil.Form } | Sort-Object Name))
    {
        '      {0,-12} {1,3}' -f $g.Name, $g.Count
    }

    # Dieselben drei Kontrollen wie fuer C#: ohne sie sagt "0 riskante" nur, dass der Scan
    # angefangen und aufgehoert hat.
    Check 'PowerShell queries were found at all' ($psFunde.Count -gt 0) "$($psFunde.Count)"
    Check 'the PowerShell half has a query carrying the flag' `
    (@($psFunde | Where-Object { $_.Urteil.Schalter }).Count -gt 0) 'none does - the scan cannot see the flag'
    Check 'the PowerShell half has a query carrying a user' `
    (@($psFunde | Where-Object { $_.Urteil.Benutzer }).Count -gt 0) 'none does - the scan cannot see a user'

    $psRiskant = @($psFunde | Where-Object { $_.Urteil.Riskant })
    Check 'no user-less movie query is missing its cure (PowerShell)' ($psRiskant.Count -eq 0) `
    ('{0} query/queries' -f $psRiskant.Count)
    foreach ($x in $psRiskant)
    {
        ''
        '      jf-lint.ps1:{0}   Form={1}' -f $x.Zeile, $x.Urteil.Form
        '      {0}' -f $x.Flach
    }

    # Der interpolierte Typ ist hier dieselbe Ausnahme wie die Verkettung drueben, mit
    # derselben Pflicht: die Aufrufstellen entscheiden. '& $fetch ''Movie'' $UserId' gibt einen
    # Benutzer mit, '& $fetch ''Movie'' $null' nicht - und nur das zweite ist der Fehler.
    ''
    $psDyn = @($psFunde | Where-Object { $_.Urteil.Form -eq 'dynamic' })
    '  {0} Stelle(n) mit interpoliertem Typ' -f $psDyn.Count
    if ($psDyn.Count -gt 0)
    {
        $ganz = $zeilenPs -join "`n"
        $rufePs = @([regex]::Matches($ganz, '&\s*\$(\w+)\s+''([A-Za-z,]+)''\s+(\$\w+)'))
        Check 'PowerShell dynamic-type call sites were located' ($rufePs.Count -gt 0) `
            '0 - the exemption below checks nothing'

        foreach ($r in $rufePs)
        {
            if (@($r.Groups[2].Value -split ',') -notcontains 'Movie') { continue }
            $arg = $r.Groups[3].Value
            Check ('a Movie call site passes a user: & ${0} ''{1}'' {2}' -f `
                    $r.Groups[1].Value, $r.Groups[2].Value, $arg) ($arg -ne '$null') $arg
        }
    }
}

''
if ($fail -eq 0) { '  PASSED' } else { '  {0} CHECK(S) FAILED' -f $fail; exit 1 }
