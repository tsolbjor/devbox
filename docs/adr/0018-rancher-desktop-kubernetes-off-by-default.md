# 0018. Rancher Desktop starts with Kubernetes off; after that the user decides

- **Date:** 2026-12-09
- **Status:** Accepted

## Context

[ADR 0013](0013-rancher-desktop-container-engine.md) set Rancher Desktop up with
Kubernetes enabled, and `Ensure-RancherDesktopConfig` enforced that on every run of
`setup-windows.ps1`, through `rdctl set` while Rancher Desktop ran or in its
`settings.json` otherwise. Two problems followed:

- k3s holds memory in the WSL VM all day, shared with containers and builds, while
  most work targets remote clusters (AKS through kubelogin). Rancher Desktop installs
  `kubectl`, `helm` and the docker CLI whether Kubernetes is on or not.
- Turning Kubernetes off in Rancher Desktop was undone by the next setup run, which
  also restarted the backend. That breaks the rule that reruns don't move what an
  existing machine runs.

Setup cannot tell a fresh install from an existing one through `settings.json`.
Rancher Desktop writes that file on its first start, and the first-run dialog
presets Kubernetes on, so the file is already there by the time setup could look.

## Decision

`Ensure-RancherDesktopDefaults` writes Rancher Desktop's own **"defaults"
deployment profile** under `HKCU\Software\Policies\Rancher Desktop\Defaults`, with
`kubernetes\enabled` set to `$Config.RancherDesktopConfig.kubernetesDefault`
(`$false`), `containerEngine\name`, and the profile `version` (0x12) if it is not
already set. Rancher Desktop reads that profile only when it has no saved settings,
that is on a first run or after a factory reset. It changes nothing on a machine that
is already set up.

`kubernetesEnabled` now defaults to `$null`, which leaves Kubernetes alone.
`$true` or `$false` still enforce it on every run, as before. `audit-windows.ps1`
reports profile drift, reports a mismatch only when `kubernetesEnabled` is set, and
otherwise shows the current state as information.

## Alternatives considered

- **Enforce `$false` on every run.** It would turn Kubernetes off on machines where
  it is wanted, and repeat the original problem with the opposite value.
- **A "locked" profile.** It would take the toggle away from the user.
- **A devbox marker file recording that the default was applied once.** Existing
  machines have no marker, so each would get Kubernetes turned off once.
- **kind or k3d instead of Rancher's k3s.** These are still good choices for each
  project. Rancher's k3s stays one click away for anyone who wants it.

## Consequences

- A fresh install starts without k3s. Turn it on with Preferences → Kubernetes or
  `rdctl set --kubernetes.enabled=true`.
- Setup now writes under `HKCU\Software\Policies`, which needs elevation, and setup
  already has it. An admin-context (HKLM) profile from IT overrides this one, and
  setup warns when it finds one.
- Because the defaults profile supplies values, Rancher Desktop may skip the
  first-run dialog. This has not been checked on a real first start yet.
- The profile survives an uninstall or a factory reset by design, which is why a
  reset also comes back with Kubernetes off.
