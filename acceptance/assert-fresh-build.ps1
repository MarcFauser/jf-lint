#Requires -Version 7.0
<#
    Refuses to let a check run against a stale assembly.

    Dot-source this and call Assert-FreshBuild with the dll the script is about to load.

    The hazard, and it is not hypothetical: the checks load jf-lint.dll directly into a
    runspace, so the tool's own "a source file is newer than this assembly" warning
    (Program.cs) never fires for them - that runs when the EXE starts, and they never start
    it. Edit a rule, forget to build, run the check: it passes, and it describes code nobody
    executes. That is the shape of green tick that is worse than a red one.

    Suggested by the plugin side, which hit the same class of thing from the other end: their
    vector section tests a local DLL while the rest of their suite tests the server, so they
    hold the file version against the server's reported version and refuse when they differ.

    This throws rather than warns. Their choice of a warning is right for a suite that goes
    on to test other things; here the assembly IS the subject, so continuing would produce a
    verdict about the wrong code.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Assert-FreshBuild([string]$Dll)
{
    if (-not (Test-Path -LiteralPath $Dll))
    {
        throw "no build to test: $Dll - run build.cmd"
    }

    Assert-HostRuntime $Dll

    # Walk up until the project file turns up, rather than counting directory levels. The
    # first version counted, landed one level off at JfLint\JfLint, found nothing, and took
    # the "deployed copy" exit - so it passed a check whose sources had just been touched.
    # A guard that cannot fail is not a guard, and the only reason this was caught is that
    # the control tried to make it fail.
    $sourceDir = $null
    # GetDirectoryName rather than Split-Path: "Split-Path -LiteralPath x -Parent"
    # is an invalid parameter-set combination, and the error names neither of the two.
    $walk = [System.IO.Path]::GetDirectoryName($Dll)
    for ($i = 0; $i -lt 6 -and $walk; $i++)
    {
        if (@(Get-ChildItem -LiteralPath $walk -Filter '*.csproj' -File -ErrorAction SilentlyContinue).Count -gt 0)
        {
            $sourceDir = $walk
            break
        }

        $walk = [System.IO.Path]::GetDirectoryName($walk)
    }

    if (-not $sourceDir)
    {
        # Say it rather than return quietly: "no sources here" and "sources are fine" must
        # not look the same from the outside.
        Write-Host '  (no project file above the dll - a deployed copy, freshness not checked)'
        return
    }

    $built = (Get-Item -LiteralPath $Dll).LastWriteTimeUtc

    # bin and obj carry copies of the sources and would compare against themselves.
    # Filtering in Where-Object rather than with -Include: that switch cannot be combined
    # with -LiteralPath at all, and the parameter-set error it throws says nothing about
    # which of the two is the problem.
    $newest = Get-ChildItem -LiteralPath $sourceDir -Recurse -File |
        Where-Object { $_.Extension -in '.cs', '.xaml' -and $_.FullName -notmatch '\\(bin|obj)\\' } |
        Sort-Object LastWriteTimeUtc -Descending |
        Select-Object -First 1

    if ($newest -and $newest.LastWriteTimeUtc -gt $built)
    {
        throw ("the build is older than the sources - {0} changed {1:HH:mm:ss}, the dll is from {2:HH:mm:ss}. Run build.cmd, or this check would pass on code nobody runs." -f
            $newest.Name, $newest.LastWriteTime, (Get-Item -LiteralPath $Dll).LastWriteTime)
    }

    # The other stale artefact, and this one fails much later and much less clearly. The
    # config is compiled once into jf-lint-config.cache.dll. Is that cache missing or older
    # than the dll or the .csx, Session.Open compiles it with Roslyn - inside a PowerShell process that
    # has already loaded a different Microsoft.CodeAnalysis. The runspace then dies with
    # "the located assembly's manifest definition does not match the assembly reference",
    # which names neither the config nor the cache and sends the reader hunting for a version
    # conflict that is not the point.
    #
    # Measured on 2026-08-23: after a rebuild the cache was 12:22 and the dll 12:36, and every
    # probe that opens a session broke. Running the exe once - it compiles in its own process,
    # where no other Roslyn is loaded - rebuilt the cache and they all passed again. So the
    # failure is not "probes cannot open a session", as it was written down before; it is
    # "not with a cache older than the build".
    Update-ConfigCache $Dll
}

<#
    The .NET major version a build needs, read from the runtimeconfig.json beside it, or 0 when
    there is none to read.

    Read from the file rather than from the assembly, because the point is to know BEFORE the
    assembly is loaded: a PowerShell on an older runtime loads jf-lint.dll without complaint and
    only fails when a type is first touched, with "Unable to find type [JfLint.Session]" - which
    names neither the runtime nor the version. Measured 2026-12-20 on pwsh 7.6.11 (.NET 10.0.16)
    against the net11.0 build: Add-Type -Path succeeded, GetType threw "Could not load file or
    assembly 'System.Runtime, Version=11.0.0.0'", and 59 of the 73 probes went red that way.
#>
function Get-TargetRuntimeMajor([string]$Dll)
{
    $config = [System.IO.Path]::ChangeExtension($Dll, '.runtimeconfig.json')
    if (-not (Test-Path -LiteralPath $config)) { return 0 }

    $json = Get-Content -LiteralPath $config -Raw | ConvertFrom-Json
    $core = @($json.runtimeOptions.frameworks | Where-Object { $_.name -eq 'Microsoft.NETCore.App' })
    if ($core.Count -eq 0) { return 0 }

    return ([version]$core[0].version).Major
}

<#
    The newest portable PowerShell unpacked under tmp\pwsh-<version>\, or $null.

    Portable because a system-wide PowerShell is not always an option: 7.7, the first release on
    .NET 11, ships only as a zip and an MSIX, and an MSIX installs per user. The zip unpacked into
    tmp\ runs the probes without installing anything.
#>
function Find-PortablePwsh([string]$RepoRoot)
{
    $tmp = Join-Path $RepoRoot 'tmp'
    if (-not (Test-Path -LiteralPath $tmp)) { return $null }

    $found = @(Get-ChildItem -LiteralPath $tmp -Directory -Filter 'pwsh-*' |
        Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'pwsh.exe') } |
        ForEach-Object {
            $parsed = $null
            if ([version]::TryParse($_.Name.Substring(5), [ref]$parsed))
            {
                [pscustomobject]@{ Version = $parsed; Exe = Join-Path $_.FullName 'pwsh.exe' }
            }
        } |
        Sort-Object Version -Descending)

    if ($found.Count -eq 0) { return $null }
    return $found[0].Exe
}

<#
    Refuses to load a build into a PowerShell whose runtime is older than the one it targets.
#>
function Assert-HostRuntime([string]$Dll)
{
    $needed = Get-TargetRuntimeMajor $Dll
    $have = [System.Environment]::Version.Major
    if ($needed -eq 0 -or $have -ge $needed) { return }

    $repoRoot = [System.IO.Path]::GetDirectoryName($PSScriptRoot)
    $portable = Find-PortablePwsh $repoRoot
    $hint = if ($portable) { "run it with $portable" }
        else { 'unpack a portable PowerShell built on .NET {0} (the win-x64 zip from github.com/PowerShell/PowerShell/releases) into tmp\pwsh-<version>\ and run it with that' -f $needed }

    throw ('this PowerShell {0} runs on .NET {1}, and {2} targets .NET {3} - it would load and then fail on the first type. {4}.' -f
        $PSVersionTable.PSVersion, [System.Environment]::Version, [System.IO.Path]::GetFileName($Dll), $needed, $hint)
}

<#
    Rebuilds the compiled config when it is older than the build or the .csx, by running the
    tool once.

    Both inputs, because ConfigLoader.CacheIsFresh compares both, and its own remark says why
    one is not enough. This function compared against the dll alone until 2026-09-23: after
    an edit to the config with no build after it, it called the cache fresh, the tool did not,
    and Session.Open compiled in this process and died with the Roslyn mismatch - the very
    message this function exists to keep away.

    This used to throw and tell the reader to run jf-lint.exe by hand. That was the wrong half
    of the job: EVERY rebuild makes the cache stale - CacheIsFresh compares against the tool as
    well as the .csx - and the acceptance suite is what one runs right after a build. So the
    instruction was "do this by hand, every time", and run-all.ps1 had quietly grown its own
    copy of the fix because a harness cannot ask a person mid-run. Two implementations of one
    remedy, and the one a single probe reached was the one that only complained.

    Why another PROCESS is the only way, measured 2026-09-02 on pwsh 7.6.5: the tool wants
    Microsoft.CodeAnalysis 5.6.0.0 and pwsh ships 5.0.0.0 in its own assembly list, which wins
    by simple name. Three ways of getting 5.6 into the default context were tried and all three
    were refused with the same 0x80131040 - Assembly.LoadFrom, AssemblyLoadContext.Default
    .LoadFromAssemblyPath on that exact file, and a Default.Resolving handler, which never even
    fired because the binder does not consider itself to have failed. It loads into a CUSTOM
    context, but jf-lint.dll lives in the default one and would not bind to it without turning
    every probe into reflection calls. The tool's own process has no such conflict.
#>
function Update-ConfigCache([string]$Dll)
{
    $sourceDir = $null
    $walk = [System.IO.Path]::GetDirectoryName($Dll)
    for ($i = 0; $i -lt 6 -and $walk; $i++)
    {
        if (@(Get-ChildItem -LiteralPath $walk -Filter '*.csproj' -File -ErrorAction SilentlyContinue).Count -gt 0)
        {
            $sourceDir = $walk
            break
        }

        $walk = [System.IO.Path]::GetDirectoryName($walk)
    }

    if (-not $sourceDir) { return }

    $built = (Get-Item -LiteralPath $Dll).LastWriteTimeUtc
    $repoRoot = [System.IO.Path]::GetDirectoryName($sourceDir)
    $cache = Join-Path $repoRoot 'jf-lint-config.cache.dll'
    $config = Join-Path $repoRoot 'jf-lint-config.csx'
    $needed = $built
    if (Test-Path -LiteralPath $config)
    {
        $configTime = (Get-Item -LiteralPath $config).LastWriteTimeUtc
        if ($configTime -gt $needed) { $needed = $configTime }
    }

    $cacheTime = if (Test-Path -LiteralPath $cache) { (Get-Item -LiteralPath $cache).LastWriteTimeUtc } else { [datetime]::MinValue }
    if ($cacheTime -ge $needed) { return }

    # The exe BESIDE this dll, not the newest one anywhere. The cache has to end up newer than
    # the assembly the caller is about to load, and warming with a Release exe while the probe
    # loads the Debug dll leaves it stale - run-all.ps1 hit exactly that on 2026-08-24.
    $exe = Join-Path ([System.IO.Path]::GetDirectoryName($Dll)) 'jf-lint.exe'
    if (-not (Test-Path -LiteralPath $exe))
    {
        throw ("the config cache is older than the build or the config and there is no jf-lint.exe beside {0} to rebuild it with - run the tool once by hand" -f $Dll)
    }

    Write-Host ('  config cache is older than the {0} - running "jf-lint.exe --scan paths" to rebuild it' -f
        $(if ($needed -gt $built) { 'config' } else { 'build' }))

    # Start-Process -Wait, not "& exe": jf-lint is a WinExe, and PowerShell does not wait for a
    # GUI-subsystem process. The call returns at once - its console output still arrives, which
    # is what makes it look finished - and the freshness check below then reads the cache before
    # it has been written.
    #
    # Redirected because of the same thing: a WinExe writes nothing where the caller can see it.
    # Without the file, a config that does not compile comes back as a bare exit code, which is
    # the message this function exists to improve on.
    $tmp = Join-Path $repoRoot 'tmp'
    if (-not (Test-Path -LiteralPath $tmp)) { $null = New-Item -ItemType Directory -Path $tmp -Force }
    $log = Join-Path $tmp 'config-cache-warmup.log'

    $run = Start-Process -FilePath $exe -ArgumentList '--scan', 'paths' `
        -PassThru -Wait -WindowStyle Hidden -RedirectStandardOutput $log
    if ($run.ExitCode -ne 0)
    {
        $said = @(Get-Content -LiteralPath $log -ErrorAction SilentlyContinue | Where-Object { $_.Trim() } | Select-Object -Last 3)
        throw ("jf-lint.exe --scan paths exited {0} while rebuilding the config cache: {1}" -f
            $run.ExitCode, ($said -join ' / '))
    }

    $cacheTime = if (Test-Path -LiteralPath $cache) { (Get-Item -LiteralPath $cache).LastWriteTimeUtc } else { [datetime]::MinValue }
    if ($cacheTime -lt $needed)
    {
        # Almost always the same cause, and the tool is silent about it BY DESIGN: a running
        # instance has the compiled config loaded as a module, Windows locks the file, and
        # ConfigLoader.Compile catches the IOException and carries on from memory - "it just
        # leaves no cache behind", says the comment there. So the warm-up exits 0 having written
        # nothing, and "run jf-lint.exe by hand" would send the reader to a run that fails the
        # same way without saying so.
        $holders = @(Get-Process -Name 'jf-lint' -ErrorAction SilentlyContinue)
        $why = if ($holders.Count -gt 0)
        {
            ' jf-lint is running (PID ' + (($holders | ForEach-Object { $_.Id }) -join ', ') +
            ') and holds the compiled config open, so nothing could be written. Close it and run this again.'
        }
        else
        {
            ' Run jf-lint.exe by hand and read what it says.'
        }

        throw ("the config cache did not rebuild - cache {0}, dll {1:HH:mm:ss}, config {2}.{3}" -f
            $(if ($cacheTime -eq [datetime]::MinValue) { 'missing' } else { $cacheTime.ToLocalTime().ToString('HH:mm:ss') }),
            (Get-Item -LiteralPath $Dll).LastWriteTime,
            $(if (Test-Path -LiteralPath $config) { (Get-Item -LiteralPath $config).LastWriteTime.ToString('HH:mm:ss') } else { 'missing' }),
            $why)
    }

    Write-Host '  cache rebuilt'
}
