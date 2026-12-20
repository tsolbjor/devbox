#!/usr/bin/env bash
set -euo pipefail

# =========================
# PARAMETERS (edit these)
# =========================

UPDATE_APT="${UPDATE_APT:-true}"
UPDATE_STARSHIP="${UPDATE_STARSHIP:-true}"
UPDATE_ZOXIDE="${UPDATE_ZOXIDE:-true}"
UPDATE_DELTA="${UPDATE_DELTA:-true}"
UPDATE_LAZYGIT="${UPDATE_LAZYGIT:-true}"
UPDATE_STERN="${UPDATE_STERN:-true}"
UPDATE_GLOW="${UPDATE_GLOW:-true}"
UPDATE_YQ="${UPDATE_YQ:-true}"
UPDATE_SOPS="${UPDATE_SOPS:-true}"
UPDATE_YAZI="${UPDATE_YAZI:-true}"
UPDATE_ATUIN="${UPDATE_ATUIN:-true}"
UPDATE_ASPIRE="${UPDATE_ASPIRE:-true}"               # aspire CLI (re-runs the aspire.dev installer)
UPDATE_OPENCODE="${UPDATE_OPENCODE:-true}"           # OpenCode (re-runs the opencode.ai installer)
UPDATE_T3_CODE="${UPDATE_T3_CODE:-true}"             # T3 Code (`t3 update`, then prunes the replaced version)
UPDATE_K9S="${UPDATE_K9S:-true}"
UPDATE_KUBECTX="${UPDATE_KUBECTX:-true}"
UPDATE_KUBELOGIN="${UPDATE_KUBELOGIN:-true}"
UPDATE_AZD="${UPDATE_AZD:-true}"                     # azd CLI (re-runs the Microsoft installer)
UPDATE_DOTNET="${UPDATE_DOTNET:-true}"               # each SDK major in DOTNET_INSTALL_DIR to its newest band/patch
DOTNET_INSTALL_DIR="${DOTNET_INSTALL_DIR:-$HOME/.dotnet}"   # keep in step with setup-ubuntu.sh
UPDATE_DOTNET_TOOLS="${UPDATE_DOTNET_TOOLS:-true}"   # dotnet tool update -g, per installed global tool
UPDATE_NODE="${UPDATE_NODE:-true}"                   # fnm itself + latest patch of the default Node major
FNM_DIR="${FNM_DIR:-$HOME/.local/share/fnm}"         # keep in step with setup-ubuntu.sh

# Major-version moves for the node / kubectl pins in setup-ubuntu.sh. OFF by
# default and never part of a routine refresh: kubectl's rewrites an apt source
# and replaces the installed minor, node's moves the fnm default every new shell
# gets, so each one asks first. (The dotnet pin is
# not here — SDKs coexist, so ensure_dotnet handles that on a plain setup rerun.)
UPDATE_PINS="${UPDATE_PINS:-false}"                  # --pins
PINS_ASSUME_YES="${PINS_ASSUME_YES:-false}"          # --pins-yes: take every prompt as yes
UPDATE_OMZ="${UPDATE_OMZ:-true}"                   # oh-my-zsh self-update (git pull of ~/.oh-my-zsh)
UPDATE_NPM_GLOBALS="${UPDATE_NPM_GLOBALS:-true}"   # reinstall outdated npm globals if npm is available
UPDATE_PIPX="${UPDATE_PIPX:-true}"                 # pipx upgrade-all (updates uv and other pipx tools)

# =========================
# IMPLEMENTATION
# =========================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

usage() {
  cat <<'EOF'
Usage: update-ubuntu.sh [options]

  --skip-apt           Skip apt update/upgrade
  --skip-starship      Skip starship update
  --skip-zoxide        Skip zoxide update
  --skip-delta         Skip git-delta update
  --skip-lazygit       Skip lazygit update
  --skip-stern         Skip stern update
  --skip-glow          Skip glow update
  --skip-yq            Skip yq update
  --skip-sops          Skip sops update
  --skip-yazi          Skip yazi update
  --skip-atuin         Skip atuin update
  --skip-aspire        Skip Aspire CLI update
  --skip-opencode      Skip OpenCode update
  --skip-t3-code       Skip T3 Code update
  --skip-k9s           Skip k9s update
  --skip-kubectx       Skip kubectx/kubens update
  --skip-kubelogin     Skip kubelogin update
  --skip-azd           Skip Azure Developer CLI update
  --skip-dotnet        Skip .NET SDK update (newest feature band per major)
  --skip-dotnet-tools  Skip .NET global tool updates
  --skip-node          Skip fnm + Node patch update
  --pins               Offer to move node/kubectl to the versions pinned in
                       setup-ubuntu.sh (asks before each; off by default)
  --pins-yes           As --pins, but answer yes to every prompt
  --skip-omz           Skip oh-my-zsh update
  --skip-npm-globals   Skip global npm package update
  --skip-pipx          Skip pipx upgrade-all
  -h, --help           Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --skip-apt)          UPDATE_APT=false ;;
    --skip-starship)     UPDATE_STARSHIP=false ;;
    --skip-zoxide)       UPDATE_ZOXIDE=false ;;
    --skip-delta)        UPDATE_DELTA=false ;;
    --skip-lazygit)      UPDATE_LAZYGIT=false ;;
    --skip-stern)        UPDATE_STERN=false ;;
    --skip-glow)         UPDATE_GLOW=false ;;
    --skip-yq)           UPDATE_YQ=false ;;
    --skip-sops)         UPDATE_SOPS=false ;;
    --skip-yazi)         UPDATE_YAZI=false ;;
    --skip-atuin)        UPDATE_ATUIN=false ;;
    --skip-aspire)       UPDATE_ASPIRE=false ;;
    --skip-opencode)     UPDATE_OPENCODE=false ;;
    --skip-t3-code)      UPDATE_T3_CODE=false ;;
    --skip-k9s)          UPDATE_K9S=false ;;
    --skip-kubectx)      UPDATE_KUBECTX=false ;;
    --skip-kubelogin)    UPDATE_KUBELOGIN=false ;;
    --skip-azd)          UPDATE_AZD=false ;;
    --skip-dotnet)       UPDATE_DOTNET=false ;;
    --skip-dotnet-tools) UPDATE_DOTNET_TOOLS=false ;;
    --skip-node)         UPDATE_NODE=false ;;
    --pins)              UPDATE_PINS=true ;;
    --pins-yes)          UPDATE_PINS=true; PINS_ASSUME_YES=true ;;
    --skip-omz)          UPDATE_OMZ=false ;;
    --skip-npm-globals)  UPDATE_NPM_GLOBALS=false ;;
    --skip-pipx)         UPDATE_PIPX=false ;;
    -h|--help)           usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage; exit 1 ;;
  esac
  shift
done

CURRENT_STEP=0
TOTAL_STEPS=0
FAILED_STEPS=()

# Run a step; on failure, report it, suggest the matching --skip flag, and carry
# on with the next step. The run exits non-zero at the end if any step failed,
# so one flaky GitHub lookup no longer skips the rest of the refresh.
# The step runs in a subshell started *outside* any condition, so set -e and
# pipefail stay in force inside it. Called as `if ! "$fn"` instead, bash would
# suspend set -e for the whole function: a failed sudo or `curl | sudo tar`
# fell straight through to the step's "✓ updated" line. Steps share no state
# (each activates fnm/dotnet itself), so the subshell costs nothing.
run_step() {
  local label="$1" skip_flag="$2" fn="$3" rc
  log "$label"
  set +e
  ( set -e; "$fn" )
  rc=$?
  set -e
  if (( rc != 0 )); then
    echo "⚠ '$label' failed. Re-run with $skip_flag to skip this step."
    FAILED_STEPS+=("$label")
  fi
  return 0
}

log() {
  CURRENT_STEP=$(( CURRENT_STEP + 1 ))
  printf "\n[%d/%d] %s\n" "$CURRENT_STEP" "$TOTAL_STEPS" "$*"
}

ensure_command() {
  command -v "$1" >/dev/null 2>&1
}

# Put fnm and its default Node on PATH for this script (see setup-ubuntu.sh).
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

# Latest release tag of a GitHub repo, or a non-zero return with a reason (see
# gh_latest_tag in setup-ubuntu.sh: authenticated when a token is to hand, since
# the anonymous 60 calls/hour are shared by everyone behind a corporate NAT).
# Callers write `|| return 1`: set -e does not fire on a failed `$(...)` inside
# `local x=$(...)`, so an empty tag would otherwise sail on into a broken URL.
get_github_latest_tag() {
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

update_apt() {
  echo "→ Updating package lists"
  sudo apt-get update -y
  echo "→ Upgrading packages"
  # --allow-downgrades: pinned third-party repos (e.g. Mozilla, priority 1000)
  # can require replacing an Ubuntu snap-transition deb whose epoch makes it
  # rank as "newer"; without this, apt aborts non-zero and set -e kills the run.
  sudo apt-get upgrade -y --allow-downgrades
  sudo apt-get autoremove -y
  echo "✓ apt packages up to date"
}

# Run an upstream install script quietly: its how-to-wire-your-shell boilerplate
# is noise here (the generated devbox rc already does that), so it is shown only
# when the install fails.
run_installer_quietly() {
  local out
  if ! out=$("$@" 2>&1); then
    printf '%s\n' "$out" >&2
    return 1
  fi
}

install_starship() {
  curl -fsSL https://starship.rs/install.sh | sh -s -- --yes --bin-dir "$HOME/.local/bin"
}

update_starship() {
  if ! ensure_command starship; then
    echo "✓ starship not installed, skipping"
    return
  fi
  local current latest num
  current=$(starship --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || echo "unknown")
  latest=$(get_github_latest_tag "starship/starship") || return 1   # vX.Y.Z
  num="${latest#v}"
  if [[ "$current" == "$num" ]]; then
    echo "✓ starship already at latest ($current)"
    return
  fi
  echo "→ Updating starship: $current → $num"
  run_installer_quietly install_starship || return 1
  echo "✓ starship updated to $(starship --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)"
}

# Same as ensure_zoxide in setup-ubuntu.sh: the release asset for a tag resolved
# through get_github_latest_tag, not zoxide's install.sh, whose anonymous GitHub
# API call fails behind a shared IP.
install_zoxide() {
  local version="$1" num="${1#v}" tmp
  tmp=$(mktemp -d)
  curl -fsSL "https://github.com/ajeetdsouza/zoxide/releases/download/${version}/zoxide-${num}-$(uname -m)-unknown-linux-musl.tar.gz" \
    | tar -xz -C "$tmp" zoxide
  install -Dm0755 "$tmp/zoxide" "$HOME/.local/bin/zoxide"
  rm -rf "$tmp"
}

update_zoxide() {
  if ! ensure_command zoxide; then
    echo "✓ zoxide not installed, skipping"
    return
  fi
  local current latest num
  current=$(zoxide --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || echo "unknown")
  latest=$(get_github_latest_tag "ajeetdsouza/zoxide") || return 1   # vX.Y.Z
  num="${latest#v}"
  if [[ "$current" == "$num" ]]; then
    echo "✓ zoxide already at latest ($current)"
    return
  fi
  echo "→ Updating zoxide: $current → $num"
  install_zoxide "$latest"
  echo "✓ zoxide updated to $(zoxide --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1)"
}

update_delta() {
  if ! ensure_command delta; then
    echo "✓ delta not installed, skipping"
    return
  fi
  local current latest arch
  current=$(delta --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || echo "unknown")
  latest=$(get_github_latest_tag "dandavison/delta") || return 1   # no leading 'v'
  if [[ "$current" == "$latest" ]]; then
    echo "✓ delta already at latest ($current)"
    return
  fi
  echo "→ Updating delta: $current → $latest"
  arch=$([ "$(dpkg --print-architecture)" = "amd64" ] && echo "x86_64" || echo "aarch64")
  curl -fsSL "https://github.com/dandavison/delta/releases/download/${latest}/delta-${latest}-${arch}-unknown-linux-gnu.tar.gz" \
    | sudo tar -xz --strip-components=1 -C /usr/local/bin "delta-${latest}-${arch}-unknown-linux-gnu/delta"
  echo "✓ delta updated to $latest"
}

update_lazygit() {
  if ! ensure_command lazygit; then
    echo "✓ lazygit not installed, skipping"
    return
  fi
  local current latest num arch
  current=$(lazygit --version 2>/dev/null | grep -oE 'version=[0-9]+\.[0-9]+\.[0-9]+' | cut -d= -f2 | head -1 || echo "unknown")
  latest=$(get_github_latest_tag "jesseduffield/lazygit") || return 1   # vX.Y.Z
  num="${latest#v}"
  if [[ "$current" == "$num" ]]; then
    echo "✓ lazygit already at latest ($current)"
    return
  fi
  echo "→ Updating lazygit: $current → $num"
  arch=$([ "$(dpkg --print-architecture)" = "amd64" ] && echo "x86_64" || echo "arm64")
  curl -fsSL "https://github.com/jesseduffield/lazygit/releases/download/${latest}/lazygit_${num}_Linux_${arch}.tar.gz" \
    | sudo tar -xz -C /usr/local/bin lazygit
  echo "✓ lazygit updated to $num"
}

update_stern() {
  if ! ensure_command stern; then
    echo "✓ stern not installed, skipping"
    return
  fi
  local current latest num dpkg_arch
  current=$(stern --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || echo "unknown")
  latest=$(get_github_latest_tag "stern/stern") || return 1   # vX.Y.Z
  num="${latest#v}"
  if [[ "$current" == "$num" ]]; then
    echo "✓ stern already at latest ($current)"
    return
  fi
  echo "→ Updating stern: $current → $num"
  dpkg_arch=$(dpkg --print-architecture)
  curl -fsSL "https://github.com/stern/stern/releases/download/${latest}/stern_${num}_linux_${dpkg_arch}.tar.gz" \
    | sudo tar -xz -C /usr/local/bin stern
  echo "✓ stern updated to $num"
}

update_glow() {
  if ! ensure_command glow; then
    echo "✓ glow not installed, skipping"
    return
  fi
  local current latest num arch dir
  current=$(glow --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || echo "unknown")
  latest=$(get_github_latest_tag "charmbracelet/glow") || return 1   # vX.Y.Z
  num="${latest#v}"
  if [[ "$current" == "$num" ]]; then
    echo "✓ glow already at latest ($current)"
    return
  fi
  echo "→ Updating glow: $current → $num"
  arch=$([ "$(dpkg --print-architecture)" = "amd64" ] && echo "x86_64" || echo "arm64")
  dir="glow_${num}_Linux_${arch}"
  curl -fsSL "https://github.com/charmbracelet/glow/releases/download/${latest}/${dir}.tar.gz" \
    | sudo tar -xz --strip-components=1 -C /usr/local/bin "${dir}/glow"
  echo "✓ glow updated to $num"
}

# Replaces the binary where it is, so a copy outside /usr/local/bin is updated rather
# than shadowed by a second one.
install_release_binary() {   # <url> <target path>
  local url="$1" target="$2" tmp
  tmp=$(mktemp -d)
  curl -fsSL -o "$tmp/bin" "$url" || { rm -rf "$tmp"; return 1; }
  if [[ -w "$(dirname "$target")" ]]; then
    install -m 0755 "$tmp/bin" "$target"
  else
    sudo install -m 0755 "$tmp/bin" "$target"
  fi
  rm -rf "$tmp"
}

update_yq() {
  if ! ensure_command yq; then
    echo "✓ yq not installed, skipping"
    return
  fi
  local current latest num
  current=$(yq --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || echo "unknown")
  latest=$(get_github_latest_tag "mikefarah/yq") || return 1   # vX.Y.Z
  num="${latest#v}"
  if [[ "$current" == "$num" ]]; then
    echo "✓ yq already at latest ($current)"
    return
  fi
  echo "→ Updating yq: $current → $num"
  install_release_binary "https://github.com/mikefarah/yq/releases/download/${latest}/yq_linux_$(dpkg --print-architecture)" \
    "$(command -v yq)" || return 1
  echo "✓ yq updated to $num"
}

update_sops() {
  if ! ensure_command sops; then
    echo "✓ sops not installed, skipping"
    return
  fi
  local current latest num
  # --disable-version-check: plain --version phones home to compare against the latest release
  current=$(sops --version --disable-version-check 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || echo "unknown")
  latest=$(get_github_latest_tag "getsops/sops") || return 1   # vX.Y.Z
  num="${latest#v}"
  if [[ "$current" == "$num" ]]; then
    echo "✓ sops already at latest ($current)"
    return
  fi
  echo "→ Updating sops: $current → $num"
  install_release_binary "https://github.com/getsops/sops/releases/download/${latest}/sops-${latest}.linux.$(dpkg --print-architecture)" \
    "$(command -v sops)" || return 1
  echo "✓ sops updated to $num"
}

update_yazi() {
  if ! ensure_command yazi; then
    echo "✓ yazi not installed, skipping"
    return
  fi
  local current latest num arch dir tmp
  current=$(yazi --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || echo "unknown")
  latest=$(get_github_latest_tag "sxyazi/yazi") || return 1   # vX.Y.Z
  num="${latest#v}"
  if [[ "$current" == "$num" ]]; then
    echo "✓ yazi already at latest ($current)"
    return
  fi
  echo "→ Updating yazi: $current → $num"
  arch=$([ "$(dpkg --print-architecture)" = "amd64" ] && echo "x86_64" || echo "aarch64")
  dir="yazi-${arch}-unknown-linux-musl"
  tmp=$(mktemp -d)
  curl -fsSL -o "$tmp/yazi.zip" "https://github.com/sxyazi/yazi/releases/download/${latest}/${dir}.zip"
  unzip -q -j "$tmp/yazi.zip" "${dir}/yazi" "${dir}/ya" -d "$tmp"
  sudo install -m 0755 "$tmp/yazi" "$tmp/ya" /usr/local/bin/
  rm -rf "$tmp"
  echo "✓ yazi updated to $num"
}

update_atuin() {
  if ! ensure_command atuin; then
    echo "✓ atuin not installed, skipping"
    return
  fi
  local current latest num arch dir
  current=$(atuin --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || echo "unknown")
  latest=$(get_github_latest_tag "atuinsh/atuin") || return 1   # vX.Y.Z
  num="${latest#v}"
  if [[ "$current" == "$num" ]]; then
    echo "✓ atuin already at latest ($current)"
    return
  fi
  echo "→ Updating atuin: $current → $num"
  arch=$([ "$(dpkg --print-architecture)" = "amd64" ] && echo "x86_64" || echo "aarch64")
  dir="atuin-${arch}-unknown-linux-musl"
  curl -fsSL "https://github.com/atuinsh/atuin/releases/download/${latest}/${dir}.tar.gz" \
    | sudo tar -xz --strip-components=1 -C /usr/local/bin "${dir}/atuin"
  echo "✓ atuin updated to $num"
}

# The Aspire CLI has no self-update: `aspire update` updates the *project's*
# integrations, not the CLI. Refreshing means re-running the installer, which is a
# ~150 MB download — hence the version check first. Release tags on
# microsoft/aspire are the CLI versions, and `aspire --version` reports
# "13.5.0+<sha>", so trimming the tag prefix and the build suffix compares cleanly.
update_aspire() {
  if ! ensure_command aspire; then
    echo "✓ aspire not installed, skipping"
    return
  fi
  local current latest num
  current=$(aspire --version 2>/dev/null | head -1 | cut -d+ -f1)
  latest=$(get_github_latest_tag "microsoft/aspire") || return 1   # vX.Y.Z
  num="${latest#v}"
  if [[ "$current" == "$num" ]]; then
    echo "✓ aspire already at latest ($current)"
    return
  fi
  echo "→ Updating aspire: $current → $num"
  # Same flags as ensure_aspire in setup-ubuntu.sh: own directory, no rc-file edits.
  curl -fsSL https://aspire.dev/install.sh | bash -s -- --skip-path --install-path "$HOME/.aspire/bin"
  echo "✓ aspire updated to $(aspire --version 2>/dev/null | head -1)"
}

# OpenCode's built-in updater only notifies by default, and what it does depends
# on how it was installed; re-running the installer is the one path that matches
# ensure_opencode in setup-ubuntu.sh. Its "latest" endpoint is the one the
# installer itself reads. `opencode --version` may carry a name or a leading v,
# so it is trimmed the way the installer trims it.
update_opencode() {
  if ! ensure_command opencode; then
    echo "✓ OpenCode not installed, skipping"
    return
  fi
  local current latest
  current=$(opencode --version 2>/dev/null | head -1)
  current="${current##* }"; current="${current#v}"
  latest=$(curl -fsSL https://opencode.ai/update/api/latest/cli/npm \
    | sed -n 's/.*"version":"\([^"]*\)".*/\1/p') || return 1
  if [[ -z "$latest" ]]; then
    echo "⚠ Could not read the latest OpenCode version" >&2
    return 1
  fi
  if [[ "$current" == "$latest" ]]; then
    echo "✓ OpenCode already at latest ($current)"
    return
  fi
  echo "→ Updating OpenCode: $current → $latest"
  # Same flags as ensure_opencode in setup-ubuntu.sh: no rc-file edits.
  curl -fsSL https://opencode.ai/v2/install | bash -s -- --no-modify-path --version "$latest"
  echo "✓ OpenCode updated to $(opencode --version 2>/dev/null | head -1)"
}

# T3 Code has its own updater: `t3 update` finds the newest release on the channel
# the install came from, downloads it beside the old one, repoints the launcher and
# the background service (`t3 up`) and prints its own version line. The service
# restart interrupts agent sessions running in it, so no --yes: in a terminal it
# asks first; without one it does not restart it. It never removes the version it
# replaced (~0.5 GB each), so that is pruned here — unless the service still runs
# it (restart declined) or a process still runs from it.
# On WSL setup installs no `t3` (the Windows desktop app runs and updates its own
# server in the distro), so this is a no-op there.
update_t3_code() {
  if ! ensure_command t3; then
    echo "✓ T3 Code CLI not installed, skipping (on WSL the desktop app updates its own server)"
    return
  fi
  local t3_home="${T3CODE_HOME:-$HOME/.t3}" before after active dir
  before=$(t3 --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+[^ ]*' | head -1 || true)
  t3 update
  hash -r 2>/dev/null || true
  after=$(t3 --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+[^ ]*' | head -1 || true)
  [[ -n "$before" && -n "$after" && "$before" != "$after" ]] || return 0

  dir="$t3_home/runtime/versions/$before"
  [[ -d "$dir" ]] || return 0
  active=$(sed -n 's/.*"activeVersion": *"\([^"]*\)".*/\1/p' "$t3_home/runtime/service-state.json" 2>/dev/null || true)
  if [[ "$active" == "$before" ]]; then
    echo "⚠ The T3 Code service still runs $before — run 't3 service restart', then remove $dir"
  elif pgrep -f "$dir/" >/dev/null 2>&1; then
    echo "⚠ T3 Code $before is still running — remove $dir once it has stopped"
  else
    echo "→ Removing T3 Code $before (replaced by $after)"
    rm -rf "$dir"
  fi
}

update_k9s() {
  if ! ensure_command k9s; then
    echo "✓ k9s not installed, skipping"
    return
  fi
  local current latest arch
  current=$(k9s version 2>/dev/null | grep -oE 'v[0-9]+\.[0-9]+\.[0-9]+' | head -1 || echo "unknown")
  latest=$(get_github_latest_tag "derailed/k9s") || return 1
  if [[ "$current" == "$latest" ]]; then
    echo "✓ k9s already at latest ($current)"
    return
  fi
  echo "→ Updating k9s: $current → $latest"
  arch=$(dpkg --print-architecture)
  curl -fsSL "https://github.com/derailed/k9s/releases/download/${latest}/k9s_Linux_${arch}.tar.gz" \
    | sudo tar -xz -C /usr/local/bin k9s
  echo "✓ k9s updated to $latest"
}

update_kubectx() {
  local need_ctx=false need_ns=false
  ensure_command kubectx && need_ctx=true || true
  ensure_command kubens  && need_ns=true  || true
  if [[ "$need_ctx" == "false" && "$need_ns" == "false" ]]; then
    echo "✓ kubectx/kubens not installed, skipping"
    return
  fi
  local latest dpkg_arch arch
  latest=$(get_github_latest_tag "ahmetb/kubectx") || return 1
  dpkg_arch=$(dpkg --print-architecture)
  arch=$([ "$dpkg_arch" = "amd64" ] && echo "x86_64" || echo "$dpkg_arch")
  local base="https://github.com/ahmetb/kubectx/releases/download/${latest}"
  if [[ "$need_ctx" == "true" ]]; then
    echo "→ Updating kubectx to $latest"
    curl -fsSL "${base}/kubectx_${latest}_linux_${arch}.tar.gz" \
      | sudo tar -xz -C /usr/local/bin kubectx
    echo "✓ kubectx updated to $latest"
  fi
  if [[ "$need_ns" == "true" ]]; then
    echo "→ Updating kubens to $latest"
    curl -fsSL "${base}/kubens_${latest}_linux_${arch}.tar.gz" \
      | sudo tar -xz -C /usr/local/bin kubens
    echo "✓ kubens updated to $latest"
  fi
}

update_kubelogin() {
  if ! ensure_command kubelogin; then
    echo "✓ kubelogin not installed, skipping"
    return
  fi
  # Version the copy this step manages, not whichever kubelogin wins PATH: a stray
  # copy ahead of it (e.g. ~/.local/bin from `az aks install-cli`) would otherwise
  # read as outdated forever, and every run would reinstall a binary nobody runs.
  local managed=/usr/local/bin/kubelogin current latest dpkg_arch tmp winner
  winner=$(command -v kubelogin)
  if [[ "$winner" != "$managed" ]]; then
    echo "⚠ $winner shadows $managed on PATH, so the update below does not reach it — remove it: rm '$winner'"
  fi
  current=$("$managed" --version 2>/dev/null | grep -oE 'v[0-9]+\.[0-9]+\.[0-9]+' | head -1 || echo "unknown")
  latest=$(get_github_latest_tag "Azure/kubelogin") || return 1
  if [[ "$current" == "$latest" ]]; then
    echo "✓ kubelogin already at latest ($current)"
    return
  fi
  echo "→ Updating kubelogin: $current → $latest"
  dpkg_arch=$(dpkg --print-architecture)
  tmp=$(mktemp -d)
  curl -fsSL "https://github.com/Azure/kubelogin/releases/download/${latest}/kubelogin-linux-${dpkg_arch}.zip" \
    -o "$tmp/kubelogin.zip"
  # Same nesting as ensure_kubelogin in setup-ubuntu.sh: bin/linux_<arch>/kubelogin.
  unzip -qo -j "$tmp/kubelogin.zip" "bin/linux_${dpkg_arch}/kubelogin" -d "$tmp"
  sudo install -m 0755 "$tmp/kubelogin" /usr/local/bin/kubelogin
  rm -rf "$tmp"
  echo "✓ kubelogin updated to $latest"
}

update_azd() {
  if ! ensure_command azd; then
    echo "✓ azd not installed, skipping"
    return
  fi
  local current num after
  current=$(azd version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || echo "unknown")
  # Not GitHub's releases/latest: Azure/azure-dev also publishes its extensions
  # there (azd-ext-azure-ai-agents_1.1.0), so "latest" is often not the CLI at
  # all. This is the endpoint azd's own update check reads.
  num=$(curl -fsSL https://aka.ms/azure-dev/versions/cli/latest | tr -d '[:space:]') || true
  if [[ ! "$num" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "⚠ Could not resolve the latest azd version (got '${num}')" >&2
    return 1
  fi
  if [[ "$current" == "$num" ]]; then
    echo "✓ azd already at latest ($current)"
    return
  fi
  echo "→ Updating azd: $current → $num"
  # Same call as ensure_azd in setup-ubuntu.sh — no sudo; the installer elevates
  # only the steps that need it.
  curl -fsSL https://aka.ms/install-azd.sh | bash
  after=$(azd version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1 || true)
  if [[ "$after" != "$num" ]]; then
    echo "⚠ azd is at '${after}' after the install, expected $num" >&2
    return 1
  fi
  echo "✓ azd updated to $num"
}

# Put DOTNET_INSTALL_DIR on PATH for this script (see activate_dotnet in setup-ubuntu.sh).
activate_dotnet() {
  [[ -x "$DOTNET_INSTALL_DIR/dotnet" ]] || return 1
  export DOTNET_ROOT="$DOTNET_INSTALL_DIR"
  case ":$PATH:" in *":$DOTNET_ROOT:"*) ;; *) export PATH="$DOTNET_ROOT:$PATH" ;; esac
  hash -r
}

# Same call as dotnet_install in setup-ubuntu.sh; its chatter goes to /dev/null,
# errors still reach the terminal.
dotnet_install() {
  local script
  script="$(mktemp)"
  curl -fsSL https://dot.net/v1/dotnet-install.sh -o "$script" || { rm -f "$script"; return 1; }
  bash "$script" --install-dir "$DOTNET_INSTALL_DIR" --no-path "$@" >/dev/null || { rm -f "$script"; return 1; }
  rm -f "$script"
}

# Delete all but the newest version per group under each of the given dirs.
# Group key: SDKs by feature band (10.0.403 → 10.0.4), runtimes by major.minor.
# Previews (anything with a '-') are left alone. Deleting the version directory
# is how a dotnet-install.sh install is uninstalled.
prune_dotnet_versions() {
  local kind="$1" root v key; shift
  local -A keep=()
  for root in "$@"; do
    [[ -d "$root" ]] || continue
    keep=()
    while read -r v; do
      if [[ "$kind" == sdk ]]; then
        [[ "$v" =~ ^[0-9]+\.[0-9]+\.[0-9]{3}$ ]] || continue
        key="${v:0:${#v}-2}"   # 10.0.403 → 10.0.4
      else
        [[ "$v" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || continue
        key="${v%.*}"
      fi
      if [[ -n "${keep[$key]:-}" ]]; then
        rm -rf "${root:?}/${keep[$key]}"
        echo "✓ removed replaced $(basename "$root") ${keep[$key]}"
      fi
      keep[$key]="$v"
    done < <(ls -1 "$root" | sort -V)
  done
}

# Each SDK major in DOTNET_INSTALL_DIR to its newest feature band and patch —
# Ubuntu's apt feed would never move past 1xx, which is why setup installs from
# dotnet-install.sh. The pin is not consulted: a major someone installed stays,
# and a new major is setup's job (SDKs coexist). Replaced patches are pruned,
# older feature bands kept: a global.json may pin one, and roll-forward only
# moves up.
update_dotnet() {
  if ! activate_dotnet; then
    echo "✓ no .NET in $DOTNET_INSTALL_DIR, skipping"
    return
  fi
  local before after channels ch added
  before="$(dotnet --list-sdks 2>/dev/null | awk '{print $1}')"
  mapfile -t channels < <(awk -F. 'NF >= 3 {print $1 "." $2}' <<< "$before" | sort -uV)
  for ch in "${channels[@]}"; do
    echo "→ Checking .NET SDK $ch for a newer band or patch"
    dotnet_install --channel "$ch" || return 1
  done
  after="$(dotnet --list-sdks 2>/dev/null | awk '{print $1}')"
  added="$(comm -13 <(sort <<< "$before") <(sort <<< "$after") | paste -sd' ' -)"
  if [[ -z "$added" ]]; then
    echo "✓ .NET SDKs already at latest ($(paste -sd' ' - <<< "$after"))"
    return
  fi
  echo "✓ installed .NET SDK $added"
  prune_dotnet_versions sdk "$DOTNET_INSTALL_DIR/sdk"
  prune_dotnet_versions runtime "$DOTNET_INSTALL_DIR"/shared/*
  echo "✓ .NET SDKs now: $(dotnet --list-sdks 2>/dev/null | awk '{print $1}' | paste -sd' ' -)"
}

update_dotnet_tools() {
  activate_dotnet || true
  if ! command -v dotnet >/dev/null 2>&1; then
    echo "✓ dotnet not installed, skipping"
    return
  fi
  # No `dotnet tool update --all` in the SDK, so walk the installed set. Same
  # header offset as audit-ubuntu.sh: two rows before the data.
  local tools
  mapfile -t tools < <(dotnet tool list -g 2>/dev/null | tail -n +3 | awk '{print $1}')
  if [[ ${#tools[@]} -eq 0 ]]; then
    echo "✓ no .NET global tools installed, skipping"
    return
  fi
  local t
  for t in "${tools[@]}"; do
    [[ -z "$t" ]] && continue
    echo "→ Updating $t"
    # A tool already current exits non-zero on some SDKs; don't fail the step.
    dotnet tool update -g "$t" || echo "⚠ could not update $t"
  done
  echo "✓ .NET global tools up to date (${#tools[@]} checked)"
}

# --- version pins -------------------------------------------------------------

# Ask before one pin move. Defaults to NO: this replaces a major version on a
# working machine, which is a decision, not a refresh. Never blocks without a
# terminal — a scripted run without --pins-yes skips rather than hangs.
confirm_pin() {
  local reply
  [[ "$PINS_ASSUME_YES" == "true" ]] && return 0
  if [[ ! -t 0 ]]; then
    echo "  ⚠ no terminal to prompt on and --pins-yes not given — skipping"
    return 1
  fi
  read -r -p "  Proceed? [y/N] " reply || return 1
  [[ "$reply" == "y" || "$reply" == "Y" ]]
}

update_pins() {
  local setup="$SCRIPT_DIR/setup-ubuntu.sh"
  if [[ ! -f "$setup" ]]; then
    echo "⚠ setup-ubuntu.sh not found beside this script — cannot read the pins"
    return 0
  fi
  # Parsed, not duplicated: the pin lives in setup-ubuntu.sh alone.
  setup_pin() { grep -m1 "^${1}=" "$setup" | sed -e 's/^[^:]*:-//' -e 's/}.*//'; }

  local want have kubectl_bin
  # --- kubectl ---
  # Only a kubectl inside the distro counts. On WSL, Rancher Desktop's Windows
  # copy under /mnt/c is on PATH too; reading its version made --pins "upgrade"
  # an apt package that was never installed and report success (B5).
  want=$(setup_pin KUBECTL_VERSION || true)
  kubectl_bin=$(type -aP kubectl 2>/dev/null | grep -v '^/mnt/' | head -1 || true)
  have=""
  if [[ -z "$kubectl_bin" ]]; then
    if ensure_command kubectl; then
      echo "⚠ only a Windows kubectl is on PATH ($(command -v kubectl)) — run bash setup-ubuntu.sh to install the pinned ${want}"
    else
      echo "✓ kubectl not installed, skipping (bash setup-ubuntu.sh installs it)"
    fi
  elif [[ "$(dpkg-query -W -f='${Status}' kubectl 2>/dev/null)" != "install ok installed" ]]; then
    echo "⚠ ${kubectl_bin} is not from the Kubernetes apt repo — leaving it as it is"
  else
    have=$("$kubectl_bin" version --client 2>/dev/null | grep -oE 'v[0-9]+\.[0-9]+' | head -1 || true)
  fi
  if [[ -n "$want" && -n "$have" && "$have" != "$want" ]]; then
    echo "→ kubectl ${have} installed, pin is ${want}"
    echo "  This rewrites /etc/apt/sources.list.d/kubernetes.list and its keyring,"
    echo "  then upgrades the kubectl package. kubectl must stay within one minor"
    echo "  of your clusters, so check them before moving more than one release."
    if confirm_pin; then
      sudo rm -f /etc/apt/keyrings/kubernetes-apt-keyring.gpg
      sudo mkdir -p /etc/apt/keyrings
      curl -fsSL "https://pkgs.k8s.io/core:/stable:/${want}/deb/Release.key" \
        | sudo gpg --dearmor -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg
      echo "deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/${want}/deb/ /" \
        | sudo tee /etc/apt/sources.list.d/kubernetes.list > /dev/null
      sudo apt-get update -y
      sudo apt-get install -y --only-upgrade kubectl
      echo "✓ kubectl now $("$kubectl_bin" version --client 2>/dev/null | grep -oE 'v[0-9]+\.[0-9]+\.[0-9]+' | head -1)"
    else
      echo "  skipped"
    fi
  elif [[ -n "$have" ]]; then
    echo "✓ kubectl already at the pinned ${want}"
  fi

  # --- node ---
  # Side by side under fnm: the new major is installed next to the old one and
  # nothing is removed. What moves is the default — every new shell, and every
  # directory without its own .nvmrc / .node-version, gets it.
  want=$(setup_pin NODE_MAJOR_VERSION || true)
  if ! activate_fnm; then
    echo "✓ fnm not installed, skipping node (bash setup-ubuntu.sh installs it)"
  else
    local default
    default="$(fnm_default_version)"
    have="${default#v}"; have="${have%%.*}"
    if [[ -n "$want" && "$have" != "$want" ]]; then
      echo "→ fnm default is node ${default:-unset}, pin is ${want}.x"
      echo "  This installs ${want}.x alongside and makes it the fnm default. Projects"
      echo "  that pin their own Node are unaffected. Globals live in the shared npm"
      echo "  prefix and carry over, but anything with a native addon needs reinstalling"
      echo "  against the new ABI."
      if confirm_pin; then
        fnm install "$want"
        fnm default "$want"
        echo "✓ fnm default now $(fnm_default_version)"
      else
        echo "  skipped"
      fi
    elif [[ -n "$want" ]]; then
      echo "✓ fnm default already at the pinned ${want}.x ($default)"
    fi
  fi
}

update_omz() {
  local omz="$HOME/.oh-my-zsh"
  if [[ ! -d "$omz/.git" ]]; then
    echo "✓ oh-my-zsh not installed, skipping"
    return
  fi
  local before after
  before=$(git -C "$omz" rev-parse --short HEAD)
  echo "→ Updating oh-my-zsh (current: $before)"
  # omz's own updater is interactive-zsh only; a plain fast-forward is the same thing
  git -C "$omz" pull --ff-only --quiet
  after=$(git -C "$omz" rev-parse --short HEAD)
  if [[ "$before" == "$after" ]]; then
    echo "✓ oh-my-zsh already at latest ($after)"
  else
    echo "✓ oh-my-zsh updated: $before → $after"
  fi
  # custom/plugins are separate clones (zsh-autosuggestions etc.) — omz never pulls them
  local plugin name
  for plugin in "$omz"/custom/plugins/*/.git; do
    [[ -d "$plugin" ]] || continue
    plugin="${plugin%/.git}"
    name=$(basename "$plugin")
    before=$(git -C "$plugin" rev-parse --short HEAD)
    git -C "$plugin" pull --ff-only --quiet || { echo "⚠ $name: pull failed, skipping"; continue; }
    after=$(git -C "$plugin" rev-parse --short HEAD)
    if [[ "$before" == "$after" ]]; then
      echo "✓ $name already at latest ($after)"
    else
      echo "✓ $name updated: $before → $after"
    fi
  done
}

# fnm (re-running its installer replaces the binary in place), then the newest
# patch of the default major. The replaced patch is uninstalled: it was only ever
# the default, and projects asking for the major resolve to the new one. Majors are
# never moved here — that is `--pins`.
update_node() {
  if ! activate_fnm; then
    echo "✓ fnm not installed, skipping"
    return
  fi
  echo "→ Updating fnm"
  curl -fsSL https://fnm.vercel.app/install | bash -s -- --install-dir "$FNM_DIR" --skip-shell >/dev/null
  echo "✓ fnm $(fnm --version | awk '{print $2}')"

  local current major latest
  current="$(fnm_default_version)"
  if [[ -z "$current" ]]; then
    echo "✓ no fnm default set, skipping node"
    return
  fi
  major="${current#v}"; major="${major%%.*}"
  latest="$(fnm ls-remote 2>/dev/null | grep -oE "^v${major}\.[0-9]+\.[0-9]+" | tail -1 || true)"
  if [[ -z "$latest" || "$latest" == "$current" ]]; then
    echo "✓ node $current is the latest ${major}.x"
    return
  fi
  echo "→ Updating node $current → $latest"
  fnm install "$latest"
  fnm default "$latest"
  fnm uninstall "$current"
  echo "✓ node now $latest (fnm default)"
}

update_npm_globals() {
  activate_fnm || true
  if ! ensure_command npm; then
    echo "✓ npm not found, skipping"
    return
  fi
  # Machines set up before fnm installed globals with `sudo npm install -g`, so the global
  # prefix is root-owned and a bare `npm update -g` dies with EACCES the moment an
  # update is actually available. Only reach for sudo when the prefix really isn't
  # ours — a user-level prefix (npm config set prefix ~/...) must update unelevated,
  # or root would rewrite that tree's ownership out from under the user.
  #
  # Not `npm update -g`: it rebuilds the ideal tree of every global, re-resolving each
  # transitive dependency against the registry even when nothing changed — minutes for
  # a global like sanity with ~1,100 of them. `npm outdated -g` answers the same
  # question in seconds; only the outdated packages are then reinstalled, at `wanted`,
  # which for a global is what `npm update -g` would move it to (latest, across majors).
  # npm outdated exits 1 whenever something is outdated, so its JSON is the result.
  local prefix json rc=0 sudo_cmd=()
  prefix="$(npm prefix -g 2>/dev/null || true)"
  if [[ -n "$prefix" && ! -w "${prefix}/lib/node_modules" ]]; then
    sudo_cmd=(sudo)
  fi
  json="$(npm outdated -g --json 2>/dev/null)" || rc=$?
  if (( rc > 1 )) || [[ "$json" != \{* ]]; then
    echo "⚠ npm outdated -g failed (exit $rc)" >&2
    return 1
  fi
  # name@wanted per outdated global; a linked package (npm link) is a working copy, not
  # something to replace from the registry.
  local specs=()
  mapfile -t specs < <(node -e '
    const fs = require("fs");
    const o = JSON.parse(fs.readFileSync(0, "utf8") || "{}");
    for (const [name, v] of Object.entries(o)) {
      if (!v.current || !v.wanted || v.current === v.wanted) continue;
      try { if (v.location && fs.lstatSync(v.location).isSymbolicLink()) continue; } catch {}
      console.log(`${name}@${v.wanted}`);
    }' <<<"$json")
  if (( ${#specs[@]} == 0 )); then
    echo "✓ global npm packages up to date"
    return
  fi
  echo "→ Updating global npm packages${sudo_cmd:+ (root-owned prefix: $prefix)}: ${specs[*]}"
  "${sudo_cmd[@]}" npm install -g "${specs[@]}"
  echo "✓ global npm packages up to date"
}

update_pipx() {
  if ! ensure_command pipx; then
    echo "✓ pipx not installed, skipping"
    return
  fi
  echo "→ Upgrading pipx-managed tools (uv, etc.)"
  pipx upgrade-all
  echo "✓ pipx tools up to date"
}

# =========================
# RUN
# =========================

TOTAL_STEPS=1  # always: Done
[[ "$UPDATE_APT"          == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$UPDATE_STARSHIP"     == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$UPDATE_ZOXIDE"       == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$UPDATE_DELTA"        == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$UPDATE_LAZYGIT"      == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$UPDATE_STERN"        == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$UPDATE_GLOW"         == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$UPDATE_YQ"           == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$UPDATE_SOPS"         == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$UPDATE_YAZI"         == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$UPDATE_ATUIN"        == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$UPDATE_ASPIRE"       == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$UPDATE_OPENCODE"     == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$UPDATE_T3_CODE"      == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$UPDATE_K9S"          == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$UPDATE_KUBECTX"      == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$UPDATE_KUBELOGIN"    == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$UPDATE_AZD"          == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$UPDATE_DOTNET"       == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$UPDATE_DOTNET_TOOLS" == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$UPDATE_NODE"         == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$UPDATE_PINS"         == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$UPDATE_OMZ"          == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$UPDATE_NPM_GLOBALS"  == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))
[[ "$UPDATE_PIPX"         == "true" ]] && TOTAL_STEPS=$(( TOTAL_STEPS + 1 ))

[[ "$UPDATE_APT"         == "true" ]] && run_step "Updating apt packages"      --skip-apt          update_apt
[[ "$UPDATE_STARSHIP"    == "true" ]] && run_step "Updating starship"          --skip-starship     update_starship
[[ "$UPDATE_ZOXIDE"      == "true" ]] && run_step "Updating zoxide"            --skip-zoxide       update_zoxide
[[ "$UPDATE_DELTA"       == "true" ]] && run_step "Updating git-delta"         --skip-delta        update_delta
[[ "$UPDATE_LAZYGIT"     == "true" ]] && run_step "Updating lazygit"           --skip-lazygit      update_lazygit
[[ "$UPDATE_STERN"       == "true" ]] && run_step "Updating stern"             --skip-stern        update_stern
[[ "$UPDATE_GLOW"        == "true" ]] && run_step "Updating glow"              --skip-glow         update_glow
[[ "$UPDATE_YQ"          == "true" ]] && run_step "Updating yq"                --skip-yq           update_yq
[[ "$UPDATE_SOPS"        == "true" ]] && run_step "Updating sops"              --skip-sops         update_sops
[[ "$UPDATE_YAZI"        == "true" ]] && run_step "Updating yazi"              --skip-yazi         update_yazi
[[ "$UPDATE_ATUIN"        == "true" ]] && run_step "Updating atuin"             --skip-atuin        update_atuin
[[ "$UPDATE_ASPIRE"      == "true" ]] && run_step "Updating Aspire CLI"        --skip-aspire       update_aspire
[[ "$UPDATE_OPENCODE"    == "true" ]] && run_step "Updating OpenCode"          --skip-opencode     update_opencode
[[ "$UPDATE_T3_CODE"     == "true" ]] && run_step "Updating T3 Code"           --skip-t3-code      update_t3_code
[[ "$UPDATE_K9S"         == "true" ]] && run_step "Updating k9s"               --skip-k9s          update_k9s
[[ "$UPDATE_KUBECTX"     == "true" ]] && run_step "Updating kubectx/kubens"    --skip-kubectx      update_kubectx
[[ "$UPDATE_KUBELOGIN"   == "true" ]] && run_step "Updating kubelogin"        --skip-kubelogin    update_kubelogin
[[ "$UPDATE_AZD"         == "true" ]] && run_step "Updating azd"              --skip-azd          update_azd
[[ "$UPDATE_DOTNET"      == "true" ]] && run_step "Updating .NET SDKs"         --skip-dotnet       update_dotnet
[[ "$UPDATE_DOTNET_TOOLS" == "true" ]] && run_step "Updating .NET global tools" --skip-dotnet-tools update_dotnet_tools
[[ "$UPDATE_NODE"        == "true" ]] && run_step "Updating fnm and Node"      --skip-node         update_node
[[ "$UPDATE_PINS"        == "true" ]] && run_step "Reconciling version pins"  "(omit --pins)"     update_pins
[[ "$UPDATE_OMZ"         == "true" ]] && run_step "Updating oh-my-zsh"          --skip-omz          update_omz
[[ "$UPDATE_NPM_GLOBALS" == "true" ]] && run_step "Updating global npm packages" --skip-npm-globals update_npm_globals
[[ "$UPDATE_PIPX"        == "true" ]] && run_step "Upgrading pipx tools"          --skip-pipx         update_pipx

log "Done."

if (( ${#FAILED_STEPS[@]} > 0 )); then
  echo "⚠ ${#FAILED_STEPS[@]} step(s) failed:"
  printf '  - %s\n' "${FAILED_STEPS[@]}"
  exit 1
fi
