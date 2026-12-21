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

    Before that it does what somebody does who has just unzipped it: starts jf-lint.exe without a
    config, and then with a typo in it. A window program has no console, so both have to come up as
    a message box; the script reads its text and closes it. The same start from the command line
    must end by itself, without one.

    Then it checks, from the output and from the two host traces:

      - the two message boxes appeared, in the language asked for, and say what to do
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

Add-Type -Namespace JfLintTest -Name Native -MemberDefinition @'
public delegate bool EnumProc(System.IntPtr window, System.IntPtr state);
[DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc callback, System.IntPtr state);
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(System.IntPtr window, out uint processId);
[DllImport("user32.dll")] public static extern bool IsWindowVisible(System.IntPtr window);
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassName(System.IntPtr window, System.Text.StringBuilder name, int size);
[DllImport("user32.dll")] public static extern System.IntPtr GetDlgItem(System.IntPtr dialog, int id);
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern System.IntPtr SendMessage(System.IntPtr window, uint message, System.IntPtr size, System.Text.StringBuilder text);
[DllImport("user32.dll")] public static extern bool PostMessage(System.IntPtr window, uint message, System.IntPtr w, System.IntPtr l);
'@

# The visible message box of a process, or zero. #32770 is the class of every system dialog.
function Find-MessageBox([int]$ProcessId)
{
    $found = [System.Collections.Generic.List[System.IntPtr]]::new()
    $callback = [JfLintTest.Native+EnumProc]{
        param($window)
        $owner = [uint32]0
        $null = [JfLintTest.Native]::GetWindowThreadProcessId($window, [ref]$owner)
        if ($owner -eq $ProcessId -and [JfLintTest.Native]::IsWindowVisible($window))
        {
            $class = [System.Text.StringBuilder]::new(64)
            $null = [JfLintTest.Native]::GetClassName($window, $class, 64)
            if ($class.ToString() -ceq '#32770') { $found.Add($window) }
        }
        return $true
    }
    $null = [JfLintTest.Native]::EnumWindows($callback, [System.IntPtr]::Zero)
    if ($found.Count) { return $found[0] }
    return [System.IntPtr]::Zero
}

# Starts an exe the way Explorer does, reads the message box if one comes up and closes it.
# Never waits longer than 30 s: a dialog nobody can press OK on would hang the workflow.
function Read-Start([string]$Exe, [string[]]$Arguments)
{
    $info = [System.Diagnostics.ProcessStartInfo]::new((Join-Path $app $Exe))
    foreach ($argument in $Arguments) { $info.ArgumentList.Add($argument) }
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.WorkingDirectory = [System.Environment]::GetFolderPath('Windows')
    $process = [System.Diagnostics.Process]::Start($info)
    $shown = ''
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    while (-not $process.WaitForExit(50) -and $clock.Elapsed.TotalSeconds -lt 30)
    {
        $box = Find-MessageBox $process.Id
        if ($box -eq [System.IntPtr]::Zero) { continue }
        # 0xFFFF is the text of a message box; 0x0D is WM_GETTEXT, 0x10 WM_CLOSE.
        $text = [System.Text.StringBuilder]::new(8192)
        $null = [JfLintTest.Native]::SendMessage([JfLintTest.Native]::GetDlgItem($box, 0xFFFF), 0x0D, [System.IntPtr]8192, $text)
        if ($text.Length) { $shown = $text.ToString() }
        $null = [JfLintTest.Native]::PostMessage($box, 0x10, [System.IntPtr]::Zero, [System.IntPtr]::Zero)
    }
    if (-not $process.HasExited)
    {
        $process.Kill()
        $process.WaitForExit()
        return [pscustomobject]@{ Shown = $shown; Exit = 'killed after 30 s' }
    }
    [pscustomobject]@{ Shown = $shown; Exit = $process.ExitCode }
}

$template = [System.IO.File]::ReadAllText((Join-Path $app 'jf-lint-config.template.csx'))
$noConfig = Read-Start -Exe 'jf-lint.exe' -Arguments @('--lang', 'de')
$noConfigScan = Read-Start -Exe 'jf-lint-cli.exe' -Arguments @('--scan', 'mismatch')
$broken = $template.Replace('UserName = null,', 'UserName = nul,')
if ($broken -ceq $template) { throw 'the template has no UserName = null to break' }
[System.IO.File]::WriteAllText((Join-Path $app 'jf-lint-config.csx'), $broken, [System.Text.UTF8Encoding]::new($false))
$typo = Read-Start -Exe 'jf-lint.exe' -Arguments @('--lang', 'en')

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
Test-Case 'without a config: a message box, in German, names both files and the folder' (
    $noConfig.Exit -eq 1 -and $noConfig.Shown -match 'Kopiere jf-lint-config\.template\.csx nach jf-lint-config\.csx' -and $noConfig.Shown.Contains($app))
Test-Case 'a typo in the config: a message box, in English, with the line' (
    $typo.Exit -eq 1 -and $typo.Shown -match 'could not start' -and $typo.Shown -match 'jf-lint-config\.csx\(\d+,\d+\): error CS0103')
Test-Case 'the command line without a config: exit code 1, no message box' ($noConfigScan.Exit -eq 1 -and $noConfigScan.Shown -eq '')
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
    foreach ($start in @(@{ Name = 'jf-lint.exe, no config'; Got = $noConfig }, @{ Name = 'jf-lint.exe, typo'; Got = $typo }, @{ Name = 'jf-lint-cli.exe --scan, no config'; Got = $noConfigScan }))
    {
        "--- $($start.Name): exit $($start.Got.Exit), message box: $(if ($start.Got.Shown) { $start.Got.Shown } else { '(none)' })"
    }
    '--- jf-lint-cli.exe --scan mismatch'; $scan.Output
    '--- jf-lint.exe --selftest'; $self.Output
    "--- host traces: $WorkDir\host-trace-$zipName-*.txt"
}
"failures: $fails"
exit $fails
