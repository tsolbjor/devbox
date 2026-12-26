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
  platforms. `Ensure-ClaudeCode` removes an earlier winget copy, and the Windows audit
  reports one as superseded. No update step: it updates itself.
- **OpenCode, on Ubuntu only:** the upstream installer with `--no-modify-path` into
  upstream's own `~/.opencode/bin`, plus a `~/.local/bin` launcher, so OpenCode's updater and
  a manual install replace the same file. `update_opencode` reruns it when opencode.ai
  reports a newer version. Windows doesn't install it: the code lives in WSL
  ([ADR 0009](0009-windows-host.md)), and the Windows install needed a hand-written
  downloader kept in both setup and update. An existing `~\.opencode` is left alone.
- **OpenCode's free models are off** (`OPENCODE_FREE_MODELS=false`): the launcher sets
  `OPENCODE_DISABLE_FREE_MODELS=1`. OpenCode reads it in the server process, and the
  launcher is what the terminal, the auto-started service and T3 Code all run.
- **T3 Code:**
  - Windows: the desktop app (winget `T3Tools.T3Code`) is the only install.
    `Remove-T3CliService` uninstalls a CLI service whose scheduled task holds `~/.t3`
    (`userdata` is kept). The audit reports one.
  - WSL: no `t3`. `INSTALL_T3_CODE=auto` installs the CLI on native Ubuntu only
    ([ADR 0003](0003-detect-wsl-vs-native.md)). A CLI an earlier setup left there is
    removed by hand with `t3 uninstall`. Selecting the distro in the app is a manual
    step, once per machine.
  - Native, headless: `INSTALL_T3_SERVICE=auto` runs `t3 service install` (the
    `t3code.service` user unit) and turns lingering on, when systemd runs but the
    machine does not boot to `graphical.target`. Remote access (`t3 up --lan`,
    T3 Connect, Tailscale) is left to the user and printed as a next step.
  - Native: `ensure_t3_code`; `update-ubuntu.sh` runs `t3 update` and prunes the
    replaced version.
- **Codex** stays an ordinary package: winget `OpenAI.Codex` on Windows, an npm global
  on Ubuntu.

## Alternatives considered

- **Claude Code from winget or npm:** can't self-update, or tied to the active Node.
- **OpenCode from npm, allowing its script:** a trust decision the scripts don't make.
  **From mise:** possible, but it would still need the vendor updater, so nothing is
  gained. **The bash installer through Git Bash on Windows:** a dependency, and no check.
- **OpenCode's free models off by a shell export:** T3's server reads no rc file.
  **By `opencode service set env`:** only the shared service reads it, not the plain
  `opencode serve` T3 starts. **By a policy in `opencode.jsonc`:** reaches every server,
  but not free models offered by a signed-in Console account, and it means merging into
  a file that is the user's.
- **T3: pair the app with a CLI server in WSL (`t3 pair`):** undocumented for WSL, needs
  a service, port and token, and would contend for the distro's `~/.t3`.

## Consequences

- These are the exceptions to [ADR 0002](0002-idempotent-scripts-and-parsed-audits.md)'s
  bar: OpenCode keeps one hand-written update step, on Ubuntu.
- The Windows T3 CLI-service marker (its scheduled task) is matched in setup and audit;
  if T3 changes it, update both.
