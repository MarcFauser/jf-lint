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

    Full output of every run is kept under tmp\acceptance\ so a red one can be read without
    running it again.
#>
[CmdletBinding()]
param(
    # Only run probes whose file name contains this. Empty means all of them.
    [string] $Like = '',

    # Show the last lines of every red run instead of only naming it.
    [switch] $Detail
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = [System.IO.Path]::GetDirectoryName($PSScriptRoot)
$out = Join-Path $root 'tmp\acceptance'
if (-not (Test-Path -LiteralPath $out)) { $null = New-Item -ItemType Directory -Path $out -Force }

$probes = @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.ps1' -File |
    Where-Object { $_.Name -ne 'run-all.ps1' } |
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
# The cache has to be newer than the DLL the probes load, and that is not the same thing as
# the newest exe. Ten of them search for the newest jf-lint.dll, which after building Debug
# last is the Debug one - while the newest EXE is still Release. Measured 2026-08-24: cache
# 20:16:02, Release dll 20:15:59, Debug dll 20:17:18. Warming with the Release exe found its
# own cache fresh, wrote nothing, and every probe loading the Debug dll then died on Roslyn.
# So the newest DLL decides, and the exe beside it does the warming.
$dlls = @(Get-ChildItem -LiteralPath $root -Recurse -Filter 'jf-lint.dll' -File |
    Where-Object { $_.FullName -notmatch '\\obj\\' } |
    Sort-Object LastWriteTime -Descending)

if ($dlls.Count -eq 0) { throw 'no jf-lint.dll - build first' }

$newestDll = $dlls[0]
$exePath = Join-Path ([System.IO.Path]::GetDirectoryName($newestDll.FullName)) 'jf-lint.exe'
if (-not (Test-Path -LiteralPath $exePath)) { throw "no jf-lint.exe beside $($newestDll.FullName)" }

$cache = Join-Path $root 'jf-lint-config.cache.dll'
$cacheTime = if (Test-Path -LiteralPath $cache) { (Get-Item -LiteralPath $cache).LastWriteTimeUtc } else { [datetime]::MinValue }

if ($cacheTime -lt $newestDll.LastWriteTimeUtc)
{
    '  config cache is older than the newest build - running "{0} --scan paths" to rebuild it' -f (
        $newestDll.Directory.Parent.Name)

    # Start-Process -Wait, not "& exe": jf-lint is a WinExe, and PowerShell does not wait for
    # a GUI-subsystem process. The call returns at once - its console output still arrives,
    # which is what makes it look finished - and the freshness check below then reads the
    # cache before it has been written. Measured: with "&" this threw every time while the
    # file appeared a moment later.
    $run = Start-Process -FilePath $exePath -ArgumentList '--scan', 'paths' `
        -PassThru -Wait -WindowStyle Hidden
    if ($run.ExitCode -ne 0) { throw "jf-lint.exe --scan paths exited $($run.ExitCode)" }

    $cacheTime = if (Test-Path -LiteralPath $cache) { (Get-Item -LiteralPath $cache).LastWriteTimeUtc } else { [datetime]::MinValue }

    # Say so rather than carry on: every session-opening probe would fail, and it would look
    # like the tool is broken instead of the cache being stale.
    if ($cacheTime -lt $newestDll.LastWriteTimeUtc)
    {
        throw 'the config cache did not rebuild - run jf-lint.exe by hand and read what it says'
    }

    '  cache rebuilt'
    ''
}

'{0} probe(s), output under {1}' -f $probes.Count, $out
''

$results = [System.Collections.Generic.List[object]]::new()

foreach ($p in $probes)
{
    $log = Join-Path $out ($p.BaseName + '.log')
    $text = & pwsh -NoProfile -File $p.FullName 2>&1 | Out-String
    $code = $LASTEXITCODE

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

    $marked = [bool]($text -match '!!' -or $text -match '(?m)^\s*FAILED|CHECK\(S\) FAILED')

    # A probe that refuses because THIS MACHINE cannot run it is not a defect, and lumping it
    # in with the broken ones teaches the reader to ignore red. The two that inject keystrokes
    # need a real foreground window, which an automation session does not have. Kept apart and
    # named, because it is still coverage that did not happen.
    $cannot = [bool]($text -match 'keys cannot be delivered here')

    $results.Add([pscustomobject]@{
        Name = $p.Name
        Code = $code
        Cannot = $cannot
        Bad = (($code -ne 0) -or $marked) -and -not $cannot
        Why = $why
        Log = $log
    })

    $verdict = if ($cannot) { 'cannot run here' }
        elseif ($code -ne 0) { 'exit ' + $code }
        elseif ($marked) { 'says !!' }
        else { '' }
    $tag = if ($cannot) { 'SKIP' } elseif ($verdict -eq '') { 'ok  ' } else { 'RED ' }
    '{0} {1,-34} {2}' -f $tag, $p.Name, $verdict
}

$red = @($results | Where-Object { $_.Bad })
$skipped = @($results | Where-Object { $_.Cannot })

''
'green {0}   red {1}   skipped {2}   of {3}' -f
    ($results.Count - $red.Count - $skipped.Count), $red.Count, $skipped.Count, $results.Count

if ($skipped.Count -gt 0)
{
    ''
    '--- could not run on this machine (no foreground window - needs an interactive desktop) ---'
    foreach ($r in $skipped) { '  {0}' -f $r.Name }
}

if ($red.Count -gt 0)
{
    ''
    '--- RED ---'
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

if ($red.Count -gt 0) { exit 1 }
