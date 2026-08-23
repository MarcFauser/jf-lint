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
set "EXE=%HERE%JfLint\bin\Debug\net10.0-windows\jf-lint.exe"

if exist "%EXE%" (
    "%EXE%" %*
    exit /b %ERRORLEVEL%
)

where dotnet >nul 2>&1
if %ERRORLEVEL%==0 (
    echo [jf-lint info] no build yet - building once with the SDK
    pushd "%HERE%JfLint"
    rem -c Debug for the same reason as above: the very next line runs %EXE%, which is the
    rem Debug path. Building one configuration and starting another is the whole bug.
    dotnet build -c Debug -v q --nologo
    popd
    if exist "%EXE%" (
        "%EXE%" %*
        exit /b %ERRORLEVEL%
    )
    echo [jf-lint err ] the build produced no exe
    exit /b 1
)

echo [jf-lint err ] no built exe and no .NET SDK to build one with.
exit /b 1
