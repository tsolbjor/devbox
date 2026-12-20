# 0010. Windows Terminal is the terminal; setup merges its keys into settings.json

- **Date:** 2026-12-20
- **Status:** Accepted
- **Former records:** 0023, 0026, 0028

## Context

Setup used to install WezTerm and render a 200-line `~/.wezterm.lua`. WezTerm's last
stable release is from February 2024; Ghostty has no Windows build. Windows Terminal
ships with Windows 11 and is updated through the Store. Starship's preset needs a Nerd
Font, which nothing set once WezTerm was gone.

WSL writes one terminal profile per registered distro. Rancher Desktop re-registers its
distros on upgrade or reset, which leaves a new profile under the same name each time:
about 18 entries on one machine. A deleted entry of a profile that is still generated
comes back on the next start; only `"hidden": true` keeps it out of the menu.

## Decision

- No WezTerm. Existing installs and `~/.wezterm.lua` stay; the audit lists
  `wez.wezterm` as an extra.
- The JetBrains Mono Nerd Font is installed from its release zip (`$Config.NerdFont`).
- `Ensure-WindowsTerminalSettings` merges `$Config.WindowsTerminal` key by key into every
  `settings.json` it finds (Store, Preview, unpackaged), keeps everything else, and backs
  up a changed file to `settings.json.devbox.bak`. A `$null` key is left alone. Nothing
  happens until Windows Terminal has written its file. The audit checks each key.
  - `defaultProfile`: the WSL distro, matched by name (its GUID is generated).
  - `profiles.defaults`: the Nerd Font, size, colour scheme, cursor, bell, scrollback.
  - `newTabMenu`: the WSL profile, then pwsh 7 (`PwshProfile`), pinned at the top; every
    other entry stays after them.
  - `startupActions` (`StartupTabs`): a new window opens both as tabs, WSL focused.
  - `PruneStaleWslProfiles` (on) **deletes** WSL profiles whose distro is gone
    (`Get-StaleWslTerminalProfiles`: a `Microsoft.WSL` profile without its fragment file,
    a `Windows.Terminal.Wsl` one without a registered distro of that name). With no
    evidence for a generator, nothing is stale.
  - `HideOtherProfiles` (off) **hides** every other profile, once both pinned ones exist.
- No fragment: every key above is global or `profiles.defaults`, which a fragment can't
  set.

## Alternatives considered

- **Keep WezTerm, or keep it optional:** code and docs for a stale terminal nobody set.
- **A profile fragment:** can't set the default profile or `profiles.defaults`.
- **Match stale WSL profiles by name:** misses the Rancher Desktop duplicates.
- **`HideOtherProfiles` on by default:** colleagues use Git Bash and the VS shells.

## Consequences

- A key changed in Windows Terminal's Settings UI is reverted on the next setup run,
  unless it is `$null` in `$Config`. Comments in `settings.json` are lost on a rewrite.
- Setup and audit each carry the staleness rule; change both together.
- The OSC 7 cwd reporting in the pwsh block and the WSL rc stays, for any terminal.
