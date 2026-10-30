#!/bin/bash
set -euo pipefail
umask 077

usage() {
  cat <<'EOF'
Usage: sample-runtime.sh <session-dir> <label> <seconds>
  Sample AISwitch CPU, RSS, and direct-child top invocations.
  Set AISWITCH_PID to sample a deterministic stand-in process.
EOF
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi
if [[ $# -ne 3 ]]; then
  usage >&2
  exit 2
fi

SESSION_DIR=$1
LABEL=$2
REQUESTED_SECONDS=$3
PS_COMMAND=${AISWITCH_PS:-/bin/ps}
STARTED_AT=$(/bin/date +%s)

if [[ ! -d "$SESSION_DIR" ]]; then
  printf 'Session directory does not exist: %s\n' "$SESSION_DIR" >&2
  exit 1
fi
if [[ ! "$LABEL" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; then
  printf 'Invalid label: use letters, numbers, dots, underscores, and hyphens only.\n' >&2
  exit 2
fi
if [[ ! "$REQUESTED_SECONDS" =~ ^[1-9][0-9]*$ ]]; then
  printf 'Invalid duration: seconds must be a positive integer.\n' >&2
  exit 2
fi

if [[ -n "${AISWITCH_PID:-}" ]]; then
  TARGET_PID=$AISWITCH_PID
else
  if DISCOVERED_PID="$(/usr/bin/pgrep -x AISwitch 2>/dev/null)"; then
    if [[ "$DISCOVERED_PID" == *$'\n'* ]]; then
      printf 'Multiple AISwitch processes found; set AISWITCH_PID to select one.\n' >&2
      exit 1
    fi
    TARGET_PID=$DISCOVERED_PID
  else
    PGREP_STATUS=$?
    if [[ $PGREP_STATUS -eq 1 ]]; then
      printf 'No AISwitch process found; set AISWITCH_PID to sample a stand-in.\n' >&2
    else
      printf 'Could not locate AISwitch with pgrep.\n' >&2
    fi
    exit 1
  fi
fi

if [[ ! "$TARGET_PID" =~ ^[1-9][0-9]*$ ]]; then
  printf 'Invalid PID: %s; expected a positive numeric process ID.\n' "$TARGET_PID" >&2
  exit 2
fi
if ! /bin/kill -0 "$TARGET_PID" 2>/dev/null; then
  printf 'Invalid PID: %s; process does not exist or is not observable.\n' "$TARGET_PID" >&2
  exit 1
fi
if ! TARGET_START="$("$PS_COMMAND" -p "$TARGET_PID" -o lstart= 2>/dev/null)"; then
  printf 'Invalid PID: %s; could not capture the process start time.\n' "$TARGET_PID" >&2
  exit 1
fi
read -r TARGET_START <<< "$TARGET_START"
if [[ -z "$TARGET_START" ]]; then
  printf 'Invalid PID: %s; could not capture the process start time.\n' "$TARGET_PID" >&2
  exit 1
fi

CSV_PATH="$SESSION_DIR/runtime-$LABEL.csv"
SUMMARY_PATH="$SESSION_DIR/runtime-$LABEL-summary.txt"
TOP_OBSERVATIONS="$SESSION_DIR/.runtime-$LABEL-$$.top"
IDENTITY_FLAG="$SESSION_DIR/.runtime-$LABEL-$$.identity-changed"
printf 'timestamp,cpu_percent,rss_kb,top_children_seen\n' > "$CSV_PATH"
: > "$TOP_OBSERVATIONS"

OUTCOME=error
TOP_POLLER_PID=

count_top_runs() {
  if [[ -s "$TOP_OBSERVATIONS" ]]; then
    /usr/bin/sort -u "$TOP_OBSERVATIONS" | /usr/bin/wc -l | /usr/bin/tr -d ' '
  else
    printf '0\n'
  fi
}

write_summary() {
  local duration=$1
  local metrics sample_count mean_cpu max_cpu max_rss top_runs
  metrics="$(/usr/bin/awk -F, '
    NR > 1 {
      count += 1
      cpu += $2
      if (count == 1 || $2 > max_cpu) max_cpu = $2
      if (count == 1 || $3 > max_rss) max_rss = $3
    }
    END {
      if (count == 0) {
        print "0 NA NA NA"
      } else {
        printf "%d %.3f %.3f %d\n", count, cpu / count, max_cpu, max_rss
      }
    }
  ' "$CSV_PATH")"
  read -r sample_count mean_cpu max_cpu max_rss <<< "$metrics"
  top_runs=$(count_top_runs)

  {
    printf 'label=%s\n' "$LABEL"
    printf 'pid=%s\n' "$TARGET_PID"
    printf 'outcome=%s\n' "$OUTCOME"
    printf 'samples=%s\n' "$sample_count"
    printf 'mean_cpu_percent=%s\n' "$mean_cpu"
    printf 'max_cpu_percent=%s\n' "$max_cpu"
    printf 'max_rss_kb=%s\n' "$max_rss"
    printf 'distinct_top_runs=%s\n' "$top_runs"
    printf 'distinct_top_runs_note=observed lower bound; zero cannot prove no invocation\n'
    printf 'duration_seconds=%s\n' "$duration"
  } > "$SUMMARY_PATH"
}

finish() {
  local status=$?
  local duration
  trap - EXIT INT TERM
  set +e

  if [[ -n "$TOP_POLLER_PID" ]]; then
    /bin/kill "$TOP_POLLER_PID" 2>/dev/null
    wait "$TOP_POLLER_PID" 2>/dev/null
  fi
  duration=$(( $(/bin/date +%s) - STARTED_AT ))
  write_summary "$duration"
  rm -f "$TOP_OBSERVATIONS" "$IDENTITY_FLAG"
  cat "$SUMMARY_PATH"
  exit "$status"
}

target_identity_status() {
  local observed_start
  if ! observed_start="$("$PS_COMMAND" -p "$TARGET_PID" -o lstart= 2>/dev/null)"; then
    return 2
  fi
  read -r observed_start <<< "$observed_start"
  if [[ -z "$observed_start" ]]; then
    return 2
  fi
  if [[ "$observed_start" != "$TARGET_START" ]]; then
    return 1
  fi
  return 0
}

identity_changed() {
  OUTCOME=identity-changed
  printf 'Process %s start time changed; refusing to attribute samples across PID reuse.\n' "$TARGET_PID" >&2
  exit 1
}

early_process_exit() {
  OUTCOME=early-process-exit
  printf 'Process %s exited before sampling completed; writing a partial summary.\n' "$TARGET_PID" >&2
  exit 1
}

require_target_identity() {
  local identity_status
  if [[ -e "$IDENTITY_FLAG" ]]; then
    identity_changed
  fi
  if target_identity_status; then
    return 0
  else
    identity_status=$?
  fi
  if [[ $identity_status -eq 1 ]]; then
    identity_changed
  fi
  early_process_exit
}

poll_top_children() {
  local child_pids pids_csv identity_status
  while /bin/kill -0 "$TARGET_PID" 2>/dev/null; do
    if [[ -e "$IDENTITY_FLAG" ]]; then
      return 0
    fi
    if target_identity_status; then
      :
    else
      identity_status=$?
      if [[ $identity_status -eq 1 ]]; then
        : > "$IDENTITY_FLAG"
      fi
      return 0
    fi
    if child_pids="$(/usr/bin/pgrep -P "$TARGET_PID" -x top 2>/dev/null)"; then
      if [[ -n "$child_pids" ]]; then
        pids_csv=${child_pids//$'\n'/,}
        "$PS_COMMAND" -p "$pids_csv" -o pid=,lstart= 2>/dev/null >> "$TOP_OBSERVATIONS" || true
      fi
    fi
    /bin/sleep 0.1
  done
}

trap finish EXIT
trap 'OUTCOME=interrupted; exit 130' INT
trap 'OUTCOME=terminated; exit 143' TERM

poll_top_children &
TOP_POLLER_PID=$!

SAMPLED_SECONDS=0
while (( SAMPLED_SECONDS < REQUESTED_SECONDS )); do
  if [[ -e "$IDENTITY_FLAG" ]]; then
    identity_changed
  fi
  if ! SAMPLE="$("$PS_COMMAND" -p "$TARGET_PID" -o %cpu= -o rss= -o lstart= 2>/dev/null)"; then
    early_process_exit
  fi
  if [[ -z "${SAMPLE//[[:space:]]/}" ]]; then
    early_process_exit
  fi
  read -r CPU RSS SAMPLE_START <<< "$SAMPLE"
  if [[ -z "${CPU:-}" || -z "${RSS:-}" || -z "${SAMPLE_START:-}" ]]; then
    early_process_exit
  fi
  if [[ "$SAMPLE_START" != "$TARGET_START" ]]; then
    identity_changed
  fi
  if [[ -e "$IDENTITY_FLAG" ]]; then
    identity_changed
  fi

  printf '%s,%s,%s,%s\n' \
    "$(/bin/date -u +%Y-%m-%dT%H:%M:%SZ)" "$CPU" "$RSS" "$(count_top_runs)" >> "$CSV_PATH"
  /bin/sleep 1
  require_target_identity
  SAMPLED_SECONDS=$((SAMPLED_SECONDS + 1))
done

require_target_identity
OUTCOME=normal
exit 0
