#!/usr/bin/env bash
# serve-evidence.sh — serve verify-ac / verify-spec evidence galleries over Tailscale
# so they can be viewed from another device (phone/laptop) on the tailnet.
#
# The galleries are self-contained HTML (videos embedded as base64), so a plain static
# file server is all that's needed. We copy them into a STABLE dir first (the runner's
# results dir is wiped on every run) and serve that, then expose the port over
# `tailscale serve` (tailnet-only HTTPS + MagicDNS — NOT funnel/public).
#
# Configure via env (no hardcoded project paths):
#   TA_RESULTS    the runner's results dir holding *-evidence.html   (required)
#   SERVE_DIR     stable staging dir   (default ~/.local/share/evidence/evidence-served)
#   EVIDENCE_PORT localhost port for the static server   (default 8899)
set -uo pipefail

SERVE_DIR="${SERVE_DIR:-$HOME/.local/share/evidence/evidence-served}"
PID_FILE="$(dirname "$SERVE_DIR")/evidence-server.pid"
PORT="${EVIDENCE_PORT:-8899}"
TA_RESULTS="${TA_RESULTS:-}"
if [ -z "$TA_RESULTS" ]; then
  echo "TA_RESULTS env var is required (the runner's results dir with *-evidence.html)."; exit 1
fi

# Resolve the tailscale CLI (brew or the Mac app bundle).
TS="$(command -v tailscale || true)"
[ -z "$TS" ] && [ -x "/Applications/Tailscale.app/Contents/MacOS/Tailscale" ] && TS="/Applications/Tailscale.app/Contents/MacOS/Tailscale"

ts_host() { "$TS" status --json 2>/dev/null | python3 -c "import sys,json;print(json.load(sys.stdin)['Self']['DNSName'].rstrip('.'))" 2>/dev/null; }

stage() {
  mkdir -p "$SERVE_DIR"
  local staged=0
  if [ "$#" -gt 0 ]; then
    for id in "$@"; do
      local f="$TA_RESULTS/$id-evidence.html"
      if [ -f "$f" ]; then cp "$f" "$SERVE_DIR/"; echo "  staged $id-evidence.html"; staged=$((staged+1));
      else echo "  MISSING: $id-evidence.html not in $TA_RESULTS"; fi
    done
  else
    shopt -s nullglob
    for f in "$TA_RESULTS"/*-evidence.html; do cp "$f" "$SERVE_DIR/"; staged=$((staged+1)); done
    echo "  staged $staged gallery file(s) from the results dir"
  fi
  # build a simple index
  { echo "<!doctype html><meta charset=utf-8><title>Evidence galleries</title>";
    echo "<style>body{font:16px system-ui;margin:2rem}a{display:block;padding:.4rem 0}</style>";
    echo "<h1>Evidence galleries</h1>";
    for f in "$SERVE_DIR"/*-evidence.html; do [ -e "$f" ] || continue; b=$(basename "$f"); echo "<a href=\"$b\">$b</a>"; done; } > "$SERVE_DIR/index.html"
  return 0
}

start() {
  [ -z "$TS" ] && { echo "tailscale CLI not found (brew install tailscale, or use the Mac app)"; exit 1; }
  echo "Staging galleries into $SERVE_DIR:"; stage "$@"
  # start the static server if not already running
  if [ -f "$PID_FILE" ] && kill -0 "$(cat "$PID_FILE" 2>/dev/null)" 2>/dev/null; then
    echo "static server already running (pid $(cat "$PID_FILE"), port $PORT)"
  else
    nohup python3 -m http.server "$PORT" --bind 127.0.0.1 --directory "$SERVE_DIR" >/dev/null 2>&1 &
    echo $! > "$PID_FILE"; echo "static server started on 127.0.0.1:$PORT (pid $!)"
  fi
  # expose over tailscale (tailnet-only). modern form first, fallback to explicit mapping.
  if ! "$TS" serve --bg "$PORT" 2>/dev/null; then
    "$TS" serve --bg "https:443" "/" "http://127.0.0.1:$PORT" 2>/dev/null \
      || { echo "tailscale serve failed — ensure HTTPS certs are enabled for the tailnet and the operator is set (tailscale set --operator=$USER)"; }
  fi
  local host; host="$(ts_host)"
  echo ""
  if [ -n "$host" ]; then
    echo "Tailnet URLs (open on any device signed into your tailnet):"
    echo "  index:  https://$host/"
    for f in "$SERVE_DIR"/*-evidence.html; do [ -e "$f" ] || continue; echo "  https://$host/$(basename "$f")"; done
  else
    echo "Serving — run '$TS serve status' for the URL."
  fi
}

stop() {
  if [ -f "$PID_FILE" ] && kill "$(cat "$PID_FILE" 2>/dev/null)" 2>/dev/null; then echo "stopped static server"; else echo "no running static server"; fi
  rm -f "$PID_FILE"
  if [ -n "$TS" ]; then
    "$TS" serve --https=443 off 2>/dev/null || "$TS" serve reset 2>/dev/null || true
    echo "tailscale serve cleared"
  fi
}

status() {
  if [ -f "$PID_FILE" ] && kill -0 "$(cat "$PID_FILE" 2>/dev/null)" 2>/dev/null; then echo "static server: RUNNING (pid $(cat "$PID_FILE"), 127.0.0.1:$PORT)"; else echo "static server: stopped"; fi
  echo "--- tailscale serve status ---"; [ -n "$TS" ] && "$TS" serve status 2>&1 || echo "(tailscale not found)"
  echo "--- staged galleries ($SERVE_DIR) ---"; ls -1 "$SERVE_DIR"/*-evidence.html 2>/dev/null | xargs -n1 basename 2>/dev/null || echo "(none)"
}

cmd="${1:-start}"; shift 2>/dev/null || true
case "$cmd" in
  start) start "$@";;
  stop) stop;;
  status) status;;
  *) echo "usage: serve-evidence.sh {start [<id>...] | stop | status}"; exit 1;;
esac
