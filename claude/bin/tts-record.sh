#!/usr/bin/env bash
# tts-record.sh — append a spoken clip to the rolling TTS history, for
# `/tts replay [N]` and `/tts list`. Called from the synth hooks at the same
# point they refresh tts-last.mp3. Ordering is by file mtime (sub-second on
# APFS), so naming only needs to be unique, not monotonic.
#
# Usage: tts-record.sh <mp3_path> [spoken_text]
set -u

mp3="${1:-}"
text="${2:-}"
[[ -n "$mp3" && -f "$mp3" ]] || exit 0

HIST="$HOME/.local/share/claude-tts/tts-history"
KEEP="${TTS_HISTORY_KEEP:-25}"
mkdir -p "$HIST"

base="$HIST/clip-$(date +%s)-$$-${RANDOM}"
cp "$mp3" "$base.mp3" 2>/dev/null || exit 0
[[ -n "$text" ]] && printf '%s' "$text" > "$base.txt" 2>/dev/null || true

# Prune to the newest $KEEP clips (+ their .txt sidecars), by mtime.
# shellcheck disable=SC2012
ls -t "$HIST"/clip-*.mp3 2>/dev/null | tail -n +"$((KEEP + 1))" | while IFS= read -r old; do
  rm -f "$old" "${old%.mp3}.txt"
done

exit 0
