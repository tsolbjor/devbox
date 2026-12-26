# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repo is

Idempotent setup scripts for a Windows + WSL2 development environment; the Ubuntu scripts also run on native Ubuntu. There are no build steps — the scripts *are* the product. Why things are built the way they are lives in `docs/adr/` (12 records, kept current); read the matching one before changing a design.

CI (`.github/workflows/ci.yml`, also weekly, because almost everything floats on `latest`): shellcheck and PSScriptAnalyzer (`.github/PSScriptAnalyzerSettings.psd1`); under Windows PowerShell 5.1, that `bootstrap-windows.ps1` loads and every other `.ps1` refuses to run; `setup-ubuntu.sh` twice in a blank `ubuntu:24.04` and `ubuntu:26.04` container per `DEVBOX_ENV` (`native`, and `wsl` forced) — the rerun must print no `→` — then the audit, `update-ubuntu.sh` (no failed step) and the audit again (no drift); `.github/ci/check-pins.sh` (pins vs endoflife.date); `.github/ci/rc-migration-test.sh` (`fixtures/legacy.*` → `fixtures/expected.*`). Reproduce the container job with the `docker run` line in `.github/ci/ubuntu-idempotency.sh`.

## Scripts

| File | Run as | Purpose |
|------|--------|---------|
| `bootstrap-windows.ps1` | Admin, Windows PowerShell 5.1, `irm \| iex` | Blank PC: winget check, Git, Dev Drive VHDX at `D:` + boot re-attach task, Windows `sudo`, clone to `D:\code\devbox`, pwsh 7. Nothing else (ADR 0009, 0012) |
| `setup-windows.ps1` | Admin (pwsh 7) | Apps and CLIs from winget (`$Config` lists), Claude Code from its own installer (ADR 0007), T3 Code app, mise for `[env]` (ADR 0006), Nerd Font from its zip, Windows Terminal key merge (ADR 0010), Starship + profile blocks, `.wslconfig` merge (ADR 0012), Rancher Desktop (ADR 0011), Dev Drive cache move, Git config/identity, long paths, sudo, Defender exclusion. No host Node; Aspire and Functions only behind off-by-default flags (ADR 0009) |
| `setup-ubuntu.sh` | Normal user | Detects WSL vs native first (ADR 0003). apt base, CLI tools + Node via mise, .NET via `dotnet-install.sh` (ADR 0005), Claude Code/OpenCode/T3 (ADR 0007), Azure CLI, azd, aspire, 1Password, Docker Engine and qemu-guest-agent on native (ADR 0011, 0003), opt-in az service-principal cert (ADR 0006) and Azure Repos git sign-in through az (ADR 0008), T3 service on headless (ADR 0007), Git + GCM + opt-in signing (ADR 0008), `/etc/wsl.conf` merge, the generated shell config (ADR 0004), per-folder env (ADR 0006) |
| `update-windows.ps1` | Admin (pwsh 7) | Refresh only: Windows/Defender/Store updates, `wsl --update`, `winget upgrade --all` (failures retried unelevated via `Invoke-Unelevated`) |
| `update-ubuntu.sh` | Normal user | Refresh only: apt, one `mise upgrade` (tools + Node patch), aspire, OpenCode, T3 (`t3 update`, native), azd, npm globals, pipx, .NET SDKs (newest band per major, prune replaced patches), .NET tools. `--skip-*` opts out; `--pins` moves the Node default, asking first |
| `cleanup-windows.ps1` / `cleanup-ubuntu.sh` | Admin / normal user | Clear what tools rebuild, ask per item; flags for anything that loses state; `-Compact` shrinks the WSL VHDXs (ADR 0012) |
| `audit-windows.ps1` / `audit-ubuntu.sh` | Normal user | Read-only drift report against what setup would produce, with fix/adopt hints and ignore lists. Exception: `audit-windows.ps1 -Triage` rewrites `$Config.Ignore` in the audit script itself (AST-located) |

## The audit contract

The audits derive "expected" by parsing setup (ADR 0002) — keep these shapes when editing setup:

- `audit-windows.ps1` AST-extracts the `$Config` hashtable and regexes `-Id` calls out of `setup-windows.ps1`; under StrictMode it must only read keys setup still has. A flag-gated winget id is expected only while its flag is on; an install with its flag off is reported as "switched off". Managed profile blocks are compared with the here-string inside the setup function.
- `audit-ubuntu.sh` parses the `APT_PACKAGES` array and `ensure_pkg` / `ensure_dotnet_tool <package> <command>` calls (one literal line each), asks setup for the rest — `--detect-env`, `--expected-clis` (non-mise CLIs, flags and `auto` resolved; the table is `expected_clis()` in setup), `--render-rc zsh|bash`, `--render-mise`, `--render-browser`, `--render-opencode`, `--render-azrepos` — and reads flags and the three pins as "environment first, then setup's default" (`setup_param`).
- Renaming `$Config` keys, the package array or a render flag breaks the audit; change both together.
- Anything inside a render or a profile-block here-string is compared byte for byte, so every change to it is drift on every machine until setup reruns. Keep ADR numbers and other churn-prone text out of generated content.

## Version pins

Three pins in `setup-ubuntu.sh` track upstream support; `check-pins.sh` fails CI at end of life and warns 90 days ahead. How each is reconciled: ADR 0005.

| Pin | Reviewed | Upstream |
|---|---|---|
| `DOTNET_SDK_VERSION` | 2026-09-24 → `10.0` | LTS every even November, 3 years of support. 8.0 leaves support 2026-11-10 |
| `KUBECTL_VERSION` | 2026-09-24 → `v1.37` | Only the newest three minors get patches; kubectl must stay within one minor of the cluster |
| `NODE_MAJOR_VERSION` | 2026-12-20 → `26` | Even majors go LTS each October; 26 Active LTS since 2026-10-20, 24 in maintenance to 2028-04-30. Node 25+ doesn't bundle corepack. The *default* only (`conf.d/node.toml`) |

## Running the scripts

```powershell
.\setup-windows.ps1          # elevated pwsh 7, as your own account (or: sudo pwsh -File …)
```

```bash
bash setup-ubuntu.sh         # Git identity auto-detects on WSL; export GIT_NAME/GIT_EMAIL to override
```

## Coding conventions

### All scripts
- User-configurable values live at the top in a `PARAMETERS` section (`$Config` on Windows). Core logic stays untouched when users customise.
- Status output: `✓` already done, `→` taking action, `⚠` warning.
- Every `ensure_*` / `Ensure-*` checks current state, skips if correct, acts and reports if not.

### Bash
- `set -euo pipefail`; functions `snake_case` verbs (`ensure_pkg`, `ensure_dir`); `UPPER_CASE` config, `lower_case` locals.
- WSL-only steps are guarded with `on_wsl`; `auto` settings resolve through `resolve_auto` (WSL only) or `resolve_auto_native` (native only).
- `update-ubuntu.sh`: `run_step` runs each step in a subshell started outside any `if`, so `set -e`/`pipefail` hold inside it — never call a step as an `if` condition, and never pass state between steps through globals. Write `latest=$(...) || return 1`, because `set -e` ignores a failing `$(...)` inside `local x=$(...)`. GitHub lookups go through `get_github_latest_tag` (authenticates with `GITHUB_TOKEN` or `gh auth token`) and fail loudly on an empty tag. azd's version comes from `aka.ms/azure-dev/versions/cli/latest`, not GitHub `releases/latest` (Azure/azure-dev publishes extensions there too).
- apt repos: `apt_repo_present` matches existing sources by URL — a second file for the same repo with another keyring breaks every `apt update` (Signed-By conflict).
- azd's installer must run *without* sudo (it elevates its own steps).
- mise tools are named with their full aqua backend: the short `kubelogin` is int128's OIDC plugin, not Azure's.
- `grep -c` already prints `0` on no match; a trailing `|| echo 0` yields `"0\n0"` and breaks every `[[ -eq ]]`. `grep -q` at the end of a pipe under `pipefail` can fail on SIGPIPE; compare a captured `$(...)` instead.

### PowerShell
- `Set-StrictMode -Version Latest`, `$ErrorActionPreference = "Stop"`; functions `PascalCase` verb-noun (`Ensure-WSL`, `Install-WingetPackage`).
- Every `.ps1` but the bootstrap starts with `#Requires -Version 7.4` (PS7 syntax is fine there) and keeps its UTF-8 BOM. `bootstrap-windows.ps1` stays 5.1-compatible and pure ASCII (status glyphs from code points) — ADR 0009.
- `$ErrorActionPreference = "Stop"` never sees a native exit code: check `$LASTEXITCODE` yourself (as `Install-WingetPackage` does; failed installs are collected and fail the run at the end).
- `$null` in `$Config` means "resolve at runtime" or "leave alone" (e.g. `.wslconfig` memory auto-detects; a `$null` Windows Terminal key isn't touched).
- External settings files are merged, never replaced: Rancher Desktop's `settings.json` (via `rdctl set` while it runs), `.wslconfig` (`Set-IniValue`), Windows Terminal's `settings.json`.
- Order matters in setup: `CliTools` install before the Git block (delta is wired in as the pager); the `mise` profile block sits *below* the Starship block (mise wraps `prompt`).
- `setup-windows.ps1` and `update-windows.ps1` keep a window they own open (`Test-ConsoleClosesOnExit`) and pass the exit code through; `DEVBOX_NO_PAUSE=1` turns it off.

### Managed config
- **pwsh profile blocks** are delimited `# --- devbox: <marker>` … `# --- end devbox block ---` and rewritten **in place** by `Set-ManagedProfileBlock`; never check marker presence only, or existing machines strand on the old block.
- **The WSL shell config is a generated file** (ADR 0004): `ensure_devbox_shell_config` writes `~/.config/devbox/{zshrc,bashrc}` whole; the rc files carry one `devbox: loader` block. The render is a pure function of PARAMETERS — no probing; every section guards itself at shell start. To change what a shell gets, edit `render_devbox_*`; never add another `>> ~/.zshrc`. Load order inside it: `ZSH_AUTOSUGGEST_*` → oh-my-zsh → history (after omz, whose `lib/history.zsh` sets `HISTSIZE`) → fzf-tab styles → fzf → suggestion keys → atuin (after fzf, so its `^R` wins; `--disable-up-arrow --disable-ai`) → eza/cwd → zoxide (after compinit) → starship → mise (after starship, which must record `$?` first) → direnv → apt zsh-syntax-highlighting fallback.
- **Migration is exact-match only** (`migrate_rc_to_devbox_config`). When older setups' output is newly recognised, add it to the fixtures and to `legacy_rc_re` in `audit-ubuntu.sh`. Trap: awk turns the `\$` of a `-v` value into a bare `$`, so keep regexes inside the awk program, never in `-v`.

## Documentation

User docs live in `docs/` (`windows.md`, `ubuntu.md`, `maintenance.md`, `cheatsheet.md`, `CONTRIBUTING.md`); `README.md` stays a short quick start. When what a script installs or configures changes, update the matching `docs/` page.

- **`docs/adr/`** — one record per design area, describing the current decision; edit in place when it changes (history is in git), add a new number for a new area, index in `docs/adr/README.md`. A change that goes against a record updates it in the same PR. Before reversing something that looks deliberate, read its record.
- **`docs/plans/`** — planned work not yet done (`YYYY-MM-DD-title.md`, indexed in `docs/plans/README.md`). Check items off with the commit. The open plan is `docs/plans/2026-11-08-stack-review.md`; look there before starting review work.

## DevContainer

`.devcontainer/` defines an Ubuntu 24.04 container for working on this repo in VS Code. Git identity comes from `containerEnv` in `devcontainer.json`.
