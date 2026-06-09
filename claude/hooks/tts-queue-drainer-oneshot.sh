#!/usr/bin/env bash
# Claude Code SessionStart hook: ensure the TTS queue worker is running.
#
# This is a one-shot check: if the worker isn't already running, spawn it. The
# worker stays alive until explicitly shut down or after ~5 min idle.
#
# Wired to SessionStart so each session gets a dedicated worker; also called by
# the enqueue hooks (speak-new-blocks.sh / speak-tail.sh) to self-heal/respawn a
# worker that idle-exited between turns. Idempotent — a live worker means no-op.

set -u

QUEUE_DIR="$HOME/.local/share/claude-tts/tts-queue"
WORKER_PID_FILE="$QUEUE_DIR/worker.pid"
WORKER_SCRIPT="$HOME/.claude/hooks/tts-queue-worker.sh"

mkdir -p "$QUEUE_DIR"

# Check if worker is already running
if [[ -f "$WORKER_PID_FILE" ]]; then
  old_pid=$(cat "$WORKER_PID_FILE" 2>/dev/null || echo "")
  if [[ -n "$old_pid" ]] && kill -0 "$old_pid" 2>/dev/null; then
    # Worker is alive; nothing to do
    exit 0
  fi
  # Old PID is stale; remove it
  rm -f "$WORKER_PID_FILE"
fi

# Spawn the queue worker in background
"$WORKER_SCRIPT" >/dev/null 2>&1 &
worker_pid=$!
echo "$worker_pid" > "$WORKER_PID_FILE"

exit 0
