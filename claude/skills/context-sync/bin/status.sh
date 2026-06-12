#!/usr/bin/env bash
# context-sync — report whether the MCP server is running.
# Never prints the bearer token itself.
set -euo pipefail

SKILL_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
STATE_DIR="$SKILL_ROOT/state"
PID_FILE="$STATE_DIR/server.pid"
TOKEN_FILE="$STATE_DIR/auth-token"
LOG_FILE="$STATE_DIR/server.log"

if [[ -f "$TOKEN_FILE" ]]; then
  token_status="present (chmod $(stat -f '%Lp' "$TOKEN_FILE" 2>/dev/null || stat -c '%a' "$TOKEN_FILE" 2>/dev/null || echo "?"))"
else
  token_status="absent (will be created on first start)"
fi

if [[ -f "$PID_FILE" ]]; then
  pid="$(cat "$PID_FILE" 2>/dev/null || true)"
  if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
    echo "running"
    echo "  pid:    $pid"
    echo "  url:    http://127.0.0.1:8770/mcp"
    echo "  token:  $token_status"
    echo "  log:    $LOG_FILE"
    exit 0
  fi
fi

echo "stopped"
echo "  url:    http://127.0.0.1:8770/mcp (when started)"
echo "  token:  $token_status"
echo "  log:    $LOG_FILE"
