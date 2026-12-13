#!/usr/bin/env bash
set -euo pipefail

# =========================
# PARAMETERS (edit these)
# =========================

# Where this Ubuntu runs, which decides the Windows-facing steps:
#   wsl    — inside WSL2 on a Windows host set up by setup-windows.ps1: /etc/wsl.conf,
#            Git for Windows' Credential Manager, Git identity from the Windows (Entra)
#            user, docker from Rancher Desktop's WSL integration
#   native — a standalone Ubuntu machine (or a container): none of the above
#   auto   — detect it (WSL_DISTRO_NAME or /run/WSL; a container on a WSL host is native)
# The settings below marked `auto` follow it; set them to true/false to override.
DEVBOX_ENV="${DEVBOX_ENV:-auto}"

GIT_NAME="${GIT_NAME:-}"
GIT_EMAIL="${GIT_EMAIL:-}"

# When GIT_NAME/GIT_EMAIL are empty they are taken from the existing global Git
# config, then — on WSL only — derived from the logged-in Windows (Entra) user via
# interop. Explicitly-set env vars always win.
AUTO_DETECT_GIT_IDENTITY="${AUTO_DETECT_GIT_IDENTITY:-true}"

# Where you keep repos
CODE_DIR="${CODE_DIR:-$HOME/code}"

# Base packages (keep this minimal if you rely on devcontainers)
APT_PACKAGES=(
  ca-certificates
  curl
  wget
  unzip
  zip
  git
  gnupg
  lsb-release
  build-essential
  jq
  ripgrep
  fd-find
  fzf
  zsh
  file      # yazi's mime-type detection
  micro     # terminal editor with familiar keys (Ctrl+S, Ctrl+Q)
  direnv    # loads a repo's own .envrc; devbox's per-folder convention is mise (INSTALL_MISE)
)

# Optional installs
INSTALL_GITHUB_CLI="${INSTALL_GITHUB_CLI:-true}"
INSTALL_KUBECTL="${INSTALL_KUBECTL:-true}"
KUBECTL_VERSION="${KUBECTL_VERSION:-v1.37}"   # Kubernetes minor version for apt repo. Keep within one
                                              # minor of the clusters you talk to (kubectl skew policy);
                                              # upstream supports only the newest three. https://kubernetes.io/releases/
INSTALL_HELM="${INSTALL_HELM:-true}"
INSTALL_K9S="${INSTALL_K9S:-true}"
INSTALL_KUBECTX="${INSTALL_KUBECTX:-true}"
INSTALL_KUBELOGIN="${INSTALL_KUBELOGIN:-true}"    # Entra ID credential plugin — required by kubectl against AKS
INSTALL_OPENTOFU="${INSTALL_OPENTOFU:-true}"      # `tofu` — Terraform-compatible IaC, from OpenTofu's apt repo
INSTALL_AZURE_CLI="${INSTALL_AZURE_CLI:-true}"    # `az`, from Microsoft's apt repo. Extensions go to one shared
                                                  # AZURE_EXTENSION_DIR, so a per-folder AZURE_CONFIG_DIR keeps them
INSTALL_MISE="${INSTALL_MISE:-true}"              # per-folder environment: a trusted mise.toml's [env] — e.g. a
                                                  # client's KUBECONFIG and AZURE_CONFIG_DIR, see docs/ubuntu.md
INSTALL_1PASSWORD_CLI="${INSTALL_1PASSWORD_CLI:-true}"  # `op`, from 1Password's apt repo. On WSL it cannot reach the
                                                  # Windows desktop app; use op.exe for that (docs/ubuntu.md)
INSTALL_1PASSWORD_APP="${INSTALL_1PASSWORD_APP:-auto}"  # 1Password desktop app, same repo — auto: on native only;
                                                  # on WSL the Windows app is the one to use (setup-windows.ps1)
OP_USE_WINDOWS_EXE="${OP_USE_WINDOWS_EXE:-true}"   # on WSL, `op` → the Windows op.exe when it is on PATH, so it
                                                  # unlocks through the Windows 1Password app (Windows Hello)
BROWSER_USE_WINDOWS_EDGE="${BROWSER_USE_WINDOWS_EDGE:-true}"  # on WSL, $BROWSER → Edge on Windows, so az login /
                                                  # gh auth login open their sign-in page there, not in a
                                                  # Linux browser under WSLg
INSTALL_STARSHIP="${INSTALL_STARSHIP:-true}"
STARSHIP_PRESET="${STARSHIP_PRESET:-nerd-font-symbols}"   # `starship preset --list`; empty keeps the built-in default

# Modern CLI tools (shell experience)
INSTALL_ZOXIDE="${INSTALL_ZOXIDE:-true}"            # smart cd (z / zi)
INSTALL_BAT="${INSTALL_BAT:-true}"                  # cat with syntax highlighting (bat shim over batcat)
INSTALL_EZA="${INSTALL_EZA:-true}"                  # modern ls with icons
INSTALL_DELTA="${INSTALL_DELTA:-true}"              # git-delta: nicer diffs (wires git core.pager)
INSTALL_LAZYGIT="${INSTALL_LAZYGIT:-true}"          # git TUI
INSTALL_STERN="${INSTALL_STERN:-true}"              # multi-pod Kubernetes log tailing
INSTALL_GLOW="${INSTALL_GLOW:-true}"                # rendered markdown in the terminal
INSTALL_YQ="${INSTALL_YQ:-true}"                    # jq for YAML/TOML/XML (mikefarah's Go yq, not apt's Python wrapper)
INSTALL_SOPS="${INSTALL_SOPS:-true}"                # encrypted secrets files (age / Azure Key Vault / KMS)
INSTALL_YAZI="${INSTALL_YAZI:-true}"                # terminal file manager (`y` cds to where you quit)
INSTALL_ATUIN="${INSTALL_ATUIN:-true}"              # zsh history in SQLite with cwd/repo: Ctrl+R picker and
                                                    # ghost text that prefer this directory, then this repo
DEFAULT_EDITOR="${DEFAULT_EDITOR-micro}"            # EDITOR/VISUAL in the shell config (git, yazi, crontab -e);
                                                    # an EDITOR already exported earlier wins. Empty = leave unset
INSTALL_ZSH_PLUGINS="${INSTALL_ZSH_PLUGINS:-true}"  # zsh-autosuggestions + zsh-syntax-highlighting
INSTALL_OMZ="${INSTALL_OMZ:-true}"                  # oh-my-zsh: framework only (completion, git aliases,
                                                    # tab-title support). Starship stays the prompt, so
                                                    # ZSH_THEME is forced empty — see ensure_omz.
OMZ_PLUGINS="${OMZ_PLUGINS:-git fzf-tab zsh-autosuggestions zsh-syntax-highlighting}"
# fzf-tab replaces the Tab completion menu with fzf (fuzzy filter + preview). It has to
# load after compinit but before the plugins that wrap widgets, hence its place above.
# Plugins omz loads from its own custom/plugins clones (upstream tracks newer than apt —
# the apt zsh-autosuggestions is 0.7.0 and suggests less). Cloned by ensure_omz, pulled by
# update-ubuntu.sh. ensure_zsh_plugins falls back to the apt packages when a clone is
# absent, and never sources one that omz already loads.
OMZ_CUSTOM_PLUGINS=(
  "zsh-autosuggestions https://github.com/zsh-users/zsh-autosuggestions"
  "zsh-syntax-highlighting https://github.com/zsh-users/zsh-syntax-highlighting"
  "fzf-tab https://github.com/Aloxaf/fzf-tab"
)

# Shell history + inline suggestion UX (the zsh counterpart of the Windows
# PSReadLine block). Off-by-default zsh keeps 1000 lines and oh-my-zsh raises that
# to only SAVEHIST=10000, which silently truncates the history file on every write.
CONFIGURE_SHELL_HISTORY="${CONFIGURE_SHELL_HISTORY:-true}"
SHELL_HISTORY_SIZE="${SHELL_HISTORY_SIZE:-200000}"          # HISTSIZE/SAVEHIST for zsh, HISTSIZE/HISTFILESIZE for bash
# zsh-autosuggestions defaults to fg=8 ("bright black"), which sits a shade off the
# background on the OneHalfDark/Windows Terminal palettes and reads as no suggestion
# at all. Same problem, same fix as PSReadLine's InlinePrediction colour on Windows.
ZSH_AUTOSUGGEST_COLOR="${ZSH_AUTOSUGGEST_COLOR:-fg=#7f849c}"

INSTALL_NODE="${INSTALL_NODE:-true}"             # Node via fnm (per-project versions; see ensure_node)
NODE_MAJOR_VERSION="${NODE_MAJOR_VERSION:-24}"   # fnm default. Active LTS (22 reached EOL Sep 2026);
                                                 # https://nodejs.org/en/about/previous-releases
FNM_DIR="${FNM_DIR:-$HOME/.local/share/fnm}"     # fnm binary + every Node version it installs
NPM_GLOBAL_PREFIX="${NPM_GLOBAL_PREFIX:-$HOME/.local}"   # npm -g target shared by all Node versions;
                                                         # binaries land in $NPM_GLOBAL_PREFIX/bin
MIGRATE_LEGACY_NODE="${MIGRATE_LEGACY_NODE:-ask}"      # ask | yes | no — move off apt nodejs / NodeSource / nvm
                                                         # and old root-owned npm globals (see migrate_legacy_node)

# Agentic CLIs.
# Claude Code comes from its own installer (ensure_claude_code) and needs no Node.
# Codex is an npm global installed by ensure_node (so it needs INSTALL_NODE): it
# lands in NPM_GLOBAL_PREFIX like ncu does, and `update-ubuntu.sh` bumps it with
# the other globals.
# T3 Code is a GUI over those agents, from its own installer (ensure_t3_code); it
# does not update itself, so `update-ubuntu.sh` runs `t3 update`. On WSL the
# Windows desktop app is the one to use: select this distro under Settings →
# Sharing & access and the app runs and updates its own server here (ADR 0016).
# The CLI would only compete with it for ~/.t3, so WSL gets just the agent CLIs.
# OpenCode (opencode.ai) is a provider-agnostic agent CLI, from its own installer
# (ensure_opencode): a native binary in ~/.opencode/bin plus a ~/.local/bin shim.
# Not the npm package — that is a wrapper whose postinstall picks the binary, and
# npm skips postinstall scripts it has not been told to allow. `update-ubuntu.sh`
# reruns the installer when a newer release is out.
INSTALL_CLAUDE_CODE="${INSTALL_CLAUDE_CODE:-true}"   # `claude` — native install, self-updating
INSTALL_CODEX="${INSTALL_CODEX:-true}"               # `codex`  — @openai/codex
INSTALL_OPENCODE="${INSTALL_OPENCODE:-true}"         # `opencode` — opencode.ai native binary
INSTALL_T3_CODE="${INSTALL_T3_CODE:-auto}"           # `t3`     — T3 Code CLI/server (t3.codes) — auto: on native only
MIGRATE_WSL_T3_CODE="${MIGRATE_WSL_T3_CODE:-ask}"    # ask | yes | no — on WSL, `t3 uninstall` a CLI install left by
                                                     # an earlier setup (threads in ~/.t3/userdata are kept)
CONFIGURE_WSL_CONF="${CONFIGURE_WSL_CONF:-auto}"   # merge /etc/wsl.conf — auto: on WSL only
WSL_ENABLE_SYSTEMD="${WSL_ENABLE_SYSTEMD:-true}"   # requires Windows 11 22H2+ / WSL 2.0
SET_ZSH_DEFAULT="${SET_ZSH_DEFAULT:-true}"
SET_GIT_DEFAULTS="${SET_GIT_DEFAULTS:-true}"
ENSURE_SSH_KEY="${ENSURE_SSH_KEY:-true}"
INSTALL_DOTNET="${INSTALL_DOTNET:-true}"
DOTNET_SDK_VERSION="${DOTNET_SDK_VERSION:-10.0}"  # current LTS, supported to Nov 2028. 8.0 is the previous
                                                  # LTS and leaves support Nov 2026; https://dotnet.microsoft.com/download
DOTNET_INSTALL_DIR="${DOTNET_INSTALL_DIR:-$HOME/.dotnet}"   # SDKs from dotnet-install.sh, newest feature band
                                                            # (see ensure_dotnet — Ubuntu's apt feed has 1xx only)
MIGRATE_APT_DOTNET="${MIGRATE_APT_DOTNET:-ask}"   # ask | yes | no — purge apt dotnet-sdk-* once its SDKs
                                                  # are reinstalled in DOTNET_INSTALL_DIR (see migrate_apt_dotnet)
INSTALL_ASPIRE="${INSTALL_ASPIRE:-true}"          # `aspire` CLI from aspire.dev (needs a .NET SDK to run an AppHost)
INSTALL_AZD="${INSTALL_AZD:-true}"                # `azd` — Azure Developer CLI; provisions and deploys an Aspire AppHost
AZD_USE_AZ_CLI_AUTH="${AZD_USE_AZ_CLI_AUTH:-true}"  # azd signs in through az (auth.useAzCliAuth), so it follows the
                                                    # folder's AZURE_CONFIG_DIR instead of keeping a login of its own
INSTALL_DOTNET_TOOLS="${INSTALL_DOTNET_TOOLS:-true}"  # .NET global tools, listed in ensure_dotnet_tools: dotnet-outdated
                                                      # (the NuGet counterpart to ncu), dotnet-ef, linux-dev-certs
INSTALL_PYTHON="${INSTALL_PYTHON:-true}"          # python3 venv/pip + pipx + uv
DOCKER_CHECK="${DOCKER_CHECK:-true}"              # verify docker answers (on WSL: Rancher Desktop's integration)
GIT_SIGN_COMMITS="${GIT_SIGN_COMMITS:-true}"      # SSH-sign commits/tags with the generated key
USE_WINDOWS_GCM="${USE_WINDOWS_GCM:-auto}"        # HTTPS git auth via Git for Windows' Credential Manager
                                                  # (Entra/browser sign-in; Azure DevOps and GitHub) — auto: on WSL only

# Git defaults
GIT_DEFAULT_BRANCH="${GIT_DEFAULT_BRANCH:-main}"
GIT_AUTOCRLF="${GIT_AUTOCRLF:-input}"             # LF in the repo; also right on WSL next to Windows checkouts
SSH_KEY_TYPE="${SSH_KEY_TYPE:-ed25519}"
SSH_KEY_PATH="${SSH_KEY_PATH:-$HOME/.ssh/id_ed25519}"

# =========================
# IMPLEMENTATION
# =========================

CURRENT_STEP=0
TOTAL_STEPS=0

log() {
  CURRENT_STEP=$(( CURRENT_STEP + 1 ))
  printf "\n[%d/%d] %s\n" "$CURRENT_STEP" "$TOTAL_STEPS" "$*"
}

is_pkg_installed() {
  dpkg -s "$1" >/dev/null 2>&1
}

ensure_pkg() {
  local pkg="$1"
  if is_pkg_installed "$pkg"; then
    echo "✓ apt package already installed: $pkg"
  else
    echo "→ Installing apt package: $pkg"
    sudo apt-get install -y "$pkg"
  fi
}

ensure_dir() {
  local d="$1"
  if [[ -d "$d" ]]; then
    echo "✓ Directory exists: $d"
  else
    echo "→ Creating directory: $d"
    mkdir -p "$d"
  fi
}

ensure_git_config() {
  local key="$1"
  local val="$2"
  local current
  current="$(git config --global --get "$key" || true)"
  if [[ "$current" == "$val" ]]; then
    echo "✓ git config $key already set"
  else
    echo "→ Setting git config $key = $val"
    git config --global "$key" "$val"
  fi
}

win_strip() {
  # Windows tools emit trailing CR (+ whitespace); strip to a clean single line.
  tr -d '\r' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' | head -n1
}

# Resolves DEVBOX_ENV=auto to wsl or native, then every `auto` setting that follows
# it. WSL_DISTRO_NAME is set in every WSL session but dropped by sudo; /run/WSL is
# there either way. Neither reaches a container, whose kernel string still says
# "microsoft" on a WSL host — which is why /proc/version is not the test.
detect_devbox_env() {
  case "$DEVBOX_ENV" in
    wsl|native) ;;
    auto)
      if [[ -n "${WSL_DISTRO_NAME:-}" || -d /run/WSL ]]; then DEVBOX_ENV=wsl; else DEVBOX_ENV=native; fi ;;
    *) echo "ERROR: DEVBOX_ENV must be auto, wsl or native (got '$DEVBOX_ENV')." >&2; exit 1 ;;
  esac
  resolve_auto CONFIGURE_WSL_CONF
  resolve_auto USE_WINDOWS_GCM
  resolve_auto_native INSTALL_1PASSWORD_APP
  resolve_auto_native INSTALL_T3_CODE
}

on_wsl() { [[ "$DEVBOX_ENV" == "wsl" ]]; }

# `auto` → true on WSL, false on native; an explicit true/false is left alone.
resolve_auto() {
  local -n setting="$1"
  [[ "$setting" == "auto" ]] || return 0
  if on_wsl; then setting=true; else setting=false; fi
}

# The reverse, for the desktop apps WSL gets from Windows: `auto` → true on native.
resolve_auto_native() {
  local -n setting="$1"
  [[ "$setting" == "auto" ]] || return 0
  if on_wsl; then setting=false; else setting=true; fi
}

# An identity already in the global Git config wins over detection, as on Windows
# (Ensure-GitIdentity): a rerun never swaps a name you set for a detected one.
existing_git_identity() {
  [[ -n "$GIT_NAME" ]]  || GIT_NAME="$(git config --global --get user.name 2>/dev/null || true)"
  [[ -n "$GIT_EMAIL" ]] || GIT_EMAIL="$(git config --global --get user.email 2>/dev/null || true)"
}

detect_windows_git_identity() {
  [[ "$AUTO_DETECT_GIT_IDENTITY" == "true" ]] || return 0
  # Only meaningful on WSL, where Windows interop binaries are on PATH.
  on_wsl || return 0

  if [[ -z "$GIT_EMAIL" ]] && ensure_command whoami.exe; then
    local upn
    upn="$(whoami.exe /upn 2>/dev/null | win_strip)"
    if [[ "$upn" == *@*.* ]]; then
      GIT_EMAIL="$upn"
      echo "→ Detected Git email from Windows UPN: $GIT_EMAIL"
    fi
  fi

  if [[ -z "$GIT_NAME" ]] && ensure_command powershell.exe; then
    local disp
    disp="$(powershell.exe -NoProfile -NonInteractive -Command \
      "(Get-ItemProperty -Path 'HKLM:\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Authentication\\LogonUI' -Name LastLoggedOnDisplayName -ErrorAction SilentlyContinue).LastLoggedOnDisplayName" \
      2>/dev/null | win_strip)"
    if [[ -n "$disp" ]]; then
      GIT_NAME="$disp"
      echo "→ Detected Git name from Windows logon display name: $GIT_NAME"
    fi
  fi

  # Fallback: derive a name from the UPN local-part (e.g. thomas.solbjor -> Thomas Solbjor).
  if [[ -z "$GIT_NAME" && -n "$GIT_EMAIL" ]]; then
    GIT_NAME="$(echo "${GIT_EMAIL%%@*}" | tr '._-' '   ' \
      | sed -e 's/\b\(.\)/\u\1/g' -e 's/[[:space:]]\+/ /g' -e 's/^ //;s/ $//')"
    echo "→ Derived Git name from email local-part: $GIT_NAME"
  fi
}

ensure_git_safe_directory() {
  # Repos on /mnt/c or accessed across the \\wsl$ boundary can trip Git's
  # "dubious ownership" guard. Mark CODE_DIR trusted (idempotent — no duplicate entry).
  local dir="$1"
  if git config --global --get-all safe.directory 2>/dev/null | grep -qxF "$dir"; then
    echo "✓ git safe.directory already set: $dir"
  else
    echo "→ Marking git safe.directory: $dir"
    git config --global --add safe.directory "$dir"
  fi
}

# HTTPS remotes authenticate through the Windows Git Credential Manager that Git
# for Windows ships (setup-windows.ps1 installs it): browser/Entra sign-in, tokens
# kept in the Windows credential store, one login shared by both sides. The SSH
# key below still covers GitHub over SSH; Azure DevOps clients mostly hand out
# HTTPS URLs, which is where this earns its place.
# Git for Windows has moved GCM between toolchain folders (mingw64 → ucrt64; ARM
# builds use clangarm64), so look in each rather than pin one path. Prints the
# first hit, or nothing. `--find-gcm` exposes this to audit-ubuntu.sh.
find_windows_gcm() {
  local dir gcm
  for dir in ucrt64 mingw64 clangarm64; do
    gcm="/mnt/c/Program Files/Git/$dir/bin/git-credential-manager.exe"
    if [[ -x "$gcm" ]]; then
      printf '%s\n' "$gcm"
      return
    fi
  done
}

# Whether credential.helper value $1 runs GCM at path $2. Two spellings work, since
# the helper is run through the shell: the escaped form setup writes, and the
# quoted `!"…"` form other guides (and GCM's own docs) use.
gcm_helper_matches() {
  [[ "$1" == "${2// /\\ }" || "$1" == "!\"$2\"" ]]
}

ensure_git_credential_manager() {
  local gcm current
  gcm="$(find_windows_gcm)"
  if [[ -z "$gcm" ]]; then
    echo "⚠ Git Credential Manager not found under /mnt/c/Program Files/Git/{ucrt64,mingw64,clangarm64}/bin — install Git for Windows (setup-windows.ps1), then rerun"
    return
  fi
  current="$(git config --global --get credential.helper || true)"
  if gcm_helper_matches "$current" "$gcm"; then
    echo "✓ git config credential.helper already set ($gcm)"
  else
    ensure_git_config "credential.helper" "${gcm// /\\ }"
  fi
  # Azure Repos scopes credentials per organisation, which lives in the URL path.
  # Scoped to dev.azure.com rather than set globally: a global useHttpPath makes
  # GCM store (and prompt for) a separate GitHub credential per repository.
  ensure_git_config "credential.https://dev.azure.com.useHttpPath" "true"
}

ensure_ssh_key() {
  if [[ -f "$SSH_KEY_PATH" ]]; then
    echo "✓ SSH key exists: $SSH_KEY_PATH"
    return
  fi
  echo "→ Creating SSH key: $SSH_KEY_PATH"
  mkdir -p "$(dirname "$SSH_KEY_PATH")"
  ssh-keygen -t "$SSH_KEY_TYPE" -f "$SSH_KEY_PATH" -N "" -C "$GIT_EMAIL"
  echo "✓ Created SSH key. Public key:"
  cat "${SSH_KEY_PATH}.pub"
}

ensure_command() {
  command -v "$1" >/dev/null 2>&1
}

# Latest release tag of a GitHub repo, or a non-zero return with a reason.
# Unauthenticated, the API allows 60 calls/hour per IP — a corporate NAT shares
# that budget with everyone behind it, and an empty tag would otherwise build a
# URL like .../download//k9s_... that fails with an unrelated-looking curl/tar
# error. So authenticate when a token is to hand, and fail clearly when not.
gh_latest_tag() {
  local repo="$1" tag token="${GITHUB_TOKEN:-${GH_TOKEN:-}}" auth=()
  if [[ -z "$token" ]] && ensure_command gh; then
    token="$(gh auth token 2>/dev/null || true)"
  fi
  [[ -n "$token" ]] && auth=(-H "Authorization: Bearer $token")
  tag="$(curl -fsSL "${auth[@]}" "https://api.github.com/repos/${repo}/releases/latest" 2>/dev/null \
    | grep '"tag_name"' | cut -d'"' -f4)" || true
  if [[ -z "$tag" ]]; then
    echo "⚠ Could not resolve the latest ${repo} release — GitHub API rate limit or no network?" >&2
    echo "  Authenticate and rerun: export GITHUB_TOKEN=... or run 'gh auth login'" >&2
    return 1
  fi
  printf '%s\n' "$tag"
}

ensure_kubectl() {
  if ensure_command kubectl; then
    echo "✓ kubectl already installed"
    return
  fi
  echo "→ Installing kubectl (${KUBECTL_VERSION})"
  if [[ ! -f /etc/apt/keyrings/kubernetes-apt-keyring.gpg ]]; then
    sudo mkdir -p /etc/apt/keyrings
    curl -fsSL "https://pkgs.k8s.io/core:/stable:/${KUBECTL_VERSION}/deb/Release.key" \
      | sudo gpg --dearmor -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg
  fi
  if [[ ! -f /etc/apt/sources.list.d/kubernetes.list ]]; then
    echo "deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/${KUBECTL_VERSION}/deb/ /" \
      | sudo tee /etc/apt/sources.list.d/kubernetes.list > /dev/null
    sudo apt-get update -y
  fi
  sudo apt-get install -y kubectl
  echo "✓ kubectl installed"
}

# Helm's apt repo moved from baltocdn.com to Buildkite, with a new signing key.
# The old host now serves an incomplete TLS chain, so a machine still carrying
# its source fails *every* `apt-get update`, not just helm's — hence the source
# is migrated even when helm is already installed.
ensure_helm() {
  local list=/etc/apt/sources.list.d/helm-stable-debian.list key=/usr/share/keyrings/helm.gpg
  local migrate=false
  if [[ -f "$list" ]] && grep -q 'baltocdn' "$list"; then
    echo "→ Moving the helm apt source off the retired baltocdn.com to Buildkite"
    sudo rm -f "$list" "$key"
    migrate=true
  fi
  if ensure_command helm && [[ "$migrate" == "false" ]]; then
    echo "✓ helm already installed"
    return
  fi
  if [[ ! -f "$key" ]]; then
    curl -fsSL https://packages.buildkite.com/helm-linux/helm-debian/gpgkey \
      | gpg --dearmor | sudo tee "$key" > /dev/null
  fi
  if [[ ! -f "$list" ]]; then
    echo "deb [signed-by=$key] https://packages.buildkite.com/helm-linux/helm-debian/any/ any main" \
      | sudo tee "$list" > /dev/null
    sudo apt-get update -y
  fi
  if ensure_command helm; then
    echo "✓ helm already installed; apt source migrated"
    return
  fi
  echo "→ Installing helm"
  sudo apt-get install -y helm
  echo "✓ helm installed"
}

ensure_k9s() {
  if ensure_command k9s; then
    echo "✓ k9s already installed"
    return
  fi
  echo "→ Installing k9s (latest)"
  local version arch
  version=$(gh_latest_tag derailed/k9s)
  arch=$(dpkg --print-architecture)
  curl -fsSL "https://github.com/derailed/k9s/releases/download/${version}/k9s_Linux_${arch}.tar.gz" \
    | sudo tar -xz -C /usr/local/bin k9s
  echo "✓ k9s ${version} installed"
}


# Set `key = value` under [section] of an INI file IN PLACE, leaving every other
# line alone: an existing key is rewritten where it sits, a missing one is added at
# the end of its section, a missing section is appended. A key that already holds
# the value keeps its original spelling (`key=value` vs `key = value`).
# Returns 0 when the file changed, 1 when it already matched.
ini_set() {
  local file="$1" section="$2" key="$3" value="$4" tmp
  tmp="$(mktemp)"
  awk -v sec="$section" -v key="$key" -v val="$value" '
    function trim(s) { gsub(/^[[:space:]]+|[[:space:]]+$/, "", s); return s }
    function flush() { if (insec && !done) { print key " = " val; done = 1 } }
    /^[[:space:]]*\[.*\][[:space:]]*$/ {
      flush()
      s = trim($0); s = substr(s, 2, length(s) - 2)
      insec = (trim(s) == sec); if (insec) seen = 1
      print; next
    }
    insec && !done && index($0, "=") {
      k = trim(substr($0, 1, index($0, "=") - 1))
      if (k == key) {
        v = trim(substr($0, index($0, "=") + 1))
        print (v == val ? $0 : key " = " val); done = 1; next
      }
    }
    { print }
    END {
      flush()
      if (!seen) { if (NR > 0) print ""; print "[" sec "]"; print key " = " val }
    }
  ' "$file" > "$tmp"
  if cmp -s "$tmp" "$file"; then rm -f "$tmp"; return 1; fi
  mv "$tmp" "$file"
}

# Merged key by key, never written wholesale: /etc/wsl.conf also carries settings
# this script does not own — notably `[user] default=<name>`, which the first-run
# setup of the newer tar-based WSL distros writes there. Dropping that line makes
# the distro log in as root on its next start.
ensure_wsl_conf() {
  local conf="/etc/wsl.conf" tmp changed=false
  tmp="$(mktemp)"
  if [[ -f "$conf" ]]; then cp "$conf" "$tmp"; fi
  ini_set "$tmp" automount options metadata && changed=true
  if [[ "$WSL_ENABLE_SYSTEMD" == "true" ]]; then
    ini_set "$tmp" boot systemd true && changed=true
  fi
  if [[ "$changed" == "false" ]]; then
    rm -f "$tmp"
    echo "✓ /etc/wsl.conf already matches desired settings"
    return
  fi
  echo "→ Updating /etc/wsl.conf (merging [automount]/[boot]; other settings kept)"
  sudo install -m 0644 "$tmp" "$conf"
  rm -f "$tmp"
  echo "✓ /etc/wsl.conf updated — run 'wsl --shutdown' from Windows then reopen WSL to apply."
  echo "  Note: network settings like mirrored mode and localhostForwarding belong in %UserProfile%/.wslconfig on Windows, not /etc/wsl.conf."
}

ensure_kubectx() {
  local need_ctx=true need_ns=true
  ensure_command kubectx && need_ctx=false
  ensure_command kubens  && need_ns=false
  if [[ "$need_ctx" == "false" && "$need_ns" == "false" ]]; then
    echo "✓ kubectx and kubens already installed"
    return
  fi
  echo "→ Installing kubectx and kubens (latest)"
  local version dpkg_arch arch
  version=$(gh_latest_tag ahmetb/kubectx)
  dpkg_arch=$(dpkg --print-architecture)
  arch=$([ "$dpkg_arch" = "amd64" ] && echo "x86_64" || echo "$dpkg_arch")
  local base="https://github.com/ahmetb/kubectx/releases/download/${version}"
  if [[ "$need_ctx" == "true" ]]; then
    curl -fsSL "${base}/kubectx_${version}_linux_${arch}.tar.gz" \
      | sudo tar -xz -C /usr/local/bin kubectx
  fi
  if [[ "$need_ns" == "true" ]]; then
    curl -fsSL "${base}/kubens_${version}_linux_${arch}.tar.gz" \
      | sudo tar -xz -C /usr/local/bin kubens
  fi
  echo "✓ kubectx/kubens ${version} installed"
}

# kubelogin — the Entra ID credential plugin kubectl shells out to. An AKS cluster
# with Entra integration hands back a kubeconfig whose user block is `exec:
# kubelogin`, so without this binary every kubectl call against such a cluster
# fails on the exec step. kubectl alone is not enough, which is why this sits
# beside ensure_kubectl rather than being optional.
ensure_kubelogin() {
  if ensure_command kubelogin; then
    echo "✓ kubelogin already installed"
    return
  fi
  echo "→ Installing kubelogin (latest)"
  local version dpkg_arch tmp
  version=$(gh_latest_tag Azure/kubelogin)   # e.g. v0.2.13
  dpkg_arch=$(dpkg --print-architecture)     # amd64 / arm64 — matches kubelogin's asset naming
  tmp=$(mktemp -d)
  curl -fsSL "https://github.com/Azure/kubelogin/releases/download/${version}/kubelogin-linux-${dpkg_arch}.zip" \
    -o "$tmp/kubelogin.zip"
  # The archive nests the binary under bin/linux_<arch>/; -j flattens that away.
  unzip -qo -j "$tmp/kubelogin.zip" "bin/linux_${dpkg_arch}/kubelogin" -d "$tmp"
  sudo install -m 0755 "$tmp/kubelogin" /usr/local/bin/kubelogin
  rm -rf "$tmp"
  echo "✓ kubelogin ${version} installed"
}

# From OpenTofu's own apt repo rather than the snap: apt works in the CI container
# (no snapd there), and update-ubuntu.sh's apt upgrade then keeps it current.
# Keyed on the apt package, not on `tofu` being on PATH, so an existing snap copy
# does not stop the install; it is reported for removal instead.
ensure_opentofu() {
  if ! is_pkg_installed tofu; then
    echo "→ Adding OpenTofu apt repo"
    sudo install -m 0755 -d /etc/apt/keyrings
    if [[ ! -f /etc/apt/keyrings/opentofu.gpg ]]; then
      curl -fsSL https://get.opentofu.org/opentofu.gpg | sudo tee /etc/apt/keyrings/opentofu.gpg > /dev/null
    fi
    if [[ ! -f /etc/apt/keyrings/opentofu-repo.gpg ]]; then
      curl -fsSL https://packages.opentofu.org/opentofu/tofu/gpgkey \
        | sudo gpg --no-tty --batch --dearmor -o /etc/apt/keyrings/opentofu-repo.gpg
    fi
    sudo chmod a+r /etc/apt/keyrings/opentofu.gpg /etc/apt/keyrings/opentofu-repo.gpg
    if [[ ! -f /etc/apt/sources.list.d/opentofu.list ]]; then
      echo "deb [signed-by=/etc/apt/keyrings/opentofu.gpg,/etc/apt/keyrings/opentofu-repo.gpg] https://packages.opentofu.org/opentofu/tofu/any/ any main" \
        | sudo tee /etc/apt/sources.list.d/opentofu.list > /dev/null
      sudo apt-get update -y
    fi
  fi
  ensure_pkg tofu
  if command -v snap >/dev/null 2>&1 && snap list opentofu >/dev/null 2>&1; then
    echo "⚠ the opentofu snap is installed too; the apt package now provides tofu — remove it: sudo snap remove opentofu"
  fi
}

# True when an apt source under sources.list.d already points at the URL. Matched on
# the URL rather than a file name: the same repo added under another name (by the
# vendor's own install script, say) with another keyring path makes apt refuse
# every update with "Conflicting values set for option Signed-By".
apt_repo_present() {
  grep -rqsF "$1" /etc/apt/sources.list.d/
}

# az from Microsoft's apt repo, laid out the way Microsoft's own install script
# (aka.ms/InstallAzureCLIDeb) does it, so a machine set up either way ends up with
# the same files. update-ubuntu.sh's apt upgrade keeps it current. An az from
# somewhere else (pip, a venv) is left alone rather than shadowed by a second one.
ensure_azure_cli() {
  if ensure_command az && ! is_pkg_installed azure-cli; then
    echo "✓ az already installed, not from apt ($(command -v az)) — left as it is"
    return
  fi
  if ! is_pkg_installed azure-cli && ! apt_repo_present "packages.microsoft.com/repos/azure-cli"; then
    echo "→ Adding Microsoft's azure-cli apt repo"
    sudo install -m 0755 -d /etc/apt/keyrings
    if [[ ! -f /etc/apt/keyrings/microsoft.gpg ]]; then
      curl -fsSL https://packages.microsoft.com/keys/microsoft.asc \
        | sudo gpg --no-tty --batch --dearmor -o /etc/apt/keyrings/microsoft.gpg
    fi
    sudo chmod go+r /etc/apt/keyrings/microsoft.gpg
    printf 'Types: deb\nURIs: https://packages.microsoft.com/repos/azure-cli/\nSuites: %s\nComponents: main\nArchitectures: %s\nSigned-by: /etc/apt/keyrings/microsoft.gpg\n' \
      "$(lsb_release -cs)" "$(dpkg --print-architecture)" \
      | sudo tee /etc/apt/sources.list.d/azure-cli.sources > /dev/null
    sudo apt-get update -y
  fi
  ensure_pkg azure-cli
}

# mise, used here for its per-folder environment only: a trusted mise.toml's [env]
# applies inside its directory tree and is dropped on leaving it, which is how a
# client folder picks its own KUBECONFIG and AZURE_CONFIG_DIR. The pwsh side uses
# the same tool and file format (ADR 0014). From mise's apt repo, so
# update-ubuntu.sh's apt upgrade keeps it current. Its shell hook lives in
# ~/.config/devbox/<shell>rc. direnv stays alongside it for repos that ship their
# own .envrc. A mise installed some other way (mise.run into ~/.local/bin) is left alone.
ensure_mise() {
  if ensure_command mise && ! is_pkg_installed mise; then
    echo "✓ mise already installed, not from apt ($(command -v mise)) — left as it is"
  else
    if ! is_pkg_installed mise && ! apt_repo_present "mise.jdx.dev/deb"; then
      echo "→ Adding mise apt repo"
      sudo install -m 0755 -d /etc/apt/keyrings
      curl -fsSL https://mise.jdx.dev/gpg-key.pub | sudo tee /etc/apt/keyrings/mise-archive-keyring.asc > /dev/null
      echo "deb [signed-by=/etc/apt/keyrings/mise-archive-keyring.asc] https://mise.jdx.dev/deb stable main" \
        | sudo tee /etc/apt/sources.list.d/mise.list > /dev/null
      sudo apt-get update -y
    fi
    ensure_pkg mise
  fi
}

# 1Password's own apt repo, laid out as their install docs do it: keyring, source,
# and the debsig policy that verifies their .debs. Serves both the CLI and the
# desktop app, and update-ubuntu.sh's apt upgrade keeps both current.
ensure_1password_apt_repo() {
  apt_repo_present "downloads.1password.com/linux/debian" && return 0
  echo "→ Adding 1Password apt repo"
  local arch key_id=AC2D62742012EA22
  arch="$(dpkg --print-architecture)"
  if [[ ! -f /usr/share/keyrings/1password-archive-keyring.gpg ]]; then
    curl -fsSL https://downloads.1password.com/linux/keys/1password.asc \
      | sudo gpg --no-tty --batch --dearmor -o /usr/share/keyrings/1password-archive-keyring.gpg
  fi
  sudo mkdir -p "/etc/debsig/policies/${key_id}" "/usr/share/debsig/keyrings/${key_id}"
  curl -fsSL https://downloads.1password.com/linux/debian/debsig/1password.pol \
    | sudo tee "/etc/debsig/policies/${key_id}/1password.pol" > /dev/null
  if [[ ! -f "/usr/share/debsig/keyrings/${key_id}/debsig.gpg" ]]; then
    curl -fsSL https://downloads.1password.com/linux/keys/1password.asc \
      | sudo gpg --no-tty --batch --dearmor -o "/usr/share/debsig/keyrings/${key_id}/debsig.gpg"
  fi
  echo "deb [arch=${arch} signed-by=/usr/share/keyrings/1password-archive-keyring.gpg] https://downloads.1password.com/linux/debian/${arch} stable main" \
    | sudo tee /etc/apt/sources.list.d/1password.list > /dev/null
  sudo apt-get update -y
}

# The 1Password CLI (`op`). On WSL this Linux `op` cannot talk to the 1Password
# desktop app on Windows; it still works with `op signin` or a service account
# token, and op.exe covers the app integration (docs/ubuntu.md).
ensure_1password_cli() {
  if ensure_command op && ! is_pkg_installed 1password-cli; then
    echo "✓ op already installed, not from apt ($(command -v op)) — left as it is"
    return
  fi
  is_pkg_installed 1password-cli || ensure_1password_apt_repo
  ensure_pkg 1password-cli
}

# The 1Password desktop app — native Ubuntu only by default (INSTALL_1PASSWORD_APP=auto):
# on WSL the Windows app is the real one, and a second copy under WSLg would be a
# separate, separately-unlocked app that op.exe and the SSH agent never see.
# With it running, Settings → Developer → "Integrate with 1Password CLI" lets `op`
# unlock through it.
ensure_1password_app() {
  is_pkg_installed 1password || ensure_1password_apt_repo
  ensure_pkg 1password
}

# Node comes from fnm, not apt. Client repos pin their own Node (.nvmrc,
# .node-version, package.json engines) and fnm switches on `cd`, without the
# shell-startup cost of sourcing nvm.sh. NODE_MAJOR_VERSION is only the *default*.
#
# Keyed on the pinned major rather than on `node` existing, like ensure_dotnet:
# fnm installs versions side by side, so bumping the pin and rerunning adds the
# new major and removes nothing. Moving the default onto it is a decision, not a
# refresh, so a rerun only reports that; `update-ubuntu.sh --pins` asks and moves it.
#
# npm globals go to NPM_GLOBAL_PREFIX rather than the active Node's own prefix.
# fnm gives every version its own, so globals would otherwise vanish on each patch
# update and inside any project whose .nvmrc selects another Node. It is
# user-owned, so no sudo, and the default (~/.local) drops the binaries into
# ~/.local/bin, which is already on PATH.

# Put fnm and its default Node on PATH for this (non-interactive) script.
# ~/.config/devbox/<shell>rc does the same for interactive shells.
activate_fnm() {
  [[ -x "$FNM_DIR/fnm" ]] || return 1
  export FNM_DIR
  case ":$PATH:" in *":$FNM_DIR:"*) ;; *) export PATH="$FNM_DIR:$PATH" ;; esac
  # A set but missing XDG_RUNTIME_DIR (WSL without a systemd login session) makes
  # fnm env fail; it falls back to ~/.local/state without one.
  if [[ -n "${XDG_RUNTIME_DIR:-}" && ! -w "$XDG_RUNTIME_DIR" ]]; then
    eval "$(env -u XDG_RUNTIME_DIR fnm env --shell bash)"
  else
    eval "$(fnm env --shell bash)"
  fi
}

# The version fnm's `default` alias points at (e.g. v24.21.0), or nothing.
fnm_default_version() {
  local link
  link="$(readlink "$FNM_DIR/aliases/default" 2>/dev/null)" || return 0
  basename "$(dirname "$link")"
}

# Looked up on disk, not through `npm root -g`: npm masks path segments that look
# like tokens (a UUID in the path prints as ***), which breaks any comparison.
npm_global_installed() {
  [[ -d "$NPM_GLOBAL_PREFIX/lib/node_modules/$1" ]]
}

# `npm install -g <pkg>`, shown as it runs, then the packages whose install
# scripts npm skipped, one per line. npm runs no install script it has not been
# told to allow (allow-scripts) and only warns, so a global whose postinstall
# fetches its binary is left with none. Fails when npm does.
npm_install_global_report_skipped() {
  local out
  # Explicit return: errexit does not reach inside the caller's $(...).
  out="$(npm install -g "$1" 2>&1 | tee /dev/stderr)" || return 1
  sed -nE 's/^npm warn install-scripts[[:space:]]+((@[^/[:space:]]+\/)?[^@[:space:]]+)@[^[:space:]]+ \(.*/\1/p' <<< "$out"
}

# Names the skipped packages and prints the commands rather than allowing them:
# that is a trust decision about third-party code. $1 = skipped packages,
# $2 = the globals that pulled them in, both space-separated.
warn_npm_skipped_scripts() {
  local skipped="$1" globals="$2" allowed merged
  # `config set` replaces the list, so the hint carries what is already allowed.
  allowed="$(npm config get allow-scripts 2>/dev/null | tr ',' '\n' || true)"
  # shellcheck disable=SC2086 # both are word lists; splitting them is the point
  merged="$(printf '%s\n' $allowed $skipped | awk 'NF && !seen[$0]++' | paste -sd, -)"
  echo "  ⚠ npm skipped the install scripts of: ${skipped// /, }"
  echo "    Globals that use them may be incomplete. To allow the scripts once and reinstall:"
  echo "      npm install -g --allow-scripts=${skipped// /,} $globals"
  echo "    or allow them for every global install: npm config set allow-scripts=$merged --location=user"
}


# Earlier Node installs fnm supersedes: apt's nodejs, NodeSource, nvm, and globals
# in the root-owned prefix those used. Each is left alone unless you say so —
# purging apt's nodejs takes its reverse dependencies with it, and the nvm lines
# are your own rc edits — so every step asks first (MIGRATE_LEGACY_NODE: ask |
# yes | no). audit-ubuntu.sh reports whatever is left as drift.
#
# The mode comes from the variable named by $2 (default MIGRATE_LEGACY_NODE), so
# migrate_apt_dotnet asks the same way under MIGRATE_APT_DOTNET.
confirm_migrate() {
  local reply var="${2:-MIGRATE_LEGACY_NODE}"
  case "${!var}" in
    yes) return 0 ;;
    no)  echo "  skipped ($var=no)"; return 1 ;;
  esac
  if [[ ! -t 0 ]]; then
    echo "  ⚠ no terminal to prompt on — skipped ($var=yes to run unattended)"
    return 1
  fi
  read -r -p "  $1 [y/N] " reply || return 1
  [[ "$reply" == "y" || "$reply" == "Y" ]] || { echo "  skipped"; return 1; }
}

# Package names installed in a node_modules dir, scoped ones as @scope/name.
list_global_pkgs() {
  local dir="$1" entry sub
  for entry in "$dir"/*; do
    [[ -d "$entry" ]] || continue
    case "${entry##*/}" in
      npm|corepack) ;;
      @*) for sub in "$entry"/*; do [[ -d "$sub" ]] && echo "${entry##*/}/${sub##*/}"; done ;;
      *)  echo "${entry##*/}" ;;
    esac
  done
}

migrate_legacy_node() {
  local dir bin pkgs pkg rc apt_pkgs n skipped
  local -a skipped_all=() skipped_for=()

  # 1. Globals first, while their old Node still exists to have installed them:
  #    reinstall each into NPM_GLOBAL_PREFIX under fnm, then drop the old copy and
  #    its bin links. Nothing is lost — anything you had, you keep.
  for dir in /usr/local/lib/node_modules /usr/lib/node_modules; do
    [[ "$dir" == "$NPM_GLOBAL_PREFIX/lib/node_modules" ]] && continue
    mapfile -t pkgs < <(list_global_pkgs "$dir")
    [[ ${#pkgs[@]} -gt 0 ]] || continue
    bin="${dir%/lib/node_modules}/bin"
    echo "→ npm globals in the old root-owned prefix $dir: ${pkgs[*]}"
    if confirm_migrate "Reinstall them into $NPM_GLOBAL_PREFIX and remove the old copies?"; then
      for pkg in "${pkgs[@]}"; do
        if ! npm_global_installed "$pkg"; then
          skipped="$(npm_install_global_report_skipped "$pkg")"
          if [[ -n "$skipped" ]]; then
            mapfile -t -O "${#skipped_all[@]}" skipped_all <<< "$skipped"
            skipped_for+=("$pkg")
          fi
        fi
        sudo find "$bin" -maxdepth 1 -type l -lname "*node_modules/$pkg/*" -delete
        sudo rm -rf "${dir:?}/$pkg"
      done
      sudo find "$dir" -mindepth 1 -maxdepth 1 -type d -name '@*' -empty -delete
      hash -r
      echo "✓ globals moved to $NPM_GLOBAL_PREFIX"
    fi
  done
  if [[ ${#skipped_all[@]} -gt 0 ]]; then
    warn_npm_skipped_scripts "$(printf '%s\n' "${skipped_all[@]}" | awk '!seen[$0]++' | paste -sd' ' -)" "${skipped_for[*]}"
  fi

  # 2. nvm: its rc lines (backed up first) and its directory. fnm's block already
  #    wins PATH, so this only buys back the shell-startup time.
  local nvm_rcs=()
  for rc in "$HOME/.bashrc" "$HOME/.zshrc"; do
    [[ -f "$rc" ]] && grep -q 'NVM_DIR' "$rc" && nvm_rcs+=("$rc")
  done
  if [[ ${#nvm_rcs[@]} -gt 0 || -d "$HOME/.nvm" ]]; then
    echo "→ nvm still installed${nvm_rcs[*]:+ and loaded from ${nvm_rcs[*]##*/}}"
    if confirm_migrate "Remove the NVM_DIR lines and ~/.nvm?"; then
      for rc in "${nvm_rcs[@]}"; do
        cp "$rc" "$rc.devbox-nvm.bak"
        sed -i '/NVM_DIR/d' "$rc"
        echo "✓ nvm lines removed from $(basename "$rc") (backup: $(basename "$rc").devbox-nvm.bak)"
      done
      rm -rf "$HOME/.nvm"
      echo "✓ ~/.nvm removed — open a new shell to drop it from PATH"
    fi
  fi

  # 3. apt's nodejs (Ubuntu archive or NodeSource) and the NodeSource source.
  #    Purging nodejs also purges what depends on it (npm, apt builds of eslint,
  #    webpack, …), so the prompt states how many packages go.
  mapfile -t apt_pkgs < <(dpkg-query -W -f='${db:Status-Status} ${Package}\n' nodejs npm nodejs-doc libnode-dev 2>/dev/null \
    | awk '$1 == "installed" {print $2}')
  if [[ ${#apt_pkgs[@]} -gt 0 || -f /etc/apt/sources.list.d/nodesource.list ]]; then
    n=""
    # grep -c prints 0 itself on no match; `|| true` only stops pipefail aborting.
    [[ ${#apt_pkgs[@]} -gt 0 ]] && n=$(apt-get -s purge "${apt_pkgs[@]}" 2>/dev/null | grep -c '^Purg' || true)
    echo "→ apt Node still installed: ${apt_pkgs[*]:-(none)}${n:+ — purging removes $n package(s)}$([[ -f /etc/apt/sources.list.d/nodesource.list ]] && echo ', plus the NodeSource repo')"
    if confirm_migrate "Purge them?"; then
      [[ ${#apt_pkgs[@]} -gt 0 ]] && sudo apt-get purge -y "${apt_pkgs[@]}"
      sudo rm -f /etc/apt/sources.list.d/nodesource.list /etc/apt/keyrings/nodesource.gpg
      hash -r
      echo "✓ apt Node removed (leftover libraries: sudo apt-get autoremove)"
    fi
  fi
}

ensure_node() {
  if activate_fnm; then
    echo "✓ fnm already installed ($(fnm --version))"
  else
    echo "→ Installing fnm"
    # --skip-shell: the installer would append an unmanaged block to one rc file;
    # ~/.config/devbox/<shell>rc initialises fnm for both shells.
    curl -fsSL https://fnm.vercel.app/install | bash -s -- --install-dir "$FNM_DIR" --skip-shell
    activate_fnm
    echo "✓ fnm installed ($(fnm --version))"
  fi

  if fnm list 2>/dev/null | grep -qE "^\* v${NODE_MAJOR_VERSION}\."; then
    echo "✓ node ${NODE_MAJOR_VERSION}.x already installed (fnm)"
  else
    echo "→ Installing Node.js ${NODE_MAJOR_VERSION}.x (fnm)"
    fnm install "$NODE_MAJOR_VERSION"
  fi

  local default
  default="$(fnm_default_version)"
  if [[ -z "$default" ]]; then
    echo "→ Setting fnm default to ${NODE_MAJOR_VERSION}.x"
    fnm default "$NODE_MAJOR_VERSION"
  elif [[ "$default" == "v${NODE_MAJOR_VERSION}."* ]]; then
    echo "✓ fnm default is $default"
  else
    echo "⚠ fnm default is $default, pin is ${NODE_MAJOR_VERSION}.x — move it with: bash update-ubuntu.sh --pins"
  fi
  # Re-evaluate: the multishell link fnm env made above predates any default.
  activate_fnm

  # Read from ~/.npmrc: npm refuses `npm config get prefix` ("protected"), and
  # `npm prefix -g` output is masked as npm_global_installed explains.
  if grep -qxF "prefix=$NPM_GLOBAL_PREFIX" "$HOME/.npmrc" 2>/dev/null; then
    echo "✓ npm global prefix is $NPM_GLOBAL_PREFIX"
  else
    echo "→ Setting npm global prefix to $NPM_GLOBAL_PREFIX (~/.npmrc)"
    mkdir -p "$NPM_GLOBAL_PREFIX"
    npm config set prefix "$NPM_GLOBAL_PREFIX"
  fi

  migrate_legacy_node

  # Checked in the prefix rather than on PATH: a copy left in an old root-owned
  # prefix would otherwise count as installed here.
  # The literal `npm install -g <package>` calls below are what audit-ubuntu.sh
  # greps out as the expected set of globals — keep them literal, not built from a
  # variable, or the audit reports every global as unexpected drift.
  if npm_global_installed npm-check-updates; then
    echo "✓ ncu already installed"
  else
    echo "→ Installing ncu (npm-check-updates)"
    npm install -g npm-check-updates
    echo "✓ ncu installed"
  fi

  if [[ "$INSTALL_CODEX" == "true" ]]; then
    if npm_global_installed @openai/codex; then
      echo "✓ Codex already installed"
    else
      echo "→ Installing Codex (@openai/codex)"
      npm install -g @openai/codex
      echo "✓ Codex installed — run 'codex' to sign in"
    fi
  fi
}

# Claude Code, from Anthropic's installer rather than as an npm global. The native
# install lands in ~/.local/bin and updates itself in the background, which is the
# upstream-recommended path, and it does not tie `claude` to whichever Node fnm
# has active. No Node dependency either — npm ships the same native binary, it
# just wraps it in a package.
ensure_claude_code() {
  # Migrate machines set up before this switch: two installs on one PATH means the
  # winner is whichever directory comes first, and only the native one can update
  # itself. `hash -r` so the shell forgets the just-removed /usr/bin/claude.
  # `npm ls -g` exits non-zero on unrelated grumbles (extraneous deps), and with
  # pipefail that would swallow a match — so capture first, match second.
  local npm_globals=""
  ensure_command npm && npm_globals="$(npm ls -g --depth=0 --parseable 2>/dev/null || true)"
  if [[ -n "$npm_globals" ]] && grep -q 'claude-code$' <<< "$npm_globals"; then
    echo "→ Removing the npm-global Claude Code (superseded by the native install)"
    npm uninstall -g @anthropic-ai/claude-code
    hash -r 2>/dev/null || true
  fi

  if ensure_command claude; then
    echo "✓ Claude Code already installed ($(claude --version 2>/dev/null | head -1)) — it self-updates"
    return
  fi
  echo "→ Installing Claude Code (native installer)"
  curl -fsSL https://claude.ai/install.sh | bash
  echo "✓ Claude Code installed — run 'claude' to sign in"
}

# OpenCode (opencode.ai), an open-source agent CLI that works with any model
# provider (Anthropic, OpenAI, Copilot, local models). Its installer downloads the
# native binary from the npm registry into ~/.opencode/bin; --no-modify-path stops
# it appending a PATH line to the rc files, which the generated shell config owns,
# so a ~/.local/bin shim puts it on PATH instead — the same trade ensure_aspire
# makes. No Node needed.
ensure_opencode() {
  local bin_dir="$HOME/.opencode/bin"
  if ensure_command opencode; then
    echo "✓ OpenCode already installed ($(opencode --version 2>/dev/null | head -1))"
  elif [[ -x "$bin_dir/opencode" ]]; then
    echo "✓ OpenCode already installed ($("$bin_dir/opencode" --version 2>/dev/null | head -1)), not yet on PATH"
  else
    echo "→ Installing OpenCode (opencode.ai installer)"
    curl -fsSL https://opencode.ai/v2/install | bash -s -- --no-modify-path
    echo "✓ OpenCode installed ($("$bin_dir/opencode" --version 2>/dev/null | head -1)) — run 'opencode', then /connect to sign in"
  fi

  if [[ -x "$bin_dir/opencode" ]]; then
    if [[ -L "$HOME/.local/bin/opencode" ]]; then
      echo "✓ opencode shim already exists"
    else
      echo "→ Creating opencode shim at ~/.local/bin/opencode"
      mkdir -p "$HOME/.local/bin"
      ln -sf "$bin_dir/opencode" "$HOME/.local/bin/opencode"
    fi
  fi
}

# T3 Code (t3.codes), a browser/desktop GUI that drives Claude Code, Codex and
# other agent CLIs. From its own installer: a checksummed, self-contained release
# (no Node) unpacked into ~/.t3/runtime/versions/<version>, plus a small launcher
# script at ~/.local/bin/t3. It edits no rc file. It does not update itself —
# update_t3_code in update-ubuntu.sh runs `t3 update`. The stable channel unless
# T3CODE_CHANNEL says otherwise; the installer reads that from the environment.
# Checked by path as well as by command: ~/.local/bin may not be on PATH yet in
# the run that installed it, and a rerun must not install it again.
ensure_t3_code() {
  local launcher="$HOME/.local/bin/t3"
  if ensure_command t3; then
    echo "✓ T3 Code already installed ($(t3 --version 2>/dev/null | head -1)) — update-ubuntu.sh runs 't3 update'"
  elif [[ -x "$launcher" ]]; then
    echo "✓ T3 Code already installed ($("$launcher" --version 2>/dev/null | head -1)), not yet on PATH"
  else
    echo "→ Installing T3 Code (t3.codes installer)"
    curl -fsSL https://t3.codes/install.sh | sh
    echo "✓ T3 Code installed ($("$launcher" --version 2>/dev/null | head -1)) — run 't3' in a project folder"
  fi
}

# On WSL, T3 Code is the Windows desktop app's job (INSTALL_T3_CODE=auto → off):
# it runs its own server runtime in the distro once the distro is selected under
# Settings → Sharing & access. A CLI install left by an earlier setup — its
# ~/.local/bin/t3 launcher, or the t3code.service user unit `t3 up` installs —
# would hold the same ~/.t3, so it is removed, asking first
# (MIGRATE_WSL_T3_CODE: ask | yes | no). `t3 uninstall` keeps ~/.t3/userdata,
# so the app picks up the projects and threads.
migrate_wsl_t3_cli() {
  local launcher="$HOME/.local/bin/t3" unit=false
  systemctl --user cat t3code.service >/dev/null 2>&1 && unit=true
  if [[ ! -e "$launcher" && "$unit" == false ]]; then
    echo "✓ No T3 Code CLI install in WSL — the Windows desktop app runs its own server here"
    return 0
  fi
  echo "⚠ T3 Code CLI install found in WSL — on WSL the Windows desktop app manages T3's server instead"
  if confirm_migrate "Run 't3 uninstall' (keeps your threads in ~/.t3/userdata)?" MIGRATE_WSL_T3_CODE; then
    echo "→ Removing the T3 Code CLI from WSL"
    if [[ -x "$launcher" ]]; then
      "$launcher" uninstall --yes
    else
      # The launcher is gone but the unit is not: stop and remove the unit itself.
      systemctl --user disable --now t3code.service || true
      rm -f "$HOME/.config/systemd/user/t3code.service"
      systemctl --user daemon-reload || true
    fi
  fi
}


ensure_zoxide() {
  if ensure_command zoxide; then
    echo "✓ zoxide already installed"
  else
    echo "→ Installing zoxide"
    # Not zoxide's install.sh: it asks the GitHub API for the latest release
    # anonymously, which fails behind a shared IP (CI runners, a corporate NAT).
    # gh_latest_tag authenticates when a token is to hand. The update-ubuntu.sh
    # counterpart is install_zoxide there.
    local version num tmp
    version=$(gh_latest_tag ajeetdsouza/zoxide)   # e.g. v0.10.0
    num="${version#v}"
    tmp=$(mktemp -d)
    # uname -m (x86_64 / aarch64) is zoxide's own asset naming.
    curl -fsSL "https://github.com/ajeetdsouza/zoxide/releases/download/${version}/zoxide-${num}-$(uname -m)-unknown-linux-musl.tar.gz" \
      | tar -xz -C "$tmp" zoxide
    install -Dm0755 "$tmp/zoxide" "$HOME/.local/bin/zoxide"
    rm -rf "$tmp"
    echo "✓ zoxide ${version} installed"
  fi
}

ensure_bat() {
  ensure_pkg bat
  # Debian/Ubuntu ship the binary as batcat (name clash); provide a `bat` shim like fd.
  if ensure_command batcat && ! ensure_command bat; then
    if [[ -L "$HOME/.local/bin/bat" || -f "$HOME/.local/bin/bat" ]]; then
      echo "✓ bat shim already exists"
    else
      echo "→ Creating bat shim at ~/.local/bin/bat"
      mkdir -p "$HOME/.local/bin"
      ln -s "$(command -v batcat)" "$HOME/.local/bin/bat"
    fi
  fi
}

ensure_eza() {
  if ensure_command eza; then
    echo "✓ eza already installed"
  else
    echo "→ Installing eza (gierens apt repo)"
    sudo mkdir -p /etc/apt/keyrings
    if [[ ! -f /etc/apt/keyrings/gierens.gpg ]]; then
      curl -fsSL https://raw.githubusercontent.com/eza-community/eza/main/deb.asc \
        | sudo gpg --dearmor -o /etc/apt/keyrings/gierens.gpg
      sudo chmod 0644 /etc/apt/keyrings/gierens.gpg
    fi
    if [[ ! -f /etc/apt/sources.list.d/gierens.list ]]; then
      echo "deb [signed-by=/etc/apt/keyrings/gierens.gpg] http://deb.gierens.de stable main" \
        | sudo tee /etc/apt/sources.list.d/gierens.list > /dev/null
      sudo apt-get update -y
    fi
    sudo apt-get install -y eza
    echo "✓ eza installed"
  fi
}


ensure_delta() {
  if ensure_command delta; then
    echo "✓ delta already installed"
  else
    echo "→ Installing git-delta (latest)"
    local version dpkg_arch arch
    version=$(gh_latest_tag dandavison/delta)   # tags have no leading 'v' (e.g. 0.18.2)
    dpkg_arch=$(dpkg --print-architecture)
    arch=$([ "$dpkg_arch" = "amd64" ] && echo "x86_64" || echo "aarch64")
    curl -fsSL "https://github.com/dandavison/delta/releases/download/${version}/delta-${version}-${arch}-unknown-linux-gnu.tar.gz" \
      | sudo tar -xz --strip-components=1 -C /usr/local/bin "delta-${version}-${arch}-unknown-linux-gnu/delta"
    echo "✓ delta ${version} installed"
  fi
  # Wire delta into git as the diff pager (idempotent)
  ensure_git_config "core.pager" "delta"
  ensure_git_config "interactive.diffFilter" "delta --color-only"
  ensure_git_config "delta.navigate" "true"
}

ensure_lazygit() {
  if ensure_command lazygit; then
    echo "✓ lazygit already installed"
    return
  fi
  echo "→ Installing lazygit (latest)"
  local version num dpkg_arch arch
  version=$(gh_latest_tag jesseduffield/lazygit)   # e.g. v0.44.1
  num="${version#v}"
  dpkg_arch=$(dpkg --print-architecture)
  arch=$([ "$dpkg_arch" = "amd64" ] && echo "x86_64" || echo "arm64")
  curl -fsSL "https://github.com/jesseduffield/lazygit/releases/download/${version}/lazygit_${num}_Linux_${arch}.tar.gz" \
    | sudo tar -xz -C /usr/local/bin lazygit
  echo "✓ lazygit ${version} installed"
}

ensure_stern() {
  if ensure_command stern; then
    echo "✓ stern already installed"
    return
  fi
  echo "→ Installing stern (latest)"
  local version num dpkg_arch
  version=$(gh_latest_tag stern/stern)   # e.g. v1.30.0
  num="${version#v}"
  dpkg_arch=$(dpkg --print-architecture)   # amd64 / arm64 — matches stern's asset naming
  curl -fsSL "https://github.com/stern/stern/releases/download/${version}/stern_${num}_linux_${dpkg_arch}.tar.gz" \
    | sudo tar -xz -C /usr/local/bin stern
  echo "✓ stern ${version} installed"
}

ensure_glow() {
  if ensure_command glow; then
    echo "✓ glow already installed"
    return
  fi
  echo "→ Installing glow (latest)"
  local version num dpkg_arch arch dir
  version=$(gh_latest_tag charmbracelet/glow)   # e.g. v3.0.0
  num="${version#v}"
  dpkg_arch=$(dpkg --print-architecture)
  arch=$([ "$dpkg_arch" = "amd64" ] && echo "x86_64" || echo "arm64")
  dir="glow_${num}_Linux_${arch}"   # the tarball wraps the binary in this directory
  curl -fsSL "https://github.com/charmbracelet/glow/releases/download/${version}/${dir}.tar.gz" \
    | sudo tar -xz --strip-components=1 -C /usr/local/bin "${dir}/glow"
  echo "✓ glow ${version} installed"
}

# mikefarah's yq: one static binary. Ubuntu's apt `yq` is a different tool (the
# Python jq wrapper, different syntax), so it comes from the GitHub release instead.
ensure_yq() {
  if ensure_command yq; then
    echo "✓ yq already installed"
    return
  fi
  echo "→ Installing yq (latest)"
  local version dpkg_arch tmp
  version=$(gh_latest_tag mikefarah/yq)   # e.g. v4.54.2
  dpkg_arch=$(dpkg --print-architecture)   # amd64 / arm64 — matches yq's asset naming
  tmp=$(mktemp -d)
  curl -fsSL -o "$tmp/yq" "https://github.com/mikefarah/yq/releases/download/${version}/yq_linux_${dpkg_arch}"
  sudo install -m 0755 "$tmp/yq" /usr/local/bin/yq
  rm -rf "$tmp"
  echo "✓ yq ${version} installed"
}

ensure_sops() {
  if ensure_command sops; then
    echo "✓ sops already installed"
    return
  fi
  echo "→ Installing sops (latest)"
  local version dpkg_arch tmp
  version=$(gh_latest_tag getsops/sops)   # e.g. v3.13.3
  dpkg_arch=$(dpkg --print-architecture)
  tmp=$(mktemp -d)
  curl -fsSL -o "$tmp/sops" "https://github.com/getsops/sops/releases/download/${version}/sops-${version}.linux.${dpkg_arch}"
  sudo install -m 0755 "$tmp/sops" /usr/local/bin/sops
  rm -rf "$tmp"
  echo "✓ sops ${version} installed"
}

# The musl build: statically linked, so it runs on any glibc (the devcontainer's
# 22.04 included). Ships `ya`, yazi's plugin/package manager, alongside — guarded
# here too, which also tells the audit both binaries belong to setup.
ensure_yazi() {
  if ensure_command yazi && ensure_command ya; then
    echo "✓ yazi already installed"
    return
  fi
  echo "→ Installing yazi (latest)"
  local version dpkg_arch arch dir tmp
  version=$(gh_latest_tag sxyazi/yazi)   # e.g. v26.9.1
  dpkg_arch=$(dpkg --print-architecture)
  arch=$([ "$dpkg_arch" = "amd64" ] && echo "x86_64" || echo "aarch64")
  dir="yazi-${arch}-unknown-linux-musl"
  tmp=$(mktemp -d)
  curl -fsSL -o "$tmp/yazi.zip" "https://github.com/sxyazi/yazi/releases/download/${version}/${dir}.zip"
  unzip -q -j "$tmp/yazi.zip" "${dir}/yazi" "${dir}/ya" -d "$tmp"
  sudo install -m 0755 "$tmp/yazi" "$tmp/ya" /usr/local/bin/
  rm -rf "$tmp"
  echo "✓ yazi ${version} installed"
}

# atuin: shell history in SQLite. Installs the binary, writes a starting config once
# (never over one that exists — it is the user's to edit), and imports ~/.zsh_history
# once, while atuin has no history database yet. Its shell init lives in
# ~/.config/devbox/zshrc. Current releases keep both under ~/.atuin; older ones used
# ~/.config/atuin + ~/.local/share/atuin, which count as existing too. Both checks
# look at the files rather than ask atuin: any atuin command (even `atuin info`)
# writes a default config and an empty database first, hiding a fresh install.
ensure_atuin() {
  if ensure_command atuin; then
    echo "✓ atuin already installed"
  else
    echo "→ Installing atuin (latest)"
    local version dpkg_arch arch dir
    version=$(gh_latest_tag atuinsh/atuin)   # e.g. v18.24.3
    dpkg_arch=$(dpkg --print-architecture)
    arch=$([ "$dpkg_arch" = "amd64" ] && echo "x86_64" || echo "aarch64")
    dir="atuin-${arch}-unknown-linux-musl"
    curl -fsSL "https://github.com/atuinsh/atuin/releases/download/${version}/${dir}.tar.gz" \
      | sudo tar -xz --strip-components=1 -C /usr/local/bin "${dir}/atuin"
    echo "✓ atuin ${version} installed"
  fi

  local config="${ATUIN_CONFIG_DIR:-$HOME/.atuin}/config.toml"
  local legacy_config="${XDG_CONFIG_HOME:-$HOME/.config}/atuin/config.toml"
  local db="$HOME/.atuin/data/history.db"
  local legacy_db="${XDG_DATA_HOME:-$HOME/.local/share}/atuin/history.db"

  if [[ -f "$config" || -f "$legacy_config" ]]; then
    echo "✓ atuin config already present"
  else
    echo "→ Writing atuin config: $config"
    mkdir -p "$(dirname "$config")"
    cat >"$config" <<'TOML'
# Written once by devbox setup-ubuntu.sh — edit freely, reruns never overwrite it.
# Every option with its default: atuin default-config
update_check = false   # update-ubuntu.sh updates atuin
style = "compact"
inline_height = 20     # open under the prompt instead of full screen

[search]
# Ctrl+R opens on this Git repo (this directory outside one); Ctrl+R again cycles.
filters = ["workspace", "directory", "global", "host", "session"]
TOML
  fi

  if [[ -f "$db" || -f "$legacy_db" ]]; then
    echo "✓ atuin history database present"
  elif [[ -s "$HOME/.zsh_history" ]]; then
    echo "→ Importing ~/.zsh_history into atuin (no directories: zsh never recorded them)"
    atuin import zsh </dev/null >/dev/null
  else
    echo "✓ no zsh history to import into atuin"
  fi
}

# oh-my-zsh is the zsh *framework* (completion defaults, git aliases, the
# termsupport hooks that title the tab) — not the prompt. Installed here, loaded by
# ~/.config/devbox/zshrc with an empty ZSH_THEME, since starship renders the prompt.
ensure_omz() {
  is_pkg_installed zsh || { echo "✓ zsh not installed, skipping oh-my-zsh"; return; }
  if [[ -d "$HOME/.oh-my-zsh" ]]; then
    echo "✓ oh-my-zsh already installed"
  else
    echo "→ Installing oh-my-zsh"
    # KEEP_ZSHRC stops the installer replacing an existing .zshrc with its template
    RUNZSH=no CHSH=no KEEP_ZSHRC=yes \
      sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"
  fi

  # Clone the zsh-users plugins omz loads from custom/plugins
  local entry name url dest
  for entry in "${OMZ_CUSTOM_PLUGINS[@]}"; do
    name="${entry%% *}"; url="${entry#* }"
    dest="$HOME/.oh-my-zsh/custom/plugins/$name"
    if [[ -d "$dest" ]]; then
      echo "✓ omz plugin already cloned: $name"
    else
      echo "→ Cloning omz plugin: $name"
      git clone --depth=1 --quiet "$url" "$dest"
    fi
  done
}

# Fallback for the zsh-users plugins: the apt packages, for when oh-my-zsh has no
# clone of one. ~/.config/devbox/zshrc sources an apt copy only if omz is not
# already loading that plugin, so each loads exactly once.
ensure_zsh_plugins() {
  is_pkg_installed zsh || { echo "✓ zsh not installed, skipping plugins"; return; }
  local name
  for name in zsh-autosuggestions zsh-syntax-highlighting; do
    if [[ -d "$HOME/.oh-my-zsh/custom/plugins/$name" ]]; then
      echo "✓ $name comes from oh-my-zsh"
    else
      ensure_pkg "$name"
    fi
  done
}

# =========================
# Shell config: ~/.config/devbox/{zshrc,bashrc}
# =========================
#
# Everything setup configures for an interactive shell lives in ONE generated file
# per shell, rewritten whole on every run, and ~/.zshrc / ~/.bashrc carry only a
# "devbox: loader" block that sources it. Load order is then a property of a file
# this script owns outright: oh-my-zsh before the history settings it would
# otherwise override, fzf before the Tab binding it would otherwise clobber,
# starship last. (The previous design spliced a dozen blocks into the user's own
# rc file and had to audit their line positions to keep that order.)
#
# The file depends on nothing but the PARAMETERS above — no probing of what is
# installed — so `bash setup-ubuntu.sh --render-rc zsh` reproduces it exactly and
# audit-ubuntu.sh diffs against that. What is installed is checked when the shell
# starts instead: every section is guarded, so a removed tool never breaks a shell.

DEVBOX_RC_DIR="$HOME/.config/devbox"
MANAGED_END='# --- end devbox block ---'

render_devbox_rc() {
  local shell="$1" fnm_dir="$FNM_DIR" dotnet_dir="$DOTNET_INSTALL_DIR"
  case "$shell" in
    zsh|bash) ;;
    *) echo "render_devbox_rc: unknown shell '$shell' (bash|zsh)" >&2; return 1 ;;
  esac
  # Written as $HOME/... when under the home directory, so the file reads the same
  # on every machine and for every user.
  [[ "$fnm_dir" == "$HOME/"* ]] && fnm_dir="\$HOME/${fnm_dir#"$HOME"/}"
  [[ "$dotnet_dir" == "$HOME/"* ]] && dotnet_dir="\$HOME/${dotnet_dir#"$HOME"/}"

  cat <<HEADER
# Generated by devbox (setup-ubuntu.sh) and rewritten on every run: edits here are lost.
# Sourced by the "devbox: loader" block in ~/.${shell}rc. Put your own settings in
# ~/.${shell}rc — lines above the loader run before this file, lines below it run
# after it and win. The section order below is load-bearing; each says why.

# ~/.local/bin holds starship, zoxide, claude and the fd/bat/aspire/opencode shims.
case ":\$PATH:" in *":\$HOME/.local/bin:"*) ;; *) export PATH="\$HOME/.local/bin:\$PATH" ;; esac
HEADER

  if [[ "$INSTALL_NODE" == "true" ]]; then
    cat <<FNM

# Node (fnm). --use-on-cd switches Node on entering a directory that carries
# .nvmrc / .node-version / package.json engines; elsewhere the fnm default applies.
# npm globals live in one prefix shared by every version (~/.npmrc).
# fnm keeps its per-shell link under \$XDG_RUNTIME_DIR when that is set, and fails
# outright when WSL sets it but never created /run/user/<uid> (no systemd login
# session). Node then never reaches PATH, nor anything started from this shell.
if [ -x "$fnm_dir/fnm" ]; then
  export FNM_DIR="$fnm_dir"
  export PATH="\$FNM_DIR:\$PATH"
  if [ -n "\${XDG_RUNTIME_DIR:-}" ] && [ ! -w "\$XDG_RUNTIME_DIR" ]; then
    eval "\$(env -u XDG_RUNTIME_DIR fnm env --use-on-cd --shell $shell)"
  else
    eval "\$(fnm env --use-on-cd --shell $shell)"
  fi
fi
FNM
  fi

  if [[ "$INSTALL_DOTNET" == "true" ]]; then
    cat <<DOTNET

# .NET (dotnet-install.sh), ahead of any apt /usr/bin/dotnet. DOTNET_ROOT is how
# the global tools' apphosts (dotnet-ef, …) find the runtime.
if [ -x "$dotnet_dir/dotnet" ]; then
  export DOTNET_ROOT="$dotnet_dir"
  case ":\$PATH:" in *":\$DOTNET_ROOT:"*) ;; *) export PATH="\$DOTNET_ROOT:\$PATH" ;; esac
fi
DOTNET
  fi

  if [[ "$INSTALL_AZURE_CLI" == "true" ]]; then
    cat <<'AZURE'

# az keeps its extensions inside AZURE_CONFIG_DIR unless told otherwise, so every
# per-folder config dir (mise.toml [env]) would need its own copies. One shared
# directory instead — az's default location, so existing extensions stay put.
export AZURE_EXTENSION_DIR="${AZURE_EXTENSION_DIR:-$HOME/.azure/cliextensions}"
AZURE
  fi

  if [[ "$shell" == "zsh" ]]; then
    render_devbox_zsh_body
  else
    render_devbox_bash_body
  fi
}

render_devbox_zsh_body() {
  if [[ "$CONFIGURE_SHELL_HISTORY" == "true" ]]; then
    cat <<ZAUTO

# Inline suggestions — BEFORE oh-my-zsh loads zsh-autosuggestions, which reads some
# of its settings only at load time. The stock fg=8 is invisible on the dark themes
# this repo configures.
ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE='$ZSH_AUTOSUGGEST_COLOR'
ZSH_AUTOSUGGEST_STRATEGY=(history completion)   # atuin's strategies go in front when it is installed (below)
ZSH_AUTOSUGGEST_BUFFER_MAX_SIZE=40              # stop suggesting on very long lines (latency)
ZAUTO
  fi

  if [[ "$INSTALL_OMZ" == "true" ]]; then
    cat <<'OMZ'

# oh-my-zsh — the framework only (completion, git aliases, tab titles). Starship
# renders the prompt, so no theme. A plugins=(...) set above the loader in ~/.zshrc
# is kept; devbox's own plugins go after it — zsh-syntax-highlighting has to load
# after every other plugin — and only those actually installed, so a missing
# clone is not an omz error.
export ZSH="$HOME/.oh-my-zsh"
if [[ -f "$ZSH/oh-my-zsh.sh" ]]; then
  ZSH_THEME=""
  typeset -ga plugins
OMZ
    printf '  _devbox_plugins=(%s)\n' "$OMZ_PLUGINS"
    cat <<'OMZ'
  plugins=(${plugins:|_devbox_plugins})
  for _p in $_devbox_plugins; do
    [[ $_p == fzf-tab ]] && (( ! $+commands[fzf] )) && continue   # Tab would call a missing fzf
    [[ -d "$ZSH/plugins/$_p" || -d "${ZSH_CUSTOM:-$ZSH/custom}/plugins/$_p" ]] && plugins+=("$_p")
  done
  unset _p _devbox_plugins
  source "$ZSH/oh-my-zsh.sh"
fi
OMZ
  fi

  if [[ "$INSTALL_ZSH_PLUGINS" == "true" ]]; then
    cat <<'ZAPT'

# zsh-autosuggestions from apt, only when oh-my-zsh is not already loading it.
if (( ! ${plugins[(Ie)zsh-autosuggestions]:-0} )) \
   && [[ -f /usr/share/zsh-autosuggestions/zsh-autosuggestions.zsh ]]; then
  source /usr/share/zsh-autosuggestions/zsh-autosuggestions.zsh
fi
ZAPT
  fi

  if [[ "$INSTALL_OMZ" == "true" ]]; then
    cat <<'ZTAB'

# fzf-tab: Tab opens completions in fzf — AFTER oh-my-zsh, whose lib/completion.zsh
# sets menu select, which fzf-tab needs off. Typing filters, < and > switch between
# groups (files / options / commands), and the right pane previews the candidate.
if (( ${+functions[enable-fzf-tab]} )); then
  zstyle ':completion:*' menu no
  zstyle ':completion:*:*:*:*:*' menu no              # omz's own, more specific, pattern
  zstyle ':completion:*:descriptions' format '[%d]'   # group headers fzf-tab switches on
  zstyle ':completion:*' list-colors ${(s.:.)LS_COLORS}
  zstyle ':completion:*:git-checkout:*' sort false    # keep git's own (recency) order
  zstyle ':fzf-tab:*' switch-group '<' '>'
  if (( $+commands[eza] )); then
    zstyle ':fzf-tab:complete:(cd|__zoxide_z):*' fzf-preview 'eza -1 --color=always --icons $realpath'
  else
    zstyle ':fzf-tab:complete:(cd|__zoxide_z):*' fzf-preview 'ls -1 --color=always $realpath'
  fi
fi
ZTAB
  fi

  if [[ "$CONFIGURE_SHELL_HISTORY" == "true" ]]; then
    cat <<ZHIST

# History — AFTER oh-my-zsh, whose lib/history.zsh assigns HISTSIZE/SAVEHIST too.
HISTFILE="\$HOME/.zsh_history"
HISTSIZE=$SHELL_HISTORY_SIZE     # entries held in memory
SAVEHIST=$SHELL_HISTORY_SIZE     # entries written to disk; a smaller value truncates the file on every write
setopt EXTENDED_HISTORY          # record timestamps
setopt HIST_EXPIRE_DUPS_FIRST    # trim duplicates before unique commands
setopt HIST_IGNORE_SPACE         # a leading space keeps a command out of history
setopt HIST_FIND_NO_DUPS         # don't re-offer a duplicate while searching
setopt HIST_REDUCE_BLANKS
setopt SHARE_HISTORY             # append immediately and share across live shells
ZHIST
  fi

  render_devbox_fzf zsh

  if [[ "$CONFIGURE_SHELL_HISTORY" == "true" ]]; then
    cat <<'ZKEYS'

# Suggestion keys. Mirrors PSReadLine on Windows: → accepts the whole suggestion,
# Ctrl+→ one word, Ctrl+R lists the history. Tab is left to completion: fzf's
# ** completion takes it and hands everything else to fzf-tab. Bound only when the
# widget exists: binding the Right arrow to a missing widget would break plain
# cursor movement.
if (( ${+widgets[autosuggest-accept]} )); then
  bindkey '^[[C' autosuggest-accept   # Right arrow: accept the whole suggestion
  bindkey '^ '   autosuggest-accept   # Ctrl+Space: accept (Right arrow is taken mid-line)
fi
bindkey '^[[1;5C' forward-word        # Ctrl+Right: accept one word of it
# Ctrl+R history picker when atuin is absent — the closest thing to PSReadLine's ListView.
export FZF_CTRL_R_OPTS="--height=45% --layout=reverse --border --info=inline --prompt='history > '"
ZKEYS
  fi

  if [[ "$INSTALL_ATUIN" == "true" ]]; then
    cat <<'ZATUIN'

# atuin keeps every command with its directory, Git repo, exit code and duration.
# AFTER fzf, so atuin's Ctrl+R picker replaces fzf's (it opens on this repo; Ctrl+R
# again cycles directory / global / host / session). The Up arrow stays zsh's own,
# and --disable-ai keeps ? a plain key instead of sending a prompt to Atuin's
# hosted AI. Ghost text tries this directory, then this repo, then all history,
# then completion: what was run here is the likeliest next command.
if command -v atuin >/dev/null 2>&1; then
  eval "$(atuin init zsh --disable-up-arrow --disable-ai)"
  _devbox_atuin_suggest() {   # <filter mode> <buffer>
    suggestion=$(ATUIN_QUERY="$2" atuin search --cmd-only --author '$all-user' --limit 1 \
      --search-mode prefix --filter-mode "$1" 2>/dev/null)
  }
  _zsh_autosuggest_strategy_atuin_directory() { _devbox_atuin_suggest directory "$1"; }
  _zsh_autosuggest_strategy_atuin_workspace() { _devbox_atuin_suggest workspace "$1"; }
  # Not atuin's own "atuin" strategy: it takes the default filter from the config,
  # whose search.filters puts workspace first — so outside a repo it finds nothing.
  _zsh_autosuggest_strategy_atuin_global() { _devbox_atuin_suggest global "$1"; }
  ZSH_AUTOSUGGEST_STRATEGY=(atuin_directory atuin_workspace atuin_global completion)
fi
ZATUIN
  fi

  render_devbox_eza
  render_devbox_yazi
  render_devbox_editor
  render_devbox_op
  render_devbox_browser

  cat <<'ZCWD'

# Report the cwd (OSC 7 — WezTerm uses it for tab titles and new-pane cwd) and the
# tab title (OSC 0). oh-my-zsh's termsupport already does both when it is loaded.
__devbox_term_cwd() {
  local leaf="${PWD##*/}"
  printf '\033]7;file://%s%s\033\\' "${HOST:-localhost}" "$PWD"
  printf '\033]0;%s\007' "${leaf:-/}"
}
autoload -Uz add-zsh-hook
(( ${+functions[omz_termsupport_precmd]} )) || add-zsh-hook precmd __devbox_term_cwd
ZCWD

  render_devbox_prompt_tools zsh

  if [[ "$INSTALL_ZSH_PLUGINS" == "true" ]]; then
    cat <<'ZSYH'

# zsh-syntax-highlighting from apt when oh-my-zsh is not loading it — LAST: it only
# highlights for widgets that exist by the time it loads.
if (( ! ${plugins[(Ie)zsh-syntax-highlighting]:-0} )) \
   && [[ -f /usr/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh ]]; then
  source /usr/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh
fi
ZSYH
  fi
}

render_devbox_bash_body() {
  if [[ "$CONFIGURE_SHELL_HISTORY" == "true" ]]; then
    cat <<BHIST

# History. Ubuntu's stock .bashrc caps it at 1000/2000 lines; these run later and win.
HISTSIZE=$SHELL_HISTORY_SIZE
HISTFILESIZE=$SHELL_HISTORY_SIZE
HISTCONTROL=ignoreboth:erasedups
HISTTIMEFORMAT='%F %T '
shopt -s histappend cmdhist
# Flush after every command so a killed terminal doesn't lose the session.
case "\${PROMPT_COMMAND:-}" in
  *'history -a'*) ;;
  *) PROMPT_COMMAND="history -a\${PROMPT_COMMAND:+;\$PROMPT_COMMAND}" ;;
esac
BHIST
  fi

  render_devbox_fzf bash
  render_devbox_eza
  render_devbox_yazi
  render_devbox_editor
  render_devbox_op
  render_devbox_browser

  cat <<'BCWD'

# Report the cwd (OSC 7 — WezTerm uses it for tab titles and new-pane cwd) and the
# tab title (OSC 0): starship replaces PS1, dropping the OSC 0 in Ubuntu's default.
__devbox_term_cwd() {
  local leaf="${PWD##*/}"
  printf '\033]7;file://%s%s\033\\' "${HOSTNAME:-localhost}" "$PWD"
  printf '\033]0;%s\007' "${leaf:-/}"
}
case "${PROMPT_COMMAND:-}" in
  *__devbox_term_cwd*) ;;
  *) PROMPT_COMMAND="__devbox_term_cwd${PROMPT_COMMAND:+;$PROMPT_COMMAND}" ;;
esac
BCWD

  render_devbox_prompt_tools bash
}

# fzf key bindings (Ctrl+T files, Ctrl+R history, Alt+C cd) and ** completion.
render_devbox_fzf() {
  local shell="$1"
  cat <<FZF

# fzf key bindings (Ctrl+T, Ctrl+R, Alt+C) and ** completion. fzf 0.48+ generates
# them (\`fzf --$shell\`); older packaged builds — Ubuntu 24.04 ships 0.44 — only
# ship example scripts, whose location has moved between releases.
if command -v fzf >/dev/null 2>&1; then
  if _devbox_fzf="\$(fzf --$shell 2>/dev/null)"; then
    eval "\$_devbox_fzf"
  else
    for _d in /usr/share/doc/fzf/examples /usr/share/fzf /usr/share/fzf/shell; do
      if [ -f "\$_d/key-bindings.$shell" ]; then
        . "\$_d/key-bindings.$shell"
        [ -f "\$_d/completion.$shell" ] && . "\$_d/completion.$shell"
        break
      fi
    done
  fi
  unset _devbox_fzf _d
fi
FZF
}

render_devbox_eza() {
  [[ "$INSTALL_EZA" == "true" ]] || return 0
  cat <<'EZA'

# ls → eza. `--icons=auto`, never a bare `--icons`: since eza 0.20 that flag takes an
# optional value, so `ls somedir` would hand "somedir" to it and fail.
if command -v eza >/dev/null 2>&1; then
  alias ls='eza --icons=auto'
  alias ll='eza -la --icons=auto --git'
  alias lt='eza --tree --level=2 --icons=auto'
fi
EZA
}

render_devbox_yazi() {
  [[ "$INSTALL_YAZI" == "true" ]] || return 0
  cat <<'YAZI'

# y → yazi, then cd to the directory it was quit in (upstream's shell wrapper).
# Quit with `q` to follow, `Q` to stay put.
if command -v yazi >/dev/null 2>&1; then
  y() {
    local tmp cwd
    tmp="$(mktemp -t yazi-cwd.XXXXXX)"
    yazi "$@" --cwd-file="$tmp"
    IFS= read -r -d '' cwd < "$tmp"
    [ -n "$cwd" ] && [ "$cwd" != "$PWD" ] && builtin cd -- "$cwd"
    rm -f -- "$tmp"
  }
fi
YAZI
}

# Git reads VISUAL/EDITOR when core.editor is unset, so this also picks the
# commit-message editor.
render_devbox_editor() {
  [[ -n "$DEFAULT_EDITOR" ]] || return 0
  cat <<EDITOR

# Default editor, unless one was exported before this file.
if command -v $DEFAULT_EDITOR >/dev/null 2>&1; then
  export EDITOR="\${EDITOR:-$DEFAULT_EDITOR}" VISUAL="\${VISUAL:-$DEFAULT_EDITOR}"
fi
EDITOR
}

# The Linux `op` cannot reach the 1Password app on the Windows side, so on WSL
# `op` runs the Windows op.exe (setup-windows.ps1 installs it machine-wide, on the
# Windows PATH WSL appends). Checked at shell start, so native Ubuntu, or a WSL
# without op.exe, keeps the apt `op`. WSL_DISTRO_NAME first: a PATH lookup that
# misses walks every /mnt/c directory, which is slow.
render_devbox_op() {
  [[ "$OP_USE_WINDOWS_EXE" == "true" ]] || return 0
  cat <<'OPEXE'

# op → the Windows 1Password CLI on WSL, so it unlocks through the Windows app.
if [ -n "${WSL_DISTRO_NAME:-}" ] && command -v op.exe >/dev/null 2>&1; then
  alias op=op.exe
fi
OPEXE
}

# On WSL, Python's webbrowser (az login via MSAL) and xdg-open find the Linux
# xdg-open/firefox that WSLg makes usable and open the sign-in page there — or
# nowhere — so MSAL's own fallback to the Windows browser never runs. $BROWSER is
# tried first by all of them, and gh too. It points at a launcher script rather
# than at msedge.exe: xdg-open and gh split $BROWSER on spaces, and the path has
# them. Checked at shell start like the op alias, so native Ubuntu is unaffected.
render_devbox_browser() {
  [[ "$BROWSER_USE_WINDOWS_EDGE" == "true" ]] || return 0
  cat <<'EDGE'

# $BROWSER → Microsoft Edge on Windows under WSL, so az login / gh auth login open their
# sign-in page there. Kept when BROWSER was set before this file (VS Code sets its own).
if [ -n "${WSL_DISTRO_NAME:-}" ] && [ -z "${BROWSER:-}" ] && [ -x "$HOME/.config/devbox/browser" ]; then
  export BROWSER="$HOME/.config/devbox/browser"
fi
EDGE
}

# The launcher $BROWSER points at — ~/.config/devbox/browser, generated like the rc
# files (and printed by --render-browser for the audit). Edge is started in the
# background: msedge.exe started in the foreground can keep the caller waiting
# until Edge exits when no Edge was running yet, and az login waits for the browser
# call before it serves the redirect. A local file argument becomes a Windows path.
render_devbox_browser_script() {
  [[ "$BROWSER_USE_WINDOWS_EDGE" == "true" ]] || return 0
  cat <<'LAUNCHER'
#!/bin/sh
# Generated by devbox (setup-ubuntu.sh) and rewritten on every run: edits here are lost.
# $BROWSER on WSL: opens URLs (or local files) in Microsoft Edge on Windows.
for edge in "/mnt/c/Program Files (x86)/Microsoft/Edge/Application/msedge.exe" \
            "/mnt/c/Program Files/Microsoft/Edge/Application/msedge.exe"; do
  [ -x "$edge" ] || continue
  for arg; do
    shift
    if [ -e "$arg" ]; then arg=$(wslpath -w "$arg"); fi
    set -- "$@" "$arg"
  done
  "$edge" "$@" </dev/null >/dev/null 2>&1 &
  exit 0
done
echo "devbox browser: msedge.exe not found under /mnt/c" >&2
exit 1
LAUNCHER
}

# zoxide, then starship, then mise and direnv: zoxide hooks in after compinit (which
# oh-my-zsh ran above), starship's prompt must be the one left standing, and
# starship's per-prompt hook must run before mise's.
render_devbox_prompt_tools() {
  local shell="$1" code_dir="$CODE_DIR"
  # As $HOME/... when under the home directory, like the fnm and dotnet paths above.
  [[ "$code_dir" == "$HOME/"* ]] && code_dir="\$HOME/${code_dir#"$HOME"/}"
  if [[ "$INSTALL_ZOXIDE" == "true" ]]; then
    cat <<ZOX

# zoxide: z / zi, a cd that learns. After compinit, which it hooks into.
if command -v zoxide >/dev/null 2>&1; then eval "\$(zoxide init $shell)"; fi
ZOX
  fi
  if [[ "$INSTALL_STARSHIP" == "true" ]]; then
    cat <<STAR

# Starship renders the prompt — after every init that could replace it.
if command -v starship >/dev/null 2>&1; then eval "\$(starship init $shell)"; fi
STAR
  fi
  if [[ "$INSTALL_MISE" == "true" ]]; then
    cat <<MISE

# mise applies a trusted mise.toml's [env] on entering its directory tree and drops
# it on leaving — how a client folder picks its own KUBECONFIG and AZURE_CONFIG_DIR
# (docs/ubuntu.md). After starship: in zsh both append a precmd hook, so starship's
# runs first and records \$? before mise's hook overwrites it. The prompt is drawn
# after every hook, so it already shows the folder's environment. MISE_STATUS_SHOW_ENV
# makes the hook name the variables it changes on cd ("mise +KUBECONFIG"): names only,
# never values.
export MISE_STATUS_SHOW_ENV=1
if command -v mise >/dev/null 2>&1; then
  eval "\$(mise activate $shell)"

  # new-client [name]: a trusted mise.toml in the current directory (or in ./<name>,
  # created if missing) that gives the folder tree its own KUBECONFIG and
  # AZURE_CONFIG_DIR, both named after the folder. Never in ~ or $code_dir itself,
  # where it would cover every client, and an existing mise.toml is never
  # overwritten. The pwsh counterpart is New-Client (setup-windows.ps1).
  new-client() {
    local dir="\$PWD" name
    [ \$# -gt 0 ] && dir="\$PWD/\${1%/}"
    name="\${dir##*/}"
    case "\$name" in
      ''|.*|*[!A-Za-z0-9._-]*)
        echo "usage: new-client [name] — the folder name must be letters, digits, . _ - (got '\$name')" >&2; return 2 ;;
    esac
    case "\$dir" in
      "\$HOME"|"$code_dir")
        echo "⚠ not in \$dir itself: its mise.toml would cover every client — cd into the client's folder first" >&2; return 2 ;;
    esac
    if [ -e "\$dir/mise.toml" ]; then
      echo "⚠ \$dir/mise.toml already exists — left as it is" >&2; return 1
    fi
    mkdir -p "\$dir" "\$HOME/.kube/clients" || return 1
    chmod 700 "\$HOME/.kube" "\$HOME/.kube/clients" || return 1
    printf '[env]\nKUBECONFIG       = "{{env.HOME}}/.kube/clients/%s.yaml"\nAZURE_CONFIG_DIR = "{{env.HOME}}/.azure-clients/%s"\n' \\
      "\$name" "\$name" > "\$dir/mise.toml" || return 1
    mise trust "\$dir" || return 1
    echo "✓ \$dir/mise.toml (KUBECONFIG ~/.kube/clients/\$name.yaml, AZURE_CONFIG_DIR ~/.azure-clients/\$name)"
  }
fi
MISE
  fi
  cat <<DIRENV

# direnv loads an allowed .envrc on entering its directory tree and unloads it on
# leaving — for repos that ship their own .envrc (devbox's own convention is the
# mise.toml above). The hook puts itself first in the prompt hooks and hands \$?
# through untouched, so the prompt already sees the new environment.
if command -v direnv >/dev/null 2>&1; then eval "\$(direnv hook $shell)"; fi
DIRENV
}

# The one block devbox keeps in ~/.zshrc / ~/.bashrc.
render_devbox_loader() {
  local shell="$1"
  cat <<LOADER
# --- devbox: loader ---
# Everything devbox configures for $shell lives in ~/.config/devbox/${shell}rc, regenerated
# by setup-ubuntu.sh. Lines above this block run before it; lines below run after it.
if [ -f "\$HOME/.config/devbox/${shell}rc" ]; then . "\$HOME/.config/devbox/${shell}rc"; fi
$MANAGED_END
LOADER
}

# Rewrite the body of an existing '# --- devbox: <marker> ---' block IN PLACE.
# Returns 1 when the block is absent, so the caller decides where it goes.
set_managed_block() {
  local file="$1" marker="$2" block_file="$3" label="$4"
  local begin="# --- devbox: ${marker} ---" tmp
  grep -qxF "$begin" "$file" || return 1
  tmp="$(mktemp)"
  awk -v begin="$begin" -v endmark="$MANAGED_END" -v blockfile="$block_file" '
    $0 == begin {
      while ((getline line < blockfile) > 0) print line
      close(blockfile); inblock = 1; next
    }
    inblock && $0 == endmark { inblock = 0; next }
    inblock { next }
    { print }
  ' "$file" > "$tmp"
  if cmp -s "$tmp" "$file"; then
    echo "✓ $label already current in $(basename "$file")"
    rm -f "$tmp"
  else
    echo "→ Rewriting $label in $(basename "$file")"
    mv "$tmp" "$file"
  fi
}

# Strip from an rc file everything earlier versions of this script wrote into it —
# now generated into ~/.config/devbox — and, in ~/.zshrc, put the loader where the
# oh-my-zsh source line was, so the user's lines keep their side of it. Only exact
# lines and marked blocks devbox itself wrote are removed; everything else stays.
# The first time it changes a file it leaves <rc>.pre-devbox-config.bak.
#
# Regexes live inside the awk program, never in -v: awk processes escapes in -v
# values and turns the `\$` of `\$ZSH` into a bare `$` — an end-of-line anchor
# that matches nothing, so the migration would silently skip that line.
migrate_rc_to_devbox_config() {
  local rc="$1" shell="$2" loader tmp has_loader=0
  loader="$(mktemp)"; tmp="$(mktemp)"
  render_devbox_loader "$shell" > "$loader"
  if grep -qxF '# --- devbox: loader ---' "$rc"; then has_loader=1; fi
  awk -v shell="$shell" -v loaderfile="$loader" -v endmark="$MANAGED_END" -v has_loader="$has_loader" '
    function flush() { while (nb > 0) { print ""; nb-- } }
    function drop()  { nb = 0 }
    skip_block { if ($0 == endmark) skip_block = 0; next }
    skip_cwd   { if ($0 ~ /^esac$/ || $0 ~ /add-zsh-hook precmd __devbox_term_cwd/) skip_cwd = 0; next }
    eza_legacy && /^alias (ls|ll|lt)=/ { next }
    { eza_legacy = 0 }
    omz_legacy {   # the lines under the old "# devbox oh-my-zsh" comment
      if (/^export ZSH=/ || /^ZSH_THEME=/) next
      if (!/^plugins=\(/) omz_legacy = 0   # plugins=(...) stays: it may hold your own
    }
    /^[[:space:]]*$/ { nb++; next }
    /^# --- devbox: (fnm|eza aliases|zsh history|zsh history keys|bash history) ---$/ { drop(); skip_block = 1; next }
    $0 == "# devbox eza aliases" { drop(); eza_legacy = 1; next }
    /^# devbox terminal cwd/     { drop(); skip_cwd = 1; next }
    /^# devbox oh-my-zsh/        { drop(); omz_legacy = 1; next }
    /^eval "\$\((starship|zoxide) init (bash|zsh)\)"$/ ||
    /^eval "\$\(fzf --(bash|zsh)\)"$/ ||
    /^source \/usr\/share\/(doc\/fzf\/examples|fzf|fzf\/shell)\/(key-bindings|completion)\.(bash|zsh)$/ ||
    /^source \/usr\/share\/zsh-(autosuggestions|syntax-highlighting)\/zsh-(autosuggestions|syntax-highlighting)\.zsh$/ ||
    /^export PATH="\$HOME\/\.local\/bin:\$PATH"$/ { drop(); next }
    shell == "zsh" && /^[[:space:]]*(source|\.)[[:space:]]+"?(\$ZSH|\$\{ZSH\})"?\/oh-my-zsh\.sh/ {
      if (!placed && has_loader == 0) {
        flush(); while ((getline l < loaderfile) > 0) print l; close(loaderfile); placed = 1
      } else drop()
      next
    }
    { flush(); print }
    END { flush() }
  ' "$rc" > "$tmp"
  rm -f "$loader"
  if cmp -s "$tmp" "$rc"; then
    rm -f "$tmp"
    return
  fi
  if [[ ! -e "$rc.pre-devbox-config.bak" ]]; then
    cp "$rc" "$rc.pre-devbox-config.bak"
    echo "  (backup of the previous $(basename "$rc"): $(basename "$rc").pre-devbox-config.bak)"
  fi
  echo "→ Moved devbox-written lines out of $(basename "$rc") into ~/.config/devbox/${shell}rc"
  mv "$tmp" "$rc"
}

# Write ~/.config/devbox/<shell>rc and make sure <rc> sources it.
ensure_devbox_shell_config() {
  local shell rc gen body
  mkdir -p "$DEVBOX_RC_DIR"
  # The generated files skip what is missing rather than break the shell, so say so.
  ensure_command fzf || echo "⚠ fzf not installed — its Ctrl+R / Ctrl+T bindings will be skipped"
  body="$(mktemp)"

  local launcher="$DEVBOX_RC_DIR/browser"
  render_devbox_browser_script > "$body"
  if [[ ! -s "$body" ]]; then
    if [[ -e "$launcher" ]]; then
      echo "→ Removing ~/.config/devbox/browser (BROWSER_USE_WINDOWS_EDGE=false)"
      rm -f "$launcher"
    fi
  elif cmp -s "$body" "$launcher" && [[ -x "$launcher" ]]; then
    echo "✓ ~/.config/devbox/browser already current"
  else
    echo "→ Writing ~/.config/devbox/browser (\$BROWSER on WSL → Edge on Windows)"
    install -m 755 "$body" "$launcher"
  fi

  for shell in bash zsh; do
    rc="$HOME/.${shell}rc"
    [[ -f "$rc" ]] || continue
    gen="$DEVBOX_RC_DIR/${shell}rc"

    render_devbox_rc "$shell" > "$body"
    if cmp -s "$body" "$gen"; then
      echo "✓ ~/.config/devbox/${shell}rc already current"
    else
      echo "→ Writing ~/.config/devbox/${shell}rc"
      cp "$body" "$gen"
    fi

    migrate_rc_to_devbox_config "$rc" "$shell"
    render_devbox_loader "$shell" > "$body"
    if ! set_managed_block "$rc" "loader" "$body" "devbox loader"; then
      echo "→ Adding the devbox loader to $(basename "$rc")"
      { printf '\n'; cat "$body"; } >> "$rc"
    fi
  done
  rm -f "$body"
}

ensure_starship() {
  # Install binary
  if ensure_command starship; then
    echo "✓ starship already installed"
  else
    echo "→ Installing starship"
    curl -fsSL https://starship.rs/install.sh | sh -s -- --yes --bin-dir "$HOME/.local/bin"
  fi

  # Apply a preset once — never clobber an existing starship.toml the user may have edited
  local config_dir="$HOME/.config"
  local config_file="$config_dir/starship.toml"
  if [[ -f "$config_file" ]]; then
    echo "✓ starship config already present: $config_file"
  elif [[ -n "$STARSHIP_PRESET" ]]; then
    echo "→ Applying starship preset: $STARSHIP_PRESET"
    mkdir -p "$config_dir"
    # starship lives in ~/.local/bin, which may not be on PATH in this non-login shell yet
    if ! ensure_command starship; then export PATH="$HOME/.local/bin:$PATH"; fi
    starship preset "$STARSHIP_PRESET" -o "$config_file"
    echo "✓ Preset saved to $config_file"
  fi
  # Its init lives in ~/.config/devbox/<shell>rc (ensure_devbox_shell_config).
}

# .NET comes from Microsoft's dotnet-install.sh into DOTNET_INSTALL_DIR, not from
# apt. Ubuntu's dotnet-sdk-* packages are source-built and only ever ship the 1xx
# feature band (10.0.1xx), so `apt upgrade` moves 10.0.114 to 10.0.115 and never
# to 10.0.4xx — and a repo whose global.json asks for 10.0.403 cannot build, since
# roll-forward only moves up. `--channel 10.0` resolves to the newest band, which
# builds everything an older band of the same major does.
#
# Keyed on the pinned SDK, not on "is dotnet present at all". .NET SDKs install
# side by side, so bumping DOTNET_SDK_VERSION and rerunning adds the new one and
# leaves the old in place — nothing is removed and no project stops building.
# (ensure_node does the same for Node majors under fnm. kubectl cannot: its pin
# replaces the installed minor, so it stays guarded and is handled by
# `update-ubuntu.sh --pins`.) `update-ubuntu.sh` moves each installed major to its
# newest band.

# Put DOTNET_INSTALL_DIR on PATH for this (non-interactive) script, ahead of any
# apt /usr/bin/dotnet. ~/.config/devbox/<shell>rc does the same for interactive
# shells; DOTNET_ROOT is how the global tools' apphosts (dotnet-ef, …) find a
# runtime outside the system locations.
activate_dotnet() {
  [[ -x "$DOTNET_INSTALL_DIR/dotnet" ]] || return 1
  export DOTNET_ROOT="$DOTNET_INSTALL_DIR"
  case ":$PATH:" in *":$DOTNET_ROOT:"*) ;; *) export PATH="$DOTNET_ROOT:$PATH" ;; esac
  hash -r
}

# Run Microsoft's installer against DOTNET_INSTALL_DIR; extra args pass through
# (--channel X.Y). --no-path: PATH is the rc file's job. A version already
# installed is a no-op for the installer.
dotnet_install() {
  local script
  script="$(mktemp)"
  curl -fsSL https://dot.net/v1/dotnet-install.sh -o "$script" || { rm -f "$script"; return 1; }
  bash "$script" --install-dir "$DOTNET_INSTALL_DIR" --no-path "$@" || { rm -f "$script"; return 1; }
  rm -f "$script"
}

# The apt packages pulled in the native dependencies; the installer does not.
# Everything else the SDK needs (libssl, zlib, libstdc++) is in the base image,
# but ICU is not, and its package name carries the version (libicu74 on 24.04,
# libicu70 on 22.04) — so ask apt which one this release has.
ensure_dotnet_deps() {
  if dpkg-query -W -f='${db:Status-Status} ${Package}\n' 'libicu[0-9]*' 2>/dev/null | grep -qE '^installed libicu[0-9]+$'; then
    echo "✓ ICU already installed"
    return
  fi
  local icu
  icu="$(apt-cache pkgnames libicu 2>/dev/null | grep -xE 'libicu[0-9]+' | sort -V | tail -1 || true)"
  if [[ -z "$icu" ]]; then
    echo "⚠ no libicu package found in apt; dotnet will fail to start without ICU"
    return
  fi
  ensure_pkg "$icu"
}

ensure_dotnet() {
  ensure_dotnet_deps
  if activate_dotnet && dotnet --list-sdks 2>/dev/null | grep -q "^${DOTNET_SDK_VERSION}\."; then
    echo "✓ dotnet SDK ${DOTNET_SDK_VERSION} already installed ($(dotnet --version 2>/dev/null) in $DOTNET_INSTALL_DIR)"
  else
    echo "→ Installing .NET SDK ${DOTNET_SDK_VERSION} (newest feature band) into $DOTNET_INSTALL_DIR"
    dotnet_install --channel "$DOTNET_SDK_VERSION"
    activate_dotnet
    echo "✓ .NET SDK installed ($(dotnet --version 2>/dev/null))"
  fi
  migrate_apt_dotnet
}

# Machines set up before this used apt's dotnet-sdk-* (Ubuntu's feed, or
# Microsoft's packages.microsoft.com one). Once DOTNET_INSTALL_DIR is ahead on
# PATH it only shadows — but it is still what /usr/bin/dotnet and any shell that
# skipped the rc file run. Every SDK major it holds is reinstalled here first, so
# nothing that built before stops building, then the packages are purged. Asks
# first (MIGRATE_APT_DOTNET: ask | yes | no); audit-ubuntu.sh reports what is left.
# Microsoft's apt feed, if one was added, stays: other Microsoft packages use it.
migrate_apt_dotnet() {
  local pkgs channels ch n
  mapfile -t pkgs < <(dpkg-query -W -f='${db:Status-Status} ${Package}\n' 2>/dev/null \
    | awk '$1 == "installed" && $2 ~ /^(dotnet-|aspnetcore-|netstandard-targeting-pack)/ {print $2}')
  [[ ${#pkgs[@]} -gt 0 ]] || return 0

  mapfile -t channels < <(/usr/bin/dotnet --list-sdks 2>/dev/null | awk '{print $1}' | cut -d. -f1,2 | sort -uV)
  # grep -c prints 0 itself on no match; `|| true` only stops pipefail aborting.
  n=$(apt-get -s purge "${pkgs[@]}" 2>/dev/null | grep -c '^Purg' || true)
  echo "→ apt .NET still installed alongside $DOTNET_INSTALL_DIR: SDK ${channels[*]:-(none)} — ${n} package(s)"
  if confirm_migrate "Reinstall ${channels[*]:-the SDKs} in $DOTNET_INSTALL_DIR and purge the apt packages?" MIGRATE_APT_DOTNET; then
    for ch in "${channels[@]}"; do
      if "$DOTNET_INSTALL_DIR/dotnet" --list-sdks 2>/dev/null | grep -q "^${ch}\."; then
        echo "✓ SDK ${ch} already in $DOTNET_INSTALL_DIR"
      else
        echo "→ Installing SDK ${ch} into $DOTNET_INSTALL_DIR"
        dotnet_install --channel "$ch"
      fi
    done
    sudo apt-get purge -y "${pkgs[@]}"
    hash -r
    echo "✓ apt .NET removed (leftover libraries: sudo apt-get autoremove) — open a new shell to pick up $DOTNET_INSTALL_DIR"
  fi
}

# Aspire CLI. Installed from aspire.dev rather than as a `dotnet tool`: the payload
# is a self-contained build, so it neither tracks DOTNET_SDK_VERSION nor needs the
# SDK present to install (only `aspire run`/`publish` do).
#
# Two deliberate deviations from the upstream one-liner:
#   --skip-path — the installer appends an unmanaged `export PATH=` line to the rc
#     file of whichever shell it runs under. That is bash here, so zsh (the default
#     shell) would never see the CLI.
#   --install-path + a shim — the archive holds more than the binary
#     (Aspire.TypeSystem.xml rides along), so it cannot be dropped into a bin
#     directory wholesale. It keeps its own directory and gets a ~/.local/bin
#     symlink, the same shape as the bat/fd shims. /proc/self/exe resolves the
#     symlink, so the binary still finds its siblings.
ensure_aspire() {
  local bin_dir="$HOME/.aspire/bin"
  if ensure_command aspire; then
    echo "✓ aspire already installed ($(aspire --version 2>/dev/null | head -1))"
  elif [[ -x "$bin_dir/aspire" ]]; then
    echo "✓ aspire already installed ($("$bin_dir/aspire" --version 2>/dev/null | head -1)), not yet on PATH"
  else
    echo "→ Installing Aspire CLI"
    curl -fsSL https://aspire.dev/install.sh | bash -s -- --skip-path --install-path "$bin_dir"
    echo "✓ aspire installed ($("$bin_dir/aspire" --version 2>/dev/null | head -1))"
  fi

  # Shim into ~/.local/bin so both shells pick it up (idempotent).
  if [[ -x "$bin_dir/aspire" ]]; then
    if [[ -L "$HOME/.local/bin/aspire" ]]; then
      echo "✓ aspire shim already exists"
    else
      echo "→ Creating aspire shim at ~/.local/bin/aspire"
      mkdir -p "$HOME/.local/bin"
      ln -sf "$bin_dir/aspire" "$HOME/.local/bin/aspire"
    fi
  fi
}

# Azure Developer CLI (azd) — the provision-and-deploy half of the Aspire story:
# `azd init` over an AppHost generates the Bicep and wires it to Container Apps.
# From Microsoft's installer because there is no apt feed for it. Unlike
# ensure_aspire this needs no ~/.local/bin shim: the installer drops the payload
# in /opt/microsoft/azd and symlinks /usr/local/bin/azd, which is already on PATH.
# Run without sudo — the script elevates only the steps that need it, and running
# the whole thing as root would install against root's environment.
ensure_azd() {
  if ensure_command azd; then
    echo "✓ azd already installed ($(azd version 2>/dev/null | head -1))"
    return
  fi
  echo "→ Installing Azure Developer CLI (azd)"
  curl -fsSL https://aka.ms/install-azd.sh | bash
  echo "✓ azd installed ($(azd version 2>/dev/null | head -1))"
}

# azd keeps a login of its own unless told to use az's. Pointed at az, it follows
# whatever AZURE_CONFIG_DIR the folder's mise.toml selects, the way az and
# kubelogin's azurecli mode already do. `azd config get` prints the value JSON-quoted.
ensure_azd_cli_auth() {
  ensure_command azd || return 0
  if [[ "$(azd config get auth.useAzCliAuth 2>/dev/null | tr -d '"[:space:]')" == "true" ]]; then
    echo "✓ azd signs in through az (auth.useAzCliAuth)"
  else
    echo "→ Pointing azd at az's login: azd config set auth.useAzCliAuth true"
    azd config set auth.useAzCliAuth true >/dev/null
  fi
}

# Symlink a ~/.dotnet/tools binary into ~/.local/bin (idempotent).
ensure_dotnet_tool_shim() {
  local name="$1" src="$HOME/.dotnet/tools/$1"
  [[ -x "$src" ]] || return 0
  if [[ -L "$HOME/.local/bin/$name" ]]; then
    echo "✓ $name shim already exists"
    return
  fi
  echo "→ Creating $name shim at ~/.local/bin/$name"
  mkdir -p "$HOME/.local/bin"
  ln -sf "$src" "$HOME/.local/bin/$name"
}

# .NET global tools — the NuGet counterpart to the npm globals ensure_node installs:
# `dotnet outdated` is to a .csproj what `ncu` is to a package.json.
#
# Keep the `ensure_dotnet_tool <package> <command>` calls literal, not built from
# a variable — audit-ubuntu.sh greps them out as the expected set, exactly as it
# does the npm globals.
#
# Tools land in ~/.dotnet/tools, which nothing here puts on PATH. Rather than add
# another rc-file PATH line, shim into ~/.local/bin, which ensure_starship already
# guarantees is on PATH — the same trade ensure_aspire makes. The shim is also what
# lets `dotnet ef` find dotnet-ef: the muxer looks for dotnet-<name> on PATH. Should
# this list grow past a handful, one PATH entry becomes the better deal.
#
# One tool: package id $1, which installs command $2. Checked on disk, not on
# PATH, since `dotnet tool install` exits non-zero on a tool that is already
# installed — fatal under `set -e`.
ensure_dotnet_tool() {
  local pkg="$1" cmd="$2"
  if [[ -x "$HOME/.dotnet/tools/$cmd" ]]; then
    echo "✓ $pkg already installed"
  else
    echo "→ Installing $pkg"
    dotnet tool install -g "$pkg"
  fi
  ensure_dotnet_tool_shim "$cmd"
}

ensure_dotnet_tools() {
  activate_dotnet || true
  if ! ensure_command dotnet; then
    echo "⚠ dotnet not installed; skipping .NET global tools"
    return
  fi
  ensure_dotnet_tool dotnet-outdated-tool dotnet-outdated   # `dotnet outdated` — NuGet counterpart to ncu
  ensure_dotnet_tool dotnet-ef dotnet-ef                    # `dotnet ef` — EF Core migrations
  ensure_dotnet_tool linux-dev-certs dotnet-linux-dev-certs # `dotnet linux-dev-certs install` — trusts the ASP.NET dev cert
}

ensure_python() {
  for p in python3 python3-venv python3-pip pipx; do
    ensure_pkg "$p"
  done
  # Put pipx-installed tools on PATH (idempotent; writes to rc files if needed).
  pipx ensurepath >/dev/null 2>&1 || true
  if pipx list 2>/dev/null | grep -q '\buv\b'; then
    echo "✓ uv already installed"
  else
    echo "→ Installing uv (via pipx)"
    pipx install uv
  fi
}

# Setup installs no docker engine either way. On WSL it comes from Rancher Desktop's
# integration (setup-windows.ps1); on a native machine it is your choice of engine.
docker_check() {
  if ensure_command docker && docker version >/dev/null 2>&1; then
    echo "✓ docker reachable ($(docker version --format '{{.Client.Version}}' 2>/dev/null))"
  elif ensure_command docker; then
    if on_wsl; then
      echo "⚠ docker CLI present but daemon not reachable. Start Rancher Desktop (moby engine)."
    else
      echo "⚠ docker CLI present but daemon not reachable. Start it (sudo systemctl start docker), or check you are in the 'docker' group."
    fi
  elif on_wsl; then
    echo "⚠ docker not found in WSL."
    echo "  In Rancher Desktop: Preferences → WSL → Integrations → enable '$(. /etc/os-release && echo "$NAME")' (this distro)."
  else
    echo "⚠ docker not found. Install Docker Engine (https://docs.docker.com/engine/install/ubuntu/) or Rancher Desktop for Linux."
  fi
}

ensure_git_signing() {
  # SSH-sign commits/tags with the key we generate. GitHub verifies these once the
  # SAME public key is added as a *Signing key* (in addition to an Authentication key).
  [[ -f "${SSH_KEY_PATH}.pub" ]] || { echo "⚠ No SSH key at ${SSH_KEY_PATH}.pub; skipping commit signing."; return; }
  ensure_git_config "gpg.format" "ssh"
  ensure_git_config "user.signingkey" "${SSH_KEY_PATH}.pub"
  ensure_git_config "commit.gpgsign" "true"
  ensure_git_config "tag.gpgsign" "true"
}

# =========================
# RUN
# =========================

# `--render-rc bash|zsh` prints the generated ~/.config/devbox/<shell>rc and exits,
# touching nothing: audit-ubuntu.sh diffs the installed file against it.
if [[ "${1:-}" == "--render-rc" ]]; then
  render_devbox_rc "${2:?usage: setup-ubuntu.sh --render-rc bash|zsh}"
  exit
fi

# `--render-browser` prints the generated ~/.config/devbox/browser (nothing when
# BROWSER_USE_WINDOWS_EDGE=false) and exits, for the same audit diff.
if [[ "${1:-}" == "--render-browser" ]]; then
  render_devbox_browser_script
  exit
fi

# `--find-gcm` prints the Windows Git Credential Manager path (or nothing) and
# exits, so audit-ubuntu.sh checks the same location setup wires in.
if [[ "${1:-}" == "--find-gcm" ]]; then
  find_windows_gcm
  exit
fi

detect_devbox_env
# `--detect-env` prints wsl or native and exits: audit-ubuntu.sh asks here rather
# than keep a second copy of the detection.
if [[ "${1:-}" == "--detect-env" ]]; then
  echo "$DEVBOX_ENV"
  exit
fi
if on_wsl; then echo "Environment: WSL"; else echo "Environment: native Ubuntu (DEVBOX_ENV=wsl to override)"; fi

# Tools this run installs into ~/.local/bin must be found by its own later checks
# (and by pipx ensurepath, which would otherwise append a PATH line to the rc files).
case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) export PATH="$HOME/.local/bin:$PATH" ;; esac

# Validate required parameters
if [[ "$SET_GIT_DEFAULTS" == "true" ]]; then
  existing_git_identity
  detect_windows_git_identity
  if on_wsl; then not_found="not in the global Git config, and could not be detected from Windows"
  else not_found="not in the global Git config"; fi
  if [[ -z "$GIT_NAME" ]]; then
    echo "ERROR: GIT_NAME is not set ($not_found)." >&2
    echo "Set it explicitly: export GIT_NAME='Your Name'" >&2
    exit 1
  fi
  if [[ -z "$GIT_EMAIL" ]]; then
    echo "ERROR: GIT_EMAIL is not set ($not_found)." >&2
    echo "Set it explicitly: export GIT_EMAIL='your.email@example.com'" >&2
    exit 1
  fi
fi

# Compute total step count for progress display
TOTAL_STEPS=7  # apt update, base packages, zsh, fd shim, code dir, shell config, Done
[[ "$CONFIGURE_WSL_CONF" == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$SET_GIT_DEFAULTS"   == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_GITHUB_CLI" == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_KUBECTL"    == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_HELM"       == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_K9S"        == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_KUBECTX"    == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_KUBELOGIN"  == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_OPENTOFU"   == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_AZURE_CLI"  == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_MISE"       == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_1PASSWORD_CLI" == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_1PASSWORD_APP" == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_STARSHIP"   == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_ZOXIDE"      == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_BAT"         == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_EZA"         == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_DELTA"       == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_LAZYGIT"     == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_STERN"       == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_GLOW"        == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_YQ"          == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_SOPS"        == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_YAZI"        == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_ATUIN"       == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_OMZ"         == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_ZSH_PLUGINS" == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_NODE"       == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_CLAUDE_CODE" == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_OPENCODE"    == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
{ [[ "$INSTALL_T3_CODE" == "true" ]] || on_wsl; } && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_DOTNET"     == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_ASPIRE"     == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_AZD"        == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_DOTNET_TOOLS" == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$INSTALL_PYTHON"     == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$DOCKER_CHECK"       == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$ENSURE_SSH_KEY"     == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))

log "Updating apt metadata"
sudo apt-get update -y

log "Installing base packages"
for p in "${APT_PACKAGES[@]}"; do
  ensure_pkg "$p"
done

if [[ "$CONFIGURE_WSL_CONF" == "true" ]]; then
  log "Configuring /etc/wsl.conf"
  ensure_wsl_conf
fi

log "Setting up zsh"
# Ensure .zshrc exists so ensure_devbox_shell_config can add its loader to it
if is_pkg_installed zsh; then
  if [[ ! -f "$HOME/.zshrc" ]]; then
    echo "→ Creating minimal ~/.zshrc"
    touch "$HOME/.zshrc"
  else
    echo "✓ ~/.zshrc exists"
  fi
  if [[ "$SET_ZSH_DEFAULT" == "true" ]]; then
    zsh_path="$(command -v zsh)"
    current_shell="$(getent passwd "$USER" | cut -d: -f7)"
    if [[ "$current_shell" == "$zsh_path" ]]; then
      echo "✓ zsh is already the default shell"
    else
      echo "→ Setting zsh as default shell"
      sudo chsh -s "$zsh_path" "$USER"
      echo "✓ Default shell set to zsh (takes effect on next login)"
    fi
  fi
fi
# Written now as well as at the end: zsh is the default shell from here on, and a
# step that fails below (a GitHub lookup, a vendor installer) would otherwise leave
# it with no config at all. Safe this early because the file probes nothing — each
# section is skipped at shell start until its tool is installed. The final pass
# picks up anything an installer adds to the rc files in between.
ensure_devbox_shell_config

log "Setting up fd shim"
# fd package is called fd-find on Ubuntu; provide `fd` alias symlink idempotently
if ensure_command fdfind && ! ensure_command fd; then
  if [[ -L "$HOME/.local/bin/fd" || -f "$HOME/.local/bin/fd" ]]; then
    echo "✓ fd shim already exists"
  else
    echo "→ Creating fd shim at ~/.local/bin/fd"
    mkdir -p "$HOME/.local/bin"
    ln -s "$(command -v fdfind)" "$HOME/.local/bin/fd"
  fi
elif ensure_command fd; then
  echo "✓ fd available: $(command -v fd)"
fi

log "Ensuring code directory"
ensure_dir "$CODE_DIR"

if [[ "$SET_GIT_DEFAULTS" == "true" ]]; then
  log "Configuring Git (global)"
  ensure_git_config "user.name" "$GIT_NAME"
  ensure_git_config "user.email" "$GIT_EMAIL"
  ensure_git_config "init.defaultBranch" "$GIT_DEFAULT_BRANCH"
  ensure_git_config "core.autocrlf" "$GIT_AUTOCRLF"
  ensure_git_config "pull.rebase" "false"
  ensure_git_config "push.autoSetupRemote" "true"
  ensure_git_safe_directory "$CODE_DIR"
  if [[ "$USE_WINDOWS_GCM" == "true" ]]; then
    ensure_git_credential_manager
  fi
fi

if [[ "$INSTALL_GITHUB_CLI" == "true" ]]; then
  log "Installing GitHub CLI (gh)"
  if ensure_command gh; then
    echo "✓ gh already installed"
  else
    echo "→ Adding GitHub CLI official apt repo"
    if [[ ! -f /usr/share/keyrings/githubcli-archive-keyring.gpg ]]; then
      curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
        | sudo dd of=/usr/share/keyrings/githubcli-archive-keyring.gpg
      sudo chmod go+r /usr/share/keyrings/githubcli-archive-keyring.gpg
    fi
    if [[ ! -f /etc/apt/sources.list.d/github-cli.list ]]; then
      echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
        | sudo tee /etc/apt/sources.list.d/github-cli.list > /dev/null
      sudo apt-get update -y
    fi
    sudo apt-get install -y gh
  fi
fi

if [[ "$INSTALL_KUBECTL" == "true" ]]; then
  log "Installing kubectl"
  ensure_kubectl
fi

if [[ "$INSTALL_HELM" == "true" ]]; then
  log "Installing helm"
  ensure_helm
fi

if [[ "$INSTALL_K9S" == "true" ]]; then
  log "Installing k9s"
  ensure_k9s
fi

if [[ "$INSTALL_KUBECTX" == "true" ]]; then
  log "Installing kubectx and kubens"
  ensure_kubectx
fi

if [[ "$INSTALL_KUBELOGIN" == "true" ]]; then
  log "Installing kubelogin"
  ensure_kubelogin
fi

if [[ "$INSTALL_OPENTOFU" == "true" ]]; then
  log "Installing OpenTofu"
  ensure_opentofu
fi

if [[ "$INSTALL_AZURE_CLI" == "true" ]]; then
  log "Installing Azure CLI"
  ensure_azure_cli
fi

if [[ "$INSTALL_MISE" == "true" ]]; then
  log "Installing mise (per-folder environment)"
  ensure_mise
fi

if [[ "$INSTALL_1PASSWORD_CLI" == "true" ]]; then
  log "Installing 1Password CLI"
  ensure_1password_cli
fi

if [[ "$INSTALL_1PASSWORD_APP" == "true" ]]; then
  log "Installing 1Password desktop app"
  ensure_1password_app
fi

if [[ "$INSTALL_STARSHIP" == "true" ]]; then
  log "Installing starship"
  ensure_starship
fi

if [[ "$INSTALL_ZOXIDE" == "true" ]]; then
  log "Installing zoxide"
  ensure_zoxide
fi

if [[ "$INSTALL_BAT" == "true" ]]; then
  log "Installing bat"
  ensure_bat
fi

if [[ "$INSTALL_EZA" == "true" ]]; then
  log "Installing eza"
  ensure_eza
fi

if [[ "$INSTALL_DELTA" == "true" ]]; then
  log "Installing git-delta"
  ensure_delta
fi

if [[ "$INSTALL_LAZYGIT" == "true" ]]; then
  log "Installing lazygit"
  ensure_lazygit
fi

if [[ "$INSTALL_STERN" == "true" ]]; then
  log "Installing stern"
  ensure_stern
fi

if [[ "$INSTALL_GLOW" == "true" ]]; then
  log "Installing glow"
  ensure_glow
fi

if [[ "$INSTALL_YQ" == "true" ]]; then
  log "Installing yq"
  ensure_yq
fi

if [[ "$INSTALL_SOPS" == "true" ]]; then
  log "Installing sops"
  ensure_sops
fi

if [[ "$INSTALL_YAZI" == "true" ]]; then
  log "Installing yazi"
  ensure_yazi
fi

if [[ "$INSTALL_ATUIN" == "true" ]]; then
  log "Installing atuin"
  ensure_atuin
fi

if [[ "$INSTALL_OMZ" == "true" ]]; then
  log "Installing oh-my-zsh (framework only — starship renders the prompt)"
  ensure_omz
fi

if [[ "$INSTALL_ZSH_PLUGINS" == "true" ]]; then
  log "Installing zsh plugins"
  ensure_zsh_plugins
fi

if [[ "$INSTALL_NODE" == "true" ]]; then
  log "Installing fnm, Node.js and npm-global CLIs"
  ensure_node
fi

if [[ "$INSTALL_CLAUDE_CODE" == "true" ]]; then
  log "Installing Claude Code"
  ensure_claude_code
fi

if [[ "$INSTALL_OPENCODE" == "true" ]]; then
  log "Installing OpenCode"
  ensure_opencode
fi

if [[ "$INSTALL_T3_CODE" == "true" ]]; then
  log "Installing T3 Code"
  ensure_t3_code
elif on_wsl; then
  log "Checking T3 Code (the Windows desktop app runs it on WSL)"
  migrate_wsl_t3_cli
fi

if [[ "$INSTALL_DOTNET" == "true" ]]; then
  log "Installing .NET SDK"
  ensure_dotnet
fi

if [[ "$INSTALL_ASPIRE" == "true" ]]; then
  log "Installing Aspire CLI"
  ensure_aspire
fi

if [[ "$INSTALL_AZD" == "true" ]]; then
  log "Installing Azure Developer CLI"
  ensure_azd
  if [[ "$AZD_USE_AZ_CLI_AUTH" == "true" ]]; then ensure_azd_cli_auth; fi
fi

if [[ "$INSTALL_DOTNET_TOOLS" == "true" ]]; then
  log "Installing .NET global tools"
  ensure_dotnet_tools
fi

if [[ "$INSTALL_PYTHON" == "true" ]]; then
  log "Installing Python (venv/pip/pipx/uv)"
  ensure_python
fi

if [[ "$DOCKER_CHECK" == "true" ]]; then
  if on_wsl; then log "Checking docker (Rancher Desktop WSL integration)"; else log "Checking docker"; fi
  docker_check
fi

log "Checking shell config (~/.config/devbox) and its loader in the rc files"
ensure_devbox_shell_config

if [[ "$ENSURE_SSH_KEY" == "true" ]]; then
  log "Ensuring SSH key"
  ensure_ssh_key
  if [[ "$SET_GIT_DEFAULTS" == "true" && "$GIT_SIGN_COMMITS" == "true" ]]; then
    ensure_git_signing
  fi
fi

log "Done."
echo "Next steps:"
if [[ -f "${SSH_KEY_PATH}.pub" ]]; then
  echo " 1. Add your SSH public key to GitHub → https://github.com/settings/keys"
  echo "    $(cat "${SSH_KEY_PATH}.pub")"
  if [[ "$SET_GIT_DEFAULTS" == "true" && "$GIT_SIGN_COMMITS" == "true" ]]; then
    echo "    Add it TWICE: once as an 'Authentication key' and once as a 'Signing key'"
    echo "    (commits are SSH-signed; signing key is required for the Verified badge)."
  fi
else
  echo " 1. Generate an SSH key and add it to GitHub → https://github.com/settings/keys"
fi
echo " 2. Authenticate GitHub CLI: gh auth login"
echo " 3. Clone repos into: $CODE_DIR"
echo " 4. Open a repo: cd <repo> && code ."
echo " 5. Select 'Reopen in Container' in VS Code when a .devcontainer/ exists"
