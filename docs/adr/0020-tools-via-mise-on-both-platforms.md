# 0020. Install CLI tools and Node through mise on both platforms

- **Date:** 2026-12-20
- **Status:** Accepted. Not implemented yet; tracked as A1, A2 and T3 in the
  [2026-11-08 review plan](../plans/2026-11-08-stack-review.md).

## Context

Each tool on the Ubuntu side exists three times: an `ensure_*` in `setup-ubuntu.sh`, an
`update_*` in `update-ubuntu.sh`, and parsing in `audit-ubuntu.sh`
([ADR 0002](0002-idempotent-scripts-with-parsed-audit.md)).

- **Size:** on `149b829`, 12 tools come from GitHub release assets through
  `gh_latest_tag`, and update has 23 `update_*` functions. The scripts total about
  8,900 lines.
- **No verification:** none of the 57 `curl` downloads checks a checksum.
- **Shadowing:** a copy of a tool elsewhere on PATH hides the managed one, and setup
  then skips installing it. Rancher Desktop's `kubectl` under `/mnt/c` does this today
  (review item B5), and kubelogin did it before.
- **Node:** fnm switches per folder ([ADR 0004](0004-node-via-fnm-shared-npm-prefix.md)),
  but releases rarely: one release between 2024-11 and 2026-03.
- **mise is already in place:** it is installed and hooked on both platforms, for
  per-folder `[env]` ([ADR 0014](0014-per-folder-env-with-mise.md)).

By December 2026 mise is the common choice for polyglot tool management. Volta's README
tells its users to migrate to it. Its aqua backend checks checksums, GitHub artifact
attestations, cosign, SLSA provenance and minisign, whichever the registry recipe
declares. `mise.lock` records URLs and checksums.

## Decision

mise installs the command-line tools and Node on Ubuntu, WSL and Windows.

- **One tool list.** Setup renders a global mise config from PARAMETERS. Like the rc
  files ([ADR 0003](0003-generated-shell-config.md)), it is a pure function of the
  PARAMETERS. The audit diffs the render and asks mise what is missing or outdated
  (`mise ls --missing`, `mise outdated`); it stops parsing installer calls. `update-*`
  runs `mise upgrade` in place of the per-tool `update_*` functions.
- **Backends:**
  - `aqua:` first, `github:` where aqua has no recipe.
  - `ubi` was removed in mise v2026.11.15, so it is not used.
  - Setup requires a minimum mise version, because lockfile revision 4 (v2026.11.1)
    cannot be read by older versions.
- **Moves to mise:**
  - The 12 GitHub-release tools: kubelogin, kubectx/kubens, zoxide, atuin, glow, delta,
    k9s, sops, lazygit, yq, stern, yazi.
  - starship, kubectl, helm, OpenTofu, gh, eza.
  - Node, replacing fnm.
  - On Windows, the matching tools in `CliTools` and `CloudCLIs`.
- **Node:**
  - mise reads `.nvmrc` and `.node-version` (`idiomatic_version_file_enable_tools`), so
    repo pins keep working.
  - The shared npm prefix from ADR 0004 stays, set through `npm_config_prefix`.
  - `NODE_MAJOR_VERSION` becomes the global mise default, and is still reconciled
    explicitly ([ADR 0011](0011-reconcile-version-pins-explicitly.md)).
  - On Windows this applies only where Node is still wanted. See
    [ADR 0021](0021-windows-host-is-terminal-gui-and-azure-clis.md).
- **Stays where it is:**
  - apt base packages, plus the apt repos for Azure CLI, 1Password (with its debsig
    policy) and mise itself on Ubuntu.
  - `dotnet-install.sh` ([ADR 0005](0005-dotnet-via-dotnet-install.md)).
  - The Claude Code native installer ([ADR 0006](0006-claude-code-native-installer.md)).
  - The vendor installers for T3 Code, OpenCode, aspire and azd.
  - winget for GUI apps.
- **mise on Windows:**
  - Installed with mise's own installer (`mise.run/powershell`, checked against
    `SHASUMS256.txt`) and kept current with `mise self-update`. The winget package
    `jdx.mise` lags upstream and has self-update turned off, so setup moves an existing
    winget install over.
  - Activated through the pwsh profile (`mise activate pwsh`), not through shims. On
    Windows the shims are copies, which breaks tools that look for DLLs beside their
    exe.
- **Order of work:** Ubuntu first, on a branch, with the CI idempotency job as the gate
  (the rerun prints no `→`). Windows follows in the same plan, not a separate decision.

## Alternatives considered

- **Keep the hand-written installers and add `sha256sum` checks:** fixes verification
  only. The three copies and the shadowing remain.
- **Ubuntu only:** leaves Windows with a second install model for the same tools, and
  the audit with two ways of knowing what is expected.
- **asdf:** a plugin-script model with no built-in verification.
- **aqua on its own:** the same registry, but without mise's `[env]` (already used) and
  Node handling.
- **Nix, devbox or Flox:** don't run natively on Windows.
- **Homebrew on Linux:** Linux only, and a second prefix besides apt.

## Consequences

- Most `ensure_*` / `update_*` pairs for release tools, and their audit parsing, are
  deleted. The hand-kept `TOTAL_STEPS` counts shrink with them.
- Downloads are verified wherever the aqua registry declares how. A tool without a
  recipe is no worse off than today.
- Per-repo `mise.toml` `[tools]` can pin kubectl, tofu, helm or node for a client, next
  to the `[env]` that ADR 0014 already puts there.
- mise becomes a hard dependency. A broken mise release breaks every tool at once.
  Pinning a minimum version, and testing new versions in the scheduled CI (review item
  A4), are how that risk is held.
- [ADR 0004](0004-node-via-fnm-shared-npm-prefix.md) is marked superseded by this record
  when the Node move lands. Until then fnm stays.
- `MIGRATE_LEGACY_NODE` gains an fnm-to-mise step that asks first, in the same way as
  the nvm migration.
