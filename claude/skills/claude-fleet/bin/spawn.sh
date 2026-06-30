#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<EOF
Usage: spawn.sh <n> <directory> [windows|tabs|tmux]

  n           Number of Claude shells to spawn (positive integer)
  directory   Path each shell should start in (absolute or relative)
  layout      windows (default) | tabs | tmux

  tmux mode creates N detached tmux sessions named claude-1..N, then opens
  N Terminal windows that attach to them. Sessions survive the Terminal
  windows being closed and are remote-attachable over SSH/Tailscale via
    ssh <host> -t 'tmux attach -t claude-N'
EOF
}

if [[ $# -lt 2 ]]; then
  usage >&2
  exit 1
fi

N=$1
DIR=$2
LAYOUT=${3:-windows}

if ! [[ "$N" =~ ^[1-9][0-9]*$ ]]; then
  echo "error: <n> must be a positive integer (got: $N)" >&2
  exit 1
fi

if [[ ! -d "$DIR" ]]; then
  echo "error: directory does not exist: $DIR" >&2
  exit 1
fi
DIR=$(cd "$DIR" && pwd)

case "$LAYOUT" in
  windows|tabs|tmux) ;;
  *)
    echo "error: layout must be 'windows', 'tabs', or 'tmux' (got: $LAYOUT)" >&2
    exit 1
    ;;
esac

if [[ "$LAYOUT" == "tmux" ]] && ! command -v tmux >/dev/null; then
  echo "error: tmux layout requested but tmux is not installed" >&2
  echo "       install with: brew install tmux" >&2
  exit 1
fi

# --- Rate limit (tmux layout only) ---
# Read max concurrent from ~/.claude/fleet-limits.json. Count existing tmux
# sessions whose name starts with "claude-". Refuse if current+requested would
# exceed the cap. Skipped if layout != tmux (we can only count tmux sessions
# reliably; windows/tabs are unmanaged).
LIMITS_FILE="${HOME}/.claude/fleet-limits.json"
if [[ "$LAYOUT" == "tmux" && -f "$LIMITS_FILE" ]] && command -v jq >/dev/null 2>&1; then
  MAX=$(jq -r '.maxConcurrent // empty' "$LIMITS_FILE" 2>/dev/null || echo "")
  if [[ -n "$MAX" && "$MAX" =~ ^[0-9]+$ ]]; then
    CURRENT=$(tmux ls 2>/dev/null | awk -F: '/^claude-/{c++} END{print c+0}')
    AVAILABLE=$(( MAX - CURRENT ))
    if (( AVAILABLE <= 0 )); then
      echo "error: fleet at capacity (${CURRENT}/${MAX} claude-* tmux sessions running)" >&2
      echo "       kill some with: tmux kill-session -t <name>" >&2
      echo "       or raise the cap in: $LIMITS_FILE" >&2
      exit 1
    fi
    if (( N > AVAILABLE )); then
      echo "error: requested $N exceeds available capacity ($AVAILABLE of $MAX; $CURRENT already running)" >&2
      echo "       lower <n> to $AVAILABLE, or kill running sessions, or raise the cap in:" >&2
      echo "       $LIMITS_FILE" >&2
      exit 1
    fi
    echo "fleet capacity: $CURRENT/$MAX in use, spawning $N (will leave $((AVAILABLE - N)) slot(s) free)"
  fi
fi

CMD="cd $(printf %q "$DIR") && claude"

if [[ "$LAYOUT" == "tmux" ]]; then
  HOSTNAME_SHORT=$(scutil --get LocalHostName 2>/dev/null || hostname -s)
  WHO=$(whoami)
  SESSIONS=()
  for ((i=1; i<=N; i++)); do
    # Pick a non-colliding session name: claude-i, then claude-i-2, claude-i-3, ...
    SESSION="claude-$i"
    SUFFIX=2
    while tmux has-session -t "$SESSION" 2>/dev/null; do
      SESSION="claude-$i-$SUFFIX"
      SUFFIX=$((SUFFIX + 1))
    done
    SESSIONS+=("$SESSION")
    # Detached session, claude already running inside it, cwd set to DIR.
    tmux new-session -d -s "$SESSION" -c "$DIR" "claude"
    # Open a Terminal window that attaches to it for local visibility.
    osascript <<EOF
tell application "Terminal"
    do script "tmux attach -t $SESSION"
    activate
end tell
EOF
  done
  echo "Spawned $N tmux-backed Claude session(s) in $DIR"
  echo
  echo "Local: each is in a Terminal window attached to its session."
  echo "Sessions survive closing the windows. To kill a session:"
  echo "  tmux kill-session -t <name>"
  echo
  echo "Remote attach (run from any device on your tailnet):"
  for SESSION in "${SESSIONS[@]}"; do
    echo "  ssh ${WHO}@${HOSTNAME_SHORT} -t 'tmux attach -t ${SESSION}'"
  done
  exit 0
fi

if [[ "$LAYOUT" == "windows" ]]; then
  for ((i=1; i<=N; i++)); do
    osascript <<EOF
tell application "Terminal"
    do script "$CMD"
    activate
end tell
EOF
  done
else
  # First shell: open a new window
  osascript <<EOF
tell application "Terminal"
    activate
    do script "$CMD"
end tell
EOF
  # Remaining shells: open new tabs in the front window via Cmd+T, then run command
  for ((i=2; i<=N; i++)); do
    osascript <<EOF
tell application "Terminal" to activate
tell application "System Events"
    tell process "Terminal" to keystroke "t" using command down
end tell
delay 0.25
tell application "Terminal"
    do script "$CMD" in front window
end tell
EOF
  done
fi

echo "Spawned $N Claude shell(s) in $DIR (layout: $LAYOUT)"
