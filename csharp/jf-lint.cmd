@echo off
setlocal
rem ---------------------------------------------------------------------------
rem  Three ways in, cheapest first. Each stage has its own precondition, so this
rem  is a chain rather than a set of retries.
rem
rem    1. jf-lint.exe        94 ms   - the normal case
rem    2. dotnet build       6.2 s first, 2.4 s incremental - needs the SDK
rem    3. pwsh + Add-Type    ~0.5 s  - needs no SDK at all, Roslyn ships with pwsh 7
rem
rem  Stage 1 does NOT check whether the sources are newer: an incremental build
rem  that finds nothing to do still costs 2.4 s against 94 ms for the start, so
rem  paying it on every launch to catch a case that only happens while editing is
rem  the wrong trade. The exe compares its own timestamp against the .cs files and
rem  says so instead - free, and it cannot be forgotten.
rem
rem  "dotnet run jf-lint.cs" is deliberately not a stage: it needs the SDK exactly
rem  like dotnet build, so it would never be reached in a case stage 2 did not
rem  already cover.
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
    set "BUILD=%ERRORLEVEL%"
    popd
    if exist "%EXE%" (
        "%EXE%" %*
        exit /b %ERRORLEVEL%
    )
    echo [jf-lint warn] the build produced no exe - falling through to PowerShell
)

where pwsh >nul 2>&1
if %ERRORLEVEL%==0 (
    pwsh -NoProfile -ExecutionPolicy Bypass -File "%HERE%jf-lint.ps1" %*
    exit /b %ERRORLEVEL%
)

echo [jf-lint err ] neither a built exe, nor the .NET SDK, nor PowerShell 7 was found.
exit /b 1
