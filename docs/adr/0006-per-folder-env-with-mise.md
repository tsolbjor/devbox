# 0006. Per-folder environment with mise on both platforms; direnv kept for repos' own .envrc

- **Date:** 2026-12-20
- **Status:** Accepted
- **Former records:** 0014

## Context

Client work means one cluster and one Azure tenant per client. Two variables select
both: `KUBECONFIG` (kubectl, k9s, helm, stern, kubectx) and `AZURE_CONFIG_DIR` (az, and
through it kubelogin's `azurecli` mode, `AzureCliCredential` and azd). Setting them per
folder means a terminal in `~/code/acme` cannot act on another client's cluster or
subscription, and two terminals in two clients do not move each other's context.

direnv did this on WSL, but on Windows it runs `.envrc` through Git Bash, with POSIX
path translation for every path handed to a Windows binary.

## Decision

mise is hooked into the shell on both platforms. A `mise.toml` above a client's repos
sets the variables in `[env]`, and `mise trust` approves it. `new-client` (bash/zsh) and
`New-Client` (pwsh) write and trust one, named after the folder, and refuse `~` and the
code root.

- **Ubuntu:** mise from its apt repo ([ADR 0005](0005-tools-and-version-pins.md)),
  activated after starship in the generated rc, so starship's precmd hook records `$?`
  first. direnv stays installed and hooked, for repos that commit their own `.envrc`
  (often with direnv's stdlib, which `[env]` cannot express).
- **Windows:** winget's `jdx.mise`, used for `[env]` only ([ADR 0009](0009-windows-host.md)).
  Its profile block must sit below the Starship one, because mise wraps `prompt`; setup
  warns and the audit reports the wrong order.
- **Shared Azure state:** `AZURE_EXTENSION_DIR` points at one extension dir (rc line on
  Ubuntu, user env var on Windows), or az keeps extensions per config dir. azd is set
  to `auth.useAzCliAuth true`, so it uses the folder's az login. On Ubuntu azcopy does
  the same through `AZCOPY_AUTO_LOGIN_TYPE=AZCLI` in the rc.

- **Service principal login:** `AZ_SP_CERT=true` makes a key and self-signed
  certificate on the machine (`~/.config/devbox/azure/sp.pem`, mode 600, never
  replaced); the user attaches `sp.crt` to the app registration and runs
  `az login --service-principal --certificate` once per `AZURE_CONFIG_DIR`. Setup
  doesn't log in: which folders and tenants get the login is the user's.

## Alternatives considered

- **Replace direnv with mise outright:** breaks repos that ship an `.envrc`.
- **direnv on Windows:** Git Bash and path translation.
- **A hand-written pwsh hook:** a second mechanism and file format.

## Consequences

- One file format and one command (`mise trust`) on both sides. The files aren't
  shared: Windows and WSL keep separate homes and code trees.
- On Ubuntu a folder can have both mise and direnv. Don't set the same variable in
  both; which one wins depends on hook timing.
- GUI tools (VS Code's Azure extensions, Visual Studio) don't read the shell's
  environment. The separation covers the CLI only.
