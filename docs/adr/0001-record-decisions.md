# 0001. Record decisions in docs/adr, kept current

- **Date:** 2026-12-20
- **Status:** Accepted
- **Former records:** 0001

## Context

Most of the reasoning behind this repo used to live in long code comments, commit
messages and the script table in CLAUDE.md. It was hard to find, and easy to undo a
decision without noticing it was one. An append-only log fixed that, but after 31
records a third of them were superseded or narrowed by later ones. To learn the
current rule you had to follow the chain.

## Decision

- `docs/adr/` holds one record per area of design. Each describes the decision **as it
  stands today**: context, decision, alternatives considered, consequences. Start from
  [template.md](template.md).
- When a decision changes, edit its record in place, update **Date**, and say what
  changed in the commit message. Git history keeps the earlier reasoning. A record
  that no longer applies is deleted.
- A new area gets the next free number. Numbers are never reused.
- Code comments and docs cite records as `ADR NNNN`.
- Work that is planned but not decided or built goes in [`docs/plans/`](../plans/).
  When a plan settles something, the matching record is written or updated in the
  same change.

## Alternatives considered

- **Append-only, immutable records:** a faithful history, but reading the current
  design meant following supersession chains, and git already keeps the history.
- **No records, reasoning in CLAUDE.md:** the file grew to 4,000 words and was loaded
  into every session.

## Consequences

- A change that goes against a record has to edit it, in the same PR.
- **Former records** on each record lists the old numbers it replaced. Code comments
  and commit messages from before 2026-12-20 cite those.
