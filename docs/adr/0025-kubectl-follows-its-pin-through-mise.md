# 0025. kubectl follows its pin through mise; a setup rerun moves it

- **Date:** 2026-12-20
- **Status:** Accepted. Supersedes the kubectl point of
  [ADR 0011](0011-reconcile-version-pins-explicitly.md).

## Context

[ADR 0011](0011-reconcile-version-pins-explicitly.md) kept kubectl off routine
reruns for one reason: Kubernetes' apt repo serves a single minor per source, so
installing a new pin *replaced* the old minor. `ensure_kubectl` therefore stayed
guarded on "present", and `update-ubuntu.sh --pins` rewrote the apt source after
asking. That guard was also the B5 bug: on WSL, Rancher Desktop's Windows kubectl
counted as present, and the pinned one was never installed.

Phase B of [ADR 0020](0020-tools-via-mise-on-both-platforms.md) moves kubectl to
mise. There, minors install side by side, and the version is a prefix in
`~/.config/mise/conf.d/devbox.toml`.

## Decision

- `KUBECTL_VERSION` is rendered as a mise version prefix (`v1.37` → `"1.37"`) in
  `MISE_TOOL_SPECS`.
  - `mise upgrade` (`update_mise_tools`) moves kubectl to the newest patch of that
    minor only.
  - A new pin is installed by the next `setup-ubuntu.sh` run, which prints it as `→`.
    The old minor stays installed beside it.
- `update-ubuntu.sh --pins` handles Node only.
- A client folder's `mise.toml` pins the kubectl its cluster needs, and that wins
  inside the folder. The devbox pin is the default everywhere else.
- `audit-ubuntu.sh` still compares the active kubectl with the pin. The fix it
  suggests is a setup run.

## Alternatives considered

- **Keep `--pins` for kubectl, and leave setup writing the old version until it is
  run.** This would need the rendered file to depend on what is installed, which
  breaks the pure render the audit diffs against.
- **Leave kubectl on apt.** That keeps the B5 class of bug and the per-minor apt
  source, and loses the per-folder pin.

## Consequences

- Bumping `KUBECTL_VERSION` reaches every machine on its next setup run, not after a
  separate opt-in. The pin moves one minor at a time, and kubectl's skew policy
  allows one minor either side of the cluster, so this matches how the pin has
  always been bumped.
- Anyone who needs an older kubectl for a cluster pins it in that client's folder.
- Node and .NET are unchanged: Node's default still moves only through `--pins`, and
  .NET SDKs still install side by side.
