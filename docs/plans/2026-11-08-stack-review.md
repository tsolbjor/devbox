# Stack review — 2026-11-08

- **Status:** Open
- **Scope:** implementation, overall approach, and tool selection across Windows, WSL and
  native Ubuntu
- **Follows:** the 2026-09-26 review. Its steps 1–3 (quick fixes, CI, generated shell
  config) are done; its open items are folded in below.
- **Revised 2026-12-20:** every open item rechecked against `149b829`, plus an outside
  check of the tools that are current in late 2026 (sources in *Notes*). Item IDs are
  unchanged, because ADRs cite them. Line numbers now refer to `149b829`. Finished
  items moved to [Done](#5-done).

## Summary

The idea is sound and well executed. Every script is safe to rerun, there is a
read-only audit, the shell config is generated as a pure function you can diff
([ADR 0003](../adr/0003-generated-shell-config.md)), and CI runs setup twice and checks
the second run changes nothing. Most of the weakness is in the approach, not in bugs:

- Every tool is built three times (setup, update, audit) in about 8,900 lines of
  hand-written installers. That is up from about 6,000 at the first review.
- On Windows, one elevated script also owns per-user state.

The six weeks since the first review added features: T3 Code, OpenCode, 1Password,
cleanup scripts, the Edge launcher and the `.wslconfig` merge. Apart from the quick
fixes, the review's own items barely moved. The outside check strengthens the case for
both structural changes:

- **mise is now the de facto polyglot tool manager.** Volta's README tells its users to
  migrate to it. Its aqua backend verifies checksums and GitHub attestations, which
  none of the 57 `curl` downloads here do.
- **WinGet Configuration on DSC v3 is usable.** DSC v3 has been GA since March 2025
  (3.3 shipped in September 2026). `winget configure test` reports drift without
  changing anything.

Two new risks came out of the outside check. WezTerm, the configured terminal, has not
had a stable release since February 2024 (T1). Node 25 stopped bundling corepack (T8).

## 0. Decisions

These block or shape other items. All five were decided on 2026-12-20, each with an ADR.

| # | Question | Shapes | Decided |
|---|---|---|---|
| D1 | Move the GitHub-release tools (and Node) onto mise? | A1, A2, T3, much of B5 / F7 / Low | Yes, on both platforms. Ubuntu goes first, Windows follows ([ADR 0020](../adr/0020-tools-via-mise-on-both-platforms.md)) |
| D2 | What is the Windows host for? | A5, A3 scope | The terminal, GUI apps and the Azure CLIs. New machines get no Node, Aspire or Functions Core Tools; existing installs stay and the audit reports them ([ADR 0021](../adr/0021-windows-host-is-terminal-gui-and-azure-clis.md)) |
| D3 | SSH: an agent with a passphrase, or signing only? | B6, F5 | HTTPS + GCM for authentication. The SSH key signs only, through an agent, with a `key::` signing key ([ADR 0022](../adr/0022-ssh-key-for-signing-only-through-an-agent.md)) |
| D4 | Which terminal is the Windows default? | T1 | Windows Terminal by default, through a fragment plus merged settings. WezTerm becomes optional ([ADR 0023](../adr/0023-windows-terminal-default-wezterm-optional.md)), then removed ([ADR 0026](../adr/0026-remove-wezterm.md)) |
| D5 | What must a tool clear before it goes in? | F10, T7, new tools | The four-point bar, for new tools and trims. Existing tools are not re-reviewed in bulk ([ADR 0024](../adr/0024-bar-for-adding-a-tool.md)) |

## 1. Approach

- [ ] **A1. Collapse setup, update and audit into one description of what should be
  installed (mise).**
  - **The duplication, measured on `149b829`:** 12 tools in setup go through
    `gh_latest_tag` (kubelogin, kubectx, zoxide, atuin, glow, delta, k9s, sops, lazygit,
    yq, stern, yazi). `update-ubuntu.sh` has 14 GitHub lookups and 23 `update_*`
    functions.
  - **No downloads are checked:** 34 `curl` calls in setup and 23 in update, none
    verified. `install_release_binary` (`update-ubuntu.sh:348`) installs whatever it
    downloads. Only the Windows OpenCode install checks a hash.
  - **mise today:** installed from its apt repo and used only for per-folder `[env]`
    ([ADR 0014](../adr/0014-per-folder-env-with-mise.md)). It installs no tools.

  What mise with the aqua backend gives, as of December 2026:
  - **Verification for free:** checksums, GitHub artifact attestations, cosign, SLSA and
    minisign, whichever the registry recipe declares.
  - **A lockfile:** `mise.lock` records URLs and checksums. Since v2026.10.19 an
    untrusted lockfile cannot switch a tool's backend or supply its download URLs.
  - **One upgrade command:** `mise upgrade` replaces ~20 `update_*` functions.
  - **Per-repo pins in `mise.toml`:** kubectl, tofu, helm and node. For a consultancy
    where each client pins different versions, this is the main gain.
  - **No more shadowing:** mise owns its install directory, which removes the "a copy
    elsewhere on PATH hides the managed one" class of bugs (B5, and kubelogin earlier).

  What changes and what stays:
  - **Candidates:** the 12 release tools, starship, kubectl, helm, tofu, gh, eza, and
    Node, replacing fnm. fnm had one release between 2024-11 and 2026-03, and mise reads
    `.nvmrc` / `.node-version` too.
  - **Stays:** apt base packages, Azure CLI, the 1Password repo and its debsig policy,
    `dotnet-install.sh`, Claude's native installer, and the vendor installers for T3,
    OpenCode, aspire and azd.
  - **Constraints from the outside check:**
    - Use the `aqua:` or `github:` backends: `ubi` was removed in v2026.11.15.
    - Lockfile revision 4 (v2026.11.1) is unreadable by older mise, so pin a minimum
      mise version.
    - On Windows, mise shims are copies, not links, which breaks tools that look for DLLs
      beside the exe. Winget's `jdx.mise` lags upstream and has self-update off.

  *Decided:* [ADR 0020](../adr/0020-tools-via-mise-on-both-platforms.md), on both
  platforms.
  - **Ubuntu first, on a branch:** a rendered global mise config, `mise upgrade` in
    update, and `mise ls --missing` / `mise outdated` in the audit. The CI rerun must
    still print no `→`.
  - **Then Windows:** install mise with its own installer, not winget's `jdx.mise`, and
    activate it through the profile rather than shims.
  - Measure the lines removed at each step, and record the figure in the plan.

  Progress:
  - [x] **Phase A (2026-12-20): the 13 GitHub-release tools on Ubuntu.** kubelogin,
    kubectx/kubens, k9s, stern, starship, zoxide, delta, lazygit, glow, yq, sops, yazi
    and atuin now come from mise.
    - **How:** `MISE_TOOL_SPECS` is rendered into `~/.config/mise/conf.d/devbox.toml`
      (`--render-mise`). The rc puts mise's shims first on PATH. Copies earlier setups
      wrote are removed. Update is one `mise upgrade` step; the audit diffs the file
      and checks for missing and shadowed tools.
    - **Lines:** setup, update and audit went from 4,306 to 3,911 (−395); update alone
      from 1,000 to 687. Unverified `curl` downloads went from 57 to 29.
    - **Trap found:** mise's short name `kubelogin` is int128's OIDC plugin, not
      Azure's. Tools are always named in full (`aqua:Azure/kubelogin`).
    - **Tests:** CI container job (WSL) clean: the rerun is quiet, and the audit is
      clean before and after update. An old-setup-to-new migration run is clean too.
  - [x] **Phase B (2026-12-20): kubectl, helm, OpenTofu, gh and eza**, off five apt
    repos and onto mise.
    - **Migration:** `LEGACY_APT_TOOLS` purges each apt package and removes its source
      and keyring once mise provides the tool. The audit reports any that are left.
    - **kubectl:** the pin is a mise prefix (`1.37`), and a setup rerun moves it, which
      reverses ADR 0011's kubectl point
      ([ADR 0025](../adr/0025-kubectl-follows-its-pin-through-mise.md)). `--pins` now
      handles Node only.
    - **B5:** settled for good, since the shims come first on PATH.
  - [x] **Phase C (2026-12-20): Node from fnm to mise** on Ubuntu; supersedes ADR 0004
    there, while the shared npm prefix stays.
    - **Default:** lives in `conf.d/node.toml`, written once and moved only by `--pins`
      (ADR 0011 holds). A machine moving off fnm keeps the major it ran.
    - **Repo pins:** `.nvmrc` / `.node-version` are read through
      `idiomatic_version_file_enable_tools`.
    - **Update:** `update_node` is gone; Node's patch moves with `mise upgrade`.
    - **fnm:** removed once mise provides Node, and the audit reports one left behind.
  - [ ] **Phase D: Windows** (with A3).
- [ ] **A2. Turn update into setup with an upgrade mode, not a second script.** Setup's
  "installed, so skip" and update's "older, so replace" are two implementations of the
  same goal. The step count is also kept by hand in both scripts: about 40
  `[[ ]] && +1` lines at `setup-ubuntu.sh:2290-2333`, mirrored at
  `update-ubuntu.sh:947+`. Most of this goes away with A1. What remains (apt, .NET,
  vendor installers) can stay in a short update script.
- [ ] **A3. On Windows, split the elevated part from the per-user part.**
  - **Today:** everything runs from the elevated token. That includes the PS profiles,
    `~/.wezterm.lua`, `~/.wslconfig`, git config, user env vars and PATH,
    fnm/Node/npm, Claude, OpenCode, VS Code extensions, azd config, HKCU Rancher
    defaults, and HKCU `Lxss` reads (`setup-windows.ps1:611`, `:1952`).
  - **Already in place:** `Invoke-Unelevated` (`update-windows.ps1:215`) already runs
    work as the signed-in user through a one-off scheduled task, so the building block
    exists.
  - **Revised proposal, after the outside check:**
    - **Elevated:** a `configuration.dsc.yaml` holding the **package list only**, run with
      `winget configure`. `winget configure test` replaces the audit's winget section.
      DSC v3 resources don't cover our custom logic (Dev Drive VHDX, managed profile
      blocks, the `.wslconfig` merge, Rancher settings), so that stays in PowerShell. Dev
      Home, the earlier GUI for this, was retired in May 2025.
    - **Not elevated:** a `setup-windows-user.ps1` for everything per-user listed above.
      The elevated script starts it through `Invoke-Unelevated`, or the user runs it
      directly.

  This fixes W5 and the winget install-scope problem at the root. Shared helpers go
  into a dot-sourced `common.ps1`; bootstrap stays standalone because it runs as
  `irm | iex`. After D2 ([ADR 0021](../adr/0021-windows-host-is-terminal-gui-and-azure-clis.md))
  the user half no longer carries Node, fnm or the npm prefix, so it is much smaller.
- [x] **A4. Run CI on a schedule, and run the update script in it.** Done 2026-12-20:
  - A weekly `schedule:` trigger.
  - The container job runs `update-ubuntu.sh` after the audit, then the audit again.
  - A `pins` job runs `.github/ci/check-pins.sh` against endoflife.date. It fails at
    end of life, warns 90 days ahead, and notes when a newer LTS exists. It also checks
    that the Windows Node pin mirrors the Ubuntu one.

  On its first run it noted that Node 26 has been the active LTS since 2026-10-20, so
  the `24` default is in maintenance; it is patched until 2028-04-30.

  Original finding:
  `ci.yml` triggers only on push, pull request and dispatch. Almost everything resolves
  `latest`, so breakage comes from upstream changes, not commits.
  - Add a weekly `schedule:` trigger.
  - Run `update-ubuntu.sh` after setup in the container. It is never run in CI, and its
    URL builders are separate code that can break quietly.
  - Check `DOTNET_SDK_VERSION`, `KUBECTL_VERSION` and `NODE_MAJOR_VERSION` against
    endoflife.date, and fail when one leaves support
    ([ADR 0011](../adr/0011-reconcile-version-pins-explicitly.md) notes nothing warns
    today).

  Do this before A1: it gives the mise trial a baseline to compare against.
- [x] **A5. Make the Windows host the terminal, GUI apps and Azure CLIs (D2).** Done
  2026-12-20:
  - `InstallNode`, `InstallAspire` and `InstallAzureFunctionsCoreTools` now default to
    `$false`.
  - The audit expects a flag-gated winget id only while its flag is on, and reports an
    existing install as "switched off", with the uninstall command and the flag to set
    instead. That also fixes a latent bug: turning off *any* flag, `Install7Zip` for
    instance, used to read as "missing".
  - `Update-Node` still refreshes an existing fnm, so a machine that keeps it stays
    current.
  - Removing `Ensure-Node` itself waits for the A3 split. Original plan: Decided:
  [ADR 0021](../adr/0021-windows-host-is-terminal-gui-and-azure-clis.md). Still to
  implement:
  - Stop installing `Ensure-Node`, Aspire and Functions Core Tools on new machines.
  - Reduce `Update-Node` and the audit's Node (fnm) section to reporting extras, with an
    uninstall hint.
  - Say in docs/windows.md that the toolchains live in WSL.

## 2. Bugs

### High

- [x] **B4. `update-ubuntu.sh` stops at the first failing step.** Done 2026-12-20:
  `run_step` records the failure in `FAILED_STEPS` and carries on. The run lists the
  failed steps and exits 1 at the end. `run_step`
  (`update-ubuntu.sh:127-138`) runs `( set -e; "$fn" )` and then `exit 1`. One flaky
  GitHub lookup skips the rest of the refresh. Each step already runs in its own
  subshell, so continuing is safe. Fix it inside `run_step`: record the failure, carry
  on, and exit non-zero at the end, as the Windows scripts do.
- [x] **B5. kubectl is never installed on WSL.** Done 2026-12-20: setup, `--pins` and
  the audit count only a kubectl inside the distro (`linux_command_path` ignores
  `/mnt/`). `--pins` also leaves a kubectl that apt didn't install alone, and the audit
  reports "only a Windows copy". Confirmed on a real WSL machine, where only Rancher's
  copy was on PATH. `ensure_kubectl`
  (`setup-ubuntu.sh:399-403`) skips when any `kubectl` is on PATH, and Rancher
  Desktop's `/mnt/c/...` copy always is. Two consequences:
  - The audit (`audit-ubuntu.sh:545-555`) reports pin drift forever.
  - `--pins` (`update-ubuntu.sh:764-786`) is worse than useless: it rewrites the apt
    source and runs `apt-get install --only-upgrade kubectl`. That does nothing when apt
    has no kubectl, so it "succeeds" and prints Rancher's version.

  Fix: ignore `/mnt/` copies in `ensure_kubectl`. Have the audit point to setup when
  only Rancher's copy exists, and have `--pins` skip with a message. A1 removes the
  cause.

### Medium

- [ ] **B6. SSH has no agent on WSL, and the Windows agent isn't used by Git (D3).**
  **Ubuntu done 2026-12-20:**
  - **Key:** made with a passphrase, and only in a terminal. An empty passphrase is
    offered `ssh-keygen -p`.
  - **Agent:** a `devbox-ssh-agent.service` user unit, with the rc pointing
    `SSH_AUTH_SOCK` at it unless the session has an agent.
  - **Git:** a `key::` signing key, plus an `allowed_signers` file so your own
    signatures verify.
  - **Audit:** checks the key form, that an agent answers, the key loaded (info) and
    the passphrase (info).
  - **Tools without a shell:** git's `gpg.ssh.program` is a generated wrapper
    (`~/.config/devbox/ssh-sign`). It finds the agent for the T3 Code server and its
    agents, which Windows starts without the rc, and in a terminal it loads the key
    on first use. It is set through an include file, so dev containers skip it.
  - **Still open on Windows:** `core.sshCommand`, `gpg.ssh.program`, and the `key::`
    form.
  - **Next, with step 6 (decided 2026-12-20):** sign in WSL through Windows' OpenSSH
    agent, over a relay, instead of the agent inside WSL.
    - **Why:** that agent keeps the key across reboots, so one `ssh-add` lasts.
      Today every WSL restart empties the WSL agent, and T3's agents cannot commit
      until someone runs `ssh-add`.
    - **Needs:** a new ADR that supersedes ADR 0022's WSL-agent point, a choice of
      relay (`wsl2-ssh-agent` or similar: check its upkeep and how it installs), and
      a test on a real machine. Native Ubuntu keeps the systemd agent.
  - **WSL:** the key is made with `-N ""` (`setup-ubuntu.sh:362-372`). It is used for
    login and, by default, for signing: `ensure_git_signing` at `:2223-2231` sets
    `GIT_SIGN_COMMITS=true`. No agent, `SSH_AUTH_SOCK` or keychain is set up anywhere.
  - **Windows:** setup enables the `ssh-agent` service (`setup-windows.ps1:1886-1897`),
    but Git uses its bundled `ssh.exe`, because no `core.sshCommand` is set.
  - **Decided** ([ADR 0022](../adr/0022-ssh-key-for-signing-only-through-an-agent.md)):
    - Authentication goes over HTTPS through GCM only.
    - The SSH key signs only, through an agent: a systemd user agent on WSL, the OpenSSH
      agent on Windows through `core.sshCommand`.
    - `user.signingkey` uses the `key::` form, so a dev container can sign through the
      forwarded agent.
    - New keys get a passphrase. Existing keys are offered `ssh-keygen -p`
      (`ADD_SSH_KEY_PASSPHRASE=ask|yes|no`).
- [x] **B7. `safe.directory ~/code` does nothing useful.** Done 2026-12-20: the step is
  removed. An entry left by earlier runs is harmless, so nothing removes it. Original finding:
  `setup-ubuntu.sh:305-315` adds an exact `~/code` entry, called at `:2396`. Its comment says it is for `/mnt/c`
  and `\\wsl$` repos, which `~/code` is neither. An exact entry only covers a repo at
  exactly that path, and repos on ext4 are owned by the user anyway. Remove it, or
  replace it with the `/mnt/d/code/*` repos it was meant for. The `/*` form needs Git
  2.46 or later; 24.04 ships 2.43.
- [ ] **B8. Some native commands aren't checked on Windows.** Partly done:
  - update-windows checks winget, npm and fnm through `Invoke-NativeCaptured`, which
    captures output but does not throw.
  - Done 2026-12-20:
    - The worst case below: nvm-windows is now uninstalled only after every global
      moved.
    - The Node MSI uninstall and the `ncu` install are checked. Failures join the
      end-of-run report.
    - `wsl --install -d` and `--set-default-version` are checked.
    - In bootstrap, `winget install Git.Git` and `git clone` now throw.

  Still unchecked:
  - **update:** `wsl --update` (`:105`).
  - **setup:**
    - Tools: `starship preset` (`:755`), `azd config set` (`:1236`),
      `code --install-extension` (`:1259`, output dropped), the Claude installer
      (`:1424`).
    - Node and npm: `fnm default` (`:1619`), `npm config set prefix` (`:1636`).
    - Other: `git config` (`:1726`), the stale-Claude winget uninstall (`:1409`).

  The worst case was `npm install -g $g` (`:1684`), followed by an unconditional
  uninstall of nvm-windows (`:1686`). Fix for the rest: one `Invoke-Native` helper that throws on a non-zero
  `$LASTEXITCODE`, shared through A3's `common.ps1`.
- [x] **B10. `2>$null` on native commands under `Stop` can throw on 5.1.** Moot since
  [ADR 0027](../adr/0027-pwsh-7-required.md): only the bootstrap runs in 5.1, and pwsh
  7.2+ no longer turns redirected native stderr into errors. The `try`/EAP workarounds
  below can go as their code is touched. Former
  sites:
  - setup: `:325`, `:620`, `:1231`, `:1253`, `:1406`, `:1418`, `:1497`, `:1693`,
    `:1720`, `:1741`.
  - update: `:411`.
  - audit: `:330`, `:437`, `:525`, `:569`, `:643`, `:858`, `:890`, `:901`.

  `update-windows.ps1:308` and `:341` are safe because they lower EAP first. It is
  unverified which commands actually write to stderr. The B8 helper should own this
  too.
- [ ] **B11. The Dev Drive can't recover from a half-finished first run.**
  - Bootstrap skips creation when `D:\` exists (`bootstrap-windows.ps1:144`).
  - When the VHDX exists, it only runs `Mount-DiskImage` (`:149-153`), without checking
    the partition, filesystem or letter.

  Fix: after attaching, check all three. Before skipping, check
  `(Get-Volume D).FileSystemType`. Because of the NTFS fallback at `:203`, a non-ReFS
  `D:` is a warning, not an error.
- [ ] **B12. `-Triage` puts personal ignores into the shared script.**
  `Save-IgnoreList` (`audit-windows.ps1:280-305`) splices one person's apps into the
  committed script and wipes the comments inside `Ignore`. Fix: a gitignored
  `audit-windows.local.psd1`, merged over the shared list.
- [x] **B13. The Starship profile line isn't guarded.** Done 2026-12-20: there is now a
  `devbox: starship` managed block with a `Get-Command` guard. The old raw line is
  swapped for the block where it stands, so it stays above mise. A user's own init line
  is left alone. The audit reports an unguarded line and an outdated block. Tested on
  5.1 and 7: a rerun is quiet. Original finding: it was a raw appended
  `Invoke-Expression (&starship init powershell)` (`setup-windows.ps1:780-785`), with a
  marker-only check at `:775`. If Starship failed to install, every new pwsh shell
  errors. Fix: a `Set-ManagedProfileBlock` with a `Get-Command` guard. It must stay
  above the mise block (`:1156ff`), which wraps `prompt`.

### Carried over from the 2026-09-26 review

- [ ] **W3.** `core.autocrlf=true` on Windows (`setup-windows.ps1:23`, applied `:1779`).
  This repo is safe since B1, but client repos without a `.gitattributes` still get
  CRLF in shell scripts built into containers from `D:\code`. Make `input` the Windows
  default.
- [ ] **W4.** `Install-WindowsUpdate -AcceptAll` (update-windows.ps1:64-90) and
  `Add-MpPreference` (setup-windows.ps1:1978) have no handling for Intune or tamper
  protection. Catch the failure, report it as managed by policy, and say so in
  docs/windows.md.
- [ ] **W5.** An elevated run under a separate admin account writes per-user config,
  and reads HKCU `Lxss`, in the wrong profile. Winget installs pass no `--scope`
  (`:332`; `e3ece27` only retries `--scope machine` on `0x8A15007D`), so user-scope
  installers such as VS Code land there too. Fixed by A3.
- [ ] **W6.** kubectl pin `v1.37`. The maintained minors are now 1.36–1.38, and kubectl
  must stay within one minor of the cluster. Check `az aks get-versions` for the client
  clusters before moving to `v1.38`. With A1, pin per client repo instead.
- [ ] **W7.** The devcontainer is on `ubuntu-22.04` (`.devcontainer/Dockerfile`), and
  `docs/ubuntu.md:8` says "20.04 LTS or later", while CI tests 24.04. Move both to
  24.04.
- [ ] **W8.** CLAUDE.md's script table is about 2,460 of the file's 4,091 words. Move
  the reasoning to ADRs and keep one line per script.

### Low

- [x] **`wsl --install` hides the UNIX-username prompt.** Done 2026-12-20: the
  distro installs with `--no-launch`, and its exit code is checked. The
  `Test-Command wsl` half is still open. Original finding (raised to medium
  2026-12-09). `wsl --install -d … | Out-Null` at `:626` has no `--no-launch`, so on
  every fresh machine's first run the hidden prompt looks like a hang. Also,
  `Test-Command wsl` (`:603`) is always true on Windows 11, because of the inbox stub.
- [ ] **The window-pause check may fire in a normal terminal too** (unverified):
  `GetConsoleProcessList` returns 1 when the script runs in the session's own process.
  Setup also ends without `exit 0` (`:2123`), so a stale `$LASTEXITCODE` can leak into
  the wrapper (`:258`).
- [ ] **User PATH entries are stored expanded as `REG_SZ`,** flattening `%VAR%` entries.
  Two sites: the npm prefix (`:1645`) and OpenCode (`:1510`).
- [ ] **The PATH refresh is copy-pasted eight times in setup** (`:743`, `:1158`,
  `:1224`, `:1246`, `:1414`, `:1435`, `:1581`, `:1772`), besides bootstrap's
  `Update-SessionPath`. Copies after `Ensure-Node` drop fnm's multishell entry. Make it
  one helper in `common.ps1`.
- [ ] **The `irm | iex` bootstrap runs from mutable `main` as admin** (README:17,
  docs/windows.md:19). Pin a release tag. GitHub immutable releases (GA 2025-10) make a
  tag verifiable with `gh release verify`. The Nerd Font zip (`:529`) and
  `claude.ai/install.ps1` (`:1423`) are not hash-checked. Claude publishes a GPG-signed
  checksum manifest that could be used.
- [ ] **`grep -q` at the end of a pipe under `pipefail`** (found 2026-12-20 by
  shellcheck 0.11's SC2337, newer than CI's). `grep -q` exits at the first match. The
  command feeding it can then die of SIGPIPE, and with `pipefail` the whole pipeline
  counts as failed even though it matched. Sites: `setup-ubuntu.sh:855`, `:2011`,
  `:2026`, `:2056`, `:2193`, and `audit-ubuntu.sh:335`, `:535`. The outputs are small,
  so it rarely fires. Fix: compare a captured `$(...)`, or use `grep -c`. Pin the CI
  shellcheck version so new rules arrive on purpose.
- [ ] **`C:\DevDrives` inherits `C:\` permissions,** but the boot task mounts the VHDX
  as SYSTEM. Tighten its ACL.
- [ ] **The expandable VHDX never shrinks after files are deleted.**
  `cleanup-windows.ps1 -CompactDevDrive` now does it on demand, so only the docs need a
  pointer. Close this once documented.
- [ ] **`winget upgrade --all` can upgrade the app running the script** (pwsh)
  or a running Rancher Desktop (`update-windows.ps1:149`). Since
  [ADR 0027](../adr/0027-pwsh-7-required.md) update always runs in pwsh, so a pwsh
  release always hits this.
- [ ] **Dead code:** `Ensure-FontPackageRegistered` (`setup-windows.ps1:450`, no
  callers).
- [ ] **`Get-SetupConfig` executes the `$Config` right-hand side**
  (`audit-windows.ps1:124`). Use `HashtableAst.SafeGetValue()`.
- [ ] **Over-engineered for the value:**
  - The font machinery (`:375-575`, about 200 lines).
  - ~~The audit's 11 regex spot-checks of the WezTerm file.~~ Gone with WezTerm
    ([ADR 0026](../adr/0026-remove-wezterm.md)).
- [ ] **BitLocker:** on an Intune-managed PC the VHDX-backed `D:` is an unencrypted
  fixed data volume, and may fail a policy that requires encrypting fixed drives
  (unverified; check with IT).

### Follow-up review 2026-12-09

- [ ] **F5. Commit signing likely breaks inside dev containers** (unverified). Signing
  is on by default with a key-file `user.signingkey`. VS Code copies `.gitconfig` into
  the container but not the key, and there is no agent to forward (B6). Setup's last
  step still recommends "Reopen in Container" (`setup-ubuntu.sh:2622`). Fixed by the B6
  work ([ADR 0022](../adr/0022-ssh-key-for-signing-only-through-an-agent.md)). Verify it
  in a container once that lands.
- [ ] **F6. A `D:` that is not a Dev Drive is accepted silently.**
  `Ensure-DevDrivePackageCaches` only checks `Test-Path D:\` (`:1847`), and nothing
  calls `Get-Volume`. Caches can land on a card reader or an NTFS data disk. Warn in
  setup and the audit when `D:` isn't ReFS (see B11).
- [ ] **F7. Slow first runs.**
  - **Ubuntu:** `ensure_pkg` runs one `apt-get install` per package. That is 17 for
    `APT_PACKAGES`, plus about 12 more single calls. Install the missing ones in one
    call.
  - **Windows:** `Install-WingetPackage` runs one `winget list` per package, about 38
    per run. One listing up front would do. A3's `configuration.dsc.yaml` solves this
    on its own.
- [ ] **F8. Claude Code parity.** Partly done. `Ensure-ClaudeCode` now removes the
  winget package, but `Test-Command claude` still accepts an npm-prefix `claude`. The
  audit flags it, but setup doesn't migrate it the way `ensure_claude_code` does on
  Ubuntu.
- [x] **F10. A bar for new tools (D5).** Since the first review, T3 Code, OpenCode,
  1Password, the Edge launcher and the cleanup scripts went in. Each brings an install,
  update and audit path on up to three targets. Done 2026-12-20: the four-point bar is
  [ADR 0024](../adr/0024-bar-for-adding-a-tool.md), and CONTRIBUTING.md links to it.
  It applies to new tools and the T7 trims; existing tools are checked against it when
  they next need work.

## 3. Tool selection

Checked against upstream on 2026-12-20; see *Notes* for sources.

**Keep:** git, gh, delta, lazygit, ripgrep, fd, fzf, bat, jq, yq, zoxide, starship,
direnv, mise, kubectl, helm, k9s, kubectx, kubelogin, stern, sops, OpenTofu, azd, Azure
CLI, uv, atuin, Claude Code (native installer), pwsh 7, VS Code, PowerToys, 1Password
`op`, Rancher Desktop, `dotnet-install.sh`.

- **Rancher Desktop** stays. Docker Desktop is still paid above 250 employees or $10M
  revenue. Rancher 1.25 (2026-11) needs WSL kernel 6.18.58.1 or later, which
  `update-windows.ps1` already reaches with `wsl --update`. See `wslc` under *Watch*.
- **`dotnet-install.sh`** stays. Ubuntu's own packages still ship only the 1xx feature
  band, and the Microsoft feed no longer carries .NET for 24.04.
- **oh-my-zsh** stays (was *Rethink*). It still dominates by an order of magnitude
  (191k stars against antidote's 1.8k), and nothing has replaced it. Measure startup
  once (`zsh -i -c exit` with `zprof`). Act only if it is slow.

**Decide:**
- [x] **T1. WezTerm is stale (D4).** The last stable release is 20240203 (February 2024).
  Only nightlies have come out since. `main` is still pushed, but in spare time, and
  forks have appeared. Ghostty 1.4 has no official Windows build. Decided:
  [ADR 0023](../adr/0023-windows-terminal-default-wezterm-optional.md), then
  [ADR 0026](../adr/0026-remove-wezterm.md). Done:
  - [x] WezTerm removed instead of made optional. Existing installs stay.
  - [x] The default profile and font (plus scheme, cursor, bell, scrollback) merged
    into Windows Terminal's `settings.json` (`Ensure-WindowsTerminalSettings`), and
    audited key by key.
  - Dropped: the fragment. It cannot set those keys, and devbox adds no profiles.
- [ ] **T2. Codex channel.** Windows uses winget `OpenAI.Codex` (native, updated by
  `winget upgrade --all`). Ubuntu uses npm `@openai/codex`. OpenAI's standalone
  installer is now the primary channel on Linux. Move Ubuntu to it, or drop Codex if
  nobody uses it (F10).

**Replace:**
- [ ] **T3. fnm and the 12 GitHub-release installers → mise** (A1, D1,
  [ADR 0020](../adr/0020-tools-via-mise-on-both-platforms.md)). Volta is unmaintained
  and points to mise. fnm still works, but releases rarely. ADR 0004 is marked
  superseded when the Node move lands.
- [ ] **T4. pipx → uv.** Ubuntu installs pipx from apt only to run `pipx install uv`
  (`ensure_python`, `:2190-2202`). Install uv from its own installer, or from mise, and
  use `uv tool` for any Python CLIs.
- [ ] **T5. Global .NET tools → local manifests where per-repo.** .NET 10's
  `dnx` / `dotnet tool exec` runs a tool once and respects local manifests. Keep
  `linux-dev-certs` global. `dotnet-ef` belongs in each repo's manifest. For
  `dotnet-outdated`, .NET 10's `dotnet package list --outdated` covers the read-only
  use.

**Add:**
- [ ] **T6. `age`**, if sops is meant for age keys and not only Key Vault. sops + age,
  `op` and Key Vault complement each other: secrets in repos, personal secrets and app
  runtime respectively.

**Trim (optional, each removes an install, update and audit path):**
- [ ] **T7.** 7-Zip (Windows 11 extracts 7z and rar itself); glow, eza and yazi if
  unused; the Windows font detection machinery (see *Low*). With A1 most of their cost
  goes away. Without it, trim.

**Watch, no action now:**
- [x] **T8. Corepack is no longer bundled from Node 25.** Done 2026-12-20: the default
  moved to 26, and `ensure_node` installs `corepack` as a global (not enabled).
  Original note: Node 24 is fine. When
  `NODE_MAJOR_VERSION` moves to 26, add `npm i -g corepack` for repos that pin a
  pnpm/yarn version through `packageManager`. Check also whether 26 is LTS yet.
- **WSL containers (`wslc`).** GA in WSL 3.0.1 (2026-09) and needs no separate engine,
  but has no compose yet. It could replace Rancher Desktop for plain container use later.
- **`.wslconfig` defaults moved.** `autoMemoryReclaim` now defaults to `dropCache`, so
  our explicit setting is redundant but harmless. `sparseVhd` is still experimental and
  off by default; it no longer needs `--allow-unsafe` since WSL 3.0.2. ADR 0019 stands.
- **DSC v3 adoption.** It is low (548 stars). If A3 uses it, keep it to the package
  list, where `winget configure` is mature.
- **Gemini CLI** is being replaced by Google's Antigravity CLI. Not installed; leave it
  out.

**Considered and rejected:**
- **chezmoi** (the cross-platform dotfiles standard, 22.6k stars). Our dotfiles are
  generated from PARAMETERS (`render_devbox_rc`, managed profile blocks), and the audit
  diffs the render. chezmoi would replace that with templates, at no gain for a single
  shared config. Reconsider only if people need personal dotfiles on top.
- **Nix, devbox and Flox.** They don't run natively on Windows, and two install models
  is one too many.

## 4. Suggested order

1. ~~Quick fixes~~. Done 2026-12-20 on branch `stack-review-2026-12`:
   - Ubuntu: B4 `run_step`, B5 kubectl `/mnt/c`, B7.
   - Windows: B13 Starship guard, the B8 worst case (nvm uninstall after a failed
     migration), `wsl --install --no-launch`, bootstrap's unchecked clone.
2. **Scheduled CI** that runs `update-ubuntu.sh` and checks the pins against
   endoflife.date (A4). It gives step 4 a baseline.
3. ~~Decide D1–D5~~. Done 2026-12-20 (ADRs 0020–0024).
4. **mise on Ubuntu,** on a branch (A1, A2, T3, ADR 0020). Measure the lines removed.
   Check the CI rerun stays quiet and the audit can use `mise outdated`.
5. **Windows host scope** (A5, ADR 0021). Stop installing Node, Aspire and Functions,
   which shrinks everything after it.
6. **Windows split and mise on Windows:** a `configuration.dsc.yaml` for packages, a
   per-user script, and mise for the CLI tools (A1, A3, W5, F7, B8's helper).
7. **Windows Terminal as the default** (T1, ADR 0023). It can go in with step 6's
   per-user script.
8. **SSH and signing** (B6, F5, ADR 0022). Ubuntu done 2026-12-20. Windows, and WSL
   signing through the Windows agent, go with step 6.
9. Everything else as it comes up.

## 5. Done

| Item | What | When |
|---|---|---|
| B1 | `.gitattributes` with `* text=auto eol=lf` | `59f9554` |
| B2 | The reboot pass reports failed installs before exiting | `59f9554` |
| B3 | Font audit: skipped in the winget list, checked by face under "Managed config" | 2026-11-16 |
| B9 | No BOM in `.wslconfig` and Rancher `settings.json`; `.wslconfig` no longer rewritten every run | 2026-11-16 |
| W1 | `.wslconfig` merged key by key, `autoMemoryReclaim=dropcache`, `sparseVhd` left out ([ADR 0019](../adr/0019-wslconfig-merged-all-cpus-swap-reclaim.md)) | `149b829` |
| W2 | Rancher VM size no longer written (WSL shares one VM); `rdctl set` while it runs | `39752c1` |
| — | Defender exclusion targets come from each distro's `BasePath` under HKCU `Lxss` | 2026-11-16 |
| F1 | Two more StrictMode null-property reads | `b1f7bdc` |
| F2 | Generated zsh config written right after the zsh step | `b1f7bdc` |
| F3 | Dev Drive cache move runs before the app installs | `b1f7bdc` |
| F4 | `Ensure-VSCodeExtensions` refreshes PATH itself | `b1f7bdc` |
| F9 | `swap=8GB` always; WSL gets every logical CPU (ADR 0019) | `149b829` |
| — | Azure CLI on Ubuntu (`ensure_azure_cli`) | before 2026-12 |
| — | Rancher Desktop Kubernetes off on a fresh install ([ADR 0018](../adr/0018-rancher-desktop-kubernetes-off-by-default.md)) | `0a09e21` |

## Notes

- **2026-11-08:** the Windows findings come from a subagent review. B1, B2 and B3 were
  spot-checked against the code. Items marked *unverified* were inferred, not tested.
- **2026-12-20:** every open item was rechecked against `149b829` by two read-only
  passes, one Ubuntu and one Windows. The outside check was web research on the same
  day, with sources:
  - **mise:**
    - Releases: <https://github.com/jdx/mise/releases>
    - aqua backend verification: <https://mise.jdx.dev/dev-tools/backends/aqua.html>
    - Installing on Windows: <https://mise.jdx.dev/installing-mise.html>
  - **Volta (unmaintained):** <https://github.com/volta-cli/volta>
  - **DSC v3:** <https://devblogs.microsoft.com/powershell/announcing-dsc-v3-3-0/>
  - **`winget configure`:**
    <https://learn.microsoft.com/windows/package-manager/winget/configure>
  - **Dev Home retired:**
    <https://learn.microsoft.com/en-us/previous-versions/windows/dev-home/>
  - **WezTerm releases:** <https://github.com/wezterm/wezterm/releases>
  - **Ghostty 1.4:** <https://ghostty.org/docs/install/release-notes/1-4-0>
  - **Rancher Desktop 1.25:**
    <https://github.com/rancher-sandbox/rancher-desktop/releases/tag/v1.25.0>
  - **Docker Desktop licence:** <https://docs.docker.com/subscription/desktop-license/>
  - **WSL:**
    - Settings: <https://learn.microsoft.com/windows/wsl/wsl-config>
    - Releases: <https://github.com/microsoft/WSL/releases>
    - `wslc`:
      <https://devblogs.microsoft.com/commandline/wsl-container-is-now-available-for-public-preview>
  - **Immutable releases:**
    <https://github.blog/changelog/2025-10-28-immutable-releases-are-now-generally-available/>
  - **kubectl skew policy:** <https://kubernetes.io/releases/version-skew-policy/>
  - **Corepack:** <https://socket.dev/blog/node-js-tsc-votes-to-stop-distributing-corepack>
  - **.NET on Ubuntu:**
    <https://learn.microsoft.com/en-us/dotnet/core/install/linux-ubuntu-install>
  - **`dotnet tool exec`:**
    <https://learn.microsoft.com/dotnet/core/tools/dotnet-tool-exec>
  - **Claude Code setup:** <https://code.claude.com/docs/en/setup>
  - **Codex CLI:** <https://learn.chatgpt.com/docs/codex/cli>
  - **Gemini CLI:** <https://github.com/google-gemini/gemini-cli>

  Star counts come from the GitHub API on that day. Not verified: the details of
  WinGet 1.30, whether Codex updates itself, and the mise lockfile release notes, which
  were read through an aggregator.
