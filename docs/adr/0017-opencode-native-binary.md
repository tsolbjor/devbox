# 0017. OpenCode is installed as its native binary, not the npm package

- **Date:** 2026-12-07
- **Status:** Accepted

## Context

OpenCode (opencode.ai) is added as a provider-agnostic alternative to Claude Code
and Codex. It can use Anthropic, OpenAI, GitHub Copilot or local models. Its
release is one native binary per platform, published to the npm registry as
`@opencode/cli-<os>-<arch>[-baseline]`.

The channels on offer do not fit the usual ones here:

- **No winget package.** The upstream docs say Windows package managers are not
  supported.
- **The npm package `@opencode/cli` is a wrapper.** Its postinstall script picks
  the platform binary. npm runs no install script that `allow-scripts` does not
  allow, so a plain `npm install -g` leaves no working `opencode`
  (`Update-NpmGlobals` already warns about this for other packages).
- **The installer script** (`opencode.ai/v2/install`) is bash. It downloads the
  platform tarball into `~/.opencode/bin` and, unless given `--no-modify-path`,
  appends a PATH line to the rc file. It needs Git Bash on Windows, and it does
  not check what it downloaded.

## Decision

- **Ubuntu:** `ensure_opencode` runs the upstream installer with
  `--no-modify-path`, then links `~/.local/bin/opencode` to `~/.opencode/bin/opencode`,
  the same way `ensure_aspire` does. `update_opencode` in `update-ubuntu.sh`
  compares `opencode --version` with `opencode.ai/update/api/latest/cli/npm` (the
  endpoint the installer reads) and reruns the installer when they differ.
  `INSTALL_OPENCODE` / `--skip-opencode` turn it off.
- **Windows:** `Install-OpenCodeRelease` in `setup-windows.ps1` does what the
  installer does in PowerShell. It reads the same endpoint, picks
  `windows-arm64`, `windows-x64` or `windows-x64-baseline` (no AVX2), downloads
  the registry tarball, checks it against the registry's `dist.integrity`
  sha512, and extracts `opencode.exe` into `~/.opencode/bin`. `Ensure-OpenCode`
  puts that directory on the user PATH. `update-windows.ps1` carries a copy of
  the function for `Update-OpenCode`. `InstallOpenCode` / `UpdateOpenCode` turn
  it off.
- Both platforms use upstream's own install directory, so a later manual
  `curl … | bash` or OpenCode's own updater replaces the same file rather than
  adding a second copy.
- OpenCode's built-in updater is left at its default (`update: "notify"`). The
  update scripts are the path that is known to work.

## Alternatives considered

- **npm global, like Codex on Ubuntu:** breaks under `allow-scripts`, and
  allowing the script is a trust decision the scripts do not make.
- **`mise use -g opencode`:** mise is used here for per-folder `[env]` only
  ([ADR 0014](0014-per-folder-env-with-mise.md)). Making it a tool installer for
  one CLI would reopen that decision.
- **Running the bash installer from Git Bash on Windows:** adds a dependency on
  Git Bash being installed and on PATH from an elevated PowerShell, and still
  checks nothing.

## Consequences

- One more update step on each platform, outside winget and apt.
- `Install-OpenCodeRelease` exists twice (setup and update on Windows) and must
  be kept in step. It also depends on two upstream details: the
  `update/api/latest/cli/npm` endpoint and the `@opencode/cli-<target>` package
  naming. If either changes, the install fails loudly; it does not install the
  wrong thing.
- `audit-windows.ps1` checks OpenCode in its native-installs section.
  `audit-ubuntu.sh` picks up `opencode` from the `ensure_command opencode` in
  `setup-ubuntu.sh`, like every other expected CLI.
