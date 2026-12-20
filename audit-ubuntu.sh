#!/usr/bin/env bash
# shellcheck disable=SC2088  # report messages show ~ paths as text, never expand them
# Read-only DRIFT AUDIT for the Ubuntu side (WSL or native — setup-ubuntu.sh
# --detect-env decides, honouring DEVBOX_ENV). Compares the current machine
# against what setup-ubuntu.sh / update-ubuntu.sh install and configure, and
# reports where they diverge. It changes NOTHING — every finding carries a
# two-way reconcile hint: how to fix the drift, and (for unexpected apps) how to
# adopt it into setup, so the report doubles as a setup-update worklist.
#
# "Expected" state comes straight out of setup-ubuntu.sh — the APT_PACKAGES array
# and ensure_pkg / ensure_command calls are parsed, and the generated shell config
# is rendered by `setup-ubuntu.sh --render-rc` — so this audit can never drift
# from setup itself.
#
# Not -e: the audit probes with commands that routinely exit non-zero.
set -uo pipefail

# =========================
# PARAMETERS
# =========================
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP="${SETUP:-$SCRIPT_DIR/setup-ubuntu.sh}"

CHECK_CLIS="${CHECK_CLIS:-true}"        # expected CLIs present?
CHECK_CONFIG="${CHECK_CONFIG:-true}"    # rc blocks, starship.toml, wsl.conf, git, shell
CHECK_EXTRAS="${CHECK_EXTRAS:-true}"    # snap / pipx / npm / dotnet globals not in setup
CHECK_SERVICES="${CHECK_SERVICES:-true}" # systemd running-state + startup inventory (enabled units, crontab)
CHECK_DOCKER="${CHECK_DOCKER:-true}"    # on WSL: Rancher Desktop is the intended engine — flag shadow apt/snap engines
CHECK_PINS="${CHECK_PINS:-true}"        # installed major versions vs the version pins in setup-ubuntu.sh
APT_EXTRAS=false                        # --apt-extras: list manual apt pkgs not in setup (noisy: includes base)
LOCAL_BIN=false                         # --local-bin: list /usr/local/bin binaries not in setup

# ensure_command names that are interop/optional, not things setup installs on Linux
CMD_DENYLIST="whoami powershell docker batcat fdfind ncu"

# Extras installed on purpose that are not part of the dev environment. Listing one
# here stops it being reported — the third answer the remove/adopt hint has no room
# for. Space-separated exact names; IGNORE_PATTERNS entries are extended regexes
# applied to every extras category. (The Windows side keeps the same idea in
# $Config.Ignore, and fills it interactively with `audit-windows.ps1 -Triage`.)
IGNORE_SNAP="${IGNORE_SNAP:-}"
IGNORE_PIPX="${IGNORE_PIPX:-}"
IGNORE_NPM="${IGNORE_NPM:-}"
IGNORE_DOTNET="${IGNORE_DOTNET:-microsoft.powerapps.cli.tool}"   # pac — client-specific Power Platform CLI
IGNORE_PATTERNS="${IGNORE_PATTERNS:-}"

# Keep in step with setup-ubuntu.sh.
FNM_DIR="${FNM_DIR:-$HOME/.local/share/fnm}"   # where earlier setups put fnm
NPM_GLOBAL_PREFIX="${NPM_GLOBAL_PREFIX:-$HOME/.local}"
DOTNET_INSTALL_DIR="${DOTNET_INSTALL_DIR:-$HOME/.dotnet}"

for arg in "$@"; do
  case "$arg" in
    --apt-extras) APT_EXTRAS=true ;;
    --local-bin)  LOCAL_BIN=true ;;
    -h|--help) grep -E '^#( |$)' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done

# =========================
# IMPLEMENTATION
# =========================
# Likewise the .NET in DOTNET_INSTALL_DIR, ahead of any apt /usr/bin/dotnet, as
# ~/.config/devbox/<shell>rc puts it: the CLI, tools and pin checks read that one.
if [[ -x "$DOTNET_INSTALL_DIR/dotnet" ]]; then
  export DOTNET_ROOT="$DOTNET_INSTALL_DIR" PATH="$DOTNET_INSTALL_DIR:$PATH"
fi
# And mise's shims, which the generated rc puts first: the CLI tools come from
# mise (ADR 0020), and every check below should see the copy a shell sees.
MISE_SHIMS="${MISE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/mise}/shims"
MISE_TOOLS_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/mise/conf.d/devbox.toml"
NODE_DEFAULT_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/mise/conf.d/node.toml"
# mise's shims, as the generated rc puts them: Node (the default, read from $HOME —
# the audit cds there before reading it) and the CLI tools, whatever shell this was
# launched from.
[[ -d "$MISE_SHIMS" ]] && export PATH="$MISE_SHIMS:$PATH"

drift=0
section() { printf '\n=== %s ===\n' "$1"; }
report_ok()   { printf '✓ %s\n' "$1"; }
report_warn() { printf '⚠ %s\n' "$1"; }
report_info() { printf '· %s\n' "$1"; }   # inventory line — visibility only, never counted as drift
report_drift() {
  drift=$((drift + 1))
  printf '⚠ %s\n' "$1"; shift
  for line in "$@"; do printf '    %s\n' "$line"; done
}

[[ -f "$SETUP" ]] || { echo "setup script not found: $SETUP" >&2; exit 1; }

# wsl or native, resolved by setup's own detection so the two can never disagree
DEVBOX_ENV="$(bash "$SETUP" --detect-env)" || exit 1
on_wsl() { [[ "$DEVBOX_ENV" == "wsl" ]]; }

if on_wsl; then echo "devbox drift audit (Ubuntu on WSL)"; else echo "devbox drift audit (native Ubuntu)"; fi
echo "Comparing this machine against $(basename "$SETUP") + update-ubuntu.sh"

# ---- parse expected sets ----
mapfile -t EXPECTED_APT < <(
  { sed -n '/APT_PACKAGES=(/,/^)/p' "$SETUP" | grep -oE '^[[:space:]]+[a-z0-9][a-z0-9._+-]*' | tr -d '[:space:]'
    grep -oE 'ensure_pkg [a-z0-9._+-]+' "$SETUP" | awk '{print $2}'
  } | sort -u
)

# On WSL, `t3` is not expected: the Windows T3 Code desktop app runs its own
# server in the distro (INSTALL_T3_CODE=auto → native only; ADR 0016). The
# "T3 Code" section below reports a CLI install left there instead.
cmd_denylist="$CMD_DENYLIST"
on_wsl && cmd_denylist="$cmd_denylist t3"
mapfile -t EXPECTED_CMDS < <(
  grep -oE 'ensure_command [a-z0-9_-]+' "$SETUP" | awk '{print $2}' | sort -u \
    | grep -vwE "$(echo "$cmd_denylist" | tr ' ' '|')"
)

# binaries setup drops into /usr/local/bin (two tar patterns: plain and strip-components)
mapfile -t EXPECTED_LOCALBIN < <(
  { grep -oE '\-C /usr/local/bin [a-z0-9-]+' "$SETUP" | awk '{print $3}'
    grep -oE '/usr/local/bin "[a-z0-9-]+/[a-z0-9-]+"' "$SETUP" | sed -E 's|.*/([a-z0-9-]+)"$|\1|'
  } | sort -u
)

in_list() { local needle="$1"; shift; local x; for x in "$@"; do [[ "$x" == "$needle" ]] && return 0; done; return 1; }

ignored=0
# Silenced by one of the IGNORE_* lists (exact) or IGNORE_PATTERNS (ERE)? Both
# lists are deliberately unquoted below — they are space-separated by contract.
is_ignored() {
  local name="$1" list="$2" x
  for x in $list;            do [[ "$x" == "$name" ]] && return 0; done
  for x in $IGNORE_PATTERNS; do grep -qE "$x" <<< "$name" && return 0; done
  return 1
}
# Count and skip: `is_ignored ... && skip_ignored && continue` reads left to right.
skip_ignored() { ignored=$((ignored + 1)); return 0; }

# ---------- expected CLIs present ----------
if [[ "$CHECK_CLIS" == "true" ]]; then
  section "CLIs"
  missing=0
  for cmd in "${EXPECTED_CMDS[@]}"; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
      report_drift "Missing CLI: $cmd" "fix: bash setup-ubuntu.sh"
      missing=$((missing + 1))
    fi
  done
  [[ $missing -eq 0 ]] && report_ok "All ${#EXPECTED_CMDS[@]} expected CLIs present."
fi

# ---------- CLI tools from mise ----------
# The file is rendered by `setup-ubuntu.sh --render-mise`, so it is diffed, not
# parsed. Each tool line ends in a comment naming its binaries, which the shadow
# check uses: a copy earlier on PATH than mise's (one an older setup put in
# /usr/local/bin, say) is what a script would run.
if [[ "$CHECK_CLIS" == "true" ]]; then
  section "CLI tools (mise)"
  mise_expected="$(bash "$SETUP" --render-mise 2>/dev/null)"
  mapfile -t mise_bins < <(sed -n 's/^"[^"]*" = "[^"]*"  # //p' <<<"$mise_expected" | tr ' ' '\n' | grep .)
  if [[ ${#mise_bins[@]} -eq 0 ]]; then
    report_ok "No CLI tools from mise enabled in setup-ubuntu.sh."
  elif ! command -v mise >/dev/null 2>&1; then
    report_drift "mise is not installed, and setup-ubuntu.sh installs ${#mise_bins[@]} CLI tools through it." \
      "fix: bash setup-ubuntu.sh   (INSTALL_MISE=true)"
  else
    mise_ok=true
    if [[ ! -f "$MISE_TOOLS_FILE" ]]; then
      report_drift "$MISE_TOOLS_FILE missing — the CLI tools still come from the hand-written installers." "fix: bash setup-ubuntu.sh"
      mise_ok=false
    elif ! cmp -s <(printf '%s\n' "$mise_expected") "$MISE_TOOLS_FILE"; then
      report_drift "$MISE_TOOLS_FILE differs from what setup-ubuntu.sh generates (edited, or setup changed since)." \
        "see:  diff <(bash setup-ubuntu.sh --render-mise) $MISE_TOOLS_FILE" \
        "fix:  bash setup-ubuntu.sh — it rewrites the file; your own tools go in ~/.config/mise/config.toml"
      mise_ok=false
    fi
    if [[ -f "$MISE_TOOLS_FILE" ]]; then
      mise_missing=$(cd "$HOME" && mise ls --missing --json 2>/dev/null \
        | jq -r --arg f "$MISE_TOOLS_FILE" 'to_entries[] | select(any(.value[]; .source.path == $f)) | .key' | paste -sd' ' - || true)
      if [[ -n "$mise_missing" ]]; then
        report_drift "mise tools not installed: $mise_missing" "fix: bash setup-ubuntu.sh"
        mise_ok=false
      fi
    fi
    for bin in "${mise_bins[@]}"; do
      got=$(command -v "$bin" 2>/dev/null || true)
      [[ -z "$got" || "$got" == "$MISE_SHIMS/"* ]] && continue
      want=$(cd "$HOME" && mise which "$bin" 2>/dev/null || true)
      [[ -n "$want" && "$got" == "$want" ]] && continue
      report_drift "$bin on PATH is $got, not mise's${want:+ ($want)}." \
        "fix: bash setup-ubuntu.sh   (removes the copies earlier setups wrote; remove any other yourself)"
      mise_ok=false
    done
    # The apt packages and sources earlier setups used for these tools, parsed out
    # of setup's LEGACY_APT_TOOLS: once mise provides the tool, setup removes them.
    while IFS='|' read -r pkg bin files; do
      [[ -n "$pkg" ]] || continue
      in_list "$bin" "${mise_bins[@]}" || continue
      left=""
      [[ "$(dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null)" == "install ok installed" ]] && left="the apt package"
      for f in $files; do [[ -e "$f" ]] && left="${left:+$left, }$f"; done
      [[ -n "$left" ]] || continue
      report_drift "$bin: $left still installed beside mise's" "fix: bash setup-ubuntu.sh   (purges the package, removes its apt source)"
      mise_ok=false
    done < <(sed -n '/^LEGACY_APT_TOOLS=(/,/^)/p' "$SETUP" | grep -oE '"[^"]+"' | tr -d '"')
    [[ "$mise_ok" == "true" ]] && report_ok "${#mise_bins[@]} CLI tools from mise, as setup-ubuntu.sh lists them."
    mise_outdated=$(cd "$HOME" && mise outdated --json 2>/dev/null \
      | jq -r --arg f "$MISE_TOOLS_FILE" 'to_entries[] | select(.value.source.path == $f) | "\(.key) \(.value.current) → \(.value.latest)"' 2>/dev/null || true)
    if [[ -n "$mise_outdated" ]]; then
      while IFS= read -r line; do report_info "newer release: $line"; done <<<"$mise_outdated"
      report_info "bash update-ubuntu.sh moves them (mise upgrade)."
    fi
  fi
fi

# ---------- T3 Code (WSL) ----------
# Same markers migrate_wsl_t3_cli in setup-ubuntu.sh looks for.
if [[ "$CHECK_CLIS" == "true" ]] && on_wsl; then
  section "T3 Code"
  if [[ -e "$HOME/.local/bin/t3" ]] || systemctl --user cat t3code.service >/dev/null 2>&1; then
    report_drift "T3 Code CLI installed in WSL — the Windows desktop app runs its own server here and competes with it for ~/.t3" \
      "fix: bash setup-ubuntu.sh   (offers 't3 uninstall'; threads in ~/.t3/userdata are kept; MIGRATE_WSL_T3_CODE=yes to skip the prompt)"
  else
    report_ok "No T3 Code CLI in WSL — select this distro in the desktop app under Settings → Sharing & access."
  fi
fi

# ---------- config drift ----------
if [[ "$CHECK_CONFIG" == "true" ]]; then
  section "Managed config"

  # Shell config. Setup generates ~/.config/devbox/<shell>rc whole and leaves a
  # single loader block in each rc file (ensure_devbox_shell_config). So: the
  # generated file must match what setup would write now, the loader must be there
  # exactly once, and nothing an older setup wrote straight into the rc file may be
  # left behind — it would run a second time, in whatever order it happens to sit.
  #
  # Lines those older setups wrote. The same set migrate_rc_to_devbox_config removes.
  legacy_rc_re='^# --- devbox: (fnm|eza aliases|zsh history|zsh history keys|bash history) ---$'
  legacy_rc_re+='|^# devbox (eza aliases|terminal cwd|oh-my-zsh)'
  legacy_rc_re+='|^eval "\$\((starship|zoxide) init (bash|zsh)\)"$|^eval "\$\(fzf --(bash|zsh)\)"$'
  legacy_rc_re+='|^source /usr/share/(doc/fzf/examples|fzf|fzf/shell)/(key-bindings|completion)\.(bash|zsh)$'
  legacy_rc_re+='|^source /usr/share/zsh-(autosuggestions|syntax-highlighting)/'
  # The generated zshrc loads oh-my-zsh itself; a second source line loads it twice.
  omz_source_re='^[[:space:]]*(source|\.)[[:space:]]+"?(\$ZSH|\$\{ZSH\})"?/oh-my-zsh\.sh'

  # The $BROWSER launcher the generated rc points at on WSL — generated the same way.
  launcher="$HOME/.config/devbox/browser"
  launcher_expected="$(bash "$SETUP" --render-browser 2>/dev/null)"
  if [[ -z "$launcher_expected" ]]; then
    if [[ -e "$launcher" ]]; then
      report_drift "~/.config/devbox/browser exists, but BROWSER_USE_WINDOWS_EDGE=false." \
        "fix: bash setup-ubuntu.sh (removes it)"
    fi
  elif [[ ! -x "$launcher" ]]; then
    report_drift "~/.config/devbox/browser missing or not executable (the $BROWSER launcher for Edge on WSL)." \
      "fix: bash setup-ubuntu.sh"
  elif [[ "$(cat "$launcher")" != "$launcher_expected" ]]; then
    report_drift "~/.config/devbox/browser differs from what setup-ubuntu.sh generates." \
      "see:  diff <(bash setup-ubuntu.sh --render-browser) ~/.config/devbox/browser" \
      "fix:  bash setup-ubuntu.sh"
  fi

  for shell in bash zsh; do
    rc="$HOME/.${shell}rc"; gen="$HOME/.config/devbox/${shell}rc"
    if [[ "$shell" == "zsh" ]] && ! command -v zsh >/dev/null 2>&1; then continue; fi
    if [[ ! -f "$rc" ]]; then
      report_drift "~/.${shell}rc missing entirely." "fix: bash setup-ubuntu.sh"
      continue
    fi
    # grep -c prints 0 itself on no match; `|| true` only absorbs its exit status.
    n=$(grep -cxF '# --- devbox: loader ---' "$rc" || true)
    if [[ "$n" -eq 0 ]]; then
      report_drift "~/.${shell}rc does not load ~/.config/devbox/${shell}rc (devbox loader block missing)." \
        "fix: bash setup-ubuntu.sh"
    elif [[ "$n" -gt 1 ]]; then
      report_drift "~/.${shell}rc has the devbox loader $n times — everything devbox configures runs $n times." \
        "fix: delete all but one '# --- devbox: loader ---' block"
    fi
    if [[ ! -f "$gen" ]]; then
      report_drift "~/.config/devbox/${shell}rc missing." "fix: bash setup-ubuntu.sh"
    elif ! cmp -s <(bash "$SETUP" --render-rc "$shell" 2>/dev/null) "$gen"; then
      report_drift "~/.config/devbox/${shell}rc differs from what setup-ubuntu.sh generates (edited, or setup changed since)." \
        "see:  diff <(bash setup-ubuntu.sh --render-rc $shell) ~/.config/devbox/${shell}rc" \
        "fix:  bash setup-ubuntu.sh — it rewrites the file, so move anything of yours into ~/.${shell}rc first"
    fi
    leftovers=$(grep -nE "$legacy_rc_re" "$rc" | cut -d: -f1 | paste -sd, - || true)
    if [[ -n "$leftovers" ]]; then
      report_drift "~/.${shell}rc still carries lines devbox now generates (line $leftovers) — they run twice." \
        "fix: bash setup-ubuntu.sh (moves them out, keeping ~/.${shell}rc.pre-devbox-config.bak)"
    fi
    if [[ "$shell" == "zsh" ]]; then
      omz_lines=$(grep -nE "$omz_source_re" "$rc" | cut -d: -f1 | paste -sd, - || true)
      if [[ -n "$omz_lines" ]]; then
        report_drift "~/.zshrc sources oh-my-zsh itself (line $omz_lines); the devbox zshrc loads it too, so it loads twice." \
          "fix: bash setup-ubuntu.sh (puts the devbox loader in its place)"
      fi
    fi
  done

  # Effective values, from a real interactive zsh: whatever ~/.zshrc does after the
  # loader wins, and only a started shell shows the end result. DISABLE_AUTO_UPDATE
  # and </dev/null keep oh-my-zsh's update prompt from waiting on an answer.
  want_hist=$(grep -m1 '^SHELL_HISTORY_SIZE=' "$SETUP" 2>/dev/null | grep -oE '[0-9]+' | head -1)
  want_omz=$(grep -m1 '^INSTALL_OMZ=' "$SETUP" 2>/dev/null | grep -oE 'true|false' | head -1 || true)
  if command -v zsh >/dev/null 2>&1 && [[ -f "$HOME/.zshrc" ]]; then
    probe=$(DISABLE_AUTO_UPDATE=true timeout 30 zsh -ic \
      'print -r -- "DEVBOX_PROBE|$HISTSIZE|$SAVEHIST|${ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE-}|$+functions[omz]"' \
      </dev/null 2>/dev/null | grep '^DEVBOX_PROBE|' | tail -1)
    if [[ -z "$probe" ]]; then
      report_warn "Could not start an interactive zsh to read its effective settings."
    else
      IFS='|' read -r _ have_hist have_save style omz_loaded <<< "$probe"
      if [[ -n "$want_hist" ]]; then
        for pair in "HISTSIZE:$have_hist" "SAVEHIST:$have_save"; do
          var=${pair%%:*}; have=${pair#*:}
          if [[ -z "$have" || "$have" -lt "$want_hist" ]]; then
            report_drift "zsh ends up with $var=${have:-unset}, below the expected $want_hist — history is being truncated." \
              "fix: remove the later $var= from ~/.zshrc, or adopt it by setting SHELL_HISTORY_SIZE in setup-ubuntu.sh"
          fi
        done
      fi
      case "$style" in
        ''|fg=8|fg=black|fg=0)
          report_drift "zsh ends up with ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE='${style}' — suggestions are invisible on dark themes." \
            "fix: bash setup-ubuntu.sh, or remove the later override from ~/.zshrc" ;;
        *) report_ok "Inline suggestion colour set ($style)." ;;
      esac
      if [[ "$want_omz" == "true" && -d "$HOME/.oh-my-zsh" && "$omz_loaded" != "1" ]]; then
        report_drift "oh-my-zsh is installed but an interactive zsh does not load it." "fix: bash setup-ubuntu.sh"
      fi
    fi
  fi
  if [[ "$want_omz" == "true" && ! -d "$HOME/.oh-my-zsh" ]] && command -v zsh >/dev/null 2>&1; then
    report_drift "oh-my-zsh missing (setup installs it)." "fix: bash setup-ubuntu.sh"
  fi

  # starship.toml (setup never overwrites it, but it should exist)
  if [[ -f "$HOME/.config/starship.toml" ]]; then
    report_ok "starship.toml present."
  else
    report_drift "~/.config/starship.toml missing." "fix: bash setup-ubuntu.sh"
  fi

  # /etc/wsl.conf — setup merges it on WSL only (CONFIGURE_WSL_CONF=auto)
  if on_wsl && [[ -f /etc/wsl.conf ]]; then
    grep -qE 'options[[:space:]]*=[[:space:]]*metadata' /etc/wsl.conf \
      || report_drift "/etc/wsl.conf missing 'options = metadata'." "fix: bash setup-ubuntu.sh"
    grep -qE 'systemd[[:space:]]*=[[:space:]]*true' /etc/wsl.conf \
      || report_warn "/etc/wsl.conf has no 'systemd = true' (expected unless WSL_ENABLE_SYSTEMD=false)."
  elif on_wsl; then
    report_drift "/etc/wsl.conf missing." "fix: bash setup-ubuntu.sh"
  fi

  # default shell = zsh
  login_shell=$(getent passwd "$USER" | cut -d: -f7)
  if [[ "$login_shell" == *zsh ]]; then
    report_ok "Default shell is zsh."
  else
    report_drift "Default shell is '$login_shell', not zsh." "fix: chsh -s \"\$(command -v zsh)\""
  fi

  # git global config keys setup manages
  if command -v git >/dev/null 2>&1; then
    for key in user.name user.email init.defaultBranch pull.rebase push.autoSetupRemote core.pager; do
      if [[ -z "$(git config --global --get "$key" 2>/dev/null)" ]]; then
        report_drift "git config --global $key is unset." "fix: bash setup-ubuntu.sh"
      fi
    done
    # HTTPS auth via the Windows Git Credential Manager (ensure_git_credential_manager),
    # checked only where setup would have wired it: on WSL, with Git for Windows present.
    # The path comes from setup (--find-gcm): Git for Windows moves it between toolchain folders.
    gcm="$(bash "$SETUP" --find-gcm)"
    if on_wsl && grep -qE '^USE_WINDOWS_GCM="\$\{USE_WINDOWS_GCM:-(auto|true)\}"' "$SETUP" && [[ -n "$gcm" ]]; then
      helper=$(git config --global --get credential.helper 2>/dev/null)
      # Either spelling runs GCM through the shell: setup's escaped form or the quoted !"…" form.
      if [[ "$helper" != "${gcm// /\\ }" && "$helper" != "!\"$gcm\"" ]]; then
        report_drift "git credential.helper is '${helper:-unset}', not the Windows Git Credential Manager." \
          "fix: bash setup-ubuntu.sh" "keep: set USE_WINDOWS_GCM=false in setup-ubuntu.sh"
      fi
    fi
  fi

  # Commit signing (ADR 0022): the key itself in user.signingkey (key::, so a dev
  # container's forwarded agent can sign too), and an agent to sign through. Off by
  # default (ADR 0029): checked when GIT_SIGN_COMMITS is true in the environment or
  # as setup's default, the same way setup itself reads it.
  sign_commits="${GIT_SIGN_COMMITS:-$(sed -nE 's/^GIT_SIGN_COMMITS="\$\{GIT_SIGN_COMMITS:-([a-z]+)\}".*/\1/p' "$SETUP")}"
  if command -v git >/dev/null 2>&1 && [[ "$sign_commits" != "true" ]]; then
    # Earlier setups turned signing on; setup leaves that in place rather than undo it.
    if [[ "$(git config --global --get commit.gpgsign 2>/dev/null)" == "true" ]]; then
      report_info "git commit.gpgsign is on, though setup no longer turns signing on (ADR 0029) — keep it: GIT_SIGN_COMMITS=true bash setup-ubuntu.sh; or turn it off: git config --global --unset commit.gpgsign"
    fi
  fi
  if command -v git >/dev/null 2>&1 && [[ "$sign_commits" == "true" ]]; then
    ssh_key="${SSH_KEY_PATH:-$HOME/.ssh/id_ed25519}"   # setup-ubuntu.sh's default
    if [[ ! -f "$ssh_key.pub" ]]; then
      report_info "No SSH key at $ssh_key — commits are not signed. bash setup-ubuntu.sh in a terminal creates one (with a passphrase)."
    else
      want_sk="key::$(awk '{print $1" "$2}' "$ssh_key.pub")"
      have_sk=$(git config --global --get user.signingkey 2>/dev/null || true)
      if [[ "$have_sk" != "$want_sk" ]]; then
        report_drift "git user.signingkey is '${have_sk:-unset}', not the key itself (key::…) — signing fails in a dev container, where that path does not exist" \
          "fix: bash setup-ubuntu.sh"
      fi
      # The wrapper that finds the agent for programs that skip the rc (the T3 Code
      # server and its agents), and the include file that points git at it.
      for gen in ssh-sign gitconfig; do
        if [[ "$(cat "$HOME/.config/devbox/$gen" 2>/dev/null)" != "$(bash "$SETUP" --render-$gen 2>/dev/null)" ]]; then
          report_drift "~/.config/devbox/$gen missing or not what setup-ubuntu.sh generates — commits from tools started outside a shell (T3 Code) may fail to sign" \
            "fix: bash setup-ubuntu.sh"
        fi
      done
      if [[ $'\n'"$(git config --global --get-all include.path 2>/dev/null)"$'\n' != *$'\n'"$HOME/.config/devbox/gitconfig"$'\n'* ]]; then
        report_drift "~/.gitconfig does not include ~/.config/devbox/gitconfig (git's signing wrapper)" "fix: bash setup-ubuntu.sh"
      fi
      if [[ "$(git config --global --get commit.gpgsign 2>/dev/null)" != "true" ]]; then
        report_drift "git commit.gpgsign is not true — commits go out unsigned." "fix: bash setup-ubuntu.sh"
      fi
      agent_sock="${SSH_AUTH_SOCK:-${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/devbox-ssh-agent.socket}"
      agent_keys=$(SSH_AUTH_SOCK="$agent_sock" ssh-add -L 2>/dev/null) && agent_rc=0 || agent_rc=$?
      if (( agent_rc == 2 )); then
        report_drift "No ssh-agent answers at $agent_sock — signed commits fail." \
          "fix: bash setup-ubuntu.sh   (starts devbox-ssh-agent.service; needs systemd in WSL)"
      elif ! grep -qF "$(awk '{print $2}' "$ssh_key.pub")" <<<"$agent_keys"; then
        report_info "The signing key is not loaded in the agent: run ssh-add once per sign-in, or the next signed commit fails."
      fi
      if ssh-keygen -y -P "" -f "$ssh_key" >/dev/null 2>&1; then
        report_info "$ssh_key has no passphrase — bash setup-ubuntu.sh offers to add one (or: ssh-keygen -p -f $ssh_key)."
      fi
    fi
  fi

  # azd signs in through az, so it follows the folder's AZURE_CONFIG_DIR like az does.
  if grep -qE '^AZD_USE_AZ_CLI_AUTH="\$\{AZD_USE_AZ_CLI_AUTH:-true\}"' "$SETUP" && command -v azd >/dev/null 2>&1; then
    azd_cli_auth=$(azd config get auth.useAzCliAuth 2>/dev/null | tr -d '"[:space:]' || true)
    if [[ "$azd_cli_auth" != "true" ]]; then
      report_drift "azd keeps a login of its own (auth.useAzCliAuth is '${azd_cli_auth:-unset}'), so it ignores the folder's AZURE_CONFIG_DIR." \
        "fix: bash setup-ubuntu.sh" "keep: set AZD_USE_AZ_CLI_AUTH=false in setup-ubuntu.sh"
    fi
  fi
fi

# ---------- extras (snap / pipx / npm) ----------
if [[ "$CHECK_EXTRAS" == "true" ]]; then
  section "Extra apps (not in setup)"

  # snap — ignore the base snaps every install carries
  if command -v snap >/dev/null 2>&1; then
    snap_base='^(core|core[0-9]+|snapd|bare|gtk-common-themes|gnome-.*|mesa-.*|snapd-desktop-integration)$'
    while read -r sn _; do
      [[ -z "$sn" || "$sn" == "Name" ]] && continue
      echo "$sn" | grep -qE "$snap_base" && continue
      is_ignored "$sn" "$IGNORE_SNAP" && skip_ignored && continue
      report_drift "Extra snap: $sn" "remove: sudo snap remove $sn" "adopt: add a 'snap install $sn' step to setup-ubuntu.sh"
    done < <(snap list 2>/dev/null)
  fi

  # pipx tools vs expected (pipx install <name>)
  if command -v pipx >/dev/null 2>&1; then
    mapfile -t EXPECTED_PIPX < <(grep -oE 'pipx install [a-z0-9._-]+' "$SETUP" | awk '{print $3}' | sort -u)
    while read -r pkg; do
      [[ -z "$pkg" ]] && continue
      is_ignored "$pkg" "$IGNORE_PIPX" && skip_ignored && continue
      in_list "$pkg" "${EXPECTED_PIPX[@]:-}" || \
        report_drift "Extra pipx tool: $pkg" "remove: pipx uninstall $pkg" "adopt: add 'pipx install $pkg' to setup-ubuntu.sh"
    done < <(pipx list --short 2>/dev/null | awk '{print $1}')
  fi

  # npm globals vs expected (npm install -g <name>)
  if command -v npm >/dev/null 2>&1; then
    mapfile -t EXPECTED_NPM < <(grep -oE 'npm install -g [@a-z0-9._/-]+' "$SETUP" update-ubuntu.sh 2>/dev/null | awk '{print $4}' | sort -u)
    while read -r pkg; do
      # npm and corepack ship bundled with Node — not "extra" installs
      [[ -z "$pkg" || "$pkg" == "npm" || "$pkg" == "corepack" ]] && continue
      is_ignored "$pkg" "$IGNORE_NPM" && skip_ignored && continue
      in_list "$pkg" "${EXPECTED_NPM[@]:-}" || \
        report_drift "Extra npm global: $pkg" "remove: npm uninstall -g $pkg" "adopt: add 'npm install -g $pkg' to setup-ubuntu.sh"
    done < <(npm ls -g --depth=0 --parseable 2>/dev/null | sed '1d' | sed -E 's|.*/node_modules/||')
  fi

  # .NET global tools vs expected (the `ensure_dotnet_tool <package>` lines in setup). `dotnet tool
  # list -g` prints a header row plus a dashed rule before the data, hence +3.
  if command -v dotnet >/dev/null 2>&1; then
    mapfile -t EXPECTED_DOTNET < <(grep -oE '^[[:space:]]*ensure_dotnet_tool [a-zA-Z0-9._-]+' "$SETUP" | awk '{print $2}' | sort -u)
    installed_dotnet=$(dotnet tool list -g 2>/dev/null | tail -n +3 | awk '{print $1}')
    for pkg in "${EXPECTED_DOTNET[@]}"; do
      grep -qxiF "$pkg" <<< "$installed_dotnet" || report_drift "Missing .NET global tool: $pkg" "fix: bash setup-ubuntu.sh"
    done
    while read -r pkg; do
      [[ -z "$pkg" ]] && continue
      is_ignored "$pkg" "$IGNORE_DOTNET" && skip_ignored && continue
      in_list "$pkg" "${EXPECTED_DOTNET[@]:-}" || \
        report_drift "Extra .NET global tool: $pkg" "remove: dotnet tool uninstall -g $pkg" "adopt: add 'ensure_dotnet_tool $pkg <command>' to ensure_dotnet_tools in setup-ubuntu.sh"
    done <<< "$installed_dotnet"
  fi
fi

# ---------- startup & services ----------
if [[ "$CHECK_SERVICES" == "true" ]]; then
  section "Startup & services"

  if command -v systemctl >/dev/null 2>&1; then
    # systemd expected up when WSL_ENABLE_SYSTEMD (default). is-system-running prints
    # 'running'/'degraded' when the manager is PID 1, or errors when it is not.
    state=$(systemctl is-system-running 2>/dev/null || true)
    case "$state" in
      running)  report_ok "systemd is running." ;;
      degraded) report_warn "systemd running but degraded — 'systemctl --failed' to inspect." ;;
      "")       if on_wsl; then report_warn "systemd not managing this session (WSL_ENABLE_SYSTEMD=false?)."
                else report_warn "systemd not managing this session."; fi ;;
      *)        report_warn "systemd state: $state." ;;
    esac

    # Inventory (informational — not counted as drift): units enabled AGAINST their
    # vendor preset, i.e. someone turned them on by hand. Baseline enabled-by-preset
    # units are skipped so the list stays high-signal.
    echo "  startup inventory (informational — review, adopt into setup, or disable):"
    while read -r unit unit_state preset _; do
      [[ -z "$unit" ]] && continue
      # newer systemd prints a PRESET column; flag enabled-but-preset-disabled
      if [[ "$unit_state" == "enabled" && "$preset" == "disabled" ]]; then
        report_info "manually enabled unit: $unit"
      fi
    done < <(systemctl list-unit-files --type=service --state=enabled --no-legend --no-pager 2>/dev/null)

    # user-scoped systemd units enabled against preset (baseline sockets skipped)
    while read -r unit unit_state preset _; do
      [[ -z "$unit" ]] && continue
      if [[ "$unit_state" == "enabled" && "$preset" == "disabled" ]]; then
        report_info "user unit manually enabled: $unit"
      fi
    done < <(systemctl --user list-unit-files --state=enabled --no-legend --no-pager 2>/dev/null)
  else
    report_warn "systemctl not available — skipping service checks."
  fi

  # user crontab (high-signal; usually empty)
  if command -v crontab >/dev/null 2>&1; then
    while read -r line; do
      [[ -z "$line" || "$line" == \#* ]] && continue
      report_info "crontab: $line"
    done < <(crontab -l 2>/dev/null)
  fi
fi

# ---------- docker engine ----------
# On WSL, setup-ubuntu.sh installs NO docker on the Linux side — Rancher Desktop (moby)
# injects the CLI + socket via its WSL integration. A rival apt docker-ce or snap
# docker ships its own dockerd that grabs /var/run/docker.sock ahead of Rancher,
# so the shell silently talks to the wrong engine. The generic services check
# misses this: those daemons sit at preset=enabled, and it never inspects which
# engine owns the socket. This section does.
#
# On a native machine there is no Rancher to shadow: docker-ce is the ordinary
# engine there, so only reachability is reported, never counted as drift.
if [[ "$CHECK_DOCKER" == "true" ]] && ! on_wsl; then
  section "Docker engine"
  if ! command -v docker >/dev/null 2>&1; then
    report_warn "docker CLI not found — install Docker Engine or Rancher Desktop for Linux if you need containers."
  elif os=$(docker info --format '{{.OperatingSystem}}' 2>/dev/null) && [[ -n "$os" ]]; then
    report_ok "docker daemon answers ($os)."
  else
    report_warn "docker CLI present ($(command -v docker)) but the daemon is not reachable."
  fi
elif [[ "$CHECK_DOCKER" == "true" ]]; then
  section "Docker engine (Rancher Desktop)"

  # Shadow engines — any of these is drift that fights Rancher for the socket.
  shadow=0
  if command -v dpkg-query >/dev/null 2>&1; then
    while read -r pkg; do
      [[ -z "$pkg" ]] && continue
      shadow=1
      report_drift "Shadow apt docker package: $pkg" \
        "remove: sudo apt-get purge -y $pkg && sudo apt-get autoremove -y" \
        "why: Rancher Desktop provides docker in WSL; apt docker-ce runs a rival dockerd"
    done < <(dpkg-query -W -f='${Package}\n' docker-ce docker-ce-cli containerd.io docker-ce-rootless-extras 2>/dev/null)
  fi
  if command -v snap >/dev/null 2>&1 && snap list docker >/dev/null 2>&1; then
    shadow=1
    report_drift "Shadow snap docker installed" \
      "remove: sudo snap remove docker" \
      "why: snap dockerd grabs /var/run/docker.sock ahead of Rancher Desktop"
  fi
  [[ "$shadow" == "0" ]] && report_ok "No shadow docker engines (apt/snap)."

  # CLI wired to Rancher, and which daemon actually answers?
  if command -v docker >/dev/null 2>&1; then
    docker_path=$(command -v docker)
    case "$docker_path" in
      *[Rr]ancher*) report_ok "docker CLI is Rancher's ($docker_path)." ;;
      *) report_drift "docker CLI is not Rancher's: $docker_path" \
           "fix: remove shadow docker (above), then re-toggle Rancher Desktop → WSL Integrations" \
           "expect: a path under Rancher Desktop resources or /mnt/wsl/rancher-desktop/bin" ;;
    esac

    os=$(docker info --format '{{.OperatingSystem}}' 2>/dev/null || true)
    case "$os" in
      *"Rancher Desktop"*) report_ok "docker daemon is Rancher Desktop ($os)." ;;
      "") report_warn "docker daemon not reachable — start Rancher Desktop (moby engine)." ;;
      *)  report_drift "docker daemon is not Rancher: $os" \
            "fix: stop/remove the rival dockerd, then re-toggle Rancher Desktop → WSL Integrations" \
            "expect: OperatingSystem = 'Rancher Desktop WSL Distribution'" ;;
    esac
  else
    report_warn "docker CLI not found — enable Rancher Desktop → WSL Integrations for this distro."
  fi
fi

# ---------- opt-in noisy checks ----------
if [[ "$LOCAL_BIN" == "true" ]]; then
  section "/usr/local/bin binaries not in setup"
  for bin in /usr/local/bin/*; do
    [[ -f "$bin" || -L "$bin" ]] || continue
    name=$(basename "$bin")
    # expected if setup drops it here, or if it's any CLI setup otherwise manages
    in_list "$name" "${EXPECTED_LOCALBIN[@]:-}" && continue
    in_list "$name" "${EXPECTED_CMDS[@]:-}" && continue
    report_drift "Extra binary: /usr/local/bin/$name" "remove: sudo rm /usr/local/bin/$name" "adopt: add an ensure_* installer to setup-ubuntu.sh"
  done
fi

if [[ "$APT_EXTRAS" == "true" ]]; then
  section "Manually apt-installed, not in setup (includes base system — review)"
  comm -23 <(apt-mark showmanual 2>/dev/null | sort) <(printf '%s\n' "${EXPECTED_APT[@]}" | sort) \
    | while read -r pkg; do
        [[ -z "$pkg" ]] && continue
        report_drift "Manual apt package: $pkg" "remove: sudo apt remove $pkg" "adopt: add '$pkg' to APT_PACKAGES in setup-ubuntu.sh"
      done
fi

# ---------- version pins ----------
# The three pins in setup-ubuntu.sh track upstream support windows, but every
# ensure_* that uses them short-circuits on "command already present" — so bumping
# a pin provisions a NEW machine correctly and silently does nothing to this one.
# Nothing else would ever tell you, hence this section. Read-only, like the rest:
# `update-ubuntu.sh --pins` is what actually performs the upgrade.
if [[ "$CHECK_PINS" == "true" ]]; then
  section "Version pins"

  # Parsed from setup-ubuntu.sh so the pin lives in exactly one place.
  setup_pin() { grep -m1 "^${1}=" "$SETUP" | sed -e 's/^[^:]*:-//' -e 's/}.*//'; }

  pin_drift() {  # label, want, have, extra-hint
    report_drift "$1: pinned $2, installed $3" \
      "fix:  bash update-ubuntu.sh --pins" \
      "keep: change the pin in setup-ubuntu.sh${4:+ ($4)}"
  }

  want_dotnet=$(setup_pin DOTNET_SDK_VERSION)
  if [[ -n "$want_dotnet" ]] && command -v dotnet >/dev/null 2>&1; then
    if dotnet --list-sdks 2>/dev/null | grep -q "^${want_dotnet}\."; then
      report_ok "dotnet SDK ${want_dotnet}.x installed."
    else
      have=$(dotnet --list-sdks 2>/dev/null | awk '{print $1}' | paste -sd, - )
      report_drift "dotnet SDK: pinned ${want_dotnet}.x, installed ${have:-none}" \
        "fix:  bash setup-ubuntu.sh   (adds it alongside; SDKs coexist, nothing is removed)" \
        "keep: change DOTNET_SDK_VERSION in setup-ubuntu.sh"
    fi
  fi

  want_kubectl=$(setup_pin KUBECTL_VERSION)
  # Only a kubectl inside the distro counts: on WSL, Rancher Desktop's Windows
  # copy under /mnt/c is on PATH as well, and setup used to skip on it (B5).
  kubectl_bin=$(type -aP kubectl 2>/dev/null | grep -v '^/mnt/' | head -1 || true)
  if [[ -n "$want_kubectl" && -z "$kubectl_bin" ]]; then
    if command -v kubectl >/dev/null 2>&1; then
      report_drift "kubectl: only a Windows copy on PATH ($(command -v kubectl)), none in the distro" \
        "fix: bash setup-ubuntu.sh   (installs the pinned ${want_kubectl} through mise)"
    else
      report_drift "kubectl not installed" "fix: bash setup-ubuntu.sh"
    fi
  elif [[ -n "$want_kubectl" ]]; then
    have=$("$kubectl_bin" version --client 2>/dev/null | grep -oE 'v[0-9]+\.[0-9]+' | head -1)
    [[ "$have" == "$want_kubectl" ]] \
      && report_ok "kubectl ${want_kubectl} installed." \
      || report_drift "kubectl: pinned ${want_kubectl}, installed ${have:-unknown}" \
           "fix:  bash setup-ubuntu.sh   (mise installs the pinned minor beside the old one)" \
           "keep: change KUBECTL_VERSION in setup-ubuntu.sh"
  fi

  want_node=$(setup_pin NODE_MAJOR_VERSION)
  if [[ -n "$want_node" ]]; then
    if [[ -f "$NODE_DEFAULT_FILE" ]]; then
      have=$(sed -n 's/^node = "\([^"]*\)".*/\1/p' "$NODE_DEFAULT_FILE" | head -1)
      node_default=$(cd "$HOME" && node --version 2>/dev/null || true)
      [[ "$have" == "$want_node" ]] \
        && report_ok "node ${want_node}.x is the default (${node_default:-not installed})." \
        || pin_drift "node (default, $NODE_DEFAULT_FILE)" "${want_node}" "${have:-unset}"
    elif grep -q '^INSTALL_NODE="${INSTALL_NODE:-true}"' "$SETUP"; then
      report_drift "No default Node ($NODE_DEFAULT_FILE missing) — setup provides Node through mise" "fix: bash setup-ubuntu.sh"
    fi
  fi
fi

# ---------- node toolchain ----------
# Setup provides Node through mise, with npm globals in one prefix shared by every
# Node version. Anything else providing node — fnm, the apt package, NodeSource, nvm,
# a root-owned global prefix from before — is either shadowed by mise or shadowing it,
# and never updated either way. The `node` that wins PATH can look fine while an
# off-pin copy sits behind it, reachable as `nodejs`, /usr/bin/node, or from any
# shell that skipped the rc block, so each is checked on its own.
if [[ "$CHECK_CONFIG" == "true" && -f "$NODE_DEFAULT_FILE" ]]; then
  section "Node toolchain (mise)"
  node_clean=true

  if [[ -d "$FNM_DIR" ]]; then
    node_clean=false
    report_drift "fnm and its Node versions are still in $FNM_DIR (unused: mise provides Node)" \
      "fix: bash setup-ubuntu.sh   (removes it)" "or:  rm -rf $FNM_DIR"
  fi

  apt_node=$(dpkg-query -W -f='${db:Status-Status} ${Version}' nodejs 2>/dev/null || true)
  if [[ "$apt_node" == installed\ * ]]; then
    node_clean=false
    report_drift "apt nodejs ${apt_node#installed } installed alongside mise's Node" \
"fix: bash setup-ubuntu.sh   (offers to migrate it; MIGRATE_LEGACY_NODE=yes to skip the prompt)" \
      "or:  sudo apt-get purge nodejs npm && sudo apt-get autoremove"
  fi
  if [[ -f /etc/apt/sources.list.d/nodesource.list ]]; then
    node_clean=false
    report_drift "NodeSource apt repo still configured" \
"fix: bash setup-ubuntu.sh   (offers to migrate it; MIGRATE_LEGACY_NODE=yes to skip the prompt)" \
      "or:  sudo rm /etc/apt/sources.list.d/nodesource.list /etc/apt/keyrings/nodesource.gpg"
  fi
  for rc in "$HOME/.bashrc" "$HOME/.zshrc"; do
    if [[ -f "$rc" ]] && grep -q 'NVM_DIR' "$rc"; then
      node_clean=false
      report_drift "$(basename "$rc") still loads nvm (slows startup; mise supersedes it)" \
"fix: bash setup-ubuntu.sh   (offers to migrate it; MIGRATE_LEGACY_NODE=yes to skip the prompt)" \
        "or:  remove the NVM_DIR lines from $rc, then rm -rf ~/.nvm"
    fi
  done
  for dir in /usr/local/lib/node_modules /usr/lib/node_modules; do
    [[ "$dir" == "$NPM_GLOBAL_PREFIX/lib/node_modules" ]] && continue
    leftovers=$(find "$dir" -mindepth 1 -maxdepth 1 ! -name npm ! -name corepack -printf '%f ' 2>/dev/null)
    if [[ -n "$leftovers" ]]; then
      node_clean=false
      report_drift "npm globals left in old root-owned prefix $dir: $leftovers" \
"fix: bash setup-ubuntu.sh   (offers to reinstall them under mise's Node and remove these; MIGRATE_LEGACY_NODE=yes to skip the prompt)" \
        "or:  sudo rm -rf $dir/<pkg> plus its link in ${dir%/lib/node_modules}/bin"
    fi
  done
  if command -v npm >/dev/null 2>&1; then
    npm_prefix=$(npm prefix -g 2>/dev/null)
    if [[ "$npm_prefix" != "$NPM_GLOBAL_PREFIX" ]]; then
      node_clean=false
      report_drift "npm global prefix is ${npm_prefix:-unset} (expected $NPM_GLOBAL_PREFIX — globals would be per Node version)" \
        "fix: bash setup-ubuntu.sh"
    fi
  fi

  # Several node installs on PATH — the winner depends on rc load order, and
  # `nodejs` / non-interactive shells may get a different one. Windows copies under
  # /mnt/ arrive via interop PATH and are ignored; usrmerge makes /bin and /usr/bin
  # one directory, so dedupe on the resolved path.
  node_paths=$(type -ap node 2>/dev/null | grep -v -e '^/mnt/' -e "^$MISE_SHIMS/" | while read -r p; do readlink -f "$p"; done | awk '!seen[$0]++' || true)
  if [[ $(grep -c . <<<"$node_paths") -gt 1 ]]; then
    node_clean=false
    report_warn "multiple node installs on PATH (first wins): $(paste -sd' ' <<<"$node_paths")"
  fi

  [[ "$node_clean" == "true" ]] && report_ok "mise is the only Node provider; npm globals in $NPM_GLOBAL_PREFIX."
fi

# ---------- .NET toolchain ----------
# Setup installs .NET with dotnet-install.sh into DOTNET_INSTALL_DIR, because
# Ubuntu's apt feed only ever ships the 1xx feature band. An apt SDK left beside it
# is shadowed in a devbox shell but is still what /usr/bin/dotnet — and any shell
# that skipped the rc file — runs, stuck on 1xx; so it is drift even when the
# `dotnet` on PATH looks right.
if [[ "$CHECK_CONFIG" == "true" ]] && grep -q '^INSTALL_DOTNET="${INSTALL_DOTNET:-true}"' "$SETUP"; then
  section ".NET toolchain ($DOTNET_INSTALL_DIR)"
  dotnet_clean=true

  if [[ ! -x "$DOTNET_INSTALL_DIR/dotnet" ]]; then
    dotnet_clean=false
    report_drift "no .NET in $DOTNET_INSTALL_DIR — setup installs it there (newest feature band)" "fix: bash setup-ubuntu.sh"
  fi
  apt_dotnet=$(dpkg-query -W -f='${db:Status-Status} ${Package}\n' 2>/dev/null \
    | awk '$1 == "installed" && $2 ~ /^(dotnet-|aspnetcore-|netstandard-targeting-pack)/ {print $2}' | paste -sd' ' -)
  if [[ -n "$apt_dotnet" ]]; then
    dotnet_clean=false
    report_drift "apt .NET installed alongside $DOTNET_INSTALL_DIR (1xx feature band only): $apt_dotnet" \
      "fix: bash setup-ubuntu.sh   (reinstalls its SDKs in $DOTNET_INSTALL_DIR, then offers to purge; MIGRATE_APT_DOTNET=yes to skip the prompt)" \
      "or:  sudo apt-get purge $apt_dotnet && sudo apt-get autoremove"
  fi

  # Several dotnet installs on PATH: which one runs depends on rc load order. As
  # for node: Windows copies under /mnt/ are interop and ignored, and the resolved
  # path dedupes usrmerge's /bin vs /usr/bin.
  dotnet_paths=$(type -ap dotnet 2>/dev/null | grep -v '^/mnt/' | while read -r p; do readlink -f "$p"; done | awk '!seen[$0]++' || true)
  if [[ $(grep -c . <<<"$dotnet_paths") -gt 1 ]]; then
    dotnet_clean=false
    report_warn "multiple dotnet installs on PATH (first wins): $(paste -sd' ' <<<"$dotnet_paths")"
  fi

  [[ "$dotnet_clean" == "true" ]] && report_ok "$DOTNET_INSTALL_DIR is the only .NET; SDKs: $("$DOTNET_INSTALL_DIR/dotnet" --list-sdks 2>/dev/null | awk '{print $1}' | paste -sd' ' -)."
fi

# ---------- summary ----------
echo
if [[ $drift -eq 0 ]]; then
  echo "No drift detected — machine matches setup."
else
  echo "$drift drift item(s) found. Each lists a fix and (for extras) how to adopt it into setup."
  echo "Tip: rerun with --apt-extras / --local-bin for the noisier checks."
fi
if [[ $ignored -gt 0 ]]; then
  echo "$ignored extra(s) silenced by the IGNORE_* lists at the top of this script."
fi
