#Requires -Version 7.0
<#
    Does "Duplicate episodes" leave out the versions the user keeps on purpose - the numbers
    whose files differ in his -var- mark (-var-A-CGI-Neu / -var-B-Sendefassung) - and ONLY those?

    Two parts:
      1. the rule itself, on invented files through reflection on the shipped build:
         var-A + var-B is on purpose; var-A + an unmarked file is not (the unmarked one is a
         copy); var-A twice is not (two copies of one version); a single var file is not
      2. the scan against the real server, from the command line: no row left whose file
         carries a -var- mark, while Buck Rogers (alternate cut, deliberately NOT covered yet)
         and Knight Rider (REMUX against x264, real copies) are still there
    On 3.1.7 part 2 was red: 50 -var- rows in the tab. Part 1 cannot run on 3.1.7 at all -
    the method did not exist.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$exe = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.exe'
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

# ---- part 1: the rule on invented files, in its own runspace so the build is loaded fresh
$sb = {
    param($dll)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    $asm = [System.Reflection.Assembly]::LoadFrom($dll)
    $scan = $asm.GetType('JfLint.Scans.DuplicatesScan', $true)
    $ep = $scan.GetNestedType('DupEpisode', [System.Reflection.BindingFlags]::NonPublic)
    $rule = $scan.GetMethod('IsVersionsOnPurpose', [System.Reflection.BindingFlags]'NonPublic, Static')
    if (-not $rule) { return 'the rule does not exist in this build' }
    $listType = [System.Collections.Generic.List``1].MakeGenericType($ep)
    function Case([string[]]$names)
    {
        $list = [System.Activator]::CreateInstance($listType)
        foreach ($n in $names)
        {
            $e = [System.Activator]::CreateInstance($ep, $true)
            $ep.GetProperty('Path').SetValue($e, '/lib/Show/' + $n)
            $list.Add($e)
        }
        $rule.Invoke($null, @(, $list))
    }
    [ordered]@{
        'var-A + var-B'            = Case @('show.s01e01-1080p-var-A-CGI-Neu.mkv', 'show.s01e01-1080p-var-B-Sendefassung.mkv')
        'var-A + unmarked'         = Case @('show.s01e01-1080p-var-A-CGI-Neu.mkv', 'show.s01e01-1080p.mkv')
        'var-A + var-A'            = Case @('show.s01e01-1080p-var-A-CGI-Neu.mkv', 'show.s01e01-720p-var-A-CGI-Neu.mkv')
        'var-A alone'              = Case @('show.s01e01-1080p-var-A-CGI-Neu.mkv')
        'var-a + VAR-B (case)'     = Case @('show.s01e01-var-a-x.mkv', 'show.s01e01-VAR-B-y.mkv')
        'word "various" is no mark' = Case @('show.s01e01-various-A.mkv', 'show.s01e01-various-B.mkv')
    }
}
$rs = [runspacefactory]::CreateRunspace(); $rs.Open()
$ps = [powershell]::Create(); $ps.Runspace = $rs
$null = $ps.AddScript($sb.ToString()).AddArgument($dll)
$r1 = @($ps.Invoke())[0]
foreach ($err in $ps.Streams.Error) { "  ERROR: $err" }
$ps.Dispose(); $rs.Close()

$expected = [ordered]@{ 'var-A + var-B' = $true; 'var-A + unmarked' = $false; 'var-A + var-A' = $false; 'var-A alone' = $false; 'var-a + VAR-B (case)' = $true; 'word "various" is no mark' = $false }
'  --- part 1, the rule on invented files'
if ($r1 -is [string]) { '  !! ' + $r1 }
else
{
    foreach ($k in $expected.Keys) { '  {0,-28} {1,-5} expected {2,-5} {3}' -f $k, $r1[$k], $expected[$k], $(if ($r1[$k] -eq $expected[$k]) { 'OK' } else { '!! NO' }) }
}

# ---- part 2: the real server
$out = Join-Path $root 'tmp\probe-dup-var.rows.json'
if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out }
$null = & $exe --scan duplicates --lang en --out $out | Out-String
$rows = @([System.IO.File]::ReadAllText($out) | ConvertFrom-Json | Where-Object { $_.TabKey -eq 'DupEpisode' -and -not $_.IsPlaceholder })
$var = @($rows | Where-Object { ($_.JellyfinFolder -split '/')[-1] -match '(?i)-var-[a-z0-9]+([-.]|$)' })
$buck = @($rows | Where-Object { $_.Series -eq 'Buck Rogers' })
$knight = @($rows | Where-Object { $_.Series -eq 'Knight Rider' })
'  --- part 2, the real server'
'  episode rows now: {0} (450 on 3.1.7, 50 of them -var-)' -f $rows.Count
'  no -var- row left                 : {0}' -f $(if ($var.Count -eq 0) { 'OK' } else { '!! NO - ' + $var.Count })
'  Buck Rogers still there (8 rows)  : {0}' -f $(if ($buck.Count -eq 8) { 'OK' } else { '!! NO - ' + $buck.Count })
'  Knight Rider still there (6 rows) : {0}' -f $(if ($knight.Count -eq 6) { 'OK' } else { '!! NO - ' + $knight.Count })
