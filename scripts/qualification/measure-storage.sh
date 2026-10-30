#!/bin/bash
set -euo pipefail
umask 077

usage() {
  cat <<'EOF'
Usage: AISWITCH_DATA_DIR=<path> ./scripts/qualification/measure-storage.sh <session-dir> <label>
  Append timestamped storage sizes to <session-dir>/storage.csv.
  AISWITCH_DATA_DIR defaults to ~/Library/Application Support/AI Switch.
  Missing entries are recorded as absent; absence is data, not an error.
EOF
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi
if [[ $# -ne 2 ]]; then
  usage >&2
  exit 2
fi

SESSION_DIR=$1
LABEL=$2
DATA_DIR="${AISWITCH_DATA_DIR:-$HOME/Library/Application Support/AI Switch}"

if [[ ! -d "$SESSION_DIR" ]]; then
  printf 'Session directory does not exist: %s\n' "$SESSION_DIR" >&2
  exit 1
fi
if [[ ! "$LABEL" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; then
  printf 'Invalid label: use letters, numbers, dots, underscores, and hyphens only.\n' >&2
  exit 2
fi

file_size_or_absent() {
  local path=$1
  if [[ -f "$path" ]]; then
    /usr/bin/stat -f %z "$path"
  else
    printf 'absent\n'
  fi
}

directory_size_or_absent() {
  local path=$1
  if [[ -d "$path" ]]; then
    /usr/bin/du -sk "$path" | /usr/bin/awk '{print $1}'
  else
    printf 'absent\n'
  fi
}

CSV_PATH="$SESSION_DIR/storage.csv"
if [[ ! -s "$CSV_PATH" ]]; then
  printf 'label,timestamp,operations_json_bytes,exposure_baseline_json_bytes,confirmed_settings_json_bytes,models_kb,data_dir_kb\n' > "$CSV_PATH"
fi

ROW="$(printf '%s,%s,%s,%s,%s,%s,%s\n' \
  "$LABEL" \
  "$(/bin/date -u +%Y-%m-%dT%H:%M:%SZ)" \
  "$(file_size_or_absent "$DATA_DIR/operations.json")" \
  "$(file_size_or_absent "$DATA_DIR/exposure-baseline.json")" \
  "$(file_size_or_absent "$DATA_DIR/confirmed-settings.json")" \
  "$(directory_size_or_absent "$DATA_DIR/Models")" \
  "$(directory_size_or_absent "$DATA_DIR")")"
printf '%s\n' "$ROW" >> "$CSV_PATH"
printf '%s\n' "$ROW"
