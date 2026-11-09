#!/bin/bash
set -euo pipefail
umask 077

usage() {
  cat <<'EOF'
Usage: AISWITCH_DATA_DIR=<path> ./scripts/qualification/start-session.sh
  Capture qualification state and a verified backup under .build/qualification/.
  AISWITCH_DATA_DIR defaults to ~/Library/Application Support/AI Switch.
EOF
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi
if [[ $# -gt 0 ]]; then
  printf 'Unknown option: %s\n' "$*" >&2
  usage >&2
  exit 2
fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$REPO_ROOT"
DATA_DIR="${AISWITCH_DATA_DIR:-$HOME/Library/Application Support/AI Switch}"
PACKAGED_PLIST="build/AI Switch.app/Contents/Info.plist"

if [[ ! -d "$DATA_DIR" ]]; then
  printf 'AI Switch data directory does not exist: %s\n' "$DATA_DIR" >&2
  exit 1
fi
if [[ -e "$DATA_DIR/SHA256SUMS" || -L "$DATA_DIR/SHA256SUMS" ]]; then
  printf 'AI Switch data directory contains reserved backup entry: %s\n' "$DATA_DIR/SHA256SUMS" >&2
  exit 1
fi
if ! NON_REGULAR_ENTRY="$(find "$DATA_DIR" ! -type d ! -type f -print -quit 2>/dev/null)"; then
  printf 'Could not validate AI Switch data directory for a regular-file-only backup.\n' >&2
  exit 1
fi
if [[ -n "$NON_REGULAR_ENTRY" ]]; then
  printf 'AI Switch data directory contains non-regular entry: %s\n' "$NON_REGULAR_ENTRY" >&2
  exit 1
fi

read_or_unknown() {
  local output
  if output="$("$@" 2>/dev/null)"; then
    printf '%s\n' "$output"
  else
    printf 'Unknown\n'
  fi
}

capture_or_unknown() {
  local label="$1"
  shift
  printf '%s:\n' "$label"
  if ! "$@" 2>/dev/null; then
    printf 'Unknown\n'
  fi
}

preference_or_unknown() {
  read_or_unknown /usr/bin/defaults read "$@"
}

packaged_or_unknown() {
  if [[ -f "$PACKAGED_PLIST" ]]; then
    read_or_unknown /usr/libexec/PlistBuddy -c "Print :$1" "$PACKAGED_PLIST"
  else
    printf 'Unknown\n'
  fi
}

capture_aiswitch_processes() {
  local pids
  if pids="$(/usr/bin/pgrep -x AISwitch 2>/dev/null)"; then
    pids="${pids//$'\n'/,}"
    if ! /bin/ps -p "$pids" -o pid=,ppid=,uid=,start=,command= 2>/dev/null; then
      printf 'Unknown\n'
    fi
  elif [[ $? -eq 1 ]]; then
    printf 'None observed\n'
  else
    printf 'Unknown\n'
  fi
}

QUALIFICATION_ROOT="$REPO_ROOT/.build/qualification"
mkdir -p "$QUALIFICATION_ROOT"
SESSION="$(mktemp -d "$QUALIFICATION_ROOT/$(date +%Y%m%d-%H%M%S).XXXXXX")"
chmod 700 "$SESSION"
BACKUP="$SESSION/backup"

{
  printf 'AI Switch qualification environment\n'
  printf 'Captured at (UTC): %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  printf 'Repository commit: %s\n' "$(read_or_unknown git rev-parse HEAD)"
  printf 'Data directory: %s\n' "$DATA_DIR"
  printf '\nmacOS\n'
  capture_or_unknown 'sw_vers' /usr/bin/sw_vers
  printf 'Architecture: %s\n' "$(read_or_unknown /usr/bin/uname -m)"
  printf 'Hardware model: %s\n' "$(read_or_unknown /usr/sbin/sysctl -n hw.model)"
  printf 'Physical memory (bytes): %s\n' "$(read_or_unknown /usr/sbin/sysctl -n hw.memsize)"
  printf '\nToolchain\n'
  capture_or_unknown 'Xcode' /usr/bin/xcodebuild -version
  capture_or_unknown 'Swift' /usr/bin/swift --version
  capture_or_unknown 'Metal' /usr/bin/xcrun metal --version
  printf '\nPackaged application\n'
  printf 'Bundle identifier: %s\n' "$(packaged_or_unknown CFBundleIdentifier)"
  printf 'Version: %s\n' "$(packaged_or_unknown CFBundleShortVersionString)"
  printf 'Build: %s\n' "$(packaged_or_unknown CFBundleVersion)"
  printf 'Minimum system version: %s\n' "$(packaged_or_unknown LSMinimumSystemVersion)"
  printf '\nAISwitch processes\n'
  capture_aiswitch_processes
  printf '\nDisk space (repository)\n'
  capture_or_unknown 'df -h' /bin/df -h "$REPO_ROOT"
  printf '\nDisk space (data directory)\n'
  capture_or_unknown 'df -h' /bin/df -h "$DATA_DIR"
} > "$SESSION/environment.txt"

{
  printf 'AI Switch qualification initial state\n'
  printf 'Captured at (UTC): %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  printf '\nSiri domain (com.apple.assistant.support)\n'
  preference_or_unknown com.apple.assistant.support
  printf '\nApplication permission state\n'
  printf 'Notifications: Unknown\n'
  printf 'Launch at Login: Unknown\n'
  printf '\nAccessibility and appearance defaults\n'
  printf 'VoiceOver (com.apple.universalaccess / voiceOverOnOffKey): %s\n' \
    "$(preference_or_unknown com.apple.universalaccess voiceOverOnOffKey)"
  printf 'Full Keyboard Access (com.apple.universalaccess / fullKeyboardAccessEnabled): %s\n' \
    "$(preference_or_unknown com.apple.universalaccess fullKeyboardAccessEnabled)"
  printf 'Dark mode (NSGlobalDomain / AppleInterfaceStyle): %s\n' \
    "$(preference_or_unknown NSGlobalDomain AppleInterfaceStyle)"
  printf 'Increase Contrast (com.apple.universalaccess / increaseContrast): %s\n' \
    "$(preference_or_unknown com.apple.universalaccess increaseContrast)"
  printf 'Reduce Motion (com.apple.universalaccess / reduceMotion): %s\n' \
    "$(preference_or_unknown com.apple.universalaccess reduceMotion)"
  printf 'Accent color (NSGlobalDomain / AppleAccentColor): %s\n' \
    "$(preference_or_unknown NSGlobalDomain AppleAccentColor)"
} > "$SESSION/initial-state.txt"

cat > "$SESSION/change-log.md" <<'EOF'
# Change log

| Time | Change | Before | After | Restoration | Restored at |
| --- | --- | --- | --- | --- | --- |
EOF

cat > "$SESSION/results.md" <<'EOF'
# Qualification results

| ID | Check | Method | Pass/Fail/Not established | Evidence | Notes |
| --- | --- | --- | --- | --- | --- |
EOF

ditto "$DATA_DIR" "$BACKUP"
chmod 700 "$BACKUP"
(
  cd "$BACKUP"
  find . -type f ! -path './SHA256SUMS' -exec shasum -a 256 {} + > SHA256SUMS
)
if ! (cd "$BACKUP" && shasum -a 256 -c SHA256SUMS) > "$SESSION/backup-verification.txt" 2>&1; then
  printf 'Backup hash verification failed; session retained at %s\n' "$SESSION" >&2
  exit 1
fi

printf '%s\n' "$SESSION"
