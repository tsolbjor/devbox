# 0002. Idempotent scripts, audits that parse setup, and a bar for new tools

- **Date:** 2026-12-20
- **Status:** Accepted
- **Former records:** 0002, 0024

## Context

A developer machine is set up once and then lives for years. Scripts that only work
on a blank machine are useless after day one, and a separate list of what *should*
be installed drifts away from what setup actually installs.

Each tool also costs an install path, often an update path and audit code, on up to
three targets (Windows, WSL, native Ubuntu). Between November and December 2026 the
scripts grew from about 6,000 to 8,900 lines, mostly from new tools.

## Decision

- **Idempotent.** Every step is an `ensure_*` / `Ensure-*` function: check the current
  state, skip if it is already right, act and report if it is not (`✓` / `→` / `⚠`).
  Every script is safe to rerun.
- **One list of what is expected.** `audit-ubuntu.sh` and `audit-windows.ps1` are
  read-only and derive the expected state by parsing the setup scripts: the
  `APT_PACKAGES` array, `ensure_pkg` / `ensure_command` / `ensure_dotnet_tool` calls and
  the rendered mise config on Ubuntu; the `$Config` hashtable (AST) and literal `-Id` /
  `npm install -g` calls on Windows. Generated files (rc files, the mise config, Windows
  Terminal keys) are diffed against a render of them.
- **CI proves it.** `setup-ubuntu.sh` runs twice in a blank `ubuntu:24.04` container
  per `DEVBOX_ENV`. The second run must print no `→`, and the audit must find no drift,
  before and after `update-ubuntu.sh`. CI also runs weekly, because almost everything
  floats on `latest` and breaks with upstream releases rather than commits.
- **The bar for a new tool.** It goes in only if all four hold:
  1. Someone uses it weekly.
  2. It updates itself, or a generic updater covers it (apt, winget, mise, or a
     vendor installer that self-updates). No new hand-written `update_*` / `Update-*`.
  3. It needs no special audit code: the generic inventory (winget, apt, mise, npm,
     dotnet tools) covers it.
  4. If only some people use it, it is optional and off by default.

  An exception needs a reason in its PR and a record here (that is how the native
  installers in [ADR 0007](0007-agent-tools-from-vendor-installers.md) got in).
  Existing tools are checked against the bar when they next need work, not in bulk.
- **Migrations are temporary.** Moving machines off an older setup (another Node
  manager, apt copies of tools that moved to mise) is done by asking, once. When the
  known machines are past it, the migration and its leftover checks in the audit are
  deleted. The rc-file migration is the exception: CI pins it with fixtures.
- **The audit reads what setup would do, not how.** For anything setup decides at run
  time (flags, `auto` settings, the environment) the audit asks setup
  (`--detect-env`, `--expected-clis`, the `--render-*` flags) rather than re-deriving it.

## Alternatives considered

- **A separate manifest of expected state:** two lists that drift apart.
- **Keeping every migration forever:** each one costs setup and audit code on every
  run, for machines that no longer exist.
- **Re-reviewing every existing tool against the bar at once:** a large one-off,
  while the move to mise already removed most of their cost.

## Consequences

- Setup must keep the parsed things literal (`ensure_dotnet_tool <pkg> <cmd>`, the
  `APT_PACKAGES` array, `$Config` and `-Id`). Renaming `$Config` keys or the package array
  breaks the audit, so change both together.
- The Windows scripts have no end-to-end CI. They are tested by running setup twice on
  a real machine.
- Some tools stay out that someone would like. They can be installed by hand, or in a
  personal `mise.toml`.
