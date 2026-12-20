# 0007. Claude Code, OpenCode and T3 Code come from their vendors' own channels

- **Date:** 2026-12-20
- **Status:** Accepted
- **Former records:** 0006, 0016, 0017

## Context

These three don't fit winget, apt or npm well:

- **Claude Code**'s native build updates itself in the background. The winget package
  cannot replace a running `claude.exe`, and the npm global ties `claude` to whichever
  Node is active. Two installs on one PATH means whichever directory comes first wins.
- **OpenCode** has no winget package, and its npm package is a wrapper whose
  postinstall picks the platform binary; npm doesn't run install scripts that
  `allow-scripts` doesn't allow, so `npm install -g` leaves no working `opencode`. Its
  installer script is bash, and doesn't verify what it downloads.
- **T3 Code** ships a desktop app and a CLI server (`t3 up`) that share `~/.t3`. A
  Windows CLI service beside the app made the app refuse to start ("This T3 home is
  unavailable"). The code lives in WSL, and T3's own docs set up WSL from the app
  (Settings → Sharing & access), which then runs its own server in the distro.

## Decision

- **Claude Code:** Anthropic's installer (`claude.ai/install.sh` / `install.ps1`) on both
  platforms. `ensure_claude_code` / `Ensure-ClaudeCode` remove an earlier npm or winget
  copy. No update step: it updates itself. The Windows audit flags a non-native
  `claude.exe` that wins the PATH race.
- **OpenCode:** upstream's own directory, `~/.opencode/bin`, so OpenCode's updater and a
  manual install replace the same file.
  - Ubuntu: the upstream installer with `--no-modify-path`, plus a `~/.local/bin` shim.
    `update_opencode` reruns it when opencode.ai reports a newer version.
  - Windows: `Install-OpenCodeRelease` reads the same endpoint, downloads the platform
    tarball from the npm registry, checks its sha512 against `dist.integrity`, and puts
    the directory on the user PATH. `update-windows.ps1` carries a copy for
    `Update-OpenCode`.
- **T3 Code:**
  - Windows: the desktop app (winget `T3Tools.T3Code`) is the only install.
    `Remove-T3CliService` uninstalls a CLI service whose scheduled task holds `~/.t3`
    (`userdata` is kept). The audit reports one.
  - WSL: no `t3`. `INSTALL_T3_CODE=auto` installs the CLI on native Ubuntu only
    ([ADR 0003](0003-detect-wsl-vs-native.md)). `migrate_wsl_t3_cli` offers
    `t3 uninstall` for a CLI an earlier setup left (`MIGRATE_WSL_T3_CODE`). Selecting
    the distro in the app is a manual step, once per machine.
  - Native: `ensure_t3_code`; `update-ubuntu.sh` runs `t3 update` and prunes the
    replaced version.
- **Codex** stays an ordinary package: winget `OpenAI.Codex` on Windows, an npm global
  on Ubuntu.

## Alternatives considered

- **Claude Code from winget or npm:** can't self-update, or tied to the active Node.
- **OpenCode from npm, allowing its script:** a trust decision the scripts don't make.
  **From mise:** possible, but it would still need the vendor updater, so nothing is
  gained. **The bash installer through Git Bash on Windows:** a dependency, and no check.
- **T3: pair the app with a CLI server in WSL (`t3 pair`):** undocumented for WSL, needs
  a service, port and token, and would contend for the distro's `~/.t3`.

## Consequences

- These are the exceptions to [ADR 0002](0002-idempotent-scripts-and-parsed-audits.md)'s
  bar: OpenCode keeps a hand-written update step on each platform, and
  `Install-OpenCodeRelease` exists twice on Windows. If the opencode.ai endpoint or the
  `@opencode/cli-<target>` naming changes, the install fails loudly.
- T3's leftover markers (the Windows scheduled task, the WSL launcher and unit) are
  matched in setup and audit on each platform; if T3 changes them, update both.
