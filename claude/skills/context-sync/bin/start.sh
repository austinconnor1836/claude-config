#!/usr/bin/env bash
# context-sync — start the MCP server as a backgrounded process.
#
# Writes the PID to state/server.pid and stdout/stderr to state/server.log.
# Idempotent: refuses to start if a live process already owns the PID file.
set -euo pipefail

SKILL_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
VENV_PY="$SKILL_ROOT/.venv/bin/python"
STATE_DIR="$SKILL_ROOT/state"
PID_FILE="$STATE_DIR/server.pid"
LOG_FILE="$STATE_DIR/server.log"
TOKEN_FILE="$STATE_DIR/auth-token"

mkdir -p "$STATE_DIR"

if [[ ! -x "$VENV_PY" ]]; then
  echo "error: venv missing at $VENV_PY" >&2
  echo "       run: python3 -m venv $SKILL_ROOT/.venv && $SKILL_ROOT/.venv/bin/pip install 'mcp[cli]'" >&2
  exit 1
fi

if [[ -f "$PID_FILE" ]]; then
  pid="$(cat "$PID_FILE" 2>/dev/null || true)"
  if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
    echo "already running (pid $pid)"
    echo "  url:  http://127.0.0.1:8770/mcp"
    echo "  log:  $LOG_FILE"
    exit 0
  fi
  rm -f "$PID_FILE"
fi

cd "$SKILL_ROOT"
PYTHONPATH="$SKILL_ROOT/src" nohup "$VENV_PY" -m context_sync.server \
  >>"$LOG_FILE" 2>&1 &
new_pid=$!
echo "$new_pid" > "$PID_FILE"
chmod 600 "$PID_FILE"

# Give it a moment to bind, then verify it's still alive.
sleep 0.6
if ! kill -0 "$new_pid" 2>/dev/null; then
  echo "error: server exited immediately. tail of log:" >&2
  tail -n 30 "$LOG_FILE" >&2 || true
  rm -f "$PID_FILE"
  exit 1
fi

echo "started (pid $new_pid)"
echo "  url:    http://127.0.0.1:8770/mcp"
echo "  log:    $LOG_FILE"
echo "  token:  $TOKEN_FILE (chmod 600; never share)"
