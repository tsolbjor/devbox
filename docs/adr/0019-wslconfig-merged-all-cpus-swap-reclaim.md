# 0019. Merge .wslconfig key by key; give WSL every CPU, swap and memory reclaim

- **Date:** 2026-12-20
- **Status:** Accepted

## Context

`Ensure-WSLConfigFile` in `setup-windows.ps1` wrote `~/.wslconfig` whole on every
run. It set WSL to 75% of RAM and 75% of logical CPUs, and to `swap=0` once WSL got
≥ 16 GB of RAM. That caused three problems:

- Every run deleted any line the user had added to the file (stack review W1).
- With no swap, a large .NET build next to Rancher Desktop gets killed for lack of
  memory instead of slowing down. Rancher Desktop's distros run in the same WSL VM
  (stack review F9).
- The VM keeps its page cache, so memory Windows could use stays inside WSL until
  `wsl --shutdown`.

Holding back a quarter of the CPUs made little sense either: the Windows scheduler
already shares cores between the VM and the host. RAM is different, because WSL
holds on to RAM it has taken but never takes over a core.

## Decision

- `.wslconfig` is merged key by key (`Set-IniValue`, the counterpart of
  `setup-ubuntu.sh`'s `ini_set`). Setup sets only the keys it manages and keeps every
  other line. A `$null` value in `$Config.WslConfig` leaves that key as it is in the
  file. `memory` and `processors` are the exception, because they auto-detect.
- `processors` defaults to every logical processor. That is WSL's own default, but
  setup writes the number out so the file is readable and the audit can check it.
  The count comes from `Win32_ComputerSystem.NumberOfLogicalProcessors`, already
  totalled across sockets. `memory` stays at 75%.
- `swap` defaults to `8GB` in every case.
- `[experimental] autoMemoryReclaim=dropcache`.
- `audit-windows.ps1` checks each managed key (`Get-IniValue`), not just
  `networkingMode`.

## Alternatives considered

- **Leave `processors` out and use WSL's default.** Gives the same result, but the
  file no longer says it, and the audit has nothing to compare.
- **`processors=0`.** Not a documented value. At best WSL ignores it.
- **`autoMemoryReclaim=gradual`.** Has broken Docker running in the VM. `dropcache`
  is the safe mode.
- **`sparseVhd=true`.** It only affects disks created after it is set. Existing
  distros need `wsl --manage --set-sparse`, which newer WSL versions put behind
  `--allow-unsafe` after reports of data corruption. `cleanup-windows.ps1 -Compact`
  already shrinks the disks safely ([ADR 0015](0015-cleanup-scripts-ask-per-item.md)).
- **`dnsTunneling=true`.** It has been WSL's default since Windows 11 22H2, so
  writing it adds nothing.

## Consequences

- On an existing machine the next setup run changes `processors` and `swap`, adds
  `[experimental]`, and asks for `wsl --shutdown`. Until then the audit reports it as
  drift.
- Lines the user adds to `.wslconfig` survive setup runs. When a user changes a key
  setup manages, setup sets it back on the next run, unless the matching
  `$Config.WslConfig` value is changed.
- New WSL settings need an entry in `Ensure-WSLConfigFile` and in the audit's
  `$want` table.
