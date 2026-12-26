# 0003. Detect WSL from WSL_DISTRO_NAME or /run/WSL, never /proc/version

- **Date:** 2026-12-20
- **Status:** Accepted
- **Former records:** 0009

## Context

The Ubuntu scripts run inside WSL, on native Ubuntu and in containers (CI). The
Windows-facing steps (`/etc/wsl.conf`, the Windows Git Credential Manager, the Git
identity from Windows, the Rancher Desktop docker check, the `op.exe` and Edge
launchers) must not run outside WSL. `/proc/version` says "microsoft" inside a
container on a WSL host too, so it misdetects containers as WSL.

## Decision

- `detect_devbox_env` resolves `DEVBOX_ENV=auto` to `wsl` when `WSL_DISTRO_NAME` is set
  (sudo drops it) or `/run/WSL` exists, and to `native` otherwise. A container is
  always native.
- Settings default to `auto` and follow it: `resolve_auto` for WSL-only steps
  (`CONFIGURE_WSL_CONF`, `USE_WINDOWS_GCM`), `resolve_auto_native` for native-only ones
  (the T3 Code CLI; the 1Password app also needs a desktop, the T3 Code service a
  machine without one, and Docker Engine systemd as PID 1). A desktop means an
  enabled display manager (`/etc/systemd/system/display-manager.service`), not
  `systemctl get-default`: Ubuntu Server and WSL report `graphical.target` without one. New WSL-only steps are guarded with `on_wsl`.
- `INSTALL_QEMU_GUEST_AGENT=auto` follows the hypervisor's agent port
  (`/dev/virtio-ports/org.qemu.guest_agent.0`), not the virtualisation type: a KVM or
  Proxmox VM without the agent option has nothing for the agent to talk to, and the
  port never reaches a container or WSL.
- `setup-ubuntu.sh --detect-env` prints the result, so the audit uses the same logic.
- The generated shell config stays environment-free: WSL-only lines check
  `WSL_DISTRO_NAME` when the shell starts ([ADR 0004](0004-generated-shell-config.md)).

## Alternatives considered

- **`/proc/version` or `uname -r`:** wrong inside containers on a WSL host.

## Consequences

CI runs the container job once per `DEVBOX_ENV` (`native`, and `wsl` forced) to cover
both paths.
