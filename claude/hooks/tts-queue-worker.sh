#!/usr/bin/env bash
# Claude Code TTS Queue Worker: background daemon to serially drain and play queued audio.
#
# Spawned by tts-queue-drainer-oneshot.sh (SessionStart hook). Runs continuously,
# consuming marker files from the queue directory, playing audio, and cleaning up.
#
# Queue protocol:
#   - Marker file: ~/.local/share/claude-tts/tts-queue/pending-<id>.marker
#   - Contents: path to a synthesized MP3 file
#   - Single consumer (the SessionStart drainer guarantees exactly one worker via
#     worker.pid), so NO lock is needed: markers are created atomically by the
#     enqueue hooks (write temp + mv), so the worker only ever sees complete ones.
#   - Worker grabs the lexicographically-first marker, claims it (deletes it),
#     plays its mp3, deletes the mp3, repeats.
#   - Exits after ~5 min idle or on explicit shutdown.
#
# Requires: mpv. (afplay/ffplay don't route through some virtual/remote audio
#   devices; mpv does — swap the player here if you prefer afplay/mpg123.)

set -u

STATE_DIR="$HOME/.local/share/claude-tts/tts-state"
QUEUE_DIR="$HOME/.local/share/claude-tts/tts-queue"
ACTIVITY_FILE="$QUEUE_DIR/worker-activity"
SHUTDOWN_FILE="$QUEUE_DIR/worker-shutdown"
PLAYING_PID_FILE="$QUEUE_DIR/playing.pid"   # PID of the mpv currently playing — lets tts-stop.sh kill exactly this clip (not unrelated mpv)
MUTED_UNTIL_FILE="$QUEUE_DIR/muted-until"   # epoch seconds; while now < this, drop queued clips unplayed (barge-in / dictation window)

mkdir -p "$STATE_DIR" "$QUEUE_DIR"

# Never leave a stale PID file pointing at a dead/zombie mpv.
cleanup_playing() { rm -f "$PLAYING_PID_FILE"; }
trap cleanup_playing EXIT

# === Main Loop ===
idle_count=0
max_idle=3000  # ~5 minutes at 100ms per iteration (idle-exit; enqueue hooks also self-heal/respawn)

while true; do
  # Check for explicit shutdown signal
  if [[ -f "$SHUTDOWN_FILE" ]]; then
    rm -f "$SHUTDOWN_FILE"
    exit 0
  fi

  # Single worker (the SessionStart drainer guarantees one via worker.pid), so
  # no lock is needed. Markers are created atomically (mv) by the hooks, so we
  # only ever see complete ones. Pick the lexicographically-first pending marker.
  pending=$(ls -1 "$QUEUE_DIR"/pending-*.marker 2>/dev/null | sort | head -1)

  if [[ -z "$pending" ]]; then
    # No work; increment idle counter
    (( idle_count++ ))

    if (( idle_count >= max_idle )); then
      exit 0
    fi

    sleep 0.1
    continue
  fi

  # Work available; reset idle counter
  idle_count=0

  # Read the mp3 path, then claim the marker immediately (delete) so a partial
  # read or restart never replays it.
  mp3_path=$(cat "$pending" 2>/dev/null || echo "")
  rm -f "$pending"

  # Optional: live mic = you're dictating / on a call. Drop this clip unplayed
  # rather than talk over you. Deduced locally by the OPTIONAL ~/.claude/bin/mic-in-use
  # helper (skipped entirely if absent). Catches dictation that started AFTER the
  # clip was already enqueued.
  MIC_BUSY="$HOME/.claude/bin/mic-in-use"
  if [[ -x "$MIC_BUSY" ]] && "$MIC_BUSY" >/dev/null 2>&1; then
    rm -f "$pending" "$mp3_path"
    continue
  fi

  # Barge-in mute window: if a dictation tool (or anything) requested quiet, drop
  # this clip unplayed instead of talking over the user. tts-stop.sh writes the window.
  if [[ -f "$MUTED_UNTIL_FILE" ]]; then
    muted_until=$(cat "$MUTED_UNTIL_FILE" 2>/dev/null || echo 0)
    if [[ "$muted_until" =~ ^[0-9]+$ ]] && (( $(date +%s) < muted_until )); then
      rm -f "$pending" "$mp3_path"
      continue
    fi
  fi

  # Play the audio (if file exists). Run mpv in the background so we can record its
  # PID for surgical barge-in (tts-stop.sh kills exactly this PID), then wait on it.
  if [[ -n "$mp3_path" && -f "$mp3_path" ]]; then
    mpv --no-video --really-quiet --no-cache \
        --profile=low-latency --audio-channels=stereo "$mp3_path" \
        >/dev/null 2>&1 &
    mpv_pid=$!
    printf '%s' "$mpv_pid" > "$PLAYING_PID_FILE"
    wait "$mpv_pid" 2>/dev/null || true   # returns immediately if tts-stop.sh killed it
    rm -f "$PLAYING_PID_FILE"
    sleep 0.05  # Brief pause between clips
  fi

  # Cleanup: remove marker and mp3
  rm -f "$pending" "$mp3_path"

  # Update activity marker (for monitoring)
  touch "$ACTIVITY_FILE"
done
