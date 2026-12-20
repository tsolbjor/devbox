# 0027. Require pwsh 7 for every Windows script but the bootstrap; manage only the pwsh profile

- **Date:** 2026-12-20
- **Status:** Accepted. Narrows [0012](0012-powershell-utf8-bom.md): its BOM is no
  longer load-bearing for the scripts that require pwsh 7.

## Context

A blank PC has only Windows PowerShell 5.1, and `setup-windows.ps1` was the script
that installed pwsh 7. So setup, and with it update, audit and cleanup, had to run in
5.1. That cost every change something: no `??`, `?:` or `` `e ``; `ConvertFrom-Json`
rejecting the `//` comments Windows Terminal's file can carry; native stderr turning
into terminating errors under `Stop` (plan item B10); TLS and module workarounds; a
BOM on every file (ADR 0012), with a CI job to enforce it. Setup also wrote its
Starship, PSReadLine, tab-title and mise blocks into both profiles, and the PSReadLine
block carried guards for the PSReadLine 2.0 that 5.1 ships.

Interactive use of 5.1 has mostly gone. Windows Terminal opens Ubuntu by default
(ADR 0026), and pwsh is installed everywhere setup has run.

## Decision

- `setup-windows.ps1`, `update-windows.ps1`, `audit-windows.ps1` and
  `cleanup-windows.ps1` start with `#Requires -Version 7.4`. Started from 5.1, they
  stop with PowerShell's own "requires 7.4" message, which it reports before any
  syntax error, so PS7-only syntax is allowed in them from now on.
- `bootstrap-windows.ps1` stays 5.1-compatible and pure ASCII, because it is what a
  blank PC runs, as `irm | iex`. It gains `Ensure-PowerShell7` (winget
  `Microsoft.PowerShell`) and tells the user to continue in `pwsh`.
- Setup writes its profile blocks into the pwsh 7 profile only
  (`Get-PowerShellProfileTargets`), and the audit checks only that one. Blocks an
  earlier run left in the 5.1 profile stay; nothing removes them.
- The PSReadLine block drops its 5.1 guards: pwsh 7.4 ships PSReadLine 2.3.
- CI's 5.1 job checks that the bootstrap loads, from disk and as an `irm | iex`
  string, and that every other root `.ps1` has the `#Requires` line.
- The scripts keep their BOM (harmless, and the editing tools keep it), but nothing
  depends on it any more.

## Alternatives considered

- **Keep 5.1 support:** a lasting tax on every change for a shell nobody runs the
  scripts from by choice.
- **Setup relaunches itself under pwsh:** 5.1 parses the whole file before running
  any of it, so a relaunch stub still forces the rest of the file to be 5.1 syntax.
- **Keep writing the 5.1 profile blocks:** half the profile code in setup and audit
  for a shell that is rarely opened.

## Consequences

- Docs and the `sudo` one-liners say `pwsh`, not `powershell`.
- "Windows PowerShell" opened by hand gets a plain prompt, and on machines set up
  before this change it keeps the older blocks, frozen as they were.
- The 5.1 workarounds still in the code (B10's `2>$null` handling, the TLS line, the
  explicit BOM-less writes) can be removed as their code is touched. None of them is
  wrong under pwsh.
- `update-windows.ps1` now always runs in pwsh, so `winget upgrade --all` upgrading
  `Microsoft.PowerShell` mid-run (already an open plan item) gets more likely.
