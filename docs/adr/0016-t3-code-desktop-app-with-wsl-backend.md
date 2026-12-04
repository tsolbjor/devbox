# 0016. T3 Code is the Windows desktop app, with its own server in WSL

- **Date:** 2026-12-04
- **Status:** Accepted

## Context

T3 Code (t3.codes) ships two things: a desktop app (winget `T3Tools.T3Code`) and a
CLI that runs a server, optionally as a background service (`t3 up`). Both default
to the same home, `~/.t3`.

On the first machine, a Windows CLI service (0.1.10, a `t3code-*` scheduled task)
had been installed beside the desktop app (0.1.13). The app refused to start ("This
T3 home is unavailable"), so T3 Code was used from a browser tab instead.
`setup-ubuntu.sh` also installed the CLI in WSL, and its service ran there
(`t3code.service`, on another port because Windows held 3773).

The code lives in WSL (`~/code`). Agents have to run there to see the same files,
toolchains and Git credentials as the developer. T3's install docs
(t3.codes/docs/install, "Windows Subsystem for Linux") describe the setup for this:
in the desktop app, select a WSL distro under **Settings → Sharing & access**, and
"T3 Code manages its own server runtime inside WSL automatically". The only thing
installed in the distro is the agent CLIs. The docs do not describe pairing the
app with a separately installed CLI server in WSL.

## Decision

Follow T3's documented setup.

- **Windows:** the desktop app is the only T3 Code install. `setup-windows.ps1`
  installs it with winget, then calls `Remove-T3CliService`. That function finds a
  scheduled task that runs `<home>\runtime\versions\<v>\t3.exe __service-launcher`
  and runs that exe's `uninstall --base-dir <home> --yes`. The uninstall keeps
  `userdata` (projects, threads, settings). `audit-windows.ps1` reports such a
  service as drift.
- **WSL:** no `t3`. `INSTALL_T3_CODE` defaults to `auto`, resolved by
  `resolve_auto_native` (as for the 1Password app), so the CLI is installed on
  native Ubuntu only. On WSL, `migrate_wsl_t3_cli` finds a CLI install left by an
  earlier setup (the `~/.local/bin/t3` launcher or the `t3code.service` user unit)
  and offers to run `t3 uninstall` (`MIGRATE_WSL_T3_CODE` = ask | yes | no).
  `audit-ubuntu.sh` drops `t3` from the expected CLIs on WSL and reports a leftover
  install. The agent CLIs (Claude Code, Codex) are installed in WSL as before.
- **The app's WSL setting is manual.** The distro is selected in the app's GUI once
  per machine; no script sets it.

## Alternatives considered

- **Pair the app with a CLI server in WSL (`t3 pair`).** This works over mirrored
  networking, but T3 documents pairing for other machines, not for WSL. It needs
  a service, a port and a token that the app's own WSL support makes unnecessary,
  and it would likely contend for the distro's `~/.t3` with the runtime the app
  manages there.
- **Use the browser UI against a CLI service.** This gives up the desktop app.
- **Give the app a separate `T3CODE_HOME` and keep the Windows service.** The app
  and the service would then keep separate threads, and nothing needs the service.

## Consequences

- The scripts install no `t3` command on Windows or on WSL. Native Ubuntu keeps
  it, and `update-ubuntu.sh` still runs `t3 update` there; on WSL that step finds
  nothing and skips.
- On WSL, the app installs and updates T3's server. The scripts do not track its
  version.
- A new machine needs one manual step: select the distro in the app.
- The leftover markers are matched in two places on each platform: the scheduled
  task command line on Windows, and the launcher and unit on WSL. If T3 changes
  them, update setup and audit together. If the app's own WSL runtime ever adds a
  `~/.local/bin/t3` or `t3code.service`, the WSL check would wrongly report it, and
  this ADR needs another look.
