#Requires -Version 7.0
<#
    Runs every check and probe in this folder and says which ones are red.

    Red is the EXIT CODE or a failure marker in the output, and it needs both. Measured:
    only 6 of the 36 can exit non-zero for a FINDING at all - 20 more only throw when the
    setup is wrong and report a real difference as text, and 3 cannot go red under any
    circumstances. Judging on the exit code alone would call all of those green forever.

    The marker is '!!', which is what they already print, always in the else branch opposite
    an 'OK'. So the verdict is enforced here rather than by editing thirty files, and a probe
    written later inherits it. 'FAILED' counts too, for the handful that use that word.

    What is NOT a criterion is 'PASSED': an ad-hoc collector looking for it called twelve
    healthy probes broken, because several end by listing their own 'OK' lines and never
    print the word. Absence of praise is not a fault.

    There are THREE verdicts, not two, and the third is the one that took a dead server to
    notice. A probe can also be UNMEASURED: it needs the Jellyfin server, the server is not
    answering, and this run therefore knows nothing about it. That is not a finding and must
    not be printed in the words used for findings - measured 2026-08-24, a run with the host
    down came out "16 red, 0 skipped", which reads exactly like sixteen real defects.

    Exit codes follow the same three: 0 all good, 1 something is red, 2 nothing is red but
    part of the suite did not run.

    Full output of every run is kept under tmp\acceptance\ so a red one can be read without
    running it again, and every probe is timed so "this got slower" stays answerable.
#>
[CmdletBinding()]
param(
    # Only run probes whose file name contains this. Empty means all of them.
    [string] $Like = '',

    # Show the last lines of every red run instead of only naming it.
    [switch] $Detail,

    # The pwsh.exe every probe runs in. Empty means the newest portable one under
    # tmp\pwsh-<version>\, and the pwsh on the PATH when there is none.
    [string] $PowerShell = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Every number this prints is a measurement, and a measurement leaves the process - it gets
# read, pasted, compared against last week. On a de-DE machine "{0:N1}" writes 0,9 and the
# comma becomes a thousands separator on the way back in. The seconds are the whole point of
# the timings, so they are formatted invariantly at the source rather than per format string.
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture

$root = [System.IO.Path]::GetDirectoryName($PSScriptRoot)
$out = Join-Path $root 'tmp\acceptance'
if (-not (Test-Path -LiteralPath $out)) { $null = New-Item -ItemType Directory -Path $out -Force }

# The two files the others dot-source are no probes: run on their own they do nothing and would be
# counted as green.
$probes = @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.ps1' -File |
    Where-Object { $_.Name -notin 'run-all.ps1', 'assert-fresh-build.ps1', 'invented-library.ps1' } |
    Where-Object { $Like -eq '' -or $_.Name -like "*$Like*" } |
    Sort-Object Name)

if ($probes.Count -eq 0) { throw "no probes matched '$Like' in $PSScriptRoot" }

# Warm the config cache before anything opens a session. A rebuild makes the cache stale -
# CacheIsFresh compares against the TOOL as well as the .csx - and a stale cache sends
# Session.Open into Roslyn, inside a pwsh that has already loaded Microsoft.CodeAnalysis
# 5.0.0.0 against the 5.6.0.0 the tool wants. Measured: pwsh 7 has both loaded before the
# first Add-Type, so a resolve handler could not help; only compiling in another process can.
# assert-fresh-build.ps1 says the same thing and tells the reader to do this by hand - which
# is right for one probe and wrong for a harness that exists to be run right after a build.
# The cache has to be newer than the DLL the probes load, so the exe beside THAT dll does the
# warming. Every probe loads the Debug build of this tree. Until 7.1.3 ten of them took the
# newest jf-lint.dll anywhere below the root instead - a Release publish, a copy in tmp\ - and
# this harness followed them (measured 2026-08-24: warming with the Release exe found its own
# cache fresh, wrote nothing, and every probe loading the Debug dll then died on Roslyn). One
# fixed path for all of them ends that class of mismatch.
$probeDll = Get-Item -LiteralPath (Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll') -ErrorAction Ignore
if ($null -eq $probeDll) { throw 'no JfLint\bin\Debug\net11.0-windows\jf-lint.dll - run build.cmd first' }
# The remedy itself lives in assert-fresh-build.ps1, which is what a single probe reaches for.
# It used to only complain there and act here, so the same fix existed twice and the copy a
# lone probe could get at was the one that did nothing.
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')

# Which PowerShell the probes run in, settled once here instead of 73 times. They load
# jf-lint.dll into their own process, so that process has to run on the .NET the build
# targets. Measured 2026-12-20, the first run after moving to net11.0 with the pwsh 7.6.11 on
# the PATH (.NET 10.0.16): 59 of 73 red, every one of them "Unable to find type", and nothing in
# the verdict said why. Each probe now refuses on its own (Assert-HostRuntime), and this stops
# the whole run before it starts, which is one line instead of fifty-nine.
if ($PowerShell -eq '')
{
    $portable = Find-PortablePwsh $root
    $PowerShell = if ($portable) { $portable } else { 'pwsh' }
}

$hostRuntime = (& $PowerShell -NoProfile -Command '[System.Environment]::Version.ToString()' | Out-String).Trim()
$neededMajor = Get-TargetRuntimeMajor $probeDll.FullName
if ($neededMajor -gt 0 -and ([version]$hostRuntime).Major -lt $neededMajor)
{
    throw ('{0} runs on .NET {1} and {2} targets .NET {3}. Pass -PowerShell with a pwsh built on .NET {3}, or unpack a portable one (the win-x64 zip from github.com/PowerShell/PowerShell/releases) into tmp\pwsh-<version>\.' -f
        $PowerShell, $hostRuntime, $probeDll.FullName, $neededMajor)
}

'probes run in {0} (.NET {1})' -f $PowerShell, $hostRuntime
Update-ConfigCache $probeDll.FullName

# Is the server there at all? Asked BEFORE anything runs, because the answer decides what a
# failure MEANS, and a verdict printed while the run is going has to be right the first time.
#
# Measured 2026-08-24, with the machine hosting Jellyfin down: 16 of 37 went red and 0 were
# skipped. Every one of the 16 was a consequence of the dead server, and the run said "16
# broken" in exactly the words it uses for sixteen real findings. That is the dead-line
# failure: the instrument reported confidently on a channel that was carrying nothing. A red
# meaning "could not measure" is worse than no run at all, because it reads as coverage.
#
# The evidence-only version of this was tried first and does not carry: only 8 of those 16
# logs held jf-lint's own marker, because the check-csharp-* scripts talk to Jellyfin through
# Invoke-RestMethod and fail in the .NET socket layer's wording instead. Matching that wording
# would be a list of foreign strings to keep up to date. One connect attempt is not.
#
# The address comes out of the config the tool itself compiles, and it was checked against the
# tool rather than trusted: the URL parsed here is the same one jf-lint printed in its own
# "could not reach" line. Two sources, one answer.
$serverUp = $null      # $true, $false, or $null for "could not find out"
$serverWhere = ''

$csx = Join-Path $root 'jf-lint-config.csx'
if (Test-Path -LiteralPath $csx)
{
    $hit = [regex]::Match([System.IO.File]::ReadAllText($csx), 'ServerUrl\s*=\s*"(https?://[^"]+)"')
    if ($hit.Success)
    {
        $target = [Uri]$hit.Groups[1].Value
        $serverWhere = '{0}:{1}' -f $target.Host, $target.Port
        $client = [System.Net.Sockets.TcpClient]::new()
        try { $serverUp = $client.ConnectAsync($target.Host, $target.Port).Wait(5000) }
        catch { $serverUp = $false }
        finally { $client.Dispose() }
    }
}

# Evidence that a probe actually went looking for the server. A dead server is only half the
# reason to forgive a failure - the other half is that THIS probe needed it.
#
# The first version of the rule below left this out and reclassified every failure, and it hid
# something on its very first full run: probe-verdict-rules, which touches no network at all,
# came out SKIP. It had failed for a reason entirely of its own - two of its case names contain
# the literal '!!' the harness reads as a failure marker - and the forgiving rule swallowed it.
# A false red is visible and gets investigated; a false skip is not and does not.
#
# So this list is allowed to be incomplete, and that is the whole argument for having it here
# rather than as the only mechanism: if a wording is missing, the failure mode is a red that
# should have been a skip. Visible, and wrong in the safe direction.
#
# It also found two checks that were hiding their own reason rather than lacking one, which is
# the better outcome by far - asking "why does this log never mention the network?" is a
# sharper question than "which wording do I add?". check-childless was piping the scan's output
# to Out-Null and then reporting that the scan wrote nothing; check-csharp-layout let the legacy
# PowerShell scriptblock die under StrictMode after 274 s with a property-access message that
# said nothing about a server. Both now name the cause, so both match here on their own words -
# no symptom phrases needed in this list, and none are in it.
#
# The note under RED below stays regardless: nothing guarantees the next unforgiven failure has
# a reason this list knows.
$networkEvidence =
    'could not reach |not asking again|did not answer|connection attempt failed|' +
    'connected host has failed to respond|No such host is known|actively refused|' +
    'HttpRequestException|SocketException|operation has timed out'

if ($serverUp -eq $false)
{
    '  !! {0} did not answer within 5 s.' -f $serverWhere
    '     Everything that needs it cannot be measured this run - those are reported as SKIP,'
    '     not as red, and this run proves nothing about them.'
    ''
}
elseif ($null -eq $serverUp)
{
    '  note: could not work out which server to check - failures will all be judged as red'
    ''
}

'{0} probe(s), output under {1}' -f $probes.Count, $out
''

$results = [System.Collections.Generic.List[object]]::new()

foreach ($p in $probes)
{
    $log = Join-Path $out ($p.BaseName + '.log')
    # Timed because a run that got slower is a finding too, and without a number per probe the
    # only way to find the slow one is to sit and watch. Measured 2026-08-24: the whole suite
    # takes about 6 minutes with the server up and about 13 with it down - the connect budget
    # gets paid again in each of the 37 processes, and Session.Open alone was 5.06 s of that.
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    $text = & $PowerShell -NoProfile -File $p.FullName 2>&1 | Out-String
    $code = $LASTEXITCODE
    $clock.Stop()

    [System.IO.File]::WriteAllText($log, $text, [System.Text.UTF8Encoding]::new($false))

    # The last line that says something went wrong, for the table. Deliberately not the
    # first: the first is often a warning the probe survived.
    $lines = $text -split "`r?`n"
    $why = @($lines | Where-Object { $_ -match '!!' } | Select-Object -First 1)
    if ($why.Count -eq 0)
    {
        $why = @($lines |
            Where-Object { $_ -match 'FAILED|Exception|error|not found|cannot' } |
            Select-Object -Last 1)
    }
    $why = if ($why.Count -gt 0) { ($why[0] -replace '\s+', ' ').Trim() } else { '' }

    # -cmatch, not -match: FAILED is a shout and 'failed' is an ordinary English word, and
    # PowerShell's -match ignores case. Measured 2026-08-24 - probe-verdict-rules prints a line
    # beginning '  failed    (($code -ne 0) ...' as part of showing what it lifted, and the
    # harness called it broken on that alone. Any probe printing a line that starts with the
    # word would have done the same, at any time, for as long as this file has existed.
    #
    # And [ \t]* rather than \s*, because \s matches newlines: with (?m) the old pattern could
    # start at one line's beginning, eat the line break, and find FAILED somewhere further down
    # that is not at the start of anything. Sixteen files print the shouted form deliberately
    # and all of them still match - checked against a text with FAILED at a line start, one
    # with 'CHECK(S) FAILED', one with the lower-case word, and one with neither.
    $marked = [bool]($text -match '!!' -or $text -cmatch '(?m)^[ \t]*FAILED|CHECK\(S\) FAILED')

    # A probe that refuses because THIS MACHINE cannot run it is not a defect, and lumping it
    # in with the broken ones teaches the reader to ignore red. The two that inject keystrokes
    # need a real foreground window, which an automation session does not have. Kept apart and
    # named, because it is still coverage that did not happen.
    $cannot = [bool]($text -match 'keys cannot be delivered here')

    $failed = (($code -ne 0) -or $marked) -and -not $cannot

    # A failure while the server is known to be down is not a finding, it is a gap - but only
    # if this probe went looking for the server at all. Three conditions, and each one is load
    # bearing: it FAILED (a green probe measured something real and stays green), the server
    # was DOWN, and the probe's own output shows it TRIED to reach it.
    #
    # The third was learned the hard way; see $networkEvidence above. Without it the rule was
    # "any failure is forgiven while the server is down", which on its first run swallowed a
    # probe that had failed for its own reasons and never touched the network.
    $touchedNetwork = [bool]($text -match $networkEvidence)
    $noServer = $failed -and ($serverUp -eq $false) -and $touchedNetwork

    $results.Add([pscustomobject]@{
        Name = $p.Name
        Code = $code
        Cannot = $cannot
        NoServer = $noServer
        Bad = $failed -and -not $noServer
        Seconds = $clock.Elapsed.TotalSeconds
        Why = $why
        Log = $log
    })

    $verdict = if ($cannot) { 'cannot run here' }
        elseif ($noServer) { 'no server - not measured' }
        elseif ($code -ne 0) { 'exit ' + $code }
        elseif ($marked) { 'says !!' }
        else { '' }
    $tag = if ($cannot -or $noServer) { 'SKIP' } elseif ($verdict -eq '') { 'ok  ' } else { 'RED ' }
    '{0} {1,-34} {2,6:N1}s  {3}' -f $tag, $p.Name, $clock.Elapsed.TotalSeconds, $verdict
}

$red = @($results | Where-Object { $_.Bad })
$skipped = @($results | Where-Object { $_.Cannot })
$unmeasured = @($results | Where-Object { $_.NoServer })

''
'green {0}   red {1}   skipped {2}   of {3}   in {4:N1} min' -f
    ($results.Count - $red.Count - $skipped.Count - $unmeasured.Count),
    $red.Count, ($skipped.Count + $unmeasured.Count), $results.Count,
    (($results | Measure-Object Seconds -Sum).Sum / 60)

if ($skipped.Count -gt 0)
{
    ''
    '--- could not run on this machine (no foreground window - needs an interactive desktop) ---'
    foreach ($r in $skipped) { '  {0}' -f $r.Name }
}

if ($unmeasured.Count -gt 0)
{
    ''
    '--- NOT MEASURED: {0} did not answer ---' -f $serverWhere
    'These are not findings. Nothing is known about them until the server is back.'
    foreach ($r in $unmeasured) { '  {0}' -f $r.Name }
}

# The three slowest, always - it costs three lines and it is the only thing that makes "this
# got slower" answerable later without instrumenting the run again.
''
'--- slowest ---'
foreach ($r in @($results | Sort-Object Seconds -Descending | Select-Object -First 3))
{
    '  {0,-34} {1,6:N1}s' -f $r.Name, $r.Seconds
}

if ($red.Count -gt 0)
{
    ''
    '--- RED ---'
    if ($serverUp -eq $false)
    {
        # Everything still red at this point failed WITHOUT mentioning the network - that is
        # what kept it out of the list above. Saying so is the price of refusing to forgive a
        # failure on the strength of an outage alone, and it is wrong in the safe direction:
        # visible and investigable, rather than quietly filed as "not measured".
        'The server is down, so a red here may still be a consequence of it: all {0} of them' -f $red.Count
        'failed without ever naming the network, which is why they are not forgiven. Read the log.'
    }
    foreach ($r in $red)
    {
        '  {0,-34} {1}' -f $r.Name, $(
            if ($r.Code -ne 0) { 'exit {0}. {1}' -f $r.Code, $r.Why }
            else { 'exits 0 but reports: ' + $r.Why })
    }
}

if ($Detail -and $red.Count -gt 0)
{
    foreach ($r in $red)
    {
        ''
        '=== {0} ===' -f $r.Name
        Get-Content -LiteralPath $r.Log -Tail 20
    }
}

# Three outcomes, three codes, because two of them used to share one. A run with the server
# down had no red left after the change above and would have exited 0 - which reads as "all
# good" and is the opposite of what happened. Coverage that did not happen gets its own code.
#   0  everything that could be measured was, and it was green
#   1  something is red
#   2  nothing is red, but the server was not there and part of the suite did not run
if ($red.Count -gt 0) { exit 1 }
if ($unmeasured.Count -gt 0) { exit 2 }
