# 0012. A Dev Drive at D:, a merged .wslconfig, and cleanup scripts that ask

- **Date:** 2026-12-20
- **Status:** Accepted
- **Former records:** 0010, 0015, 0019

## Context

- A blank, Entra-joined PC has no free partition for `D:`. Microsoft recommends a ReFS
  Dev Drive for source and package caches: faster, and Defender skips real-time scanning.
- `.wslconfig` used to be written whole, deleting any line the user had added. It held
  back a quarter of the CPUs, and with `swap=0` a large build next to Rancher Desktop
  (same VM) was killed rather than slowed.
- Disk images only grow. On one machine Ubuntu's `ext4.vhdx` was 238 GB, Rancher's data
  distro 212 GB (150 GB Docker build cache), the Dev Drive 112 GB for 56 GB of data,
  plus 51 GB of npm/NuGet caches left on C: after the cache move. Space freed inside a
  VHDX reaches C: only after the image is compacted, which needs it detached.

## Decision

- **Dev Drive:** `bootstrap-windows.ps1` creates an expandable VHDX at `D:`, formatted
  ReFS as a Dev Drive (NTFS on older builds), with a boot task (`DevboxMountDevDrive`)
  that re-attaches it. `setup-windows.ps1` moves the npm and NuGet caches to
  `D:\packages`.
- **`.wslconfig`** is merged key by key (`Set-IniValue`); other lines survive. Managed:
  75% of RAM, every logical CPU (written out so the audit can check it), `swap=8GB`,
  mirrored networking, `[experimental] autoMemoryReclaim=dropcache`. A `$null` in
  `$Config.WslConfig` leaves that key alone. On WSL, `/etc/wsl.conf` is merged the same
  way (`ini_set`), because it holds the distro's `[user] default=`.
- **Cleanup:** `cleanup-ubuntu.sh` and `cleanup-windows.ps1`, separate from update and
  audit.
  - By default only what tools rebuild: package caches, IDE caches and indexes (for
    JetBrains only `caches/` and `index/`: the rest holds Local History), apt archives,
    superseded Windows components, and the C: caches the Dev Drive replaced, only while
    their env var points elsewhere (`.nuget\packages`, never `.nuget`).
  - Each item shows its size and cost, and asks `[y/N]`. `--yes`/`-Yes` answers yes;
    with no terminal, nothing is deleted; `--dry-run`/`-DryRun` lists.
  - Anything that loses state needs a flag: `--docker` (never volumes), `-TempFiles`,
    `-RecycleBin`, `-Compact` (shuts WSL and Rancher down, compacts every distro under
    `Lxss`), `-CompactDevDrive`. Compaction uses diskpart, not `Optimize-VHD` (Hyper-V
    only). `hiberfil.sys` is reported, never changed.

## Alternatives considered

- **Sparse VHDX:** WSL put it behind `--allow-unsafe` after corruption reports; on-demand
  compaction is safe. Revisit once it's stable.
- **`autoMemoryReclaim=gradual`:** has broken Docker in the VM.
- **A cleanup step in update:** an update shouldn't delete, and can't shut WSL down from
  inside it.
- **All of `~/.cache/JetBrains`:** lost the IDEs' Local History once.

## Consequences

- The bootstrap must stay pure ASCII ([ADR 0009](0009-windows-host.md)).
- Lines the user adds to `.wslconfig` survive; a managed key they change is set back.
- `CACHE_DIRS` and `Clear-StalePackageCaches` change when setup moves a cache.
- After a cleanup, the first build or IDE start is slower.
- Open: recovery from a half-finished Dev Drive, and whether an unencrypted VHDX `D:`
  fails a BitLocker policy (see the plan).
