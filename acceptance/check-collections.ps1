#Requires -Version 7.0
<#
    Eight invented pages through the collection-page parser.

    Why invented: this parser reads a page nobody here controls, and its failure mode is the
    quiet one. A pattern that finds SOME of a collection's films reports the rest as missing -
    and "missing" is exactly the answer this tab exists to give, so a broken parser produces a
    plausible tab rather than an empty one. The library cannot tell the two apart.

    The sharp vector is the second: TWO cards with a real title between them. With only one
    card a greedy and a lazy bound are indistinguishable, and greedy is the likely mistake -
    the first card would take the SECOND card's title, so every row would name the wrong film
    while the COUNT stayed right.

    No server, no network, no library: this is the pattern alone. The library numbers are
    reported at the end and asserted on nothing, because a collection the user completes must
    not turn this red.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$dll = Join-Path $root 'JfLint\bin\Debug\net11.0-windows\jf-lint.dll'

. (Join-Path $PSScriptRoot 'assert-fresh-build.ps1')
Assert-FreshBuild $dll

function Card([string]$id, [string]$title, [string]$filler = '')
{
    '<div class="card"><a data-media-type="movie" href="/movie/' + $id + '-slug">' +
    '<div class="image">' + $filler + '<img alt="' + $title + '" class="poster"></div></a></div>'
}

$vectors = @(
    @{ n = 'one card';
       h = (Card '447332' 'A Quiet Place');
       e = '447332=A Quiet Place';
       w = 'the base case'
    }

    @{ n = 'TWO cards, title between';
       h = (Card '447332' 'A Quiet Place') + (Card '520763' 'A Quiet Place 2');
       e = '447332=A Quiet Place|520763=A Quiet Place 2';
       w = 'greedy would give card 1 the SECOND title'
    }

    @{ n = 'three cards in a row';
       h = (Card '11' 'Krieg der Sterne') + (Card '1891' 'Das Imperium') + (Card '1892' 'Die Rueckkehr');
       e = '11=Krieg der Sterne|1891=Das Imperium|1892=Die Rueckkehr';
       w = 'no drift across a longer page'
    }

    @{ n = 'same film linked twice';
       h = (Card '447332' 'A Quiet Place') + (Card '447332' 'A Quiet Place');
       e = '447332=A Quiet Place';
       w = 'deduplicated, or the count is inflated'
    }

    @{ n = 'alt too far away';
       h = '<a href="/movie/999999-x">' + ('.' * 500) + '<img alt="Weit weg">';
       e = '';
       w = 'the 400-char bound holds'
    }

    @{ n = 'umlauts and punctuation in the title';
       h = (Card '658' 'James Bond 007 - Goldfinger: Grose Prufung');
       e = '658=James Bond 007 - Goldfinger: Grose Prufung';
       w = 'the title is taken whole'
    }

    @{ n = 'a page with no film cards';
       h = '<div>Diese Sammlung ist leer.</div>';
       e = '';
       w = 'no parts rather than a wrong one'
    }

    @{ n = 'a person link must not count';
       h = '<a href="/person/1234-jemand"><img alt="Jemand"></a>' + (Card '660' 'Feuerball');
       e = '660=Feuerball';
       w = 'only /movie/ is a part'
    })

$sb = {
    param($dll, $pages)
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    Add-Type -Path $dll
    $f = [JfLint.Scans.IncompleteCollectionScan].GetField(
        'PartOnPage', [System.Reflection.BindingFlags]'NonPublic,Static')
    if (-not $f) { throw 'PartOnPage not found' }
    $rx = $f.GetValue($null)
    foreach ($p in $pages)
    {
        $seen = [System.Collections.Generic.HashSet[string]]::new()
        $out = @()
        foreach ($m in $rx.Matches([string]$p))
        {
            $id = $m.Groups[1].Value
            if (-not $seen.Add($id)) { continue }
            $out += ($id + '=' + $m.Groups[3].Value)
        }
        ($out -join '|')
    }
}

$rs = [runspacefactory]::CreateRunspace()
$rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
$ps = [powershell]::Create(); $ps.Runspace = $rs
$null = $ps.AddScript($sb.ToString()).AddArgument($dll).AddArgument([string[]]($vectors.h))
$got = @($ps.Invoke())
foreach ($e in $ps.Streams.Error) { "  ERROR: $e" }
$ps.Dispose(); $rs.Close()

$bad = 0
'{0,-34} {1}' -f 'Case', 'checks'
foreach ($i in 0..($vectors.Count - 1))
{
    $ok = $got[$i] -ceq $vectors[$i].e
    if (-not $ok) { $bad++ }
    '{0,-34} {1}{2}' -f $vectors[$i].n, $vectors[$i].w, $(if ($ok) { '' } else { '   <<< WEICHT AB' })
    if (-not $ok)
    {
        '      want: {0}' -f $vectors[$i].e
        '      got : {0}' -f $got[$i]
    }
}
''
'  {0} of {1} as expected {2}' -f ($vectors.Count - $bad), $vectors.Count, $(if ($bad -eq 0) { '- OK' } else { '- !! ' + $bad + ' differing' })

# Reported, never asserted: every one of these numbers falls when the user buys a missing
# sequel or files a stray film, and a check that goes red for THAT is a bet on a defect.
$out = Join-Path $root 'tmp\collections.json'
if (Test-Path -LiteralPath $out)
{
    $rows = @((Get-Content -LiteralPath $out -Raw | ConvertFrom-Json))
    if ($rows.Count -gt 0 -and $rows[0].PSObject.Properties['Rows']) { $rows = @($rows.Rows) }
    ''
    '  library, for information only: {0} row(s)' -f $rows.Count
    $rows | Group-Object Group | Sort-Object Name | ForEach-Object { '    {0,-46} {1}' -f $_.Name, $_.Count }
}
else
{
    ''
    '  (no tmp\collections.json yet - run: jf-lint --scan collections --out tmp\collections.json)'
}
