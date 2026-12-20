# Terminal cheatsheet

Quick reference for the terminal this devbox sets up: **Windows Terminal** + **Starship** and the
CLI addons. Keys marked **(custom)** are configured by these scripts; the rest are the
tool's own defaults.

> Where things live: Starship → `~/.config/starship.toml`
> (one on Windows, one inside WSL). See [Configs & how to change defaults](#configs--how-to-change-defaults).

---

## Windows Terminal

Windows 11 ships Windows Terminal, so devbox installs nothing. `setup-windows.ps1` sets
its font (**JetBrainsMono NFM** 12pt, which Starship's icons need), the One Half Dark
scheme, a bar cursor, no bell, 30 000 lines of scrollback, and Ubuntu as the tab that
opens by default. Everything else, including these keys, is the stock behaviour below.

| Key | Action |
|---|---|
| `Ctrl+Shift+T` | New tab (default profile) |
| `Ctrl+Shift+1` … `9` | New tab with profile 1 … 9 (pwsh, Ubuntu, … in the `⌄` menu's order) |
| `Ctrl+Shift+Space` | Open the new-tab dropdown |
| `Ctrl+Shift+D` | Duplicate the tab |
| `Ctrl+Shift+W` | Close the pane |
| `Ctrl+Tab` / `Ctrl+Shift+Tab` | Next / previous tab |
| `Ctrl+Shift+N` | New window |
| `Alt+Shift+D` | Split the pane (direction picked automatically) |
| `Alt+Shift++` / `Alt+Shift+-` | Split right / down |
| `Alt+←/→/↑/↓` | Move focus between panes |
| `Ctrl+Shift+C` / `Ctrl+Shift+V` | Copy / paste |
| `Ctrl+Shift+F` | Search scrollback |
| `Ctrl+=` / `Ctrl+-` / `Ctrl+0` | Zoom font in / out / reset |
| `Ctrl+Shift+P` | **Command palette**: every action by name, with its key |
| `Alt+Enter` / `F11` | Full screen |


---

## Starship prompt

The prompt is built from left to right: **directory**  **git branch**  **git status** 
**language/tool versions** (Node, Python, .NET, etc., shown only in relevant dirs) 
**duration** (for slow commands)  a `❯` that turns red on the last command's failure.

### Git status symbols

Shown after the branch, e.g. ` main [!?⇡2]`:

| Symbol | Meaning |
|---|---|
| `!` | Modified (unstaged) |
| `+` | Staged |
| `?` | Untracked |
| `»` | Renamed |
| `✘` | Deleted |
| `$` | Stashed |
| `⇡N` / `⇣N` | Ahead / behind remote by N |
| `⇕` | Diverged |
| `=` | Conflicts |

### Customizing

| Command | Does |
|---|---|
| `starship explain` | Explains every module in your current prompt |
| `starship preset --list` | List available presets |
| `starship preset nerd-font-symbols -o ~/.config/starship.toml` | Re-apply the configured preset |
| `starship config` | Open `starship.toml` in `$EDITOR` |
| `starship timings` | Find which module is making the prompt slow |

Edit `~/.config/starship.toml` to tweak. Common tweaks:

```toml
# Hide a module
[package]
disabled = true

# Add a newline before each prompt
add_newline = true

# Shorten long paths
[directory]
truncation_length = 3
```

> Setup applies the `nerd-font-symbols` preset **only if no `starship.toml` exists** — it
> never overwrites your edits. Windows and WSL each have their own file.

---

## Terminal addons

### zoxide — smarter `cd`

Learns the directories you visit; jump by a fragment of the name.

| Command | Does |
|---|---|
| `z proj` | Jump to the best-matching dir containing "proj" |
| `z foo bar` | Match on multiple fragments |
| `z -` | Back to previous directory |
| `zi proj` | Interactive pick (fzf) among matches |

### fzf — fuzzy finder

Wired into bash/zsh **and** PowerShell (via PSFzf):

| Key | Does |
|---|---|
| `Ctrl+T` | Insert file/dir path(s) into the command line |
| `Ctrl+R` | Fuzzy-search command history |
| `Alt+C` | `cd` into a subdirectory *(bash/zsh only)* |
| `**<Tab>` | Fuzzy-complete after a command *(bash/zsh)*, e.g. `vim **<Tab>` |

In the picker: type to filter, `Tab` to multi-select, `Enter` to accept, `Esc` to cancel.

### bat — `cat` with highlighting

`bat file.ts` (syntax-highlighted, paged) · `bat -A file` (show whitespace/tabs) ·
`bat -l json` (force a language). It's the pager behind git-delta too.

### eza — modern `ls`

Setup defines these aliases for you (in `~/.config/devbox/<shell>rc`):

| Alias | Expands to |
|---|---|
| `ls` | `eza --icons` |
| `ll` | `eza -la --icons --git` (long, hidden, git status column) |
| `lt` | `eza --tree --level=2 --icons` |

Direct flags still work too: `eza -l --git`, `eza --tree`, `eza -la`.

### git-delta — better diffs

Automatic for `git diff`, `git show`, `git log -p`, `git blame`. Inside the pager:

| Key | Does |
|---|---|
| `n` / `N` | Jump to next / previous file (navigate is enabled) |
| `Space` / `q` | Page down / quit |

Want side-by-side? `git -c delta.side-by-side=true diff`, or set it permanently:
`git config --global delta.side-by-side true`.

### lazygit — git TUI

Run `lazygit` inside a repo.

| Key | Does |
|---|---|
| `Tab` or `1`–`5` | Move between panels (status/files/branches/commits/stash) |
| `Space` | Stage / unstage the selected file |
| `c` | Commit · `A` amend last commit |
| `p` / `P` | Pull / push |
| `?` | Context help (per panel) · `q` quit |

### PSReadLine predictions (pwsh)

As you type, greyed-out suggestions appear from history + plugins (ListView).

| Key | Does |
|---|---|
| `↑` / `↓` | Move through the suggestion list |
| `→` / `End` | Accept the whole suggestion |
| `Ctrl+→` | Accept the next word only |
| `F2` | Toggle inline ↔ list view |

Syntax colours are remapped onto the OneHalfDark palette in the same managed
profile block — PSReadLine's stock DarkGray parameters/operators are unreadable
on that background. Commands are blue, `-Parameters` cyan, strings green,
variables red. Edit the `Set-PSReadLineOption -Colors` hashtable in
`Ensure-PowerShellExperience` (setup-windows.ps1) and rerun setup to change
them — setup rewrites the block in place.

### zsh predictions (WSL)

The zsh counterpart of the PSReadLine block above — same keys, same idea.

| Key | Does |
|---|---|
| `→` / `End` | Accept the whole suggestion |
| `Ctrl+→` | Accept the next word only |
| `Ctrl+Space` | Accept (useful mid-line, where `→` just moves the cursor) |
| `Tab` | Accept the suggestion if one is showing, otherwise complete as usual |
| `↑` | Prefix-search history — type `git ` first and `↑` walks only your git commands |
| `Ctrl+R` | fzf history picker — the nearest thing zsh has to ListView |

- **zsh-autosuggestions** — greyed suggestion drawn from history, falling back to
  completion when history has no match.
- **zsh-syntax-highlighting** — commands turn **green** when valid, **red** when not,
  before you even press Enter. No keys — it's purely visual.

If the grey suggestion is invisible rather than absent, the colour is the problem,
not the plugin: the stock `fg=8` ("bright black") is within a shade of the
background on most WSL themes. Setup pins it to `#7f849c` via `ZSH_AUTOSUGGEST_COLOR`
in `setup-ubuntu.sh`. `bash audit-ubuntu.sh` flags the stock value as drift.

### Shell history (WSL)

Both shells keep **200 000** lines (`SHELL_HISTORY_SIZE` in `setup-ubuntu.sh`) and
flush after every command, so a killed terminal loses nothing. Out of the box zsh
keeps 1000 and oh-my-zsh raises `SAVEHIST` to only 10 000 — which silently
*truncates* `~/.zsh_history` on every write once you pass it.

The zsh settings are load-order sensitive — the history sizes must come after
oh-my-zsh (which reassigns them), the Tab binding after fzf (which binds it too) —
so they live in one generated file, `~/.config/devbox/zshrc`, where setup fixes the
order. Anything you set in `~/.zshrc` *below* the devbox loader wins; the audit
starts a real zsh to check the values you actually end up with.

---

## Kubernetes quickies

| Tool | Use |
|---|---|
| `k9s` | Full-screen cluster TUI. `:pods`, `:svc`, `:deploy` to switch views; `?` help; `Ctrl+C` quit |
| `kubectx` | Switch cluster/context: `kubectx` (list/pick), `kubectx -` (previous) |
| `kubens` | Switch namespace: `kubens` (list/pick), `kubens -` (previous) |
| `stern` | Tail logs across many pods: `stern <name>`, `stern . -n <ns>`, `stern deploy/<name> --since 15m` |

---

## Configs & how to change defaults

| What | File | Note |
|---|---|---|
| Starship | `~/.config/starship.toml` (Windows **and** WSL, separately) | Never overwritten once it exists. |
| PowerShell profiles | `Documents\PowerShell\Microsoft.PowerShell_profile.ps1` (pwsh 7) | Starship init + the PSReadLine/PSFzf, tab-title and mise blocks live here. Windows PowerShell 5.1's profile is no longer managed; blocks an older setup wrote there stay until you delete them. |
| Windows Terminal | its `settings.json` (under `%LOCALAPPDATA%\Packages\Microsoft.WindowsTerminal_…\LocalState`) | Setup merges only the keys in `$Config.WindowsTerminal` (font, scheme, cursor, bell, scrollback, default profile, Ubuntu + PowerShell pinned first in the new-tab menu, both opened as startup tabs, stale WSL profiles removed, and with `HideOtherProfiles` every other profile hidden) and keeps the rest. Unhide a profile in Settings → the profile → "Hide profile from dropdown". Change those in the script, or set one to `$null` (`PwshProfile`) / `$false` (`StartupTabs`) to manage it yourself in Settings. |
| Shell config (WSL) | `~/.config/devbox/zshrc`, `~/.config/devbox/bashrc` | **Managed** — regenerated on every `setup-ubuntu.sh` run: starship, zoxide, fzf, oh-my-zsh and its plugins, mise's shims (CLI tools and Node), history/prediction settings, eza aliases, and on WSL `BROWSER` → `~/.config/devbox/browser` (Edge on Windows, for `az login`). Don't edit it; change the `render_devbox_*` functions in `setup-ubuntu.sh`, or override in your rc file. |
| mise tools (WSL) | `~/.config/mise/conf.d/devbox.toml` | **Managed** — the CLI tools devbox installs through mise, regenerated on every `setup-ubuntu.sh` run. Your own tools go in `~/.config/mise/config.toml`. |
| Shell rc (WSL) | `~/.bashrc`, `~/.zshrc` | **Yours.** Setup only keeps a `# --- devbox: loader ---` block here that sources the file above: lines above the block run before it, lines below run after it and win. Moving a machine from the old layout keeps a one-time `*.pre-devbox-config.bak`. |

To reapply the whole setup, rerun `setup-windows.ps1` (as Admin) / `bash setup-ubuntu.sh` —
both are idempotent. To keep tools current, run `update-windows.ps1` / `bash update-ubuntu.sh`.
