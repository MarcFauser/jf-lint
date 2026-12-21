@echo off
setlocal
rem ---------------------------------------------------------------------------
rem  Two ways in, cheapest first.
rem
rem    1. jf-lint.exe    ~190 ms  - the normal case
rem    2. dotnet build   6.2 s first, 2.4 s incremental - needs the SDK, once
rem
rem  There used to be a third stage: pwsh compiling the sources with Add-Type, so
rem  the tool would run on a machine with PowerShell and no SDK. It is gone, and
rem  not as a simplification - it was the thing standing in the way. Add-Type
rem  cannot restore NuGet packages, so keeping that route banned EVERY dependency,
rem  including Roslyn - and Roslyn is what lets the tool compile the user's config
rem  at startup instead of at build time. The fallback cost more than it bought.
rem
rem  Stage 1 does NOT build first: an incremental build that finds nothing to do
rem  still costs 2.4 s against 190 ms for the start. The exe compares its own
rem  timestamp against the sources and says "run build.cmd" instead - free, and
rem  it cannot be forgotten.
rem ---------------------------------------------------------------------------

rem  DEBUG on purpose, and stated here rather than left to be inferred: build.cmd passes
rem  -c Debug, so this path and that build are the same thing by agreement instead of by
rem  coincidence. They used to agree only because "dotnet build" with no -c produces Debug -
rem  and the day someone built Release instead, this launcher kept starting a stale exe that
rem  then refused to run because the sources were newer than it was.
rem
rem  Measured before choosing: Debug 394 ms against Release 377 ms on a real scan, same file
rem  size. The time goes on the server and on SMB, so Release would buy 17 ms and cost the
rem  stack traces in the crash log.
set "HERE=%~dp0"
set "EXE=%HERE%JfLint\bin\Debug\net11.0-windows\jf-lint.exe"
rem  The command line goes to the console twin of the exe, built next to it since 7.3.0. jf-lint.exe
rem  is a window program: run from here its log lines never reached the console (measured
rem  2026-12-21), only a redirect showed them. jf-lint-cli.exe is the same app as a console program.
set "CLI=%HERE%JfLint\bin\Debug\net11.0-windows\jf-lint-cli.exe"
rem  This file is the starter for the working copy only; a release zip ships the two exes instead.

rem ---------------------------------------------------------------------------
rem  Two ways OUT, and the argument list decides which.
rem
rem    interactive  ->  start it detached, so this console does not sit there for
rem                     the whole life of the window
rem    batch        ->  run it here, so the caller gets the exit code
rem
rem  "start" alone cannot do both. Measured 2026-08-25 with start on every path:
rem
rem    with a pipe    2.52 s, output file written   <- looks fine
rem    without one    0.05 s, output file MISSING
rem    a failing scan exit code 0, where the exe itself gives 1
rem
rem  The first line is the trap. It waits by ACCIDENT: the detached child inherits
rem  the pipe, which stays open until it exits, so the shell blocks on the pipe and
rem  not on the process. Every caller in acceptance\ happens to pipe, so the suite
rem  went on passing - and would have started reading half-written files the moment
rem  one of them stopped piping. A green tick resting on a coincidence.
rem ---------------------------------------------------------------------------
set "ARGS=%*"
set "SYNC="
if defined ARGS echo(%ARGS%| findstr /i /c:"--scan" /c:"--out" /c:"--screenshot" /c:"--selftest" >nul && set "SYNC=1"

if exist "%EXE%" goto :run

where dotnet >nul 2>&1
if errorlevel 1 goto :nosdk

echo [jf-lint info] no build yet - building once with the SDK
pushd "%HERE%JfLint"
rem -c Debug for the same reason as above: the very next line runs %EXE%, which is the
rem Debug path. Building one configuration and starting another is the whole bug.
dotnet build -c Debug -v q --nologo
popd
if not exist "%EXE%" goto :nobuild

:run
if defined SYNC goto :foreground
start "" "%EXE%" %*
rem  Nothing to report: start returns as soon as it has launched, so any number here
rem  would be a statement about the launch and not about the run.
exit /b 0

:foreground
if exist "%CLI%" set "EXE=%CLI%"
"%EXE%" %*
rem  NOT inside a parenthesised block, and that is the whole point. cmd expands %ERRORLEVEL%
rem  when it PARSES a block, so the same line one indent further in returns the code from
rem  before the block instead of from the program. Measured 2026-08-25 against a child that
rem  always exits 7: inside a block 0, after a goto 7. Both branches of this file used to be
rem  written the first way, so the exit code was already meaningless before start was added.
exit /b %ERRORLEVEL%

:nobuild
echo [jf-lint err ] the build produced no exe
exit /b 1

:nosdk
echo [jf-lint err ] no built exe and no .NET SDK to build one with.
exit /b 1
