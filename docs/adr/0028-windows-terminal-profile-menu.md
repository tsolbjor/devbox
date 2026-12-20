# 0028. Pin Ubuntu and pwsh in Windows Terminal; delete stale WSL profiles, only hide the rest

- **Date:** 2026-12-20
- **Status:** Accepted. Extends [0026](0026-remove-wezterm.md).

## Context

[ADR 0026](0026-remove-wezterm.md) made the WSL distro Windows Terminal's default
profile. The new-tab menu still listed every generated profile in Windows Terminal's
own order. On a machine that had used Rancher Desktop for a while, that meant about 18
`rancher-desktop` / `rancher-desktop-data` entries. WSL writes one profile per
registered distro, with a GUID derived from the registration ID. Rancher Desktop
re-registers its distros on upgrade or factory reset, which creates a new profile under
the same name each time, and nothing ever removes the old one.

Windows Terminal profiles come from generators (WSL, PowerShell, Git, Visual Studio,
Azure). If you delete the entry of a profile that is still generated, Windows Terminal
writes it back on the next start. Only `"hidden": true` keeps such a profile out of the
menu.

## Decision

Four `$Config.WindowsTerminal` keys, all merged by `Ensure-WindowsTerminalSettings`:

- `PwshProfile` (default `"PowerShell"`, matched by name): `newTabMenu` starts with
  the WSL profile, then this one, both by GUID. The menu is merged: entries for those
  two move to the top, and every other entry stays after them. No menu counts as a lone
  `remainingProfiles`.
- `StartupTabs` (default on): `startupActions` opens both as tabs with the WSL tab
  focused. This stands in for WezTerm's dev layout.
- `PruneStaleWslProfiles` (default on) **deletes** WSL profiles whose distro is gone
  (`Get-StaleWslTerminalProfiles`). For a `Microsoft.WSL` profile, stale means no
  fragment file with its GUID under `Fragments\Microsoft.WSL`. A name check would keep
  every Rancher Desktop duplicate, so it is not used here. For a
  `Windows.Terminal.Wsl` profile (GUID derived from the name), stale means no
  registered distro with that name. Without evidence for a generator (no fragment
  folder, no `Lxss` key), none of its profiles is treated as stale. This runs before
  the name lookups, because a stale profile can share its name with the live one.
- `HideOtherProfiles` (default **off**) **hides** every profile but the two pinned
  ones. It does nothing until both pinned profiles exist, so it never hides the whole
  menu.

The audit checks all four.

## Alternatives considered

- **Delete the unused profiles:** generated ones come back on the next start.
- **`HideOtherProfiles` on by default:** colleagues use Git Bash, the VS developer
  shells and Windows PowerShell; the menu is a personal choice.
- **Match stale WSL profiles by name:** misses exactly the Rancher Desktop case.
- **Hide the Rancher Desktop distros' profiles too:** that is what `HideOtherProfiles`
  is for. Pruning only removes what can no longer launch.

## Consequences

- The menu stays clean across Rancher Desktop upgrades without manual edits.
- Someone who turns on `HideOtherProfiles` and unhides a profile in Settings gets it
  hidden again on the next setup run. They need to turn the switch off.
- Setup and audit each carry the staleness rule (the audit copies it), so a change to
  one has to go into the other.
