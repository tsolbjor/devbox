#!/usr/bin/env bash
set -euo pipefail

# Frees disk space by clearing caches that tools rebuild on their own: package
# caches, mise's cache, IDE indexes, apt's .deb archive and, with
# --docker, unused Docker images and build cache. Nothing here is a project
# file, an app's settings or history. Each item shows its size and asks first.
#
# On WSL the space is freed inside the distro's ext4.vhdx, which does not shrink
# by itself: run `cleanup-windows.ps1 -Compact` afterwards to hand it back to C:.

# =========================
# PARAMETERS (edit these)
# =========================

CLEAN_NPM="${CLEAN_NPM:-true}"                 # npm's download cache and npx's package cache
NPM_CACHE_DIR="${NPM_CACHE_DIR:-$HOME/.npm}"   # npm config get cache
CLEAN_NUGET="${CLEAN_NUGET:-true}"             # dotnet nuget locals all --clear
DOTNET_INSTALL_DIR="${DOTNET_INSTALL_DIR:-$HOME/.dotnet}"   # keep in step with setup-ubuntu.sh
CLEAN_UV="${CLEAN_UV:-true}"                   # uv cache clean
CLEAN_MISE="${CLEAN_MISE:-true}"               # mise cache clear (downloaded tool archives, version lists)
CLEAN_APT="${CLEAN_APT:-true}"                 # apt-get clean (downloaded .deb files)
CLEAN_JETBRAINS="${CLEAN_JETBRAINS:-true}"     # caches/ and index/ of each IDE under ~/.cache/JetBrains
CLEAN_DOCKER="${CLEAN_DOCKER:-false}"          # --docker: stopped containers, unused images, build cache

# Folders under ~/.cache that are safe to delete outright, each with what it
# costs. Add a name here only when the tool fills it again by itself, or when
# the note says how to get it back. Not JetBrains: on Linux ~/.cache/JetBrains
# is each IDE's system directory, which also holds Local History and per-project
# workspace state. CLEAN_JETBRAINS clears only its caches/ and index/.
declare -A CACHE_DIRS=(
  [puppeteer]="Chrome builds puppeteer downloaded; the next npm install of puppeteer fetches one again"
  [pip]="pip's download cache"
  [go-build]="Go build cache"
  [yarn]="Yarn's package cache"
)
# Not uv or mise: CLEAN_UV / CLEAN_MISE clear them through their own commands.
# Not ms-playwright: its browsers are not fetched again by themselves.

MIN_KIB="${MIN_KIB:-102400}"                   # skip items smaller than this (100 MB)
ASSUME_YES="${ASSUME_YES:-false}"              # --yes: take every prompt as yes
DRY_RUN="${DRY_RUN:-false}"                    # --dry-run: list sizes, delete nothing

# =========================
# IMPLEMENTATION
# =========================

usage() {
  cat <<'EOF'
Usage: cleanup-ubuntu.sh [options]

Lists caches that are safe to delete, with their sizes, and asks before each.

  --docker     Also offer to prune Docker: stopped containers, images no
               container uses, and the whole build cache (never volumes)
  --yes        Answer yes to every prompt
  --dry-run    Only list what could be freed
  -h, --help   Show this help

Without a terminal and without --yes nothing is deleted.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --docker)   CLEAN_DOCKER=true ;;
    --yes)      ASSUME_YES=true ;;
    --dry-run)  DRY_RUN=true ;;
    -h|--help)  usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage; exit 1 ;;
  esac
  shift
done

FAILED=0

# Total size in KiB of the given paths; missing ones count as 0.
kib_of() {
  local existing=() p
  for p in "$@"; do [[ -e "$p" ]] && existing+=("$p"); done
  (( ${#existing[@]} )) || { echo 0; return; }
  du -skc -- "${existing[@]}" 2>/dev/null | tail -1 | cut -f1
}

human() {
  awk -v k="$1" 'BEGIN { if (k >= 1048576) printf "%.1f GB", k/1048576; else printf "%d MB", k/1024 }'
}

# Defaults to NO, and never blocks without a terminal: a scripted run without
# --yes lists and skips rather than hangs.
confirm() {
  local reply
  [[ "$DRY_RUN" == "true" ]] && return 1
  [[ "$ASSUME_YES" == "true" ]] && return 0
  if [[ ! -t 0 ]]; then
    echo "  ⚠ no terminal to prompt on and --yes not given — skipping"
    return 1
  fi
  read -r -p "  Delete? [y/N] " reply || return 1
  [[ "$reply" == "y" || "$reply" == "Y" ]]
}

# offer <label> <KiB> <what it costs> <function>
# The function runs in a subshell started outside any condition, so set -e
# holds inside it (see run_step in update-ubuntu.sh).
offer() {
  local label="$1" kib="$2" note="$3" fn="$4" rc
  if (( kib < MIN_KIB )); then
    echo "✓ $label: $(human "$kib"), nothing worth clearing"
    return 0
  fi
  echo "→ $label: $(human "$kib")"
  echo "  $note"
  if ! confirm; then
    return 0
  fi
  set +e
  ( set -e; "$fn" )
  rc=$?
  set -e
  if (( rc != 0 )); then
    echo "  ⚠ $label failed"
    FAILED=1
  else
    echo "  ✓ cleared"
  fi
}

clean_npm() { rm -rf -- "$NPM_CACHE_DIR/_cacache" "$NPM_CACHE_DIR/_npx"; }

nuget_dirs() {
  echo "${NUGET_PACKAGES:-$HOME/.nuget/packages}"
  echo "$HOME/.local/share/NuGet/http-cache"
  echo "$HOME/.local/share/NuGet/v3-cache"
  echo "$HOME/.local/share/NuGet/plugin-cache"
  echo "/tmp/NuGetScratch$USER"
}

clean_nuget() {
  local dotnet=""
  if [[ -x "$DOTNET_INSTALL_DIR/dotnet" ]]; then
    dotnet="$DOTNET_INSTALL_DIR/dotnet"
  elif command -v dotnet >/dev/null 2>&1; then
    dotnet=dotnet
  fi
  if [[ -n "$dotnet" ]]; then
    "$dotnet" build-server shutdown >/dev/null 2>&1 || true   # running servers hold package files open
    "$dotnet" nuget locals all --clear >/dev/null
  else
    local d
    while IFS= read -r d; do rm -rf -- "$d"; done < <(nuget_dirs)
  fi
}

clean_uv() { uv cache clean >/dev/null; }

clean_mise() { mise cache clear; }

clean_apt() { sudo apt-get clean; }

jetbrains_dirs() {
  local d
  for d in "$HOME"/.cache/JetBrains/*/caches "$HOME"/.cache/JetBrains/*/index; do
    [[ -d "$d" ]] && echo "$d"
  done
  return 0
}

clean_jetbrains() {
  local d
  while IFS= read -r d; do rm -rf -- "$d"; done < <(jetbrains_dirs)
}

CACHE_DIR_TO_CLEAN=""
clean_cache_dir() { rm -rf -- "${HOME:?}/.cache/$CACHE_DIR_TO_CLEAN"; }

clean_docker() {
  docker container prune -f >/dev/null
  docker image prune -a -f >/dev/null
  docker builder prune -a -f >/dev/null
}

# =========================
# RUN
# =========================

before_kib=$(df -Pk / | awk 'NR==2 { print $3 }')
[[ "$DRY_RUN" == "true" ]] && echo "Dry run: nothing is deleted."

if [[ "$CLEAN_NPM" == "true" ]]; then
  offer "npm cache ($NPM_CACHE_DIR)" "$(kib_of "$NPM_CACHE_DIR/_cacache" "$NPM_CACHE_DIR/_npx")" \
    "Downloaded packages; the next install fetches what it needs again." clean_npm
fi

if [[ "$CLEAN_NUGET" == "true" ]]; then
  mapfile -t nuget_paths < <(nuget_dirs)
  offer "NuGet caches" "$(kib_of "${nuget_paths[@]}")" \
    "Restored packages; the next dotnet restore downloads them again." clean_nuget
fi

if [[ "$CLEAN_JETBRAINS" == "true" ]]; then
  mapfile -t jetbrains_paths < <(jetbrains_dirs)
  offer "JetBrains IDE caches and indexes" "$(kib_of "${jetbrains_paths[@]}")" \
    "Close the IDEs first; the next start re-indexes. Local History and settings are kept." clean_jetbrains
fi

for name in $(printf '%s\n' "${!CACHE_DIRS[@]}" | sort); do
  CACHE_DIR_TO_CLEAN="$name"
  offer "$HOME/.cache/$name" "$(kib_of "$HOME/.cache/$name")" "${CACHE_DIRS[$name]}." clean_cache_dir
done

if [[ "$CLEAN_UV" == "true" ]] && command -v uv >/dev/null 2>&1; then
  offer "uv cache" "$(kib_of "$(uv cache dir 2>/dev/null)")" \
    "Downloaded Python packages; uv fetches them again when needed." clean_uv
fi

if [[ "$CLEAN_MISE" == "true" ]] && command -v mise >/dev/null 2>&1; then
  offer "mise cache" "$(kib_of "$(mise cache path 2>/dev/null)")" \
    "Downloaded tool archives and version lists; installed tools are kept, mise downloads again only for a new version." clean_mise
fi

if [[ "$CLEAN_APT" == "true" ]]; then
  offer "apt package archive" "$(kib_of /var/cache/apt/archives)" \
    "Downloaded .deb files of packages that are already installed." clean_apt
fi

if [[ "$CLEAN_DOCKER" == "true" ]]; then
  if ! docker info >/dev/null 2>&1; then
    echo "⚠ Docker: no daemon answers (is Rancher Desktop running?) — skipping"
  else
    echo "→ Docker"
    docker system df | sed 's/^/  /'
    echo "  Removes stopped containers (and anything written inside them), images no"
    echo "  container uses, and the whole build cache. Volumes are kept."
    if confirm; then
      set +e
      ( set -e; clean_docker )
      rc=$?
      set -e
      if (( rc != 0 )); then echo "  ⚠ Docker prune failed"; FAILED=1; else echo "  ✓ pruned"; fi
    fi
  fi
else
  echo "✓ Docker: not checked (add --docker to prune unused images and build cache)"
fi

after_kib=$(df -Pk / | awk 'NR==2 { print $3 }')
freed=$(( before_kib - after_kib ))
(( freed < 0 )) && freed=0
echo
echo "Freed $(human "$freed") on /."

if [[ -n "${WSL_DISTRO_NAME:-}" || -e /run/WSL ]]; then
  echo "On WSL this space is free inside the distro's disk image only. Docker's lives"
  echo "in Rancher Desktop's. To hand it back to Windows, run from an Administrator"
  echo "PowerShell (it shuts WSL down):"
  echo "  .\\cleanup-windows.ps1 -Compact"
fi

exit "$FAILED"
