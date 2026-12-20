# 0023. Windows Terminal is the default terminal on Windows; WezTerm is optional

- **Date:** 2026-12-20
- **Status:** Accepted. Not implemented yet; tracked as T1 in the
  [2026-11-08 review plan](../plans/2026-11-08-stack-review.md).

## Context

`setup-windows.ps1` installs WezTerm and writes a managed `~/.wezterm.lua`.
`audit-windows.ps1` checks that file with 11 regex spot-checks. As of 2026-12-20,
WezTerm's last stable release is 20240203-110809 (February 2024). Its `main` branch is
still pushed in spare time, nightlies are the only builds, and forks have appeared.
Ghostty (1.4, October 2026) has no official Windows build. Windows Terminal ships with
Windows 11, is updated through the Store, and is supported by Microsoft.

## Decision

- **Windows Terminal is the default.**
  - Setup writes its devbox profiles and colour scheme as a JSON fragment under
    `%LOCALAPPDATA%\Microsoft\Windows Terminal\Fragments\devbox\`. That fragment is a
    file setup owns, rendered whole, so the audit can diff it.
  - Fragments cannot set global settings. So the few keys setup needs (the default
    profile, and the Nerd Font in `profiles.defaults`) are merged key by key into
    `settings.json`, the way Rancher Desktop's settings are, never replacing the file.
- **WezTerm is optional:** `$Config.InstallWezTerm`, default `$false`. When it is on,
  setup still installs it and writes `~/.wezterm.lua`, and the audit still checks it.
- **Existing machines** keep WezTerm. Setup neither uninstalls it nor removes its
  config. The audit reports WezTerm as an extra only when it is off in `$Config`.
- The JetBrains Mono Nerd Font stays, because the Starship prompt needs it in either
  terminal.

## Alternatives considered

- **Keep WezTerm as the default:** it depends on a project that hasn't tagged a release
  in almost three years.
- **Windows Terminal only, dropping the WezTerm config:** throws away a working config
  that some people prefer. Keeping it optional costs little.
- **Ghostty:** no official Windows support.
- **Alacritty:** no tabs or panes.

## Consequences

- One more managed file, the fragment, plus a merged `settings.json`. The WezTerm regex
  checks can become a render diff, or go away for people with WezTerm off.
- The WezTerm dev layout has no Windows Terminal equivalent beyond `wt` command lines.
  The docs say how to get one.
- Revisit if WezTerm tags a new stable release, or Ghostty ships for Windows.
