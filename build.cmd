@echo off
setlocal
rem Rebuild the exe. Only needed while editing - jf-lint.cmd runs the built exe directly,
rem and the exe says so itself when a source file is newer than it is.
rem
rem The local config is NOT a source of this project: jf-lint-config.csx is compiled when
rem the tool starts, so editing it needs no build at all.
rem
rem -c Debug is written out rather than inherited from the SDK default, because jf-lint.cmd
rem runs the Debug path by name. The two used to agree by coincidence: build with no -c
rem happens to produce Debug. Anyone typing -c Release once - which is what happened - builds
rem an exe the launcher never looks at and leaves the one it does look at stale, and the tool
rem then refuses to start because its sources are newer than it is.
rem
rem Debug and not Release on purpose. Measured on a real scan: 394 ms against 377 ms, same
rem file size. The work is waiting on the server and on SMB, so Release buys 17 ms - and
rem costs the stack traces in the crash log, which are worth more in a tool that changes
rem every day.

where dotnet >nul 2>&1
if not %ERRORLEVEL%==0 (
    echo [jf-lint err ] no .NET SDK - nothing here can build the tool
    exit /b 1
)

pushd "%~dp0JfLint"
dotnet build -c Debug -v q --nologo
set "RESULT=%ERRORLEVEL%"
popd
exit /b %RESULT%
