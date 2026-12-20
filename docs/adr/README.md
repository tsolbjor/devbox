# Architecture decision records

Why devbox is built the way it is. Each record captures one decision: the context,
what was decided, and what it costs. See [0001](0001-record-architecture-decisions.md)
for how they work.

## Adding one

1. Copy [template.md](template.md) to `NNNN-short-title.md`, using the next free number.
2. Fill it in. Status starts as **Proposed**, and becomes **Accepted** once it is merged.
3. Add a row to the table below.
4. To reverse a decision, write a new ADR and mark the old one
   `Superseded by [NNNN](…)`. Don't rewrite history.

Work that is planned but not yet decided or built belongs in [../plans/](../plans/).

## Index

| # | Decision | Status | Date |
|---|---|---|---|
| [0001](0001-record-architecture-decisions.md) | Record architecture decisions in docs/adr | Accepted | 2026-11-08 |
| [0002](0002-idempotent-scripts-with-parsed-audit.md) | Idempotent ensure-scripts, with audits that parse setup for the expected state | Accepted | 2026-07-12 |
| [0003](0003-generated-shell-config.md) | Generate the WSL shell config into ~/.config/devbox | Accepted | 2026-09-26 |
| [0004](0004-node-via-fnm-shared-npm-prefix.md) | Node via fnm, npm globals in one shared prefix | Superseded by [0020](0020-tools-via-mise-on-both-platforms.md) on Ubuntu (the shared prefix stays) | 2026-09-26 |
| [0005](0005-dotnet-via-dotnet-install.md) | .NET SDK from dotnet-install.sh into ~/.dotnet, not apt | Accepted | 2026-11-02 |
| [0006](0006-claude-code-native-installer.md) | Claude Code from the native installer, not winget or npm | Accepted | 2026-09-24 |
| [0007](0007-starship-prompt-omz-framework-only.md) | Starship is the only prompt; oh-my-zsh as a framework only | Accepted | 2026-08-05 |
| [0008](0008-windows-gcm-for-wsl-https.md) | HTTPS Git auth in WSL through the Windows Git Credential Manager | Accepted | 2026-09-26 |
| [0009](0009-detect-wsl-vs-native.md) | Detect WSL from WSL_DISTRO_NAME or /run/WSL, never /proc/version | Accepted | 2026-10-21 |
| [0010](0010-dev-drive-vhdx.md) | A VHDX-backed Dev Drive at D:, created by the bootstrap | Accepted | 2026-07-12 |
| [0011](0011-reconcile-version-pins-explicitly.md) | Version pins are reconciled explicitly; reruns never move them | Accepted | 2026-09-24 |
| [0012](0012-powershell-utf8-bom.md) | PowerShell scripts are UTF-8 with a BOM; the bootstrap is pure ASCII | Accepted | 2026-09-26 |
| [0013](0013-rancher-desktop-container-engine.md) | Rancher Desktop (moby) is the container engine | Accepted (rationale reconstructed) | 2026-02-28 |
| [0014](0014-per-folder-env-with-mise.md) | Per-folder environment with mise on both platforms; direnv kept for repos' own .envrc | Accepted | 2026-11-11 |
| [0015](0015-cleanup-scripts-ask-per-item.md) | Cleanup scripts clear only what tools rebuild, and ask before each item | Accepted | 2026-12-02 |
| [0016](0016-t3-code-desktop-app-with-wsl-backend.md) | T3 Code is the Windows desktop app, with its own server in WSL | Accepted | 2026-12-04 |
| [0017](0017-opencode-native-binary.md) | OpenCode is installed as its native binary, not the npm package | Accepted | 2026-12-07 |
| [0018](0018-rancher-desktop-kubernetes-off-by-default.md) | Rancher Desktop starts with Kubernetes off; after that the user decides | Accepted | 2026-12-09 |
| [0019](0019-wslconfig-merged-all-cpus-swap-reclaim.md) | Merge .wslconfig key by key; give WSL every CPU, swap and memory reclaim | Accepted | 2026-12-20 |
| [0020](0020-tools-via-mise-on-both-platforms.md) | Install CLI tools and Node through mise on both platforms | Accepted (Ubuntu done; Windows pending) | 2026-12-20 |
| [0021](0021-windows-host-is-terminal-gui-and-azure-clis.md) | The Windows host is for the terminal, GUI apps and the Azure CLIs; toolchains live in WSL | Accepted | 2026-12-20 |
| [0022](0022-ssh-key-for-signing-only-through-an-agent.md) | Git authenticates over HTTPS; the SSH key signs commits, through an agent | Accepted (not yet implemented) | 2026-12-20 |
| [0023](0023-windows-terminal-default-wezterm-optional.md) | Windows Terminal is the default terminal on Windows; WezTerm is optional | Accepted (not yet implemented) | 2026-12-20 |
| [0024](0024-bar-for-adding-a-tool.md) | A tool must clear a bar before it goes into devbox | Accepted | 2026-12-20 |
| [0025](0025-kubectl-follows-its-pin-through-mise.md) | kubectl follows its pin through mise; a setup rerun moves it (supersedes the kubectl point of 0011) | Accepted | 2026-12-20 |
| [0026](0026-remove-wezterm.md) | Remove WezTerm; configure Windows Terminal by merging keys into its settings.json (supersedes the WezTerm point of 0023) | Accepted | 2026-12-20 |
| [0027](0027-pwsh-7-required.md) | Require pwsh 7 for every Windows script but the bootstrap; manage only the pwsh profile | Accepted | 2026-12-20 |
| [0028](0028-windows-terminal-profile-menu.md) | Pin Ubuntu and pwsh in Windows Terminal; delete stale WSL profiles, only hide the rest | Accepted | 2026-12-20 |
| [0029](0029-commit-signing-off-by-default.md) | Commit signing is off by default; GIT_SIGN_COMMITS=true turns it on (supersedes the signing default of 0022) | Accepted | 2026-12-20 |
