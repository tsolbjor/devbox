#!/usr/bin/env bash
# Check the three version pins in setup-ubuntu.sh against endoflife.date.
# Nothing in the scripts warns when a pin ages out (ADR 0005), so CI does,
# on every push and on the weekly schedule:
#
# - fail when a pinned release has reached end of life
# - warn when it reaches end of life within WARN_DAYS
# - note when it is out of active support (still patched), naming the newest
#   release, so a bump is considered before the pin goes stale
#
# Also fails when setup-windows.ps1's NodeMajorVersion no longer mirrors
# NODE_MAJOR_VERSION. Needs curl and jq.
#
#   bash .github/ci/check-pins.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SETUP="$ROOT/setup-ubuntu.sh"
WARN_DAYS="${WARN_DAYS:-90}"
API="https://endoflife.date/api/v1/products"

# The same parse update-ubuntu.sh and audit-ubuntu.sh use: the default in
# NAME="${NAME:-value}".
setup_pin() { grep -m1 "^${1}=" "$SETUP" | sed -e 's/^[^:]*:-//' -e 's/}.*//'; }

# GitHub annotations when running in Actions, plain lines otherwise.
annotate() {  # level message
  if [[ -n "${GITHUB_ACTIONS:-}" ]]; then echo "::$1::$2"; else echo "$1: $2"; fi
}

status=0
today=$(date -u +%F)
warn_by=$(date -u -d "+${WARN_DAYS} days" +%F)

check() {  # label product release
  local label="$1" product="$2" release="$3" json eol is_eol eoas is_eoas newest
  if ! json=$(curl -fsSL "$API/$product"); then
    annotate error "$label: could not reach endoflife.date for '$product'"
    status=1; return
  fi
  if ! jq -e --arg r "$release" '.result.releases[] | select(.name == $r)' <<<"$json" >/dev/null; then
    annotate error "$label: endoflife.date has no '$product' release '$release' — check the pin"
    status=1; return
  fi
  read -r is_eol eol is_eoas eoas < <(jq -r --arg r "$release" \
    '.result.releases[] | select(.name == $r) | "\(.isEol) \(.eolFrom // "-") \(.isEoas // false) \(.eoasFrom // "-")"' <<<"$json")
  # Newest release of the same kind: LTS for products that have it, else any.
  newest=$(jq -r '[.result.releases[] | select(.isEol == false)]
                  | (map(select(.isLts == true)) | if length > 0 then . else null end) as $lts
                  | ($lts // .) | first | .name' <<<"$json")

  if [[ "$is_eol" == "true" ]]; then
    annotate error "$label $release reached end of life on $eol — move the pin (newest: $newest)"
    status=1
  elif [[ "$eol" != "-" && ! "$eol" > "$warn_by" ]]; then
    annotate warning "$label $release reaches end of life on $eol, within ${WARN_DAYS} days (newest: $newest)"
  elif [[ "$is_eoas" == "true" && "$newest" != "$release" ]]; then
    annotate notice "$label $release is out of active support since $eoas, patched until $eol (newest: $newest)"
  else
    echo "✓ $label $release supported until $eol"
  fi
}

node=$(setup_pin NODE_MAJOR_VERSION)
kubectl=$(setup_pin KUBECTL_VERSION)
dotnet=$(setup_pin DOTNET_SDK_VERSION)

echo "Pins in setup-ubuntu.sh (checked $today):"
check "NODE_MAJOR_VERSION" nodejs "$node"
check "KUBECTL_VERSION" kubernetes "${kubectl#v}"
check "DOTNET_SDK_VERSION" dotnet "${dotnet%%.*}"

win_node=$(grep -m1 -oE 'NodeMajorVersion[[:space:]]*=[[:space:]]*[0-9]+' "$ROOT/setup-windows.ps1" | grep -oE '[0-9]+$' || true)
if [[ "$win_node" != "$node" ]]; then
  annotate error "setup-windows.ps1 NodeMajorVersion is '${win_node:-missing}', NODE_MAJOR_VERSION is '$node' — keep them in step"
  status=1
else
  echo "✓ setup-windows.ps1 NodeMajorVersion mirrors NODE_MAJOR_VERSION ($node)"
fi

exit $status
