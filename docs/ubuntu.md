# Ubuntu / WSL setup

Covers `setup-ubuntu.sh`, which runs inside WSL2 or on a standalone (native)
Ubuntu machine. For the short version, see the [Quick Start](../README.md#quick-start).

## Prerequisites

- Ubuntu 24.04 or 26.04 LTS (the versions CI tests) — inside WSL2, or native
- sudo access

## Running it

Inside your Ubuntu terminal, from a checkout of this repo:

```bash
bash setup-ubuntu.sh
```

On WSL, the copy `bootstrap-windows.ps1` cloned to `D:\code\devbox` works directly:
`bash /mnt/d/code/devbox/setup-ubuntu.sh`. The repo's `.gitattributes` checks every
file out with LF endings whatever `core.autocrlf` says, so Windows Git does not break
the scripts for bash. A clone made before `.gitattributes` existed may still hold CRLF
files (`$'\r': command not found`); rewrite them once from PowerShell with
`git -C D:\code\devbox rm -r --cached -q . ; git -C D:\code\devbox reset --hard`.
On native Ubuntu, clone the repo anywhere and run it from there.

The script detects where it runs (`DEVBOX_ENV=auto`) and prints it first:

| | WSL | Native Ubuntu |
|---|---|---|
| `/etc/wsl.conf` | merged | skipped |
| Git identity | existing Git config, else the Windows (Entra) user | existing Git config, else `GIT_NAME`/`GIT_EMAIL` required |
| HTTPS Git auth | Git for Windows' Credential Manager | none set — `gh auth login` covers GitHub |
| Docker | checks Rancher Desktop's WSL integration | installs Docker Engine (systemd machines; `INSTALL_DOCKER_ENGINE`), then checks it answers |

Force either path with `DEVBOX_ENV=wsl` / `DEVBOX_ENV=native` (a container always detects as native).

Unless the global Git config already has them, Git name/email auto-detect on WSL from
the logged-in Windows (Entra) user — email from the UPN (`whoami.exe /upn`), name
from the Windows logon display name. Override by exporting them first (required
on a fresh native machine), or set `AUTO_DETECT_GIT_IDENTITY=false` to disable:

```bash
export GIT_NAME="Your Name"
export GIT_EMAIL="your@email.com"
bash setup-ubuntu.sh
```

After the script finishes it prints next steps (and, with signing on, your SSH public key).

### Signing commits

Commits are **not signed by default**
([ADR 0008](adr/0008-git-https-auth-and-opt-in-signing.md)): git logs in over HTTPS
through the Credential Manager, and Azure DevOps ignores signatures anyway. Turn it
on when a repo's branch protection requires signed commits, or you want GitHub's
Verified badge:

```bash
GIT_SIGN_COMMITS=true bash setup-ubuntu.sh     # or set it in PARAMETERS
```

Run it in a terminal: it creates the key with a passphrase (keep it in 1Password).
Commits and tags are then SSH-signed with `~/.ssh/id_ed25519`
([ADR 0008](adr/0008-git-https-auth-and-opt-in-signing.md)):

- **GitHub:** add the public key under Settings → SSH and GPG keys → *New SSH key*,
  with key type **Signing Key**. That gives the Verified badge. An authentication key
  is not needed, because git logs in over HTTPS.
- **The key must be in an agent.** Git signs through the session's agent, so load the
  key once per session: `eval "$(ssh-agent -s)"; ssh-add` (WSL), or rely on the
  desktop session's agent on native Ubuntu, or use the 1Password SSH agent. Until
  then commits fail, including those from tools without a terminal (T3 Code's
  agents).
- **Dev containers:** VS Code forwards the agent into the container. `user.signingkey`
  holds the key itself (`key::ssh-ed25519 …`), not a path, so signing works there as
  well.
- **Turning it off again:** `git config --global --unset commit.gpgsign` and
  `--unset tag.gpgsign`, then leave `GIT_SIGN_COMMITS` at `false`. Setup never turns
  off signing an earlier run turned on; the audit reports it as info.

## What gets installed and configured

| Category | What gets set up |
|---|---|
| Shell | zsh (set as default), oh-my-zsh as a framework, Starship, fzf, zoxide, zsh-autosuggestions + zsh-syntax-highlighting + fzf-tab (oh-my-zsh plugins) — all configured in a generated `~/.config/devbox/<shell>rc`; your `~/.zshrc`/`~/.bashrc` only gets one loader block, and stays yours |
| Shell UX | 200 000-line history for bash and zsh (flushed per command), inline suggestions in a readable colour, PSReadLine-style accept keys (`→` at the end of the line, `Ctrl+Space`, `Ctrl+→`, `Tab`), `Ctrl+R` history picker |
| Dev tools | git, build-essential, ripgrep, fd, bat, eza, jq, yq, sops, wget, zip, git-delta, lazygit, glow, yazi, micro, GitHub CLI, 1Password CLI (`op`; native only — on WSL `op` is the Windows `op.exe`, see below), Node.js via mise (a repo's `.nvmrc` / `.node-version` picks its version) |
| Desktop apps | 1Password (native Ubuntu that boots to a desktop only — not a headless server or VM, and on WSL the Windows app is the one to use; `INSTALL_1PASSWORD_APP=true` forces it) |
| VM guest | qemu-guest-agent, on a KVM/Proxmox VM whose guest agent option is on (`INSTALL_QEMU_GUEST_AGENT=auto` checks for its port; Proxmox: Options → QEMU Guest Agent, then restart the VM from the host) |
| Agentic CLIs | Claude Code (native install, self-updating), Codex (npm global), OpenCode (`opencode`, its own installer into `~/.opencode/bin` with a `~/.local/bin` launcher that [hides its free models](#opencodes-free-models); `update-ubuntu.sh` reinstalls when a newer release is out), T3 Code (`t3`, native Ubuntu only — its own installer; `update-ubuntu.sh` runs `t3 update`. On WSL the Windows desktop app runs its own server in the distro, see [below](#t3-code-on-wsl)) |
| Languages | .NET SDK (10 LTS, newest feature band, in `~/.dotnet` — Ubuntu's apt feed stops at 1xx), Aspire CLI, `dotnet outdated` (NuGet's `ncu`), Python (venv/pip/pipx/uv) |
| Azure | Azure Developer CLI (`azd`) — provisions and deploys an Aspire AppHost |
| Kubernetes | kubectl, helm, k9s, kubectx, kubens, stern, kubelogin (Entra auth for AKS); a kubeconfig per folder via mise (below) |
| Where tools come from | apt for the base, mise for the single-binary CLIs (kubectl at the pinned minor, helm, OpenTofu, gh, eza, kubelogin, azcopy, kubectx/kubens, k9s, stern, starship, zoxide, delta, lazygit, glow, yq, sops, yazi, atuin — listed in the generated `~/.config/mise/conf.d/devbox.toml`, downloads verified against the aqua registry's checksums and attestations; azcopy isn't in that registry and comes from its GitHub releases). Your own global mise tools go in `~/.config/mise/config.toml` |
| Per-folder env | mise (`mise.toml` `[env]`, the devbox convention, same as pwsh); direnv for repos that ship their own `.envrc` |
| Azure | Azure CLI (Microsoft's apt repo, extensions in one shared `AZURE_EXTENSION_DIR`), `azd` signing in through az; an az login per folder via mise (below); `azcopy` for bulk copies to and from Azure Storage, signing in through az (`AZCOPY_AUTO_LOGIN_TYPE=AZCLI`) |
| Containers | Docker Engine with buildx and compose on native Ubuntu (Docker's apt repo; you join the `docker` group, so log in again once; a docker from Rancher Desktop or Podman is left alone), then verifies docker answers — on WSL, that Rancher Desktop's docker is wired in |
| Git | user config (on WSL auto-detected from Windows), defaults, SSH commit signing (opt-in), on WSL HTTPS auth via the Windows Git Credential Manager |
| SSH | only with `GIT_SIGN_COMMITS=true` (off by default): an ed25519 key with a passphrase that **signs** commits — git logs in over HTTPS, not SSH. Setup creates it only in a terminal; git signs through the session's agent. See [Signing commits](#signing-commits) |
| System | on WSL: /etc/wsl.conf (automount metadata, systemd — merged key by key, other settings kept) |

Keyboard shortcuts and how-tos for the shell tools are in the
[terminal cheatsheet](cheatsheet.md).

## A kubeconfig and az login per folder

mise (hooked into the generated shell config) applies the `[env]` of a trusted
`mise.toml` when you `cd` into its tree and drops it when you leave. Two variables
pick a client's cluster and Azure tenant:

- `KUBECONFIG` — kubectl, k9s, helm, stern and kubectx all use the folder's cluster
- `AZURE_CONFIG_DIR` — az uses the folder's own login, tenant and default
  subscription. So do kubelogin's `azurecli` mode, `AzureCliCredential` in apps you
  start from that shell, and azd and azcopy, which setup points at
  az's login.

Put the `mise.toml` in the folder *above* a client's repos. One file covers all of
them, and no credentials path lands in a repo. `new-client` writes and trusts it in
the current directory, naming both paths after the folder:

```bash
cd ~/code && mkdir acme && cd acme
new-client                   # or, from ~/code: new-client acme
cat mise.toml
# [env]
# KUBECONFIG       = "{{env.HOME}}/.kube/clients/acme.yaml"
# AZURE_CONFIG_DIR = "{{env.HOME}}/.azure-clients/acme"

cd ~/code/acme/some-repo
az login --tenant <tenant>                                         # lands in the folder's AZURE_CONFIG_DIR
az aks get-credentials -g <rg> -n <cluster> --file "$KUBECONFIG"   # az ignores KUBECONFIG without --file
kubelogin convert-kubeconfig -l azurecli                           # Entra clusters
k9s
```

`new-client` never overwrites an existing `mise.toml`. It refuses `~` and `~/code`
itself, because a file there would cover every client. It also creates
`~/.kube/clients` (mode 700). The file is yours to extend, for example with
`AZURE_SUBSCRIPTION_ID` or a `[tools]` table. Run `mise trust` again after each
edit. To write one by hand, use `{{env.HOME}}`, not `~`: mise does not expand `~` in `[env]` values. az
extensions stay shared, because setup sets `AZURE_EXTENSION_DIR` to one directory.
Entering or leaving the folder prints the variables that changed (`mise
+AZURE_CONFIG_DIR +KUBECONFIG`, names only); `mise env` shows their values.

Each folder's `kubectx` / `kubens` switches only rewrite that folder's file, so two
terminals in two clients never move each other's current context. Outside any
`mise.toml` tree, `~/.kube/config` and `~/.azure` apply as usual. To see the
context in the prompt, set `[kubernetes] disabled = false` in
`~/.config/starship.toml`. The pwsh side works the same way
([windows.md](windows.md#a-kubeconfig-and-az-login-per-folder)).

### az as a service principal with a certificate

For a machine that signs in to Azure as an app rather than as you (a headless VM,
say), set `AZ_SP_CERT=true`. Setup then creates a key and a self-signed certificate
at `~/.config/devbox/azure/sp.pem` (`AZ_SP_CERT_PATH`; key and certificate in one
file, mode 600, valid `AZ_SP_CERT_DAYS`, 365 by default), so the private key never
leaves the machine. The public half goes next to it as `sp.crt`; attach it to the
app registration from a session that may edit it, then log in on this machine:

```bash
az ad app credential reset --id <appId> --cert @sp.crt --append    # anywhere with rights on the app
az login --service-principal -u <appId> --tenant <tenant> \
  --certificate ~/.config/devbox/azure/sp.pem                       # on this machine
```

The login lands in the current `AZURE_CONFIG_DIR`, so do it once per client folder,
like an interactive `az login`. az renews its tokens from the certificate, and azd,
kubelogin (`azurecli`) and azcopy follow az. az reads no passphrase-protected PEM,
so the key is protected only by its file mode. Setup never replaces the file; the
audit warns 30 days before it expires. To rotate, move the old file aside, rerun
setup, attach the new `sp.crt` with `--append`, and remove the old credential from
the app.

### Git on Azure Repos through az

Native Ubuntu sets no git credential helper of its own. With `AZURE_REPOS_AZ_AUTH=true`,
setup writes `~/.local/bin/git-credential-azrepos` and points git at it for
`https://dev.azure.com` and `https://*.visualstudio.com` only. It hands git an Entra
token from `az account get-access-token`, so git signs in to Azure Repos as whoever
az is logged in as in the folder's `AZURE_CONFIG_DIR`: a client folder's service
principal, or you. Nothing is stored; without an az login git falls through to its
prompt. A service principal must be a user in each Azure DevOps organisation, with a
Basic licence (Organization settings → Users), before it can read repos.

Helpers are chosen per host, so the others sit beside it: `gh auth setup-git` for
GitHub, `glab auth login` for GitLab, and for any other host (Gitea, Forgejo) a
host-scoped helper (`git config --global credential.https://git.example.com.helper
store`, a token kept in plain text in `~/.git-credentials`) or an SSH remote.

direnv stays installed and hooked for repos that ship their own `.envrc` (`direnv
allow` it as before). For a folder of your own, prefer `mise.toml`: it works the
same in pwsh. A plain `.envrc` of yours with only `export` lines moves over as-is,
each line becoming an `[env]` key.

## 1Password CLI on WSL

On WSL a Linux `op` cannot reach the 1Password desktop app on Windows, so it cannot
unlock through it (Windows Hello). Setup therefore installs no Linux `op` there
(`INSTALL_1PASSWORD_CLI=auto`), and the generated shell config aliases `op` to the
Windows `op.exe` that `setup-windows.ps1` installs. Turn on *Settings → Developer →
Integrate with 1Password CLI* in the Windows app once. The alias only applies at
the prompt, so a script calls `op.exe` itself. `OP_USE_WINDOWS_EXE=false` drops the
alias; `INSTALL_1PASSWORD_CLI=true` installs the Linux `op` anyway (for `op signin`
or a service account token).

On native Ubuntu, setup installs `op` from 1Password's apt repo, plus the desktop app
when the machine boots to a desktop, and the same setting lets `op` unlock through the
app. On a headless machine `op` signs in on its own (`op signin`, or a service account
token).

## Sign-in pages open in Edge on WSL

`az login`, `gh auth login` and anything else that opens a browser ask `$BROWSER`
first. Without it, on WSL they find the Linux `xdg-open`/Firefox that WSLg makes
usable, so the sign-in page opens in a Linux window, or nowhere, instead of on
Windows. That's where your work account and its Entra sign-in live. The generated
shell config therefore points `BROWSER` at `~/.config/devbox/browser`, a small
launcher that opens the URL (or a local file) in Microsoft Edge on Windows. It
only does this on WSL, and leaves a `BROWSER` you exported earlier alone (VS Code's
terminal sets its own). `BROWSER_USE_WINDOWS_EDGE=false` turns it off and removes
the launcher.

## OpenCode's free models

OpenCode offers free hosted models without signing in. Setup turns them off:
`~/.local/bin/opencode` is a small launcher that sets
`OPENCODE_DISABLE_FREE_MODELS=1`, so the terminal, the background service and the
servers T3 Code starts all get it. Until you connect a provider (`/connect`), the
model list is therefore empty. Servers already running keep their old list: run
`opencode service restart`, and restart T3 Code.

Set `OPENCODE_FREE_MODELS=true` to keep them, or start one server with
`OPENCODE_DISABLE_FREE_MODELS=0 opencode --standalone`.

## T3 Code as a service on a headless machine

On native Ubuntu without a desktop (systemd, but no display manager, such as a
Proxmox VM), setup runs T3 Code's server as a systemd user service:
`t3 service install` writes and starts `t3code.service`, and `loginctl enable-linger`
keeps it running at boot and after you log out. `INSTALL_T3_SERVICE=true` or `false`
overrides the detection. Run setup from your own login (SSH or the console), not
through `sudo -u`, or there is no user systemd to install into.

How your other machines reach it is yours to choose: `t3 up --lan` serves it on the
local network (plain HTTP, so a trusted network only), then `t3 pair` prints a
one-time pairing link. `t3 status` shows the address. T3 Connect (`t3 up --connect`)
and Tailscale (`t3 pair --tailscale`) are the alternatives. `update-ubuntu.sh` keeps
running `t3 update`.

## T3 Code on WSL

On WSL, T3 Code is the Windows desktop app that `setup-windows.ps1` installs,
following T3's own WSL instructions. In the app, open **Settings → Sharing &
access** and select this distro, once per machine. The app then installs and
updates its own server inside WSL, so agents run next to the code. Setup installs
only the agent CLIs (Claude Code, Codex) here, and they are signed in here.

Setup therefore installs no `t3` CLI on WSL (`INSTALL_T3_CODE=auto` installs it
on native Ubuntu only). A CLI an earlier setup left there competes with the app's
server for `~/.t3`; remove it with `t3 uninstall` (your projects and threads in
`~/.t3/userdata` are kept). The same
applies on Windows: a T3 CLI service there holds the app's own `~/.t3`, and the
app then refuses to start ("This T3 home is unavailable"). `setup-windows.ps1`
removes that service. See [ADR 0007](adr/0007-agent-tools-from-vendor-installers.md).

## Customisation

The script has a `PARAMETERS` section at the very top — edit values there (or
export them as env vars) before running. No changes to the implementation section
are needed for common adjustments.

Set `INSTALL_KUBECTL=false` to skip Kubernetes tools; toggle `INSTALL_DOTNET` /
`INSTALL_PYTHON` (or pin `DOTNET_SDK_VERSION`); set `GIT_SIGN_COMMITS=true` to SSH-sign commits; change
`STARSHIP_PRESET` to any name from [starship.rs/presets](https://starship.rs/presets/)
(or empty for the built-in default); set `WSL_ENABLE_SYSTEMD=false` on older
Windows builds.
