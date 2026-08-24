#Requires -Version 7.0
<#
    The closing verdict of probe-keyboard.ps1, fed the state sets it cannot produce here.

    probe-keyboard needs a real foreground window. In this session GetForegroundWindow returns
    0, so the probe aborts at its first check and everything after it is dead code as far as
    any run on this machine is concerned - which is precisely the situation in which a rule
    ships untested and is believed for weeks.

    The property under test is negative and it is the one that matters: the phrase the harness
    reads as "skip me" must NOT appear when a check actually failed. Get that backwards and a
    defect in the tool is filed as a problem with the desktop. Measured 2026-08-24, twice in one
    evening at two different levels - once in run-all.ps1, which swallowed a failing probe
    because the server happened to be down, and once here, where three consecutive runs of
    probe-keyboard reported "stuck", "not active" and clean in that order and two of the three
    were reports about the desktop printed in the words used for findings.

    Lifted from the shipping file rather than copied, for the usual reason: a copy drifts, and
    from the moment it does this file tests itself instead of the probe.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture

$file = Join-Path $PSScriptRoot 'probe-keyboard.ps1'
if (-not (Test-Path -LiteralPath $file)) { throw 'no probe-keyboard.ps1 beside this file' }
$src = [System.IO.File]::ReadAllText($file)

# Anchored on the assignment itself, and a miss is a failure rather than a skip: silently
# testing nothing is worse than saying so.
$start = $src.IndexOf("if (`$states -contains 'fail')")
if ($start -lt 0) { throw 'could not find the closing verdict in probe-keyboard.ps1 - has it been rewritten?' }
$block = $src.Substring($start)
'lifted {0} characters from probe-keyboard.ps1' -f $block.Length
''

$judge = [scriptblock]::Create("param(`$states)`nSet-StrictMode -Version Latest`n$block")

$cases = @(
    @{ Name = 'one failure, nothing unmeasured'; States = @('ok', 'fail', 'ok');         Phrase = $false }
    @{ Name = 'failure AND unmeasured together'; States = @('unmeasured', 'fail', 'ok'); Phrase = $false }
    @{ Name = 'only unmeasured';                 States = @('ok', 'unmeasured', 'ok');   Phrase = $true }
    @{ Name = 'everything unmeasured';           States = @('unmeasured', 'unmeasured'); Phrase = $true }
    @{ Name = 'all clean';                       States = @('ok', 'ok', 'ok');           Phrase = $false }
)

$bad = 0
foreach ($c in $cases)
{
    $out = (& $judge ([System.Collections.Generic.List[string]]$c.States)) -join ' '
    $hasPhrase = [bool]($out -match 'keys cannot be delivered here')
    $ok = $hasPhrase -eq $c.Phrase
    if (-not $ok) { $bad++ }
    '{0} {1,-32} skip-phrase={2,-5} wanted={3}' -f $(if ($ok) { '  OK  ' } else { '  WRONG' }),
        $c.Name, $hasPhrase, $c.Phrase
}

''
# Case two is the whole reason this file exists. A failure and an unmeasured check in the same
# run must come out as a FAILURE - the other way round is not a cosmetic slip, it files a
# defect in the tool as a problem with the desktop, where nobody will ever look for it.
#
# The last case is the control that keeps the other four honest: a judge hard-wired to print
# the phrase passes cases three and four, and a judge that never prints it passes one, two and
# five. Neither survives the set.
if ($bad -eq 0) { 'all {0} case(s) OK' -f $cases.Count }
else { 'FAILED {0} case(s) wrong' -f $bad; exit 1 }
