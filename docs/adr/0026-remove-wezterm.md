# 0026. Remove WezTerm; configure Windows Terminal by merging keys into its settings.json

- **Date:** 2026-12-20
- **Status:** Accepted. Supersedes the "WezTerm is optional" point of
  [0023](0023-windows-terminal-default-wezterm-optional.md), and for now replaces its
  fragment with a plain key merge.

## Context

[ADR 0023](0023-windows-terminal-default-wezterm-optional.md) made Windows Terminal the
default and kept WezTerm behind `$Config.InstallWezTerm`, with setup still writing
`~/.wezterm.lua` and the audit still checking it. That kept about 200 lines of Lua
rendering in `setup-windows.ps1`, 11 regex spot-checks in `audit-windows.ps1` and a
WezTerm section in the cheatsheet, all for a terminal whose last stable release is
February 2024 and that nobody on the team asked to keep.

Without WezTerm, nothing set the terminal's font, and Starship's preset shows empty
boxes without a Nerd Font. 0023 planned a rendered profile fragment plus merged global
keys for Windows Terminal. What actually mattered was a handful of keys.

## Decision

- Setup no longer installs WezTerm (`wez.wezterm`) or writes `~/.wezterm.lua`.
  `Ensure-WezTermConfig`, `$Config.InstallWezTerm`, `WezTermConfig` and
  `SetWslAsDefaultInWezTerm` are gone. The audit no longer checks the file.
- The Nerd Font stays. Its settings moved from `WezTermConfig` to `$Config.NerdFont`,
  and the audit still checks that a face from `NerdFont.FaceCandidates` is registered.
- **Windows Terminal** (`Ensure-WindowsTerminalSettings`, `$Config.WindowsTerminal`):
  setup merges a few keys into each `settings.json` it finds (Store, Preview,
  unpackaged), key by key like Rancher Desktop's settings, and keeps everything else:
  - `defaultProfile` = the WSL distro's profile, matched by name, because Windows
    Terminal generates its GUID;
  - in `profiles.defaults`: the Nerd Font face and size, colour scheme, cursor shape,
    bell style and scrollback, the values the WezTerm config used to set.
  - `newTabMenu`: the WSL profile, then pwsh 7's (`PwshProfile`, by name), pinned at
    the top by GUID. This is a merge: entries for those two profiles are moved, and
    every other entry stays after them (no menu at all counts as a lone
    `remainingProfiles`).
  - `startupActions` (`StartupTabs`): a new window opens both as tabs, with the WSL
    one focused. This replaces the dev layout WezTerm used to give.
  - A `$null` key is left alone. Nothing happens until Windows Terminal has written its
    file on first launch. A changed file is backed up to `settings.json.devbox.bak`
    first, because rewriting it drops any comments.
  - The audit reads the same keys and reports drift.
- No fragment for now: the keys above are all global or `profiles.defaults`, which a
  fragment cannot set anyway. A fragment comes back if devbox ever adds profiles of
  its own.
- **Existing machines** keep WezTerm and their `~/.wezterm.lua`; setup removes neither.
  The audit's winget section lists `wez.wezterm` as an extra, with its uninstall hint.
- The OSC 7 cwd reporting in the pwsh profile block and the generated WSL rc stays:
  other terminals use it too.

## Alternatives considered

- **Keep WezTerm optional (0023):** code and docs to maintain for a setting nobody sets.
- **Uninstall WezTerm on existing machines:** setup never uninstalls on its own; the
  audit points it out instead.
- **0023's fragment:** it can't set the default profile or `profiles.defaults`, which
  are the keys that matter, so it would only add a second file.
- **Leave Windows Terminal to the user:** a new machine's prompt would show empty boxes
  until someone found the font setting.

## Consequences

- The startup tabs (WSL + pwsh) stand in for the dev layout (Ctrl+Shift+3); WezTerm's
  custom keys have no replacement. Windows Terminal's own keys are in the cheatsheet.
- Windows PowerShell 5.1 cannot parse a `settings.json` with `//` comments. Setup and
  audit then warn and skip that file, and pwsh 7 handles it.
- Someone who changes one of the merged keys in Windows Terminal's Settings UI gets it
  reverted on the next setup run, unless they set it to `$null` in `$Config`.
