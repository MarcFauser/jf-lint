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
    dotnet build -v q --nologo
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
