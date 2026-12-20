# devbox

Automated, idempotent setup scripts for a Windows + WSL2 development environment.
The Ubuntu scripts also run on a standalone (native) Ubuntu machine.

> 📄 **New here?** See the [**terminal cheatsheet**](docs/cheatsheet.md) for Windows Terminal, Starship,
> and CLI-addon keyboard shortcuts and how-tos.

## Quick Start

### 1. Windows

On a blank PC (no Git, no `D:` drive yet), open **PowerShell as Administrator**:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
irm https://raw.githubusercontent.com/tsolbjor/devbox/main/bootstrap-windows.ps1 | iex
```

Or from an elevated **cmd** prompt:

```cmd
powershell -NoProfile -ExecutionPolicy Bypass -Command "irm https://raw.githubusercontent.com/tsolbjor/devbox/main/bootstrap-windows.ps1 | iex"
```

This installs Git and PowerShell 7, creates a Dev Drive at `D:`, enables Windows
`sudo` and clones this repo to `D:\code\devbox`. Then run the full setup from
PowerShell 7 (every script but the bootstrap needs it):

```powershell
pwsh
Set-Location D:\code\devbox
.\setup-windows.ps1
```

Later runs need no admin window. From any terminal:
`sudo pwsh -NoProfile -ExecutionPolicy Bypass -File D:\code\devbox\update-windows.ps1`
([details](docs/windows.md#running-elevated-with-sudo)).

Details, what gets installed and how to customise it: [docs/windows.md](docs/windows.md).

### 2. Ubuntu (WSL or native)

Inside your Ubuntu terminal:

```bash
bash setup-ubuntu.sh
```

On WSL, Git name/email auto-detect from the Windows (Entra) user; on a fresh native
machine export `GIT_NAME` / `GIT_EMAIL` first. Details: [docs/ubuntu.md](docs/ubuntu.md).

### 3. Keep it current

```powershell
.\update-windows.ps1    # as Administrator
.\audit-windows.ps1     # read-only drift report
```

```bash
bash update-ubuntu.sh
bash audit-ubuntu.sh
```

Short on disk? `bash cleanup-ubuntu.sh --docker`, then `.\cleanup-windows.ps1 -Compact`
as Administrator: they clear caches that rebuild themselves, asking before each one, and
shrink the WSL disk images ([details](docs/maintenance.md#freeing-disk-space)).

Every script is safe to rerun. Updates, drift reports, version pins and ignore
lists: [docs/maintenance.md](docs/maintenance.md).

## Documentation

| | |
|---|---|
| [docs/windows.md](docs/windows.md) | Windows bootstrap and setup: what gets installed, customisation, requirements |
| [docs/ubuntu.md](docs/ubuntu.md) | Ubuntu / WSL setup, WSL vs native, a kubeconfig per folder |
| [docs/maintenance.md](docs/maintenance.md) | Update scripts, drift audits, version pins, freeing disk space |
| [docs/cheatsheet.md](docs/cheatsheet.md) | Terminal keyboard shortcuts and how-tos |
| [docs/CONTRIBUTING.md](docs/CONTRIBUTING.md) | Working on the scripts: conventions, testing |
| [docs/adr/](docs/adr/) | Architecture decision records — why things are the way they are |
| [docs/plans/](docs/plans/) | Planned work that is not implemented yet |
