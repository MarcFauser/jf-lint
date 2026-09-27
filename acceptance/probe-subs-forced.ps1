#Requires -Version 7.0
<#
    Does "Subtitles" read the language of a name like `...de.forced.idx` the way Jellyfin does -
    skipping the flags "forced", "foreign", "default" (contained) and "cc", "hi", "sdh" (equal)
    before it takes the language?

    Two parts:
      1. the rule itself, on invented names through reflection on the shipped build
      2. the scan against the real disk, from the command line: no row left whose name ends in
         `.<language>.forced` with a header naming that language, while the rows Jellyfin
         really reads without a language (`...x264-excited-forced.idx`, `...1080p.subs.idx`)
         are still there
    On 3.2.0 part 2 was red: 766 of 783 rows ended in `.de.forced` or `.en.forced`, all of them
    "the file name has no language". Part 1 cannot run on 3.2.0 at all - the method did not exist.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$exe = Join-Path $root 'JfLint\bin\Debug\net10.0-windows\jf-lint.exe'
$dll = Join-Path $root 'JfLint\bin\Debug\net10.0-windows\jf-lint.dll'
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

# ---- part 1: the rule on invented names, in its own runspace so the build is loaded fresh
$sb = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    $asm = [System.Reflection.Assembly]::LoadFrom($dll)
    $scan = $asm.GetType('JfLint.Scans.SubtitleScan', $true)
    $flags = [System.Reflection.BindingFlags]'NonPublic, Static'
    $rule = $scan.GetMethod('NameLanguagePart', $flags)
    if (-not $rule) { return 'the rule does not exist in this build' }
    $map = $scan.GetMethod('LanguageMap', $flags).Invoke($null, @())
    $cases = [ordered]@{
        'show.s01e01.german.1080p-grp.de.forced' = 'de'
        'show.s01e01-grp.forced.de'              = 'de'
        'show.s01e01-grp.de'                     = 'de'
        'show.s01e01-grp.de.default.forced'      = 'de'
        'show.s01e01-grp.de.foreign'             = 'de'
        'show.s01e01-grp.de.FORCED'              = 'de'
        'show.s01e01-grp.de.sdh'                 = 'de'
        'show.s01e01-grp.en.cc'                  = 'en'
        'show.s01e01-grp.en.hi'                  = 'en'
        'show.s01e01-grp.hi'                     = 'hi'
        'show.s01e01-grp.forced'                 = 's01e01-grp'
        'show.s01e01-grp.en.forced.de'           = 'de'
        'untertitel_german_forced'               = ''
    }
    $out = [ordered]@{}
    foreach ($k in $cases.Keys)
    {
        $got = $rule.Invoke($null, @($k, $map))
        $out[$k] = @{ Got = $(if ($null -eq $got) { '' } else { [string]$got }); Want = $cases[$k] }
    }
    $out
}
$rs = [runspacefactory]::CreateRunspace(); $rs.Open()
$ps = [powershell]::Create(); $ps.Runspace = $rs
$null = $ps.AddScript($sb.ToString()).AddArgument($dll)
$r1 = @($ps.Invoke())[0]
foreach ($err in $ps.Streams.Error) { "  ERROR: $err" }
$ps.Dispose(); $rs.Close()

'  --- part 1, the rule on invented names'
if ($r1 -is [string]) { '  !! ' + $r1 }
else
{
    foreach ($k in $r1.Keys)
    {
        $c = $r1[$k]
        '  {0,-42} {1,-16} expected {2,-16} {3}' -f $k, ('"' + $c.Got + '"'), ('"' + $c.Want + '"'), $(if ($c.Got -ceq $c.Want) { 'OK' } else { '!! NO' })
    }
}

# ---- part 2: the real disk
$out = Join-Path $root 'tmp\probe-subs-forced.rows.json'
if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out }
$null = & $exe --scan subtitles --lang en --out $out | Out-String
$rows = @([System.IO.File]::ReadAllText($out) | ConvertFrom-Json | Where-Object { $_.Group -like '*different languages*' -and -not $_.IsPlaceholder })
function Name($row) { [System.IO.Path]::GetFileNameWithoutExtension(($row.JellyfinFolder -split '[\\/]')[-1]) }
$flagged = @($rows | Where-Object { (Name $_) -match '\.(de|en)\.forced$' -and $_.Finding -like '*has no language*' })
$excited = @($rows | Where-Object { (Name $_) -match 'x264-excited-forced$' })
$subs = @($rows | Where-Object { (Name $_) -match '\.1080p\.subs$' })
'  --- part 2, the real disk'
'  language rows now: {0} (783 on 3.2.0, 766 of them .de.forced / .en.forced)' -f $rows.Count
'  no ".xx.forced" called languageless : {0}' -f $(if ($flagged.Count -eq 0) { 'OK' } else { '!! NO - ' + $flagged.Count })
'  "-excited-forced" still there (2)   : {0}' -f $(if ($excited.Count -eq 2) { 'OK' } else { '!! NO - ' + $excited.Count })
'  ".1080p.subs" still there (1)       : {0}' -f $(if ($subs.Count -eq 1) { 'OK' } else { '!! NO - ' + $subs.Count })
$rows | Group-Object Finding | Sort-Object Count -Descending | ForEach-Object { '    {0,4}  {1}' -f $_.Count, $_.Name }
