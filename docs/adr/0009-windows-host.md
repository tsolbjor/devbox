# 0009. The Windows host runs the terminal, GUI apps and Azure CLIs, from one pwsh 7 script on winget

- **Date:** 2026-12-20
- **Status:** Accepted
- **Former records:** 0012, 0021, 0027, 0030

## Context

- `setup-windows.ps1` installed Node (fnm), the Aspire CLI and Functions Core Tools but
  no .NET SDK: neither a full dev environment nor just a front end to WSL. Each host
  toolchain cost a second install, update and audit path. Code lives and builds in WSL.
- A blank PC has only Windows PowerShell 5.1. While setup had to run there, every change
  paid for it: no `??`, `?:`, `` `e ``; `ConvertFrom-Json` rejecting `//` comments; native
  stderr turning into errors under `Stop`; a BOM on every file, because 5.1 reads a
  BOM-less file as Windows-1252 and the bytes of `✓` and `→` break its parser.
- mise replaced hand-written installers on Ubuntu ([ADR 0005](0005-tools-and-version-pins.md)).
  Windows had none to replace: winget installs, `winget upgrade --all` updates and the
  winget inventory audits every app and CLI.

## Decision

- **What the host has:** Windows Terminal ([ADR 0010](0010-windows-terminal.md)), pwsh
  7 and Starship; GUI apps (VS Code, Rancher Desktop, PowerToys, 1Password, the T3 Code
  app); the Azure and Kubernetes CLIs used against clients (`CloudCLIs`; kubectl and helm
  come with Rancher Desktop); Claude Code, Codex and the T3 app; and a short `CliTools`
  list (ripgrep, bat, fd, jq, yq, sops, `op`, delta, lazygit, gh), so pwsh feels like the
  WSL shell. `Editor` is VS Code (`code --wait`).
- **No host Node.** Setup installs no Node, fnm or npm globals, and update refreshes
  none. Someone who wants Node on the host installs it themselves; the audit lists the
  winget package as an extra. Aspire and Functions Core Tools stay behind their
  off-by-default flags, as one-line winget installs.
- **No SSH agent service.** Git logs in over HTTPS and Windows doesn't sign
  ([ADR 0008](0008-git-https-auth-and-opt-in-signing.md)), so setup doesn't enable
  the OpenSSH agent. It doesn't disable one either.
- **No language toolchains by default.** `InstallAspire` and
  `InstallAzureFunctionsCoreTools` are `$false`. Turning one off never uninstalls it; the
  audit lists an existing install as "switched off", with the uninstall command.
- **winget for everything,** except the vendor installers in [ADR 0007](0007-agent-tools-from-vendor-installers.md)
  and the Nerd Font zip. mise is winget's `jdx.mise`, for per-folder `[env]` only
  ([ADR 0006](0006-per-folder-env-with-mise.md)).
- **One elevated script.** `setup-windows.ps1` runs elevated as the signed-in user, by
  `sudo` (enabled by `Ensure-Sudo`) or *Run as administrator*. Per-user winget upgrades
  that refuse an elevated session are retried unelevated through `Invoke-Unelevated`.
- **pwsh 7.4 is required** by every script but the bootstrap (`#Requires -Version 7.4`,
  which 5.1 reports before any syntax error). Profile blocks go into the pwsh 7 profile
  only. `bootstrap-windows.ps1` stays 5.1-compatible and pure ASCII, because a blank PC
  runs it as `irm | iex`, where a BOM becomes a stray U+FEFF; it installs pwsh 7.
  The other scripts keep their UTF-8 BOM, though nothing depends on it.

## Alternatives considered

- **Host Node behind a flag:** about 380 lines of setup, update and audit (fnm, the
  nvm-windows and MSI migrations, npm globals) for a flag that was off by default.
- **yazi, glow and micro on the host:** yazi needed its own glue; none is used weekly on
  a host where no code lives. They stay in WSL.
- **A full dev environment on the host (add the .NET SDK):** doubles every toolchain and
  pin, for builds that run in WSL.
- **mise for the Windows CLIs:** a second install model next to winget, which still
  installs every GUI app, and Windows mise shims are copies that break tools looking for
  DLLs beside their exe.
- **Split into a DSC package list plus a per-user script:** it fixes only an elevation
  under a *separate* admin account, which `sudo` avoids. DSC resources can't express the
  custom steps, and it adds a YAML model next to PowerShell.
- **Keep 5.1 support,** or **relaunch under pwsh:** 5.1 parses the whole file first, so a
  relaunch stub still forces 5.1 syntax everywhere.

## Consequences

- Someone who builds on the host installs their own toolchain, or sets the flags.
  Aspire and Functions projects run from WSL.
- Elevating under a separate admin account writes per-user config (profiles, PATH,
  `.wslconfig`, git config) into that account. Run the scripts from your own account.
- Windows tools follow winget's versions; no per-folder tool pins on the host.
- `winget upgrade --all` in `update-windows.ps1` can upgrade the pwsh it runs in.
- `.github/ci/Test-WindowsPowerShellLoad.ps1` checks under 5.1 that the bootstrap loads
  and every other script has the `#Requires` line.
