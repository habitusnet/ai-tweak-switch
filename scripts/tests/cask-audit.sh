#!/bin/bash
# Checks a generated cask with Homebrew's own tools: brew style and brew audit --strict.
#
# It puts the cask in a throwaway local tap (habitusnet-local/cask-audit), trusts it in a throwaway
# Homebrew config folder, runs both checks without --online or --new, so nothing is downloaded or
# installed, and removes the tap and the folder again.
#
# Before Homebrew runs, it checks the url line itself: it must use #{version} and contain no
# backslash or whitespace. Neither check downloads the file, so neither proves the URL works.
#
# Usage: scripts/tests/cask-audit.sh <cask-file>     (e.g. packaging/homebrew/ai-switch.rb)
# Exit:  0 when every check passes, 1 when one fails, 2 on a usage error.
set -euo pipefail

usage() { sed -n 2,12p "$0" | sed 's/^# \{0,1\}//'; }
case "${1:-}" in -h|--help) usage; exit 0 ;; esac
[ $# -eq 1 ] || { usage >&2; exit 2; }
CASK="$1"
[ -f "$CASK" ] || { echo "No cask at $CASK" >&2; exit 1; }
URL_LINE="$(grep -E '^[[:space:]]*url "' "$CASK" | head -1)"
if [[ "$URL_LINE" != *'#{version}'* || "$URL_LINE" == *'\'* || "$URL_LINE" =~ url\ \"[^\"]*[[:space:]] ]]; then
  echo "Refused: the url line must use #{version} and contain no backslash or whitespace: $URL_LINE" >&2; exit 1
fi

export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ANALYTICS=1 HOMEBREW_NO_ENV_HINTS=1
# Homebrew loads casks from other taps only once they're trusted. Keep that trust in a throwaway
# config folder, so the person's own ~/.homebrew/trust.json is never changed.
CONFIG="$(mktemp -d)"
export XDG_CONFIG_HOME="$CONFIG"
TAP="habitusnet-local/cask-audit"
if brew tap | grep -qx "$TAP"; then
  echo "The tap $TAP already exists; remove it with 'brew untap $TAP' first." >&2; exit 1
fi
# Set the cleanup before creating the tap, so an interruption can't leave it behind.
trap 'brew untap --force "$TAP" >/dev/null 2>&1 || true; rm -rf "$CONFIG"' EXIT
brew tap-new --no-git "$TAP" >/dev/null
TAP_DIR="$(brew --repository "$TAP")"
mkdir -p "$TAP_DIR/Casks"
cp "$CASK" "$TAP_DIR/Casks/ai-switch.rb"
brew trust --cask "$TAP/ai-switch" >/dev/null

status=0
echo "── brew style"
brew style --cask "$TAP/ai-switch" || status=1
echo "── brew audit --strict"
brew audit --cask --strict "$TAP/ai-switch" || status=1
exit $status
