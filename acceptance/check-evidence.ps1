#Requires -Version 7.0
<#
    Fourteen invented names through the release-evidence predicate.

    Why invented: the plugin runs a hand-ported copy of this pattern, and the two are only
    compared against the real library - where a token that occurs NOWHERE cannot tell a
    correct port from a missing one. Measured: `4k` appears in 134 paths and in exactly zero
    titles, so the whole-library diff would look identical whether the token was ported or
    forgotten.

    These fourteen are also what the plugin side runs. Divergence then names the token
    instead of leaving a difference somewhere in a list of 837.

    No server, no library: this is the predicate alone.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net10.0-windows\jf-lint.dll'

# Refuse to test a stale build - the checks load the dll directly, so the tool's own
# warning about newer sources never reaches them.
. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

# name, expected, what it pins down
$vectors = @(
    @{ n = 'Irgendwas.2019.German.4k';            e = $true;  w = '4k as a token' },
    @{ n = 'Irgendwas.2019.4K.REMUX';             e = $true;  w = '4K upper case' },
    @{ n = 'Irgendwas.4kids.Fassung';             e = $false; w = '4kids is NOT 4k' },
    @{ n = 'Irgendwas.2019.German.1080p';         e = $true;  w = 'resolution' },
    @{ n = 'Irgendwas.S02E05.Der.Titel';          e = $true;  w = 'SxxExx' },
    @{ n = 'Irgendwas.s01e00.Der.Titel';          e = $true;  w = 'lower case, E00' },
    @{ n = 'Irgendwas.E012.Der.Titel';            e = $true;  w = 'bare episode token' },
    @{ n = 'Irgendwas.Teil.1.Der.Titel';          e = $false; w = 'Teil is not evidence' },
    @{ n = 'DuckTales.Neues.aus.Entenhausen';     e = $false; w = 'a real file-name title with none' },
    @{ n = 'eps1.1_ones-and-zer0es.mpeg';         e = $false; w = 'hyphen INSIDE a title' },
    @{ n = 'Irgendwas.2019.German.DL.x265-FuN';   e = $true;  w = 'group tag at the end' },
    @{ n = 'Irgendwas.OVA2.Der.Keim';             e = $true;  w = 'OVA' },
    @{ n = 'Irgendwas.2019.DVD.Fassung';          e = $false; w = 'DVD alone is not DVDRip' },
    @{ n = 'Irgendwas.2019.German.WEB-DL';        e = $true;  w = 'hyphenated source' },

    # The fifteenth, from the plugin side, and it is the sharpest of them: row 11 carries
    # x265 as well, so it fires through two branches and confirms only that SOMETHING
    # matched. This one has a group tag and nothing else, in the middle rather than at the
    # end - it is the only vector that can catch an unanchored -[A-Za-z0-9]{2,}, which is
    # precisely the mistake made once when the clause was rebuilt from prose.
    @{ n = 'Irgendwas-FuN.Der.Titel';             e = $false; w = 'the ANCHOR, isolated' })

$sb = {
    param($dll, $names)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -Path $dll
    $m = [JfLint.Scans.FileTitleScan].GetMethod(
        'HasReleaseEvidence', [System.Reflection.BindingFlags]'NonPublic,Static,Public')
    if (-not $m) { throw 'HasReleaseEvidence not found' }
    foreach ($n in $names) { [bool]$m.Invoke($null, @([string]$n)) }
}

$rs = [runspacefactory]::CreateRunspace()
$rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
$ps = [powershell]::Create(); $ps.Runspace = $rs
$null = $ps.AddScript($sb.ToString()).AddArgument($dll).AddArgument([string[]]($vectors.n))
$got = @($ps.Invoke())
foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
$ps.Dispose(); $rs.Close()

$bad = 0
'{0,-42} {1,-6} {2,-6} {3}' -f 'Name', 'soll', 'ist', 'prueft'
foreach ($i in 0..($vectors.Count - 1)) {
    $ok = $got[$i] -eq $vectors[$i].e
    if (-not $ok) { $bad++ }
    '{0,-42} {1,-6} {2,-6} {3} {4}' -f $vectors[$i].n, $vectors[$i].e, $got[$i], $vectors[$i].w, $(if ($ok) { '' } else { '   <<< WEICHT AB' })
}
''
'  {0} von {1} wie erwartet {2}' -f ($vectors.Count - $bad), $vectors.Count, $(if ($bad -eq 0) { '- OK' } else { '- !! ' + $bad + ' abweichend' })
'  Die Gegenseite laeuft dieselben Vektoren. Weicht eine Zeile ab, ist der Token benannt.'
