# 0029. Commit signing is off by default; GIT_SIGN_COMMITS=true turns it on

- **Date:** 2026-12-20
- **Status:** Accepted. Supersedes the "`GIT_SIGN_COMMITS` stays on by default" point of
  [0022](0022-ssh-key-for-signing-only-through-an-agent.md). The rest of 0022 (HTTPS
  through GCM, and signing through an agent with a `key::` signing key) stands, and
  applies whenever signing is on.

## Context

[ADR 0022](0022-ssh-key-for-signing-only-through-an-agent.md) kept signing on by
default and gave the key a passphrase. In use, that turned out to cost more than it
gave:

- **Authentication is already covered.** GCM over HTTPS controls who can push to
  GitHub and Azure DevOps. A signature adds proof of who *wrote* a commit, which
  matters only when someone else with push access writes commits as you, or when a
  repo's branch protection requires signed commits.
- **Azure DevOps ignores signatures.** It neither verifies nor shows them, so for most
  client work signing adds nothing.
- **The passphrase has a running cost.** It has to be stored somewhere (1Password),
  typed after every WSL or Windows restart, and until then tools that commit without
  a terminal (T3 Code's agents, scripts) fail to commit.
- **Setup stopped to ask for it.** A first run on an existing machine paused at the
  `ssh-keygen -p` prompt for a feature nobody had asked for.

## Decision

- `GIT_SIGN_COMMITS` defaults to `false` in `setup-ubuntu.sh`.
- `ENSURE_SSH_KEY` and `ENSURE_SSH_AGENT` default to the value of `GIT_SIGN_COMMITS`.
  The key and the agent exist only for signing (0022), so with signing off setup makes
  no key, offers no passphrase, starts no `devbox-ssh-agent.service`, and the generated
  rc has no `SSH_AUTH_SOCK` block. Each can still be set on its own.
- **Turning it on later** is one variable: `GIT_SIGN_COMMITS=true bash setup-ubuntu.sh`
  (or set it in PARAMETERS). That runs everything 0022 describes: a key with a
  passphrase, the agent, `key::` in `user.signingkey`, the `ssh-sign` wrapper, and
  `commit.gpgsign`/`tag.gpgsign`.
- **Machines an earlier setup configured are left alone.** Setup does not unset
  `commit.gpgsign`, delete the key or stop the agent unit; turning signing off is the
  user's step (`git config --global --unset commit.gpgsign`, and `tag.gpgsign`).
- `audit-ubuntu.sh` reads `GIT_SIGN_COMMITS` from the environment first, then from
  setup's default. When it is on, the signing checks run as before. When it is off and
  `commit.gpgsign` is still true, it reports that as info, with both ways out.

## Alternatives considered

- **Keep signing on, store the passphrase in 1Password:** works, but still costs a
  prompt per restart and blocks unattended commits, for a benefit most repos here do
  not use.
- **Keep signing on with a key without a passphrase:** no prompts, but anyone who can
  read the key file signs as you, which defeats the point of signing.
- **Signing through the 1Password SSH agent:** still the most convenient way to sign
  where the 1Password app runs (see 0022). A candidate for when signing is turned on,
  not a reason to keep it on.
- **Turn signing off on existing machines too:** setup would be reverting a setting the
  user may rely on (a client's branch protection), silently.

## Consequences

- A new machine commits unsigned, and setup never asks for a passphrase.
- Repos whose branch protection requires signed commits reject pushes until the user
  sets `GIT_SIGN_COMMITS=true` and reruns setup. The docs say so.
- Setup's last lines say signing is off and how to turn it on.
- An environment override must be repeated for the audit
  (`GIT_SIGN_COMMITS=true bash audit-ubuntu.sh`), or set in PARAMETERS, like any other
  parameter.
