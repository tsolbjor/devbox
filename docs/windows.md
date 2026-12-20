# Windows setup

Covers `bootstrap-windows.ps1` and `setup-windows.ps1`. For the short version, see
the [Quick Start](../README.md#quick-start).

## Prerequisites

- Windows 10/11 with WSL support
- [winget](https://learn.microsoft.com/en-us/windows/package-manager/winget/) (App Installer from the Microsoft Store)
- PowerShell run as Administrator. The bootstrap runs in the Windows PowerShell 5.1 a blank PC has, and installs PowerShell 7 (`pwsh`); every other script needs pwsh 7.4 or later and refuses to start in 5.1 ([ADR 0009](adr/0009-windows-host.md))

## Bootstrap a blank PC

A blank, Entra-joined PC has no Git and (usually) no `D:` drive yet, so start with
the **bootstrap**. Open **PowerShell as Administrator** and run:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
irm https://raw.githubusercontent.com/tsolbjor/devbox/main/bootstrap-windows.ps1 | iex
```

`bootstrap-windows.ps1` verifies winget, installs Git and PowerShell 7, creates a
**Dev Drive** at `D:` (a VHDX-backed ReFS volume — needs no free partition,
re-attached at boot), enables Windows `sudo`, and clones this repo to
`D:\code\devbox`. Apart from pwsh it installs no apps and doesn't touch WSL — it
just prepares the ground, then prints the next command.

From an elevated **cmd** prompt instead:

```cmd
powershell -NoProfile -ExecutionPolicy Bypass -Command "irm https://raw.githubusercontent.com/tsolbjor/devbox/main/bootstrap-windows.ps1 | iex"
```

Then run the full setup from PowerShell 7, in the cloned folder:

```powershell
pwsh
Set-Location D:\code\devbox
.\setup-windows.ps1
```

## Running elevated with sudo

Windows 11 24H2 and later include their own `sudo`. Bootstrap and setup switch it
on in its default *new window* mode (`SudoMode` in `$Config`; a mode you already
picked is kept). After that, you don't need a "Run as administrator" window to run
setup or update again. From any normal terminal:

```powershell
sudo pwsh -NoProfile -ExecutionPolicy Bypass -File D:\code\devbox\update-windows.ps1
sudo pwsh -NoProfile -ExecutionPolicy Bypass -File D:\code\devbox\setup-windows.ps1
```

`-ExecutionPolicy Bypass` goes on the command because the elevated pwsh is a
new process: a `Set-ExecutionPolicy -Scope Process` in your own window doesn't
reach it. In new-window mode the scripts wait for Enter before the window closes.
For output in the same terminal, switch to inline mode once with
`sudo config --enable normal` (from an elevated prompt).

On a blank PC, sudo is still off until bootstrap has run, so the first step needs
the elevated window. An organisation policy can also block sudo. Bootstrap and
setup then print a ⚠ and carry on.

Run the scripts from your own account, elevated with `sudo` or *Run as
administrator*. Elevating as a *separate* admin account writes the per-user parts
(PowerShell profile, PATH, `.wslconfig`, Git config, Windows Terminal) into that
account instead of yours ([ADR 0009](adr/0009-windows-host.md)).

> Already have Git and a `D:` drive? Skip the bootstrap — clone the repo and run
> `.\setup-windows.ps1` directly.

## What gets installed and configured

| Category | What gets set up |
|---|---|
| Apps | PowerShell 7, VS Code, Git, Rancher Desktop, PowerToys, 1Password, 7-Zip |
| Language toolchains | **None by default** — Node, .NET, Aspire and Functions Core Tools live in WSL, where the code builds ([ADR 0009](adr/0009-windows-host.md)). To build on the host anyway, set `InstallNode` (Node via fnm), `InstallAspire` or `InstallAzureFunctionsCoreTools` to `$true`. Turning one off never uninstalls it: the audit lists an existing install as an extra, with the uninstall command |
| CLI tools | ripgrep, bat, fd, jq, yq, sops, git-delta, lazygit, glow, yazi, micro, GitHub CLI, 1Password CLI (`op`) — the same basics `setup-ubuntu.sh` installs, so pwsh matches the WSL shell |
| Agentic CLIs | Claude Code (native install, self-updating), Codex (winget), OpenCode (`opencode` — no winget package, so setup downloads the native build into `~/.opencode\bin` and checks it against the npm registry's sha512; `update-windows.ps1` refreshes it), T3 Code desktop app (winget; a T3 CLI service that would lock its `~/.t3` is removed — for code in WSL select the distro under Settings → Sharing & access, see [ubuntu.md](ubuntu.md#t3-code-on-wsl)) |
| Fonts | JetBrains Mono Nerd Font (from its release zip; Cascadia Code ships with Windows). Starship's icons need it; setup makes it Windows Terminal's font (below) |
| Cloud CLIs | Azure CLI (extensions in one shared `AZURE_EXTENSION_DIR`), Azure Developer CLI (`azd`, signing in through az), kubelogin (Entra auth for AKS), k9s, kubectx, kubens, stern — add AWS CLI / Google Cloud SDK via `CloudCLIs`. kubectl and helm come with Rancher Desktop |
| Per-folder env | mise, activated in the pwsh 7 profile: a client's `KUBECONFIG` and `AZURE_CONFIG_DIR` per folder (below) |
| VS Code | Remote WSL, Dev Containers, Docker extensions |
| WSL | Ubuntu distro; `.wslconfig` merged key by key (your own lines are kept): 75% of RAM, every logical CPU, 8 GB swap, mirrored networking, `autoMemoryReclaim=dropcache` |
| Rancher Desktop | moby engine (Docker-compatible). Kubernetes starts **off** on a fresh install (a "defaults" deployment profile under `HKCU\Software\Policies\Rancher Desktop\Defaults`); after that it is yours to toggle — Preferences → Kubernetes, or `rdctl set --kubernetes.enabled=true` — and setup leaves it alone unless `RancherDesktopConfig.kubernetesEnabled` is set. Its memory and CPUs are the WSL VM's, set in `.wslconfig` |
| Windows Terminal | Ships with Windows 11, so nothing is installed. Merged key by key into its `settings.json` (everything else is kept, the previous file is saved as `settings.json.devbox.bak`): Ubuntu as the default profile, Ubuntu then PowerShell 7 at the top of the new-tab menu (your other menu entries follow), a new window opening both as tabs with Ubuntu focused (`startupActions`), WSL profiles whose distro is gone removed (Rancher Desktop leaves one behind each time it re-registers its distros; `PruneStaleWslProfiles`), every other profile hidden from the menu only if you set `HideOtherProfiles` (off by default; hidden profiles keep working), and for every profile the JetBrains Mono Nerd Font at 12pt, One Half Dark, bar cursor, bell off, 30 000 lines of scrollback. Applied once Windows Terminal has been launched; change or `$null` the keys in `$Config.WindowsTerminal` |
| PowerShell prompt | Starship (nerd-font-symbols preset) for pwsh 7, in a guarded `devbox: starship` profile block (a missing starship never breaks the shell) |
| PowerShell UX | fzf + PSFzf (Ctrl+T / Ctrl+R), PSReadLine predictive IntelliSense (ListView) |
| Package caches | npm + NuGet caches relocated onto the `D:` Dev Drive (per-user env vars) |
| System | Long path support, OpenSSH Agent, Windows `sudo` (enabled when off), Defender exclusion for every registered WSL distro's vhdx folder and Rancher Desktop's data |
| Git | identity (auto-detected from the Entra user unless already set), autocrlf, defaultBranch, pull.rebase, push.autoSetupRemote, delta as the diff pager |

Keyboard shortcuts and how-tos for Windows Terminal, Starship and the CLI tools are in the
[terminal cheatsheet](cheatsheet.md).

## A kubeconfig and az login per folder

This is the same convention as the WSL shell ([ubuntu.md](ubuntu.md#a-kubeconfig-and-az-login-per-folder)).
A trusted `mise.toml` above a client's repos sets `KUBECONFIG` and
`AZURE_CONFIG_DIR` while you are inside that folder:

```powershell
Set-Location D:\code; mkdir acme; Set-Location acme
New-Client                   # or, from D:\code: New-Client acme
# writes and trusts mise.toml:
# [env]
# KUBECONFIG       = "{{env.USERPROFILE}}/.kube/clients/acme.yaml"
# AZURE_CONFIG_DIR = "{{env.USERPROFILE}}/.azure-clients/acme"

Set-Location D:\code\acme\some-repo
az login --tenant <tenant>
az aks get-credentials -g <rg> -n <cluster> --file $env:KUBECONFIG
kubelogin convert-kubeconfig -l azurecli
k9s
```

`New-Client` is defined in the mise profile block. It names both paths after the
folder and never overwrites an existing `mise.toml`. It refuses `~`, `~\code` and
`D:\code` itself, because a file there would cover every client. Run `mise trust`
again after editing the file. To write one by hand, use `{{env.USERPROFILE}}`:
Windows has no `HOME` variable, and mise does not expand `~`. Windows and WSL keep separate files, so a client you use from both has
a `mise.toml` and a login on each side.

mise wraps the prompt function, so its profile block must stay below the Starship
line. Setup warns and the audit reports drift if it doesn't. The folder's env
applies on `cd`, and mise prints the variables that changed (`mise +AZURE_CONFIG_DIR +KUBECONFIG`,
names only); `mise env` shows their values.

## Customisation

Each script has a `PARAMETERS` section at the very top — edit values there before
running. No changes to the implementation section are needed for common adjustments.

**`setup-windows.ps1`** — remove entries from `Fonts`, `CloudCLIs`, or
`VSCodeExtensions`; change the `Starship.Preset` or the `WindowsTerminal` keys; override `WslConfig` memory/CPU/swap values explicitly
instead of auto-detecting (a `$null` swap or `autoMemoryReclaim` leaves that key as
it is in `.wslconfig`); toggle `DevDrivePackageCaches` (or repoint `Root`) to
control npm/NuGet cache relocation.

**`bootstrap-windows.ps1`** — edit the `DevDrive` block to change the drive
`Letter`, `SizeGB` (VHDX max — expandable, so it only uses real disk as it fills),
or `VhdxPath`; set `Create = $false` to reuse an existing `D:`. `Repo.Url` /
`CloneRoot` control where the repo lands. These only apply if you clone the repo
first and run the script locally — the `irm … | iex` one-liner runs the defaults.

## System requirements

| | Minimum |
|---|---|
| Windows | Windows 10/11 (Home, Pro, or Enterprise) |
| RAM | 16 GB recommended (scripts allocate 75% to WSL) |
| Dev Drive | ReFS Dev Drive at `D:` needs Windows 11 22H2 (build 22621.2338+); older builds fall back to an NTFS volume automatically |
| WSL networking | `networkingMode=mirrored` requires Windows 11 22H2+ |
| Systemd in WSL | Requires Windows 11 22H2+ / WSL 2.0 |
