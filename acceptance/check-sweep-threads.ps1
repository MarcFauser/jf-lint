#Requires -Version 7.0
<#
    Does every check of a full sweep reach the server on a machine with few cores?

    The window starts about thirty checks at once, and each blocks from its first request to its
    last. Until 7.4.0 they ran on the thread pool: they took every thread it had, and none was left
    for HttpClient to finish opening the connections they were all waiting for. After the five
    seconds of the connect budget the tool called the server unreachable. Measured 2026-12-21
    against a server that takes 80 connections in 32 ms: 23 of 29 checks failed on .NET 11 with 16
    cores, and 11 of 29 already on .NET 10 with four - so a machine with many cores hid it.

    Runs the real window off-screen in a process that is told it has four cores. -Exe takes another
    build, which is how the control was made: the 7.3.4 one fails here.
#>
[CmdletBinding()]
param(
    [string] $Exe = (Join-Path (Split-Path $PSScriptRoot -Parent) 'JfLint\bin\Debug\net11.0-windows\jf-lint.exe'),
    [int] $Cores = 4
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $Exe)) { throw "not built: $Exe" }

$shots = Join-Path (Split-Path $PSScriptRoot -Parent) ('tmp\sweep-threads-' + $PID)
$null = New-Item -ItemType Directory -Path $shots -Force
try
{
    $info = [System.Diagnostics.ProcessStartInfo]::new($Exe)
    foreach ($argument in '--screenshot', (Join-Path $shots 'w')) { $info.ArgumentList.Add($argument) }
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $info.Environment['DOTNET_PROCESSOR_COUNT'] = [string]$Cores

    $process = [System.Diagnostics.Process]::Start($info)
    $reading = $process.StandardOutput.ReadToEndAsync()
    $ended = $process.WaitForExit(600000)
    if (-not $ended) { $process.Kill() }
    $text = $reading.Result
}
finally
{
    Remove-Item -LiteralPath $shots -Recurse -Force
}

$finished = [regex]::Matches($text, "scan '\S+' finished in").Count
$failed = @([regex]::Matches($text, "scan '(\S+)' failed: ([^\r\n]*)"))

'  cores the process was told : {0}' -f $Cores
'  checks finished            : {0}' -f $finished
'  checks failed              : {0}' -f $failed.Count
foreach ($f in $failed) { '    {0,-14} {1}' -f $f.Groups[1].Value, $f.Groups[2].Value }

# Twenty is far below what a sweep starts and far above what is left when nothing was measured:
# "none failed" over a window that never ran a check must not read as a pass.
if (-not $ended) { '  !! the window did not finish inside ten minutes'; exit 1 }
if ($finished + $failed.Count -lt 20) { '  !! fewer than 20 checks ran - this measured nothing'; exit 1 }
if ($failed.Count -gt 0) { '  !! checks failed'; exit 1 }
'  OK'
