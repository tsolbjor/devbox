# 0015. Cleanup scripts clear only what tools rebuild, and ask before each item

- **Date:** 2026-12-02
- **Status:** Accepted

## Context

A machine set up this way fills C: from places no other script looks at:

- **WSL and Rancher Desktop disk images.** Each distro lives in a dynamically
  expanding `ext4.vhdx` that grows as the distro writes and never shrinks by itself.
  On the first machine measured, Ubuntu's image was 238 GB with 211 GB in use, and
  Rancher's `distro-data` was 212 GB, of which about 150 GB was Docker build cache and
  unused images.
- **The Dev Drive VHDX** ([0010](0010-dev-drive-vhdx.md)) behaves the same way: 112 GB
  on C: for 56 GB of data.
- **Caches the relocation replaced.** `DevDrivePackageCaches` in `setup-windows.ps1`
  points npm and NuGet at `D:\packages`, but leaves the old caches on C: (51 GB).
- **Package caches inside WSL**, such as npm, NuGet, JetBrains indexes and apt's
  `.deb` archive.

Deleting inside a VHDX frees nothing on C: until the image is compacted, and the
image can only be compacted when nothing has it attached.

## Decision

Two scripts, `cleanup-ubuntu.sh` and `cleanup-windows.ps1`, with these rules:

- **Only what rebuilds itself.** Package caches, IDE indexes, downloaded browsers,
  apt archives, temp files and superseded Windows components. Each item states what
  it costs to delete it. Nothing that is a project file, an app's settings or
  something installed is touched. The C: npm/NuGet caches count as stale only while
  their environment variable points elsewhere (`Test-Relocated`). Only
  `.nuget\packages` is deleted, never `.nuget` as a whole, because its `plugins\`
  holds installed credential providers.
- **Ask per item, default no.** Each item prints its size and a `[y/N]` prompt.
  `--yes` / `-Yes` answers yes to every prompt. Without a terminal and without that
  flag, the scripts list and skip, the same as `confirm_pin` in `update-ubuntu.sh`.
  `--dry-run` / `-DryRun` only lists.
- **Opt in to what loses state.** Docker pruning (`--docker`) removes stopped
  containers. Compacting (`-Compact`) shuts WSL and Rancher Desktop down. Compacting
  the Dev Drive (`-CompactDevDrive`) detaches D:. Volumes are never pruned.
  `hiberfil.sys` is reported but never changed, because removing it also turns off
  Fast Startup and hibernation.
- **Compact with diskpart** (`attach vdisk readonly` → `compact vdisk`), not
  `Optimize-VHD`: that cmdlet needs the Hyper-V module, which Windows Home lacks.
  The WSL images are found through the same `Lxss` registry keys `wsl.exe` reads,
  so Rancher's two distros are included without naming them.

These are maintenance scripts, separate from `update-*` and `audit-*`. An update
should never delete anything, and an audit is read-only.

## Alternatives considered

- **Sparse VHDX** (`wsl --manage <distro> --set-sparse true`): the image would give
  space back on its own. Current WSL refuses it without `--allow-unsafe` because of
  a known corruption risk, so it is not a default.
- **A cleanup step in `update-*`**: an update that deletes caches surprises the
  user, and compaction needs WSL shut down, which an update run from WSL cannot do.
- **Delete without asking**: fine for caches, but the same run also offers the
  Recycle Bin and Docker. One consistent rule of "ask unless `--yes`" is easier to
  trust.

## Consequences

- Two more scripts to keep in step with setup. `CACHE_DIRS` and the stale-cache
  table in `Clear-StalePackageCaches` must change when setup moves a cache.
- On WSL, the space is only returned to Windows by `cleanup-windows.ps1 -Compact`.
  `cleanup-ubuntu.sh` says so at the end of the run.
- After a cleanup, the first restore, build or IDE start is slower while the
  caches fill again.
