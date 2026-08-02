@echo off
setlocal
rem Rebuild the exe. Only needed while editing - jf-lint.cmd runs the built exe directly,
rem and the exe says so itself when a source file is newer than it is.
rem
rem The local config is NOT a source of this project: jf-lint-config.csx is compiled when
rem the tool starts, so editing it needs no build at all.

where dotnet >nul 2>&1
if not %ERRORLEVEL%==0 (
    echo [jf-lint err ] no .NET SDK - nothing here can build the tool
    exit /b 1
)

pushd "%~dp0JfLint"
dotnet build -v q --nologo
set "RESULT=%ERRORLEVEL%"
popd
exit /b %RESULT%
