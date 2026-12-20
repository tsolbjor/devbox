# Keeping a machine current

Once a machine is set up, two kinds of script look after it: the `update-*`
scripts refresh what is installed, and the `audit-*` scripts report where the
machine has drifted from what setup would produce.

## Keeping up to date

Two maintenance scripts refresh an already-provisioned machine — they install
nothing new, only upgrade what's there. Safe to rerun anytime.

```powershell
# Windows — as Administrator: OS updates, Defender defs, Store apps, WSL,
# winget upgrade --all
.\update-windows.ps1
```

```bash
# Ubuntu (WSL or native): apt upgrade, then the CLI tools and Node from mise in one
# `mise upgrade` (kubectl, gh, k9s, starship, …; Node to its newest patch),
# OpenCode, T3 Code, the .NET SDKs (newest feature band per major), npm globals,
# pipx tools. Use --skip-<step> to opt out (--skip-mise-tools for the mise ones).
bash update-ubuntu.sh
```

Toggle individual steps in each script's `PARAMETERS` block (or via `--skip-*`
flags / env vars on Ubuntu).

**Per-user winget installs** (devtunnel, apps you installed yourself, …) cannot be upgraded from
an elevated session. So when `winget upgrade --all` fails, `update-windows.ps1`
retries every package that still has an upgrade pending as you, without
elevation, through a one-off scheduled task it removes afterwards. Whatever is
still pending after that (or when the task cannot run because the elevated
account is not the one signed in) fails the step and is listed with the
`winget upgrade --id <id> -e` to run by hand.

## Detecting drift

Over time a machine accumulates apps and config the setup process doesn't know
about. The `audit-*` scripts report that drift — **read-only, they change
nothing** (bar `audit-windows.ps1 -Triage`, which edits only its own ignore
list) — and derive "expected" state by parsing the setup scripts themselves,
so they can't fall out of sync with what setup actually does.

```powershell
# Windows: winget apps / VS Code extensions not in (or missing from) setup,
# winget packages setup replaced, plus managed-config drift (Nerd Font,
# Windows Terminal, PowerShell profiles, .wslconfig, cache env vars, Git)
.\audit-windows.ps1
```

```bash
# Ubuntu (WSL or native): expected CLIs, the mise tool list (and any older copy shadowing
# one), managed rc blocks, starship.toml, /etc/wsl.conf (WSL), Git, default shell,
# version pins, plus extra snap/pipx/npm/dotnet apps
bash audit-ubuntu.sh              # add --apt-extras / --local-bin for noisier checks
```

Setup installs no .NET on Windows, but winget's `Microsoft.DotNet.SDK.<major>`
packages and Visual Studio do, and neither removes old feature bands or
out-of-support majors. When `dotnet` is on the PATH, the audit points to
`dotnet sdk check`, Microsoft's own report of what is outdated or out of support;
remove with `winget uninstall --id Microsoft.DotNet.SDK.<major> --version <v>` after
checking that no repo's `global.json` pins it. On Ubuntu, `update-ubuntu.sh`
already prunes replaced patches in `~/.dotnet`.

Each finding prints a two-way reconcile hint: how to **fix** the drift (rerun
setup, install/uninstall) and, for unexpected apps, how to **adopt** it into
setup (add to a `$Config` array / `APT_PACKAGES` / an `ensure_*` step) — so the
report doubles as a worklist for updating the setup scripts.

## Freeing disk space

The `cleanup-*` scripts by default clear only what tools fill again on their
own. Anything that cannot come back needs its own flag. They list each item with
its size, say what deleting it costs, and ask `[y/N]` first. `--yes` / `-Yes`
answers yes to every prompt. `--dry-run` / `-DryRun` only lists. Without a
terminal, nothing is deleted.

```bash
# Ubuntu (WSL or native): npm/npx and NuGet caches, JetBrains caches/ and index/
# (never Local History), ~/.cache/{puppeteer,pip,go-build,yarn}, mise's download cache, uv,
# apt's .deb archive
bash cleanup-ubuntu.sh
bash cleanup-ubuntu.sh --docker   # also stopped containers, unused images, build cache (never volumes)
```

```powershell
# Windows, as Administrator: npm/NuGet caches on C: that the Dev Drive relocation
# replaced, superseded Windows components
.\cleanup-windows.ps1
.\cleanup-windows.ps1 -TempFiles -RecycleBin   # also these; neither can be undone
.\cleanup-windows.ps1 -Compact          # shut WSL down, shrink every WSL disk image
.\cleanup-windows.ps1 -CompactDevDrive  # detach D:, shrink the Dev Drive's VHDX
```

**Space freed inside WSL does not reach C: by itself.** Ubuntu and Rancher
Desktop (and Docker's images with it) each keep their files in an `ext4.vhdx`
that grows and never shrinks. Clean inside first, then compact from Windows:
`cleanup-ubuntu.sh --docker`, then `cleanup-windows.ps1 -Compact`. Compacting
shuts down every distro and Rancher Desktop, so save your work in them first.
Compacting loses no data; it only shrinks the image file.
The Dev Drive's VHDX works the same way. `-CompactDevDrive` detaches D: for the
few minutes compacting takes, so close what uses it.

What does not come back by itself, even from the default run:

| Item | What you lose |
|---|---|
| Docker images no container uses (`--docker`) | Pull them again; images you built locally need rebuilding |
| Stopped Docker containers (`--docker`) | Anything written inside the container, not to a volume |
| Superseded Windows components | You can no longer roll back to them; installed updates stay uninstallable |
| Old temp files (`-TempFiles`) | Mostly leftovers, but apps keep recovery files there too |
| Recycle Bin (`-RecycleBin`) | The deleted files, for good |

`hiberfil.sys` is reported, never changed. `powercfg /h /type reduced` shrinks
it and keeps Fast Startup, while `powercfg /h off` removes it along with
hibernation. Why the scripts are built this way: [ADR 0012](adr/0012-disk-dev-drive-and-wsl.md).

## Version pins

`setup-ubuntu.sh` pins the .NET SDK, kubectl and Node major versions. The audit
reports any gap. For Node, a rerun never moves the default out from under you:
reconciling it is an explicit step
([ADR 0005](adr/0005-tools-and-version-pins.md)):

```bash
bash update-ubuntu.sh --pins      # asks first; --pins-yes to accept
```

- **.NET** needs no flag: SDKs install side by side, so a plain
  `bash setup-ubuntu.sh` adds the pinned SDK and leaves the old one in place.
- **Node** comes from mise, and the pin is only its
  *default*, kept in `~/.config/mise/conf.d/node.toml`. A project's `.nvmrc` /
  `.node-version` wins inside that directory. A setup rerun leaves the default
  where it is and warns; `--pins` installs the pinned major and makes it the
  default. npm globals live in `~/.local`, shared by every Node version, so they
  survive both.
- **kubectl** comes from mise, with the pin as a version prefix: `update-ubuntu.sh`
  keeps it on that minor's newest patch, and a new pin installs beside the old minor
  on the next `bash setup-ubuntu.sh` ([ADR 0005](adr/0005-tools-and-version-pins.md)).
  A client folder's own `mise.toml` can pin the kubectl its cluster needs.

## Silencing what is neither

Most machines carry software that is neither drift nor setup-worthy — 1Password,
Office, a browser, the runtime redistributables other installers drag in. There
is no honest `fix:` or `adopt:` for those, and left unanswered they bury the
findings that matter. Both audits take an ignore list for exactly that third
answer, and Windows can fill it interactively:

```powershell
.\audit-windows.ps1 -Triage
```

This walks each category of *Extra* finding through a checkbox picker (`↑`/`↓`,
`Space` to tick, `A`/`N` for all/none, `Enter` to confirm, `Esc` to skip) and
folds what you ticked into `$Config.Ignore` in `audit-windows.ps1` itself. It is
the one mode that writes anything — and only to that file, so the change lands in
git where you can read it before committing. Nothing on the machine is touched.

`$Config.Ignore.Patterns` takes regexes for families that would otherwise need a
dozen literal entries each; it ships pre-seeded with the VC++ / WindowsAppRuntime
/ UI.Xaml runtimes. On Ubuntu the same lists are the `IGNORE_*` variables at the
top of `audit-ubuntu.sh` (space-separated; `IGNORE_PATTERNS` holds regexes),
edited by hand — there is no `--triage` there yet.
