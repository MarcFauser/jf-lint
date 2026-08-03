# Acceptance harness for the C# port

These scripts run the PowerShell check and its C# port **against the same server, minutes
apart**, then compare every field of every row. That comparison is the only thing that says
a check is ported. Reading the C# and deciding it looks equivalent is what produced most of
the defects this rewrite exists to remove — three of them were found here, and one had been
live since the day the plugin was installed.

They are not unit tests and there is nothing to mock. They need a reachable Jellyfin, a
filled-in `jf-lint-config.ps1`, and a built `csharp\jf-lint.exe`.

## Running them

```powershell
pwsh -File acceptance\check-csharp-log.ps1
pwsh -File acceptance\check-csharp-batch.ps1              # all six of its checks
pwsh -File acceptance\check-csharp-batch.ps1 mismatch     # or just one
```

| script | check |
|---|---|
| `check-csharp-log.ps1` | server log |
| `check-csharp-duplicates.ps1` | duplicate movies and episodes |
| `check-csharp-stale.ps1` | gone from disk, **including the removal victims and their order** |
| `check-csharp-layout.ps1` | layout, across its three tabs |
| `check-csharp-missing.ps1` | missing episodes |
| `check-csharp-batch.ps1` | no season, orphaned extras, mismatch, no provider id, subtitles, unassigned |

Each writes its rows to `..\tmp\csharp-<check>.json` and prints the comparison. The JSON is
scratch — `tmp\` is gitignored, this directory is not.

## What "passed" means, and what it does not

The line to look for is **`every field of every row identical`**. Anything else is a
finding, including a differing row *count*.

Three checks answer zero rows on this library — no season, orphaned extras, unassigned.
**That is not a pass.** `0 == 0` proves a scan started and stopped, not that it builds the
right row; their row building is unexercised until the library grows a case.

Two honest caveats:

* The **server keeps logging between the two runs**, so a difference in the newest log rows
  can be a race rather than a defect. The script prints which rows differ, so that is
  distinguishable — run it again if a single newest-timestamp row moves.
* Comparisons use `-cne`, which is case-sensitive. `-ne` on strings is not, and would hide
  exactly the kind of difference this is looking for.

## Why they pull the scriptblock out of `jf-lint.ps1`

Every script extracts the PowerShell scan from the shipping source by name rather than
holding a copy, so the test can never run against something that drifted from what the
user actually runs.

**That is also what ends them.** When the C# replaces the PowerShell tool, the PowerShell
half of each comparison goes away with it. Until then they are the acceptance test for
every change to a check, which is why they live here instead of in the gitignored `tmp\`.

The three older scripts still in `tmp\` — `check-xaml.ps1`, `check-scans.ps1`,
`check-lang.ps1` — are **not** part of this: all three read `jf-lint.ps1` (its XAML
here-string, its scriptblocks, its `{{Key}}` placeholders) and test the PowerShell tool.
The C# has compiled XAML and no placeholders at all.
