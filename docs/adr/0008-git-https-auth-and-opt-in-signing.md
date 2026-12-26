# 0008. Git logs in over HTTPS through GCM; commit signing is opt-in, on Ubuntu only

- **Date:** 2026-12-20
- **Status:** Accepted
- **Former records:** 0008, 0022, 0029, 0031

## Context

- Azure DevOps clients mostly hand out HTTPS remotes and authenticate with Entra.
  Signing in on both sides of the WSL boundary, or keeping PATs in plain text, is worse
  than one shared login.
- An SSH key used to do both login and signing, with no passphrase and no agent. VS
  Code copies `.gitconfig` into a dev container but not the key file, so signing broke
  there.
- Signing only proves who *wrote* a commit. Azure DevOps neither verifies nor shows
  signatures. A passphrase must be typed after every restart, and until then tools
  that commit without a terminal (T3 Code's agents, scripts) fail.

## Decision

- **Authentication:** HTTPS only. On WSL (`USE_WINDOWS_GCM=auto`),
  `ensure_git_credential_manager` sets `credential.helper` to Git for Windows'
  `git-credential-manager.exe`. `useHttpPath=true` is scoped to `dev.azure.com`; set
  globally it makes GCM store a GitHub credential per repository. Native Ubuntu sets
  nothing by default; `gh auth login` covers GitHub. Existing `git@` remotes keep
  working.
- **Azure Repos on native, opt-in** (`AZURE_REPOS_AZ_AUTH=true`): a generated helper,
  `~/.local/bin/git-credential-azrepos`, scoped to `https://dev.azure.com` and
  `https://*.visualstudio.com`, hands git a token from `az account get-access-token`.
  Git then signs in as the folder's az login (a service principal on a headless
  machine, [ADR 0006](0006-per-folder-env-with-mise.md)), with no secret stored.
  Every other host keeps its own host-scoped helper (`gh`, `glab`, a token).
- **Signing is off by default** (`GIT_SIGN_COMMITS=false`), and `ENSURE_SSH_KEY`
  follows it: the SSH key exists only to sign.
- **With `GIT_SIGN_COMMITS=true`**, `setup-ubuntu.sh` does the minimum git needs:
  - an ed25519 key with a passphrase, created only in a terminal;
  - `gpg.format ssh`, `user.signingkey = key::<public key>`, `commit.gpgsign` and
    `tag.gpgsign`, plus an `allowed_signers` file so your own signatures verify.

  Git signs through whatever agent the session has: `eval "$(ssh-agent -s)"; ssh-add`,
  the desktop session's agent on native Ubuntu, or the 1Password SSH agent. The `key::`
  form lets a dev container sign through VS Code's forwarded agent.
- **Existing machines are left alone.** Setup never unsets `commit.gpgsign` or deletes a
  key, nor the `devbox-ssh-agent.service` unit, `ssh-sign` wrapper and gitconfig include
  an earlier setup wrote. The audit reports signing still on as info.
- **Windows doesn't sign.** Setup sets no `core.sshCommand` or `gpg.ssh.program`.
  Commits are made in WSL ([ADR 0009](0009-windows-host.md)).

## Alternatives considered

- **Signing on by default:** a passphrase prompt per restart and blocked unattended
  commits, for a benefit most repos here don't use. **Without a passphrase:** anyone who
  reads the key file signs as you.
- **A devbox-managed agent** (a systemd user unit, `SSH_AUTH_SOCK` in the rc, a signing
  wrapper that finds it for tools that never read the rc, and a passphrase migration):
  built and used until 2026-12. About 200 lines for an opt-in feature; the session's
  agent does the job.
- **Sign in WSL through the Windows OpenSSH agent over a relay:** one `ssh-add` would
  outlast a WSL restart, but it adds a third-party relay for an opt-in feature.
- **The 1Password SSH agent:** convenient where the app runs, but vendor-bound and
  needs a bridge on WSL. It stays open as a personal setup.
- **SSH for authentication too:** two auth paths for hosts GCM already covers.

## Consequences

- WSL depends on Git for Windows being installed, which `setup-windows.ps1` does.
- A repo whose branch protection requires signed commits rejects pushes until the user
  sets `GIT_SIGN_COMMITS=true` and reruns setup.
- With signing on, a commit fails until the key is in an agent, and tools that commit
  without a terminal (T3 Code's agents) can't load it. Load it once per session.
- Signing inside a dev container through the forwarded agent is not yet verified.
