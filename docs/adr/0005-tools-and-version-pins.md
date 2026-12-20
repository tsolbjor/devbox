# 0005. Ubuntu's tools come from mise, .NET from dotnet-install.sh; pins move only on purpose

- **Date:** 2026-12-20
- **Status:** Accepted
- **Former records:** 0004, 0005, 0011, 0020, 0025

## Context

- **Hand-written installers.** Ubuntu used to install 13 CLIs from GitHub release
  assets, each with an `ensure_*`, an `update_*` and audit parsing ([ADR 0002](0002-idempotent-scripts-and-parsed-audits.md)).
  None of the 57 `curl` downloads checked a checksum, and a copy elsewhere on PATH
  (Rancher Desktop's `kubectl` under `/mnt/c`) hid the managed one so setup skipped it.
- **Node.** Client repos pin their own Node (`.nvmrc`, `.node-version`). apt and
  NodeSource give one system version, nvm slows shell start, and fnm releases rarely.
  Every Node manager gives each version its own npm prefix, so global CLIs vanish on a
  patch bump.
- **.NET.** Ubuntu's `dotnet-sdk-*` packages only ship the 1xx feature band, so a repo
  whose `global.json` asks for 10.0.4xx cannot build: SDK roll-forward only moves up.
- **Pins.** `DOTNET_SDK_VERSION`, `KUBECTL_VERSION` and `NODE_MAJOR_VERSION` track
  upstream support windows. Moving one changes what every shell or cluster call gets,
  so it shouldn't happen as a side effect, and an `ensure_*` that short-circuits on
  "command present" hides a stale pin forever.

## Decision

- **mise installs the CLI tools and Node** on Ubuntu (WSL and native).
  - `MISE_TOOL_SPECS`, filtered by the `INSTALL_*` flags, is rendered into
    `~/.config/mise/conf.d/devbox.toml`, a pure function of PARAMETERS
    (`--render-mise`), which the audit diffs. The user's own tools go in
    `~/.config/mise/config.toml`.
  - Backends are `aqua:` first, `github:` where aqua has no recipe, always named in
    full: mise's short `kubelogin` is int128's OIDC plugin, not Azure's. aqua checks
    checksums and attestations where the registry declares them.
  - mise itself comes from its apt repo, at least `MISE_MIN_VERSION` (lockfile
    revision 4 needs v2026.11.1). The generated rc puts mise's shims first on PATH.
  - `update-ubuntu.sh` runs one `mise upgrade`.
- **Node:** mise reads `.nvmrc` / `.node-version` (`idiomatic_version_file_enable_tools`).
  npm globals go to one prefix shared by every Node version, `NPM_GLOBAL_PREFIX`
  (`~/.local`). `ensure_node` installs `ncu`, `corepack` (Node 25+ no longer bundles
  it) and Codex there.
- **.NET:** `ensure_dotnet` runs Microsoft's `dotnet-install.sh --channel
  $DOTNET_SDK_VERSION` into `~/.dotnet`. The rc sets `DOTNET_ROOT` and puts it ahead of
  `/usr/bin/dotnet`.
  Global tools are shimmed into `~/.local/bin`. `update_dotnet` moves each installed
  major to its newest band and patch.
- **Pins:**
  - **.NET:** a channel (`10.0`). SDKs install side by side, so `ensure_dotnet` keys on
    the pinned SDK: a rerun adds it and removes nothing.
  - **Node:** the default lives in `~/.config/mise/conf.d/node.toml`, written only when
    missing. A rerun leaves it and warns; `update-ubuntu.sh --pins` moves it, after
    asking. `mise upgrade` keeps it on its major's newest patch.
  - **kubectl:** a mise version prefix (`v1.37` → `"1.37"`). `mise upgrade` stays on that
    minor; a new pin installs beside the old minor on the next setup run (printed as
    `→`). A client folder's `mise.toml` can pin its own.
  - The audit compares all three; `.github/ci/check-pins.sh` fails CI when one leaves
    support on endoflife.date and warns 90 days ahead.
- **Stays outside mise:** apt base packages; the apt repos for Azure CLI, 1Password and
  mise; `dotnet-install.sh`; the vendor installers in [ADR 0007](0007-agent-tools-from-vendor-installers.md),
  aspire and azd. Windows doesn't use mise for tools ([ADR 0009](0009-windows-host.md)).

## Alternatives considered

- **Keep the release installers and add `sha256sum`:** fixes verification only; the
  three copies and the shadowing remain.
- **asdf:** plugin scripts, no built-in verification. **aqua alone:** no `[env]` and no
  Node handling. **Nix, devbox, Flox:** not native on Windows. **Homebrew:** a second
  prefix besides apt.
- **fnm for Node:** worked, but releases rarely and was a second version manager.
- **.NET from apt:** stuck on the 1xx band.
- **kubectl from Kubernetes' apt repo:** one minor per source, so a pin replaced the old
  minor, which is why it once needed `--pins`.

## Consequences

- The migrations off apt `nodejs`/NodeSource/nvm, fnm, apt .NET and the older release
  and apt copies of the mise tools ran until 2026-12 and are now retired
  ([ADR 0002](0002-idempotent-scripts-and-parsed-audits.md)). A machine still on one of
  those needs it removed by hand; the audit's checks for several `node` or `dotnet`
  binaries on PATH and for shadowed mise tools still catch the symptom.
- mise is a hard dependency: a broken release breaks every tool at once. The minimum
  version and the weekly CI run hold that risk.
- Bumping `KUBECTL_VERSION` reaches every machine on its next setup run. Node's default
  still needs `--pins`.
- `update-ubuntu.sh` callers write `latest=$(...) || return 1`, because `set -e`
  ignores a failing `$(...)` inside `local x=$(...)`.
