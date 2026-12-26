# Stack review — 2026-11-08

- **Status:** Open. Only open items are listed; IDs are kept because commits cite them.
- **Scope:** implementation, approach and tool selection across Windows, WSL and native
  Ubuntu.
- **Last revised:** 2026-12-20. The decisions the review settled are now ADRs
  [0005](../adr/0005-tools-and-version-pins.md) (mise on Ubuntu),
  [0008](../adr/0008-git-https-auth-and-opt-in-signing.md) (Git auth and signing),
  [0009](../adr/0009-windows-host.md) (Windows host scope),
  [0010](../adr/0010-windows-terminal.md) (Windows Terminal) and
  [0002](../adr/0002-idempotent-scripts-and-parsed-audits.md) (the bar for new tools).
  The full history of this plan, with the original findings, is in git.

## Summary

The approach holds up: idempotent scripts, read-only audits that parse setup, a
generated shell config the audit diffs, and CI that reruns setup and checks it changes
nothing. Since the first review, Ubuntu's 13 GitHub-release installers and Node moved to
mise (−395 lines across setup, update and audit; unverified downloads from 57 to 29),
the Windows host stopped installing toolchains, WezTerm gave way to Windows Terminal,
pwsh 7 became required and signing became opt-in.

What is left is small: hardening on Windows, a few slow paths, and optional tool trims.
No structural change is planned. The Windows split (A3, with DSC), mise on Windows
(A1 phase D) and the Windows/relay signing work were dropped on 2026-12-20; the reasons
are in ADRs 0008 and 0009.

## Open

### Windows hardening

- [ ] **B8. Unchecked native exit codes.** Add one `Invoke-Native` helper that throws on
  a non-zero `$LASTEXITCODE`, and use it at: `wsl --update` (update); `starship preset`,
  `azd config set`, `code --install-extension`, the Claude installer, `git config`, the
  stale-Claude winget uninstall (setup). The
  leftover 5.1 `2>$null` / EAP workarounds (B10) can go as these sites are touched.
- [ ] **B11 + F6. Dev Drive checks.** Bootstrap skips creation when `D:\` exists and
  only mounts an existing VHDX, without checking partition, filesystem or letter. Setup's
  cache move only checks `Test-Path D:\`. Check all three after attaching, and warn in
  setup and audit when `D:` isn't ReFS (a warning: NTFS is the documented fallback).
- [ ] **W3. `core.autocrlf=true` on Windows.** Client repos without `.gitattributes` get
  CRLF in shell scripts built into containers from `D:\code`. Make `input` the default.
- [ ] **W4. Policy-managed machines.** `Install-WindowsUpdate -AcceptAll` and
  `Add-MpPreference` fail under Intune or tamper protection. Catch it, report "managed by
  policy", and say so in docs/windows.md.
- [ ] **B12. `-Triage` writes personal ignores into the shared script.** Move them to a
  gitignored `audit-windows.local.psd1`, merged over the shared list.

### Speed

- [ ] **F7.** Ubuntu: `ensure_pkg` runs one `apt-get install` per package; install the
  missing ones in one call. Windows: `Install-WingetPackage` runs one `winget list` per
  package (~38); list once up front.

### Low

- [ ] The window-pause check may fire in a normal terminal (unverified), and setup ends
  without `exit 0`, so a stale `$LASTEXITCODE` can leak into the wrapper.
- [ ] The PATH refresh is copy-pasted several times in setup; make it one helper.
- [ ] The `irm | iex` bootstrap runs from mutable `main` as admin. Pin a release tag
  (verifiable with `gh release verify`). The Nerd Font zip and `install.ps1` aren't
  hash-checked.
- [ ] `grep -q` at the end of a pipe under `pipefail` can fail on SIGPIPE (shellcheck
  0.11, SC2337): `setup-ubuntu.sh` ×5, `audit-ubuntu.sh` ×2. Compare a captured
  `$(...)` instead, and pin CI's shellcheck version.
- [ ] `C:\DevDrives` inherits `C:\`'s ACL, but the boot task mounts the VHDX as SYSTEM.
  Tighten it.
- [ ] `winget upgrade --all` can upgrade the pwsh running `update-windows.ps1`, or a
  running Rancher Desktop. Exclude both, or upgrade them last with a note.
- [ ] `Get-SetupConfig` executes the `$Config` right-hand side; use
  `HashtableAst.SafeGetValue()`.
- [ ] The font detection code (~200 lines) is heavy for what it does. Trim it when it
  next needs work.
- [ ] Step counts are kept by hand (`TOTAL_STEPS`, ~26 lines in setup, ~15 in update).
  Count the steps as they are queued instead.
- [ ] BitLocker: an Intune policy that requires encrypting fixed drives may flag the
  VHDX `D:` (unverified; check with IT).
- [ ] Verify signing inside a dev container through VS Code's agent forwarding, the
  next time someone has `GIT_SIGN_COMMITS=true` (F5).

### Tools

Each needs to clear the bar in [ADR 0002](../adr/0002-idempotent-scripts-and-parsed-audits.md)
or removes a path.

- [ ] **T2. Codex on Ubuntu** is an npm global; OpenAI's standalone installer is now the
  primary Linux channel. Move to it, or drop Codex if nobody uses it.
- [ ] **T4. pipx → uv.** apt's pipx is installed only to `pipx install uv`. Get uv from
  mise and use `uv tool` for Python CLIs.
- [ ] **T5. .NET global tools.** `dotnet-ef` belongs in each repo's tool manifest;
  `dotnet package list --outdated` (.NET 10) covers most of `dotnet-outdated`. Keep
  `linux-dev-certs` global.
- [ ] **T6. `age`,** if sops is meant for age keys and not only Key Vault.
- [ ] **T7. Trims:** 7-Zip (Windows 11 extracts 7z and rar); on Ubuntu glow, eza or yazi
  if unused, and atuin (about 100 lines, overlaps fzf's Ctrl+R) if its history search
  isn't used weekly; bat is installed but wired into nothing.
- [ ] **Native Ubuntu** sets up no HTTPS credential helper or VS Code (Docker Engine is
  installed since 2026-12-26, ADR 0011). That is out of scope and documented; GCM for
  Linux could fill the first if someone works on Azure DevOps from a native machine.
- [ ] **Small cuts found in the 2026-12-20 script review, not yet done:** one
  `ensure_local_bin_shim` helper for the five `~/.local/bin` shims; reuse
  `write_generated` in the four places that write files by hand; fd/bat/fzf from mise
  (drops the fd/bat shims and fzf's fallback); the audit loading setup's
  `Get-StaleWslTerminalProfiles` / `Get-T3CliService` from its AST instead of copies;
  `Test-WingetUpgradePending` may miss a long id that winget truncates (unverified);
  `Update-Module PSReadLine, PSFzf` instead of the off-by-default `UpdatePSModules`.

### Watch

- **WSL containers (`wslc`):** no compose yet; could replace Rancher Desktop for plain
  container use later ([ADR 0011](../adr/0011-rancher-desktop.md)).
- **`sparseVhd`:** reportedly no longer behind `--allow-unsafe` since WSL 3.0.2, and
  `autoMemoryReclaim` reportedly defaults to `dropCache` now. Verify both; if true, the
  explicit `autoMemoryReclaim` can become `$null` and sparse disks could replace manual
  compaction ([ADR 0012](../adr/0012-disk-dev-drive-and-wsl.md)).
- **oh-my-zsh startup:** measure once with `zprof`; act only if it's slow.
- **Pins:** `check-pins.sh` warns ahead of end of life. Before moving kubectl to
  `v1.38`, check `az aks get-versions` for the client clusters.

## Done

The main items done since 2026-11-08, with their commits in git history:

| Item | What |
|---|---|
| A1 | mise for Ubuntu's CLI tools (phase A), kubectl/helm/tofu/gh/eza off apt (B), Node off fnm (C). Phase D (Windows) dropped, ADR 0009 |
| A2 | Mostly resolved by A1; what's left in `update-ubuntu.sh` (apt, .NET, vendor installers) stays a short script |
| A3, W5 | Dropped: Windows stays one elevated script, run as your own account (ADR 0009) |
| A4 | Weekly CI, `update-ubuntu.sh` in CI, `check-pins.sh` |
| A5 | No toolchains on the Windows host by default (ADR 0009) |
| B1–B5, B7, B9, B10, B13 | `.gitattributes`; reboot-pass report; font audit; `run_step` carries on; kubectl on WSL; `safe.directory` dropped; no BOM in written files; 5.1 stderr moot; guarded Starship block |
| B6, F5 | Signing through an agent with `key::` on Ubuntu; off by default; Windows and the relay dropped (ADR 0008) |
| F1–F4, F9, F10 | Review fixes; `swap=8GB` and all CPUs; the bar for new tools |
| T1, T3, T8 | WezTerm → Windows Terminal; fnm → mise; corepack as a global on Node 26 |
| W1, W2 | `.wslconfig` merged key by key; Rancher VM size no longer written |
| W7 | Devcontainer and docs on Ubuntu 24.04 |
| W8 | CLAUDE.md trimmed to conventions and pointers |
| — | `wsl --install --no-launch`; dead `Ensure-FontPackageRegistered` removed |
| F8 | Moot: no host Node, so no npm-prefix `claude` on Windows |
| Review 2026-12-20 | Script round: no host Node, no Windows OpenCode, ssh-agent or yazi/glow/micro on Windows; Ubuntu one-time migrations retired; signing reduced to git config plus the session's agent; Linux `op` native-only; apt zsh-plugin fallback gone; `--expected-clis` for the audit. Bugs: Linux az skipped on WSL, reboot exit after a distro install, Rancher merge under StrictMode, Dev Drive task repair, rdctl lookup and cwd in cleanup, flag-blind audit checks, Right-arrow binding, `.wslconfig` memory rounding, `wsl.conf` options |
