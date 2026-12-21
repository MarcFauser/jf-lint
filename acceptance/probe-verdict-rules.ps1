#Requires -Version 7.0
<#
    The three-way verdict in run-all.ps1, fed cases that must come out red.

    run-all.ps1 learned to call a failure UNMEASURED when the server is down. That is the one
    change in this suite that can make a real finding disappear: widen the condition by one
    character and every red becomes a skip, on a machine where the server is usually reachable
    and nobody would notice for weeks. The direction that matters - "failed WHILE the server
    was up" - cannot be exercised by running the suite on a day the server is down, which is
    exactly the day the rule was written. So the condition is made up here instead.

    The rules are LIFTED OUT OF run-all.ps1 by text rather than copied. A copy drifts, and from
    the moment it drifts this file tests itself instead of the harness - the same trap as a
    probe that rebuilds the thing it is meant to check. If the lift fails, that is a failure
    and not a skip: silently testing nothing is worse than saying so.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture

$harness = Join-Path $PSScriptRoot 'run-all.ps1'
if (-not (Test-Path -LiteralPath $harness)) { throw "no run-all.ps1 beside this probe" }
$src = [System.IO.File]::ReadAllText($harness)

# Three expressions, each anchored on its own assignment. Anchored on the START of the line so
# a mention in a comment cannot be picked up instead - the file talks about $noServer in prose
# a few lines above, and a looser match would have lifted the sentence.
$want = [ordered]@{
    failed   = '(?m)^\s*\$failed\s*=\s*(.+?)\s*$'
    noServer = '(?m)^\s*\$noServer\s*=\s*(.+?)\s*$'
    bad      = '(?m)^\s*Bad\s*=\s*(.+?)\s*$'
}
$expr = [ordered]@{}
foreach ($k in $want.Keys)
{
    $m = [regex]::Matches($src, $want[$k])
    if ($m.Count -ne 1) { throw ("lifted {0} occurrence(s) of '{1}' from run-all.ps1, wanted exactly 1" -f $m.Count, $k) }
    $expr[$k] = $m[0].Groups[1].Value
}
# Printing the lifted text is not decoration - it is how a reader tells "the rule changed" from
# "the lift broke", and it doubles as a regression test for the harness itself. One of these
# lines begins with the word 'failed', which run-all.ps1 used to read as its own shouted
# failure marker because PowerShell's -match ignores case: this probe was called broken on that
# alone, on its first run. If the marker ever goes back to -match, this file goes red again.
'lifted from run-all.ps1:'
foreach ($k in $expr.Keys) { '  {0,-9} {1}' -f $k, $expr[$k] }
''

# Rebuilt into one scriptblock in the same order the harness evaluates them.
$judge = [scriptblock]::Create(@"
param(`$code, `$marked, `$cannot, `$serverUp, `$touchedNetwork)
Set-StrictMode -Version Latest
`$failed = $($expr.failed)
`$noServer = $($expr.noServer)
`$bad = $($expr.bad)
if (`$cannot) { return 'skip-machine' }
if (`$noServer) { return 'skip-noserver' }
if (`$bad) { return 'red' }
return 'green'
"@)

# serverUp is deliberately a tri-state: `$true, `$false, and `$null for "could not work out
# which server to check". The null case has to judge as RED - not knowing is not a licence to
# forgive - and it is the one a careless -ne would get backwards.
#
# The last case is the one this file exists for, and it is not hypothetical: it happened on
# the first full run after the rule was written. A probe that touches no network failed for a
# reason of its own while the server happened to be down, and the rule as first written called
# it "not measured" - hiding a real failure behind an unrelated outage. If that case ever goes
# green or skip again, this probe goes red.
#
# No case name contains the two-bang marker, and that is deliberate rather than tidiness: the
# harness scans a probe's whole output for it. The first version of this file spelled the
# marker out in two case names, was judged as failing on that alone, and was then swallowed by
# the very rule it tests. A probe must not print the word the judge is listening for.
$cases = @(
    @{ Name = 'exit 1, server up';         Code = 1; Marked = $false; Cannot = $false; Up = $true;  Net = $true;  Want = 'red' }
    @{ Name = 'marked, server up';         Code = 0; Marked = $true;  Cannot = $false; Up = $true;  Net = $true;  Want = 'red' }
    @{ Name = 'exit 1, server UNKNOWN';    Code = 1; Marked = $false; Cannot = $false; Up = $null;  Net = $true;  Want = 'red' }
    @{ Name = 'exit 1, server down';       Code = 1; Marked = $false; Cannot = $false; Up = $false; Net = $true;  Want = 'skip-noserver' }
    @{ Name = 'marked, server down';       Code = 0; Marked = $true;  Cannot = $false; Up = $false; Net = $true;  Want = 'skip-noserver' }
    @{ Name = 'clean, server down';        Code = 0; Marked = $false; Cannot = $false; Up = $false; Net = $true;  Want = 'green' }
    @{ Name = 'clean, server up';          Code = 0; Marked = $false; Cannot = $false; Up = $true;  Net = $false; Want = 'green' }
    @{ Name = 'no keyboard, server down';  Code = 1; Marked = $false; Cannot = $true;  Up = $false; Net = $true;  Want = 'skip-machine' }
    @{ Name = 'exit 1, down, NO network';  Code = 1; Marked = $false; Cannot = $false; Up = $false; Net = $false; Want = 'red' }
    @{ Name = 'marked, down, NO network';  Code = 0; Marked = $true;  Cannot = $false; Up = $false; Net = $false; Want = 'red' }
)

$bad = 0
foreach ($c in $cases)
{
    $got = & $judge $c.Code $c.Marked $c.Cannot $c.Up $c.Net
    $ok = $got -eq $c.Want
    if (-not $ok) { $bad++ }
    '{0} {1,-26} -> {2,-14} {3}' -f $(if ($ok) { '  OK  ' } else { '  WRONG' }), $c.Name, $got,
        $(if ($ok) { '' } else { 'wanted ' + $c.Want })
}

''
# The control the cases themselves need: they are only meaningful because they CAN come out
# something other than red. A judge hard-wired to 'red' would pass half of them and fail here,
# and one hard-wired to 'skip-noserver' the other way round - so neither degenerate version
# survives this file.
$spread = @($cases | ForEach-Object { & $judge $_.Code $_.Marked $_.Cannot $_.Up $_.Net } | Sort-Object -Unique)
'distinct verdicts produced: {0}' -f ($spread -join ', ')
if ($spread.Count -lt 4)
{
    'FAILED the judge only ever produced {0} of the 4 verdicts - these cases cannot tell them apart' -f $spread.Count
    $bad++
}

''
if ($bad -eq 0) { 'all {0} case(s) OK' -f $cases.Count }
else { 'FAILED {0} case(s) wrong' -f $bad; exit 1 }
