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

function Assert-FreshBuild([string]$Dll) {
    if (-not (Test-Path -LiteralPath $Dll)) {
        throw "no build to test: $Dll - run build.cmd"
    }

    # Walk up until the project file turns up, rather than counting directory levels. The
    # first version counted, landed one level off at JfLint\JfLint, found nothing, and took
    # the "deployed copy" exit - so it passed a check whose sources had just been touched.
    # A guard that cannot fail is not a guard, and the only reason this was caught is that
    # the control tried to make it fail.
    $sourceDir = $null
    # GetDirectoryName rather than Split-Path: "Split-Path -LiteralPath x -Parent"
    # is an invalid parameter-set combination, and the error names neither of the two.
    $walk = [System.IO.Path]::GetDirectoryName($Dll)
    for ($i = 0; $i -lt 6 -and $walk; $i++) {
        if (@(Get-ChildItem -LiteralPath $walk -Filter '*.csproj' -File -ErrorAction SilentlyContinue).Count -gt 0) {
            $sourceDir = $walk
            break
        }

        $walk = [System.IO.Path]::GetDirectoryName($walk)
    }

    if (-not $sourceDir) {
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

    if ($newest -and $newest.LastWriteTimeUtc -gt $built) {
        throw ("the build is older than the sources - {0} changed {1:HH:mm:ss}, the dll is from {2:HH:mm:ss}. Run build.cmd, or this check would pass on code nobody runs." -f
            $newest.Name, $newest.LastWriteTime, (Get-Item -LiteralPath $Dll).LastWriteTime)
    }
}
