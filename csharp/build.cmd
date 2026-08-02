@echo off
setlocal
rem Rebuild the exe. Only needed while editing - jf-lint.cmd runs the built exe directly,
rem and the exe says so itself when a source file is newer than it is.
rem
rem Without the SDK there is nothing to do here: jf-lint.cmd falls through to
rem jf-lint.ps1, which compiles the same sources with Add-Type and caches the result.

where dotnet >nul 2>&1
if not %ERRORLEVEL%==0 (
    echo [jf-lint info] no .NET SDK here - nothing to build, jf-lint.cmd will use PowerShell
    exit /b 0
)

pushd "%~dp0JfLint"
dotnet build -v q --nologo
set "RESULT=%ERRORLEVEL%"
popd
exit /b %RESULT%
