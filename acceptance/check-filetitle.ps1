#Requires -Version 7.0
<#
    The "title is the file name" rule, against the families that decide it.

    Two of them must be ABSENT and four must be PRESENT, and both directions matter equally:
    a rule that reports everything and a rule that reports nothing both look like a pass if
    only one direction is checked.

    The two false-positive families were found by the plugin side reviewing the spec, not by
    this library complaining - which is why they are written down here rather than trusted to
    stay fixed.

    Read-only: one query, no writes.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net10.0-windows\jf-lint.dll'

# Refuse to test a stale build - the checks load the dll directly, so the tool's own
# warning about newer sources never reaches them.
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

$sb = {
    param($dll, $stage)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
    Add-Type -Path $dll
    $s = [JfLint.Session]::Open('en')
    $st = [JfLint.ScanState]::new()
    $o = [JfLint.ScanOptions]::new()
    $o.FirstStage = $stage
    @($s.Run('filetitle', $st, $o)) | Where-Object { -not $_.IsPlaceholder } |
        ForEach-Object {
            [pscustomobject]@{ Id = $_.ItemId; Name = $_.Series; Finding = $_.Finding; Path = $_.JellyfinFolder }
        }
}

function Run($stage) {
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $null = $ps.AddScript($sb.ToString()).AddArgument($dll).AddArgument($stage)
    $out = @($ps.Invoke())
    foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
    $ps.Dispose(); $rs.Close()
    $out
}

$rows = Run 1

'  findings in total : {0}' -f $rows.Count
''

# The plugin runs the same predicate, ported by hand. That is the arrangement's strength and
# its exposure: the day one side changes a token - `4k` is being ported as this is written -
# the two answers can drift apart while both still look plausible. So the two stages are
# compared BY ID, not by count. 837 against 837 with different members would pass a count.
$own = Run 3
$onlyRoute = @(@($rows.Id) | Where-Object { $_ -notin @($own.Id) })
$onlyOwn = @(@($own.Id) | Where-Object { $_ -notin @($rows.Id) })
'--- the two stages against each other ---'
'  route {0}, computed here {1}' -f $rows.Count, $own.Count
'  only from the route {0}, only here {1}' -f $onlyRoute.Count, $onlyOwn.Count
'  identical row by row    : {0}' -f $(if ($onlyRoute.Count -eq 0 -and $onlyOwn.Count -eq 0) { 'OK' } else { '!! they contradict each other' })
$all = @($rows) + @($own)
foreach ($id in @($onlyRoute + $onlyOwn) | Select-Object -First 6) {
    $hit = @($all | Where-Object { $_.Id -eq $id })[0]
    '    {0}  {1}' -f $id, $(if ($hit) { $hit.Name } else { '' })
}
''

function Count($pattern) { @($rows | Where-Object { $_.Name -like $pattern }).Count }

'--- must be ABSENT (false-alarm families) ---'
$checks = @(
    @{ t = 'Mr. Robot real titles (eps*)       '; n = (Count 'eps*'); want = 0 },
    @{ t = 'series in a folder of that name    '; n = @($rows | Where-Object { $_.Name -in 'The Sarah Jane Adventures', 'KontaktLos' }).Count; want = 0 },
    @{ t = 'acronym titles, no release words   '; n = @($rows | Where-Object {
            $_.Name -match '^([A-Za-z]\.){2,}' -and
            $_.Name -notmatch '\d{3,4}p|BluRay|WEB|German|x26[45]|HDTV' }).Count; want = 0 })
foreach ($c in $checks) {
    '  {0} {1,4}   {2}' -f $c.t, $c.n, $(if ($c.n -eq $c.want) { 'OK' } else { '!! expected ' + $c.want })
}

''
'--- must be PRESENT (or the rule checks nothing) ---'
# These are a positive control - the rule has to still fire on something - and NOT a promise
# about how much is broken. That distinction was learned the hard way on 2026-08-24: a metadata
# sweep over 580 entries healed two whole families, and the check went red for the one reason a
# check must never go red, which is the library getting better.
#
# Verified at the server before the numbers here were touched, rather than lowering them until
# the red went away:
#   Trio mit vier Faeusten  -> its seasons now read "Season 1..3", they were release names
#   Remington Steele        -> its episodes now read "Der Chef wird lebendig", they were S01E001
# Both dropped to 0 for real, so they are gone from this list instead of being given a threshold
# they can no longer meet. Four families still carry the control.
#
# The season count keeps a floor of 1 on purpose. Anything higher is a bet on how much of the
# library is still untidy, and that number is meant to fall - it was over 200 before the sweep
# and 45 after.
$must = @(
    @{ t = 'seasons with release names         '; n = @($rows | Where-Object { $_.Finding -like '*Staffel*' -or $_.Finding -like '*Season*' }).Count; min = 1 },
    @{ t = 'DuckTales / He-Man (no release)    '; n = ((Count 'DuckTales*') + (Count 'He-Man*')); min = 10 },
    @{ t = 'movies whose FOLDER is the release '; n = ((Count 'Tenjo.Tenge*') + (Count 'Starfire*')); min = 3 },
    @{ t = 'recognised and still ugly          '; n = ((Count 'Lost.S*') + (Count 'die.planeten*')); min = 5 })
foreach ($c in $must) {
    '  {0} {1,4}   {2}' -f $c.t, $c.n, $(if ($c.n -ge $c.min) { 'OK' } else { '!! expected at least ' + $c.min })
}
