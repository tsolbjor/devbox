# 0011. Rancher Desktop (moby) is the container engine; Kubernetes starts off

- **Date:** 2026-12-20
- **Status:** Accepted (the original engine choice was recorded after the fact)
- **Former records:** 0013, 0018

## Context

Containers are needed on the Windows host and inside WSL. Docker Desktop needs a paid
subscription above 250 employees or $10M revenue. A second `dockerd` inside WSL
competes with the host engine for the socket.

k3s holds memory in the WSL VM all day, while most work targets remote AKS clusters.
Enforcing Kubernetes on every setup run undid a user's choice and restarted the backend.
Setup can't tell a fresh install from `settings.json`: Rancher Desktop writes it on
first start, with the first-run dialog preset to Kubernetes on.

## Decision

- `setup-windows.ps1` installs Rancher Desktop with the moby engine, merged into its
  `settings.json` (or through `rdctl set` while it runs), never replaced. No memory or
  CPU settings: Rancher shares the WSL VM, which `.wslconfig` sizes
  ([ADR 0012](0012-disk-dev-drive-and-wsl.md)).
- `setup-ubuntu.sh` installs no engine on WSL: `docker_check` expects Rancher's WSL
  integration, and the audit flags shadow apt or snap `dockerd` installs.
- **Native Ubuntu** gets Docker Engine (`INSTALL_DOCKER_ENGINE=auto`): docker-ce, buildx
  and compose from Docker's apt repo, the service enabled, the user in the `docker`
  group. Rancher Desktop for Linux needs a desktop session, and a headless VM (Proxmox)
  has none. `auto` requires systemd as PID 1, so containers (CI) get no engine. A
  `docker` from elsewhere (Rancher Desktop, Podman, `docker.io`) is left alone.
- **Kubernetes:** `Ensure-RancherDesktopDefaults` writes Rancher's "defaults" deployment
  profile under `HKCU\Software\Policies\Rancher Desktop\Defaults` with
  `kubernetes.enabled = false` (`kubernetesDefault`). Rancher reads it only with no saved
  settings, so on a first run or after a reset. After that the user decides;
  `kubernetesEnabled` (`$null` by default) enforces a value on every run only when set.

## Alternatives considered

- **Docker Desktop:** licence cost. **Docker CE inside WSL:** fights Rancher for the socket.
- **Ubuntu's `docker.io` on native:** lags upstream and ships no buildx or compose v2.
  **Rootless docker on native:** no privileged containers or ports below 1024, and more
  state to keep idempotent; the `docker` group is root-equivalent, which is the trade
  Docker's own post-install steps make.
- **Enforce Kubernetes off on every run:** repeats the original problem the other way.
- **A locked profile:** takes the toggle away. **A marker file:** existing machines would
  get Kubernetes turned off once.
- **kind or k3d per project:** still fine; Rancher's k3s stays one click away.
- **`wslc` (WSL containers):** no compose yet. Worth another look later.

## Consequences

- Turn Kubernetes on with Preferences → Kubernetes or `rdctl set --kubernetes.enabled=true`.
- An admin (HKLM) profile from IT overrides the user one; setup warns when it finds one.
  The profile survives uninstall and reset by design.
- Whether the defaults profile skips Rancher's first-run dialog hasn't been checked on a
  real first start.
