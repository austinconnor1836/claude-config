#!/usr/bin/env bash
# tts-stop.sh — barge-in: instantly stop Claude Code TTS playback.
#
# Intended to fire the moment a dictation tool (or any mic capture) is activated,
# so the voice readback doesn't talk over you. Three actions:
#   1. Kill the mpv currently playing this turn's clip (surgical — by tracked PID,
#      falling back to the worker's distinctively-flagged mpv; never a blanket
#      `pkill mpv` that would also kill a video you're watching).
#   2. Flush the pending queue (delete every queued marker + its mp3) so the next
#      clips don't immediately start once the current one is killed.
#   3. Open a short mute window (default 4s, override with arg or $TTS_MUTE_SECS)
#      so a clip synthesized mid-dictation is dropped unplayed by the worker.
#
# Idempotent and safe to call when nothing is playing. Exit 0 always.
#
# Usage: tts-stop.sh [mute_seconds]

set -u

QUEUE_DIR="$HOME/.local/share/claude-tts/tts-queue"
PLAYING_PID_FILE="$QUEUE_DIR/playing.pid"
MUTED_UNTIL_FILE="$QUEUE_DIR/muted-until"

MUTE_SECS="${1:-${TTS_MUTE_SECS:-4}}"
[[ "$MUTE_SECS" =~ ^[0-9]+$ ]] || MUTE_SECS=4

mkdir -p "$QUEUE_DIR"

# 1. Kill the currently-playing clip ----------------------------------------
killed=""
if [[ -f "$PLAYING_PID_FILE" ]]; then
  pid="$(cat "$PLAYING_PID_FILE" 2>/dev/null || echo "")"
  if [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null; then
    # Confirm it's actually our mpv before killing (guards against PID reuse).
    if ps -p "$pid" -o command= 2>/dev/null | grep -q "mpv"; then
      kill "$pid" 2>/dev/null && killed="$pid"
    fi
  fi
  rm -f "$PLAYING_PID_FILE"
fi

# Fallback: if no tracked PID worked, target ONLY the worker's mpv by its unique
# flag combo (--profile=low-latency --no-cache), so we never touch other mpv.
if [[ -z "$killed" ]]; then
  pkill -f "mpv .*--profile=low-latency .*--no-cache" 2>/dev/null || true
fi

# 2. Flush the pending queue -------------------------------------------------
for marker in "$QUEUE_DIR"/pending-*.marker; do
  [[ -e "$marker" ]] || continue
  mp3="$(cat "$marker" 2>/dev/null || echo "")"
  rm -f "$marker"
  [[ -n "$mp3" && -f "$mp3" ]] && rm -f "$mp3"
done

# 3. Open the mute window ----------------------------------------------------
if (( MUTE_SECS > 0 )); then
  printf '%s' "$(( $(date +%s) + MUTE_SECS ))" > "$MUTED_UNTIL_FILE"
fi

exit 0
