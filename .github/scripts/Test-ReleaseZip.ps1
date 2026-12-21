#Requires -Version 7.0
<#
.SYNOPSIS
    Starts a release zip the way a user would and checks that it runs from its own folder.

.DESCRIPTION
    Unpacks the zip, writes a config whose server does not exist (127.0.0.1:9 - no request leaves
    the machine), and starts both exes from another working directory with the .NET host's trace
    switched on:

      jf-lint-cli.exe --scan mismatch   the command line. It is a console program, so it is
                                        started directly, as a user would type it.
      jf-lint.exe --selftest            the window exe, piped (a window program is not attached to
                                        a console). --selftest writes a run into a throwaway
                                        history database beside the exe and reads it back - the
                                        one part a scan never reaches, because only the window
                                        records history.

    Then it checks, from the output and from the two host traces:

      - jf-lint.exe is a window program, jf-lint-cli.exe a console program
      - the config was compiled and its cache written beside the exes: Roslyn ran from bin\ and
        the tool found its own folder
      - the scan ended at the server, which is the only thing that cannot work here
      - SQLite and its native e_sqlite3.dll work, not just resolve
      - for both exes: the standalone zip ran on the runtime in bin\dotnet, the small one on an
        installed runtime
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

$zipName = [System.IO.Path]::GetFileNameWithoutExtension($Zip)
$elsewhere = [System.Environment]::GetFolderPath('Windows')

# One start with the host's trace on. Piped in both cases: a console program shows the same
# lines either way, and the window program shows them ONLY when piped.
function Invoke-Traced([string]$Exe, [string[]]$Arguments, [string]$Trace)
{
    if (Test-Path -LiteralPath $Trace) { throw "$Trace already exists - the host would append to it" }
    $env:COREHOST_TRACE = '1'
    $env:COREHOST_TRACEFILE = $Trace
    Push-Location $elsewhere
    try
    {
        $text = & (Join-Path $app $Exe) @Arguments 2>&1 | Out-String
        [pscustomobject]@{ Output = $text; Exit = $LASTEXITCODE; Log = [System.IO.File]::ReadAllText($Trace) }
    }
    finally
    {
        Pop-Location
        Remove-Item Env:\COREHOST_TRACE, Env:\COREHOST_TRACEFILE
    }
}

$scan = Invoke-Traced -Exe 'jf-lint-cli.exe' -Arguments @('--scan', 'mismatch') -Trace (Join-Path $WorkDir "host-trace-$zipName-cli.txt")
$self = Invoke-Traced -Exe 'jf-lint.exe' -Arguments @('--selftest') -Trace (Join-Path $WorkDir "host-trace-$zipName-window.txt")

$fails = 0
function Test-Case([string]$Name, [bool]$Ok)
{
    if (-not $Ok) { $script:fails++ }
    '{0}  {1}' -f $(if ($Ok) { 'ok  ' } else { 'FAIL' }), $Name
}

# The PE header's Subsystem field: 2 is a window program, 3 a console program.
function Get-Subsystem([string]$Exe)
{
    $bytes = [System.IO.File]::ReadAllBytes((Join-Path $app $Exe))
    $pe = [BitConverter]::ToInt32($bytes, 0x3C)
    [BitConverter]::ToUInt16($bytes, $pe + 24 + 68)
}

$bin = Join-Path $app 'bin'
$runtime = Join-Path $bin 'dotnet'
# The host trace says what was resolved where. It does NOT say a file was loaded - the host
# skips the existence check for deps.json entries - so the config cache is the proof that
# Roslyn actually ran from bin\, and these lines only say where the host pointed the runtime.
$tpa = [regex]::Match($scan.Log, '(?m)^Property TRUSTED_PLATFORM_ASSEMBLIES = (.*)$').Groups[1].Value
$native = [regex]::Match($scan.Log, '(?m)^Property NATIVE_DLL_SEARCH_DIRECTORIES = (.*)$').Groups[1].Value
function Get-Fxr([string]$Log) { [regex]::Match($Log, 'Resolved fxr \[([^\]]+)\]').Groups[1].Value }
function Get-Desktop([string]$Log) { [regex]::Match($Log, 'Chose FX version \[([^\]]*Microsoft\.WindowsDesktop\.App[^\]]*)\]').Groups[1].Value }
function Test-Under([string]$Path, [string]$Folder) { $Path.StartsWith($Folder + '\', [System.StringComparison]::OrdinalIgnoreCase) }
$tpaFiles = @($tpa -split ';')

Test-Case 'jf-lint.exe is a window program'                       ((Get-Subsystem 'jf-lint.exe') -eq 2)
Test-Case 'jf-lint-cli.exe is a console program'                  ((Get-Subsystem 'jf-lint-cli.exe') -eq 3)
Test-Case 'the tool started'                                      ($scan.Output -match 'starting on an STA thread')
Test-Case 'the config compiled and lang\ was found'               ($scan.Output -match 'server http://127\.0\.0\.1:9, language [a-z]{2}')
Test-Case 'the config cache was written beside the exes'          (Test-Path -LiteralPath (Join-Path $app 'jf-lint-config.cache.dll'))
Test-Case 'the scan ended at the missing server, exit code 1'     ($scan.Exit -eq 1 -and $scan.Output -match 'HttpRequestException: .*127\.0\.0\.1:9')
Test-Case 'Roslyn resolves from bin\'                            ($tpaFiles -contains (Join-Path $bin 'Microsoft.CodeAnalysis.CSharp.dll'))
Test-Case 'SQLite resolves from bin\'                            ($tpaFiles -contains (Join-Path $bin 'Microsoft.Data.Sqlite.dll'))
Test-Case 'bin\ is on the native search path (e_sqlite3.dll)'    (@($native -split ';') -contains ($bin + '\'))
Test-Case 'the history database was written and read back'       ($self.Exit -eq 0 -and $self.Output -match 'selftest: history database OK - SQLite \d+\.\d+')
Test-Case 'the selftest left no database behind'                  (@(Get-ChildItem -LiteralPath $app -Filter 'jf-lint-selftest-*').Count -eq 0)
foreach ($run in @(@{ Exe = 'jf-lint-cli.exe'; Log = $scan.Log }, @{ Exe = 'jf-lint.exe'; Log = $self.Log }))
{
    $fxr = Get-Fxr $run.Log
    $desktop = Get-Desktop $run.Log
    if ($standalone)
    {
        Test-Case "$($run.Exe): hostfxr came from bin\dotnet"              (Test-Under $fxr $runtime)
        Test-Case "$($run.Exe): the Desktop runtime came from bin\dotnet"  (Test-Under $desktop $runtime)
    }
    else
    {
        Test-Case "$($run.Exe): hostfxr came from an installed .NET"             ($fxr -ne '' -and -not (Test-Under $fxr $app))
        Test-Case "$($run.Exe): the Desktop runtime came from an installed .NET" ($desktop -ne '' -and -not (Test-Under $desktop $app))
    }
}
if (-not $standalone)
{
    Test-Case 'the zip carries no runtime'                        (-not (Test-Path -LiteralPath $runtime))
}

if ($fails)
{
    '--- jf-lint-cli.exe --scan mismatch'; $scan.Output
    '--- jf-lint.exe --selftest'; $self.Output
    "--- host traces: $WorkDir\host-trace-$zipName-*.txt"
}
"failures: $fails"
exit $fails
