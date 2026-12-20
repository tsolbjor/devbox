# 0022. Git authenticates over HTTPS; the SSH key signs commits, through an agent

- **Date:** 2026-12-20
- **Status:** Accepted. Not implemented yet; tracked as B6 and F5 in the
  [2026-11-08 review plan](../plans/2026-11-08-stack-review.md).

## Context

- **WSL:** `ensure_ssh_key` creates an ed25519 key with no passphrase (`-N ""`).
  `ensure_git_signing` uses it for signing by default (`GIT_SIGN_COMMITS=true`, with
  `user.signingkey` set to the key file's path). No ssh-agent is set up, and the same
  key is also meant for logging in to Git hosts.
- **Windows:** setup enables the OpenSSH `ssh-agent` service, but Git uses its bundled
  `ssh.exe`, which never talks to that agent, because no `core.sshCommand` is set.
- **Dev containers:** VS Code copies `.gitconfig` into the container but not the key
  file, so signing there most likely fails. Setup's last step recommends "Reopen in
  Container".
- **HTTPS authentication is already solved.** The Windows Git Credential Manager
  handles GitHub and Azure DevOps on both sides
  ([ADR 0008](0008-windows-gcm-for-wsl-https.md)).

## Decision

- **Authentication:** Git authenticates over HTTPS through GCM only. Setup and the docs
  stop presenting the SSH key as a login key. Remotes that already use `git@` keep
  working, and nothing rewrites them.
- **Signing:** the SSH key is used for signing only, and always through an agent.
  - **Agent:** on WSL and native Ubuntu, a systemd user ssh-agent with a fixed
    `SSH_AUTH_SOCK`, exported by the generated rc. On native Ubuntu with a desktop, the
    session's own agent is used when there is one.
  - **Signing key:** `user.signingkey` holds the public key itself (`key::ssh-ed25519
    …`), not a file path. Git then signs with whichever agent holds the key: the local
    one, or the one VS Code forwards into a dev container.
- **New keys** get a passphrase. Setup asks for it interactively, and a run with no
  terminal makes no key.
- **Existing keys without a passphrase** are offered `ssh-keygen -p`
  (`ADD_SSH_KEY_PASSPHRASE=ask|yes|no`, through the same `confirm_migrate` as the other
  migrations). They are never changed silently.
- **Windows:** Git uses the OpenSSH agent the setup already enables
  (`core.sshCommand=C:/Windows/System32/OpenSSH/ssh.exe`, and Windows' `ssh-keygen` for
  `gpg.ssh.program`), and signs with the same `key::` form.
- `GIT_SIGN_COMMITS` stays on by default.

## Alternatives considered

- **An agent for both authentication and signing:** keeps two auth paths for the same
  hosts, when GCM already covers them.
- **Signing off by default:** the simplest option, but it gives up verified commits,
  which some clients require.
- **Signing through the 1Password SSH agent:** good where the 1Password app runs. It
  ties signing to one vendor's app, though, and on WSL it needs a bridge to the Windows
  app. It stays possible as a personal override.

## Consequences

- Signing works inside dev containers through VS Code's agent forwarding, as long as
  the agent is unlocked.
- After each WSL or Windows sign-in, the first signed commit asks for the passphrase
  once (`ssh-add`). The docs say how to load the key into the agent.
- The audit checks: an agent is reachable, the signing key is loaded or loadable, and
  `user.signingkey` uses the `key::` form.
- The comment in `setup-windows.ps1` that claims WSL agent forwarding is removed. That
  forwarding never existed.
