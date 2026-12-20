# 0004. Generate the shell config; Starship is the only prompt, oh-my-zsh a framework only

- **Date:** 2026-12-20
- **Status:** Accepted
- **Former records:** 0003, 0007

## Context

`setup-ubuntu.sh` used to write about a dozen separate things into `~/.zshrc` and
`~/.bashrc`: appended init lines, `sed` edits and blocks at anchors. The zsh pieces
only worked in one order, the audit compared line numbers to check it, and on a fresh
machine the order was already wrong.

The prompt was oh-my-posh on Windows and an oh-my-zsh theme in WSL. Two prompt engines
in one shell fight over the prompt hooks. The apt build of zsh-autosuggestions (0.7.0)
stops drawing inline suggestions in this stack.

## Decision

- **WSL / Ubuntu:** `ensure_devbox_shell_config` writes `~/.config/devbox/{zshrc,bashrc}`
  whole on every run (`render_devbox_rc`). `~/.zshrc` / `~/.bashrc` carry only a
  `devbox: loader` block that sources it.
  - The render is a **pure function of PARAMETERS**: it probes nothing. Every section is
    guarded at shell start (`command -v`, `-f`), so a missing tool is skipped and the
    shell still starts. `--render-rc zsh|bash` reproduces the file; the audit diffs it.
  - The load order is fixed in that file (see CLAUDE.md for the order and why).
  - Migration (`migrate_rc_to_devbox_config`) removes only exact lines and marked blocks
    older setups wrote, puts the loader where `source $ZSH/oh-my-zsh.sh` was, and keeps a
    one-time `.pre-devbox-config.bak`. `.github/ci/rc-migration-test.sh` pins it.
- **pwsh:** managed profile blocks (`# --- devbox: <marker>` … `# --- end devbox
  block ---`), rewritten in place by `Set-ManagedProfileBlock`. The audit compares each
  block with the here-string in setup.
- **Prompt:** Starship, in zsh, bash and pwsh 7, from one `starship.toml` preset.
- **oh-my-zsh** is a framework only (`ZSH_THEME=""`): completion defaults, git aliases,
  tab titles. zsh-autosuggestions, zsh-syntax-highlighting and fzf-tab load from
  `custom/plugins` git clones only. Each plugin loads once.

## Alternatives considered

- **Managed blocks in the user's rc file:** load order then depends on where the user's
  own lines sit, and the audit has to check positions.
- **Replace oh-my-zsh with a lighter plugin manager (antidote):** nothing has displaced
  it, and startup hasn't been measured as slow. Measure with `zprof` before acting.
- **The apt plugin packages as a fallback:** only reached with oh-my-zsh off, and the
  apt zsh-autosuggestions (0.7.0) stops drawing suggestions in this stack anyway.
- **chezmoi:** templates instead of a render the audit can diff, for no gain with one
  shared config.

## Consequences

- To change what a shell gets, edit the `render_devbox_*` functions. Never append to
  `~/.zshrc`.
- Lines the user puts after the loader still win, so the audit reads effective values
  (`HISTSIZE`, the suggestion colour, omz loaded) from a real `zsh -ic`.
- Newly recognised output of older setups goes into the migration fixtures and into
  `legacy_rc_re` in `audit-ubuntu.sh`.
