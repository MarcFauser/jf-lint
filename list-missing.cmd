@echo off
setlocal

rem Opens the missing-episode list in the WPF window with collapsible per-series
rem groups. Double-click to run. Change -OutView to GridView for the flat
rem sortable/filterable Out-GridView, or add -IncludeSpecials for season 0.
pwsh.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Get-JellyfinMissing.ps1" -OutView WPF

endlocal
