#!/usr/bin/env bash
# serve.sh — lifecycle for fleet-dashboard. Mirrors serve-evidence.sh:
# starts a localhost Python server, exposes it via `tailscale serve` (tailnet
# only, never funnel), persists pid + a mount marker in state/.
#
# Usage: serve.sh {start [--port <N>] | stop | status | restart | help}
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
STATE_DIR="$SKILL_DIR/state"
PID_FILE="$STATE_DIR/server.pid"
PORT_FILE="$STATE_DIR/server.port"
MOUNT_FILE="$STATE_DIR/tailscale-mount-path"
LOG_FILE="$STATE_DIR/server.log"

DEFAULT_PORT=8765
PORT="${FLEET_PORT:-$DEFAULT_PORT}"

mkdir -p "$STATE_DIR"

# Resolve the tailscale CLI (brew or the Mac app bundle).
TS="$(command -v tailscale || true)"
if [ -z "$TS" ] && [ -x "/Applications/Tailscale.app/Contents/MacOS/Tailscale" ]; then
  TS="/Applications/Tailscale.app/Contents/MacOS/Tailscale"
fi

ts_host() {
  [ -z "$TS" ] && return 1
  "$TS" status --json 2>/dev/null \
    | python3 -c "import sys,json; d=json.load(sys.stdin); print(d['Self']['DNSName'].rstrip('.'))" 2>/dev/null
}

usage() {
  cat <<EOF
Usage: serve.sh {start [--port <N>] | stop | status | restart | help}

Starts a Python HTTP server on 127.0.0.1:<port> (default $DEFAULT_PORT) that
renders the local tmux Claude fleet, then exposes it over \`tailscale serve\`
(tailnet HTTPS — NOT funnel).

State files live under: $STATE_DIR
EOF
}

is_running() {
  [ -f "$PID_FILE" ] || return 1
  local pid; pid=$(cat "$PID_FILE" 2>/dev/null || true)
  [ -z "$pid" ] && return 1
  kill -0 "$pid" 2>/dev/null
}

start() {
  # Parse optional --port flag.
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --port)
        shift
        PORT="${1:-$DEFAULT_PORT}"
        shift
        ;;
      --port=*)
        PORT="${1#--port=}"
        shift
        ;;
      *)
        echo "unknown arg: $1" >&2
        usage >&2
        exit 1
        ;;
    esac
  done

  if is_running; then
    local pid; pid=$(cat "$PID_FILE")
    local running_port; running_port=$(cat "$PORT_FILE" 2>/dev/null || echo "$PORT")
    echo "fleet-dashboard already running (pid $pid, port $running_port)"
    print_urls "$running_port"
    return 0
  fi

  if [ -z "$TS" ]; then
    echo "warning: tailscale CLI not found — the server will still run on 127.0.0.1:$PORT but won't be exposed to the tailnet."
  fi

  local host; host="$(ts_host || true)"

  # Launch the Python server in the background. nohup so it survives terminal close.
  FLEET_PORT="$PORT" \
  FLEET_BIND="127.0.0.1" \
  FLEET_TS_HOSTNAME="${host:-}" \
  FLEET_TS_USER="${USER:-user}" \
  nohup python3 "$SCRIPT_DIR/server.py" >"$LOG_FILE" 2>&1 &

  local pid=$!
  echo "$pid" >"$PID_FILE"
  echo "$PORT" >"$PORT_FILE"

  # Give it a beat to bind.
  sleep 0.3
  if ! kill -0 "$pid" 2>/dev/null; then
    echo "server failed to start; see $LOG_FILE" >&2
    rm -f "$PID_FILE" "$PORT_FILE"
    tail -n 20 "$LOG_FILE" 2>/dev/null >&2 || true
    exit 1
  fi
  echo "fleet-dashboard started on 127.0.0.1:$PORT (pid $pid)"

  # Expose via tailscale serve. Try modern form, fallback to explicit mapping.
  if [ -n "$TS" ]; then
    if "$TS" serve --bg "$PORT" 2>/dev/null; then
      echo "$PORT" >"$MOUNT_FILE"
    elif "$TS" serve --bg "https:443" "/" "http://127.0.0.1:$PORT" 2>/dev/null; then
      echo "$PORT" >"$MOUNT_FILE"
    else
      echo "warning: tailscale serve failed — ensure HTTPS certs are enabled and tailscale set --operator=\$USER has been run."
    fi
  fi

  print_urls "$PORT"
}

print_urls() {
  local port="$1"
  local host; host="$(ts_host || true)"
  echo ""
  echo "Local:   http://127.0.0.1:$port/"
  if [ -n "$host" ]; then
    echo "Tailnet: https://$host/"
    echo ""
    echo "Pin this on your iPhone home screen (Safari → Share → Add to Home Screen):"
    echo "  https://$host/"
  fi
}

stop() {
  if is_running; then
    local pid; pid=$(cat "$PID_FILE")
    kill "$pid" 2>/dev/null || true
    # give it a moment, then SIGKILL if needed
    sleep 0.2
    kill -9 "$pid" 2>/dev/null || true
    echo "stopped fleet-dashboard (was pid $pid)"
  else
    echo "no running fleet-dashboard"
  fi
  rm -f "$PID_FILE" "$PORT_FILE"

  if [ -n "$TS" ] && [ -f "$MOUNT_FILE" ]; then
    "$TS" serve --https=443 off 2>/dev/null \
      || "$TS" serve reset 2>/dev/null \
      || true
    rm -f "$MOUNT_FILE"
    echo "tailscale serve mount cleared"
  fi
}

status() {
  if is_running; then
    local pid; pid=$(cat "$PID_FILE")
    local port; port=$(cat "$PORT_FILE" 2>/dev/null || echo "$DEFAULT_PORT")
    echo "fleet-dashboard: RUNNING (pid $pid, 127.0.0.1:$port)"
    print_urls "$port"
  else
    echo "fleet-dashboard: stopped"
  fi
  echo ""
  echo "--- tailscale serve status ---"
  if [ -n "$TS" ]; then
    "$TS" serve status 2>&1 || true
  else
    echo "(tailscale CLI not found)"
  fi
}

cmd="${1:-status}"
shift 2>/dev/null || true
case "$cmd" in
  start)   start "$@" ;;
  stop)    stop ;;
  restart) stop; start "$@" ;;
  status)  status ;;
  help|-h|--help|"?") usage ;;
  *) usage >&2; exit 1 ;;
esac
