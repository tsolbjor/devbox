# 0024. A tool must clear a bar before it goes into devbox

- **Date:** 2026-12-20
- **Status:** Accepted

## Context

Between the first stack review (2026-11-08) and its revision (2026-12-20), T3 Code,
OpenCode, 1Password, the Edge launcher and the cleanup scripts went in. Most of the
review's own items stayed open. The scripts grew from about 6,000 lines to 8,900.

Each tool brings an install path, often an update path, and audit code, on up to three
targets (Windows, WSL, native Ubuntu). It also brings platform-specific handling that
someone has to keep working. Nothing decided what a tool had to justify before taking
that on.

## Decision

A new tool goes in only if all four hold:

1. **Someone uses it weekly.** Being nice to have isn't enough.
2. **It updates itself, or a generic updater covers it.** That means apt, winget, mise
   ([ADR 0020](0020-tools-via-mise-on-both-platforms.md)), or a vendor installer that
   updates itself. No new hand-written `update_*` / `Update-*` function.
3. **It needs no special audit code.** The generic inventory (winget, apt, mise, npm,
   dotnet tools) must cover it.
4. **If only some people use it, it is optional and off by default,** through a
   PARAMETERS / `$Config` flag.

An exception is allowed when the pull request explains why and records the decision in
an ADR. That is how the native installers for Claude Code and OpenCode got in.

The bar applies to new tools and to the optional trims listed as T7 in the
[review plan](../plans/2026-11-08-stack-review.md). Existing tools are not re-reviewed
in bulk. They are checked against the bar when they next need work.

## Alternatives considered

- **Re-review every existing tool against the bar now:** a large one-off effort,
  while the mise move (ADR 0020) already removes most of their cost.
- **Only rule 2:** stops the growth of updaters, but not the growth of tools nobody
  uses.

## Consequences

- Proposals for new tools are short: the PR names who uses the tool and which channel
  updates it.
- Some tools will stay out that someone would like. They can still be installed by
  hand, or in a personal `mise.toml`.
- CONTRIBUTING.md links to this record.
