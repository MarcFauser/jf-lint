#Requires -Version 7.0
<#
.SYNOPSIS
    Prints the CHANGELOG.md section of one version, for the release notes.

.DESCRIPTION
    The section starts at "## [<version>]" and ends before the next "## [" heading. Fails when the
    version has no section, so a release can never go out with empty notes.
#>
param(
    [Parameter(Mandatory)][string]$Version,
    [string]$Changelog = (Join-Path $PSScriptRoot '..\..\CHANGELOG.md')
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$lines = [System.IO.File]::ReadAllLines((Resolve-Path -LiteralPath $Changelog).Path)
$start = -1
for ($i = 0; $i -lt $lines.Count; $i++)
{
    if ($lines[$i].StartsWith("## [$Version]", [System.StringComparison]::Ordinal)) { $start = $i; break }
}
if ($start -lt 0) { throw "CHANGELOG.md has no section for $Version" }
$end = $lines.Count
for ($i = $start + 1; $i -lt $lines.Count; $i++)
{
    if ($lines[$i].StartsWith('## [', [System.StringComparison]::Ordinal)) { $end = $i; break }
}
$body = @($lines[($start + 1)..($end - 1)])
while ($body.Count -and $body[0].Trim() -eq '') { $body = @($body | Select-Object -Skip 1) }
while ($body.Count -and $body[-1].Trim() -eq '') { $body = @($body | Select-Object -SkipLast 1) }
if (-not $body.Count) { throw "the CHANGELOG.md section for $Version is empty" }

# GitHub renders every newline in release notes as a line break, so the CHANGELOG's wrapped lines
# came out broken mid-sentence (v7.1.1). A line that continues a list item or a paragraph is joined
# onto the one before it. Left alone: fenced code, headings, tables, quotes, and a line that starts
# a list item of its own.
$joined = [System.Collections.Generic.List[string]]::new()
$inFence = $false
foreach ($line in $body)
{
    if ($line.TrimStart().StartsWith('```', [System.StringComparison]::Ordinal))
    {
        $inFence = -not $inFence
        $joined.Add($line)
        continue
    }

    $previous = if ($joined.Count) { $joined[$joined.Count - 1] } else { '' }
    $continues = -not $inFence -and $line.Trim() -ne '' -and $previous.Trim() -ne '' `
        -and $line -notmatch '^\s*([-*+]|\d+\.)\s' -and $line -notmatch '^\s*[#|>]' `
        -and $previous -notmatch '^\s*[#|>]' -and -not $previous.TrimStart().StartsWith('```', [System.StringComparison]::Ordinal)
    if ($continues)
    {
        $joined[$joined.Count - 1] = $previous.TrimEnd() + ' ' + $line.Trim()
    }
    else
    {
        $joined.Add($line)
    }
}
$joined -join "`n"
