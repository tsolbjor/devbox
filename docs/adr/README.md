# Architecture decision records

Why devbox is built the way it is. One record per area of design, each describing the
decision as it stands today. See [0001](0001-record-decisions.md) for how they work.

## Changing one

- **A decision changes:** edit its record in place, update **Date**, and say what
  changed in the commit. Git history keeps the earlier reasoning.
- **A new area:** copy [template.md](template.md) to `NNNN-short-title.md` with the next
  free number, and add a row below. Numbers are never reused.
- **No longer applies:** delete the record and its row.

Work that is planned but not decided or built goes in [../plans/](../plans/).

## Index

| # | Decision |
|---|---|
| [0001](0001-record-decisions.md) | Record decisions in docs/adr, kept current |
| [0002](0002-idempotent-scripts-and-parsed-audits.md) | Idempotent scripts, audits that parse setup, and a bar for new tools |
| [0003](0003-detect-wsl-vs-native.md) | Detect WSL from `WSL_DISTRO_NAME` or `/run/WSL`, never `/proc/version` |
| [0004](0004-generated-shell-config.md) | Generate the shell config; Starship is the only prompt, oh-my-zsh a framework only |
| [0005](0005-tools-and-version-pins.md) | Ubuntu's tools come from mise, .NET from `dotnet-install.sh`; pins move only on purpose |
| [0006](0006-per-folder-env-with-mise.md) | Per-folder environment with mise on both platforms; direnv kept for repos' own `.envrc` |
| [0007](0007-agent-tools-from-vendor-installers.md) | Claude Code, OpenCode and T3 Code come from their vendors' own channels |
| [0008](0008-git-https-auth-and-opt-in-signing.md) | Git logs in over HTTPS through GCM; commit signing is opt-in, on Ubuntu only |
| [0009](0009-windows-host.md) | The Windows host runs the terminal, GUI apps and Azure CLIs, from one pwsh 7 script on winget |
| [0010](0010-windows-terminal.md) | Windows Terminal is the terminal; setup merges its keys into `settings.json` |
| [0011](0011-rancher-desktop.md) | Rancher Desktop (moby) is the container engine; Kubernetes starts off |
| [0012](0012-disk-dev-drive-and-wsl.md) | A Dev Drive at `D:`, a merged `.wslconfig`, and cleanup scripts that ask |

Records before 2026-12-20 were an append-only log of 31 entries. Each record above
lists the old numbers it replaced under **Former records**; older code comments and
commits cite those.
