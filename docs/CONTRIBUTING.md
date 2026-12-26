# Contributing

## Dev environment

A `.devcontainer/` is included for working on the scripts themselves. Open the repo in VS Code and select **Reopen in Container** — it provides Ubuntu 24.04 with git, build tools, ripgrep, fd, jq, and the GitHub CLI pre-installed.

Before building the container, set your identity in `.devcontainer/devcontainer.json`:

```json
"containerEnv": {
  "GIT_NAME": "Your Name",
  "GIT_EMAIL": "your@email.com"
}
```

## Design principles

**Idempotency is non-negotiable.** Every operation must be safe to run multiple times on the same machine. Use the `ensure_*` / `Ensure-*` pattern: check current state first, skip if already correct, act and report if not.

**Parameters at the top, implementation below.** All user-configurable values live in a clearly marked `PARAMETERS` section. Users should never need to touch the implementation to do common customisation.

**Fail loudly, skip gracefully.** Hard prerequisites (missing winget, unset `GIT_NAME`) should throw/exit immediately with a clear message. Optional steps that can't run yet (Rancher Desktop not launched, git not in PATH) should warn and continue.

**A new tool clears the bar first.** Someone uses it weekly. It updates itself, or apt, winget or mise covers its updates. It needs no special audit code. It is off by default if only some people use it. See [ADR 0002](adr/0002-idempotent-scripts-and-parsed-audits.md).

## Conventions

### Bash (`setup-ubuntu.sh`)

- Strict mode: `set -euo pipefail`
- Function names: `snake_case` verbs — `ensure_pkg`, `ensure_dotnet`, `ensure_wsl_conf`
- Variables: `UPPER_CASE` for env/config, `lower_case` for locals inside functions
- Output symbols: `✓` already satisfied · `→` taking action · `⚠` warning

```bash
ensure_thing() {
  if <check>; then
    echo "✓ thing already done"
    return
  fi
  echo "→ Doing thing"
  <action>
  echo "✓ thing done"
}
```

### PowerShell (`setup-windows.ps1`)

- Strict mode: `Set-StrictMode -Version Latest` + `$ErrorActionPreference = "Stop"`
- Function names: `PascalCase` verb-noun — `Ensure-WSL`, `Install-WingetPackage`, `Get-SystemResources`
- Config: top-level `$Config` hashtable; `$null` values are resolved at runtime (e.g. WSL memory auto-detects to 75% of system RAM)
- Output: `Write-Host` with `-ForegroundColor Green` (✓), `Cyan` (→), `Write-Warning` (⚠)
- Target pwsh 7.4+: every script but `bootstrap-windows.ps1` starts with `#Requires -Version 7.4`, so PS7 syntax (`??`, `?:`, `` `e ``) is fine there. `bootstrap-windows.ps1` alone stays Windows PowerShell 5.1–compatible and pure ASCII ([ADR 0009](adr/0009-windows-host.md))

```powershell
function Ensure-Thing {
  param([Parameter(Mandatory=$true)][string]$Name)
  if (<check>) {
    Write-Host "✓ Already done: $Name" -ForegroundColor Green
    return
  }
  Write-Host "→ Doing: $Name" -ForegroundColor Cyan
  <action>
  Write-Host "✓ Done: $Name" -ForegroundColor Green
}
```

## Testing

CI runs on every push and pull request, and weekly on a schedule, because upstream releases break things without any commit here: shellcheck and PSScriptAnalyzer, a check under Windows PowerShell 5.1 that the bootstrap loads and every other `.ps1` refuses to run there (`#Requires`), a check of the version pins against endoflife.date (`.github/ci/check-pins.sh`), and `setup-ubuntu.sh` twice in blank `ubuntu:24.04` and `ubuntu:26.04` containers — the second run must produce only `✓` lines — followed by `audit-ubuntu.sh`, which must find no drift, then `update-ubuntu.sh`, which must finish without a failed step, and the audit again. Run the Ubuntu job locally with:

```bash
docker run --rm -v "$PWD:/src:ro" ubuntu:24.04 bash /src/.github/ci/ubuntu-idempotency.sh
```

The Windows script has no end-to-end CI (winget, WSL and Rancher Desktop don't run on a hosted runner). Run it on a clean machine, then again — the second run should produce only `✓` lines. Keep `bootstrap-windows.ps1` pure ASCII; the other `.ps1` files keep their UTF-8 BOM ([ADR 0009](adr/0009-windows-host.md)).

For the Windows script, the Rancher Desktop function requires that app to have been launched at least once before its settings file exists.

## Submitting changes

Open a pull request against `main`. Keep changes focused — one logical change per PR. The scripts are the product; update the docs (`README.md`, `docs/windows.md`, `docs/ubuntu.md`) if what gets installed or configured changes. A design decision updates its ADR in `docs/adr/`, or adds one for a new area; work planned for later goes in `docs/plans/`.
