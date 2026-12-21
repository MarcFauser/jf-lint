#Requires -Version 7.0
<#
.SYNOPSIS
    Starts a release zip the way a user would and checks that it runs from its own folder.

.DESCRIPTION
    Unpacks the zip, writes a config whose server does not exist (127.0.0.1:9 - no request leaves
    the machine), and starts jf-lint.cmd --scan from another working directory with the .NET host's
    trace switched on. Then it checks, from the program's output and from the host trace:

      - the config was compiled and its cache written beside jf-lint.exe: Roslyn ran from bin\ and
        the tool found its own folder
      - Roslyn and SQLite were loaded from bin\, and bin\ is on the native search path (e_sqlite3)
      - the standalone zip ran on the runtime in bin\dotnet, the small one on an installed runtime
      - the run ended at the server, which is the only thing that cannot work here

    The scan itself fails, on purpose: there is no server. A second start with --selftest writes a
    run into a throwaway history database beside jf-lint.exe and reads it back - the one part a
    scan never reaches, because only the window records history. That is SQLite and its native
    e_sqlite3.dll actually working, not just resolving.
#>
param(
    [Parameter(Mandatory)][string]$Zip,
    [Parameter(Mandatory)][string]$WorkDir
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Zip = (Resolve-Path -LiteralPath $Zip).Path
$standalone = [System.IO.Path]::GetFileNameWithoutExtension($Zip).EndsWith('-standalone', [System.StringComparison]::Ordinal)
$null = New-Item -ItemType Directory -Force -Path $WorkDir
$WorkDir = (Resolve-Path -LiteralPath $WorkDir).Path
$unpack = Join-Path $WorkDir ([System.IO.Path]::GetFileNameWithoutExtension($Zip))
if (Test-Path -LiteralPath $unpack) { throw "$unpack already exists" }
Expand-Archive -LiteralPath $Zip -DestinationPath $WorkDir
$app = $unpack
if (-not (Test-Path -LiteralPath (Join-Path $app 'jf-lint.exe'))) { throw "no jf-lint.exe in $app" }

$template = [System.IO.File]::ReadAllText((Join-Path $app 'jf-lint-config.template.csx'))
$config = [regex]::Replace($template, 'ServerUrl\s*=\s*"[^"]*"', 'ServerUrl = "http://127.0.0.1:9"')
if ($config -eq $template) { throw 'the template has no ServerUrl to replace' }
[System.IO.File]::WriteAllText((Join-Path $app 'jf-lint-config.csx'), $config, [System.Text.UTF8Encoding]::new($false))

$trace = Join-Path $WorkDir ('host-trace-' + [System.IO.Path]::GetFileNameWithoutExtension($Zip) + '.txt')
if (Test-Path -LiteralPath $trace) { throw "$trace already exists - the host would append to it" }
$env:COREHOST_TRACE = '1'
$env:COREHOST_TRACEFILE = $trace
$elsewhere = [System.Environment]::GetFolderPath('Windows')
Push-Location $elsewhere
try
{
    $output = & (Join-Path $app 'jf-lint.cmd') --scan mismatch 2>&1 | Out-String
    $exit = $LASTEXITCODE
    Remove-Item Env:\COREHOST_TRACE, Env:\COREHOST_TRACEFILE
    $selfOutput = & (Join-Path $app 'jf-lint.cmd') --selftest 2>&1 | Out-String
    $selfExit = $LASTEXITCODE
}
finally
{
    Pop-Location
    Remove-Item Env:\COREHOST_TRACE, Env:\COREHOST_TRACEFILE -ErrorAction Ignore
}
$hostLog = [System.IO.File]::ReadAllText($trace)

$fails = 0
function Test-Case([string]$Name, [bool]$Ok)
{
    if (-not $Ok) { $script:fails++ }
    '{0}  {1}' -f $(if ($Ok) { 'ok  ' } else { 'FAIL' }), $Name
}

$bin = Join-Path $app 'bin'
$runtime = Join-Path $bin 'dotnet'
# The host trace says what was resolved where. It does NOT say a file was loaded - the host
# skips the existence check for deps.json entries - so the config cache is the proof that
# Roslyn actually ran from bin\, and these lines only say where the host pointed the runtime.
$tpa = [regex]::Match($hostLog, '(?m)^Property TRUSTED_PLATFORM_ASSEMBLIES = (.*)$').Groups[1].Value
$native = [regex]::Match($hostLog, '(?m)^Property NATIVE_DLL_SEARCH_DIRECTORIES = (.*)$').Groups[1].Value
$fxr = [regex]::Match($hostLog, 'Resolved fxr \[([^\]]+)\]').Groups[1].Value
$desktop = [regex]::Match($hostLog, 'Chose FX version \[([^\]]*Microsoft\.WindowsDesktop\.App[^\]]*)\]').Groups[1].Value
function Test-Under([string]$Path, [string]$Folder) { $Path.StartsWith($Folder + '\', [System.StringComparison]::OrdinalIgnoreCase) }
$tpaFiles = @($tpa -split ';')

Test-Case 'the tool started'                                      ($output -match 'starting on an STA thread')
Test-Case 'the config compiled and lang\ was found'               ($output -match 'server http://127\.0\.0\.1:9, language [a-z]{2}')
Test-Case 'the config cache was written beside jf-lint.exe'       (Test-Path -LiteralPath (Join-Path $app 'jf-lint-config.cache.dll'))
Test-Case 'the run ended at the missing server, exit code 1'      ($exit -eq 1 -and $output -match 'HttpRequestException: .*127\.0\.0\.1:9')
Test-Case 'Roslyn resolves from bin\'                            ($tpaFiles -contains (Join-Path $bin 'Microsoft.CodeAnalysis.CSharp.dll'))
Test-Case 'SQLite resolves from bin\'                            ($tpaFiles -contains (Join-Path $bin 'Microsoft.Data.Sqlite.dll'))
Test-Case 'bin\ is on the native search path (e_sqlite3.dll)'    (@($native -split ';') -contains ($bin + '\'))
Test-Case 'the history database was written and read back'       ($selfExit -eq 0 -and $selfOutput -match 'selftest: history database OK - SQLite \d+\.\d+')
Test-Case 'the selftest left no database behind'                  (@(Get-ChildItem -LiteralPath $app -Filter 'jf-lint-selftest-*').Count -eq 0)
if ($standalone)
{
    Test-Case 'hostfxr came from bin\dotnet'                      (Test-Under $fxr $runtime)
    Test-Case 'the Desktop runtime came from bin\dotnet'          (Test-Under $desktop $runtime)
}
else
{
    Test-Case 'the zip carries no runtime'                        (-not (Test-Path -LiteralPath $runtime))
    Test-Case 'hostfxr came from an installed .NET'               ($fxr -ne '' -and -not (Test-Under $fxr $app))
    Test-Case 'the Desktop runtime came from an installed .NET'   ($desktop -ne '' -and -not (Test-Under $desktop $app))
}

if ($fails)
{
    '--- program output'; $output
    '--- selftest output'; $selfOutput
    "--- host trace: $trace"
}
"failures: $fails"
exit $fails
