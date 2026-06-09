#!/usr/bin/env bash
# Claude Code Stop hook: speak remaining unspoken assistant text.
#
# Fires at turn end. Checks if there's any assistant text we haven't yet spoken
# (from the cursor's perspective), queues the tail, and cleans up session state.
#
# For turns with NO tool calls (only Stop fires), this speaks the entire response.
#
# Requires: an OpenAI API key in ~/.config/openai-tts-key (chmod 600 — a plain
#   text file holding only the key), plus jq, curl, mpv. No key file = no-op.

set -u

# === Skip Conditions ===
SKIP_NEXT="$HOME/.claude/tts-skip-next"
[[ -f "$SKIP_NEXT" ]] && { rm -f "$SKIP_NEXT"; exit 0; }

[[ -f "$HOME/.claude/tts-disabled" ]] && exit 0
[[ "${CLAUDE_TTS_DISABLE:-0}" == "1" ]] && exit 0

# Optional: don't speak while a microphone is live (you're dictating or on a
# call). This is deduced locally from the OS audio device state by an OPTIONAL
# helper at ~/.claude/bin/mic-in-use — if you don't ship that helper, this test
# is skipped (the `-x` guard) and TTS proceeds normally.
MIC_BUSY="$HOME/.claude/bin/mic-in-use"
[[ -x "$MIC_BUSY" ]] && "$MIC_BUSY" >/dev/null 2>&1 && exit 0

API_KEY_FILE="$HOME/.config/openai-tts-key"
[[ ! -f "$API_KEY_FILE" ]] && exit 0

# === Extract Payload ===
payload="$(cat)"
transcript="$(printf '%s' "$payload" | jq -r '.transcript_path // empty' 2>/dev/null)"
session_id="$(printf '%s' "$payload" | jq -r '.session_id // empty' 2>/dev/null)"

[[ -z "$transcript" || ! -f "$transcript" ]] && exit 0
[[ -z "$session_id" ]] && exit 0

# === Setup Paths ===
STATE_DIR="$HOME/.local/share/claude-tts/tts-state"
QUEUE_DIR="$HOME/.local/share/claude-tts/tts-queue"
mkdir -p "$STATE_DIR" "$QUEUE_DIR"

CURSOR_FILE="$STATE_DIR/cursor-$session_id.json"

# === Config ===
VOICE="${CLAUDE_TTS_VOICE:-nova}"
MODEL="${CLAUDE_TTS_MODEL:-gpt-4o-mini-tts}"
MAX_CHARS="${CLAUDE_TTS_MAX:-2000}"
SUMMARIZE_OVER="${CLAUDE_TTS_SUMMARIZE_OVER:-800}"
SUMMARY_MODEL="${CLAUDE_TTS_SUMMARY_MODEL:-gpt-4o-mini}"
NO_SUMMARIZE="${CLAUDE_TTS_NO_SUMMARIZE:-0}"

# === Extract Current Turn's Assistant Text ===
text="$(jq -rs '
  def content_blocks:
    .message.content as $c |
    if ($c | type) == "string" then [{type: "text", text: $c}]
    elif ($c | type) == "array" then $c
    else [] end;
  def has_text: (content_blocks | map(.type) | index("text")) != null;
  ([range(length) as $i | select(.[$i].type == "user" and (.[$i] | has_text)) | $i] | last // -1) as $last_user |
  .[$last_user + 1 :]
  | map(select(.type == "assistant"))
  | [.[] | content_blocks[] | select(.type == "text") | .text]
  | join("\n\n")
' "$transcript" 2>/dev/null)"

[[ -z "$text" || "$text" == "null" ]] && { rm -f "$CURSOR_FILE"; exit 0; }

# === Markdown Cleanup ===
clean_markdown() {
  awk 'BEGIN{in_block=0} /^```/{in_block=!in_block; if(in_block==0) print "(code block omitted)"; next} {if(!in_block) print}' \
    | sed -E 's/`([^`]+)`/\1/g; s/\[([^]]+)\]\([^)]+\)/\1/g; s/^[*-] //; s/^#+ //'
}

cleaned_text="$(printf '%s' "$text" | clean_markdown)"
text_len=${#cleaned_text}

# === Load Cursor (or treat as new turn) ===
if [[ -f "$CURSOR_FILE" ]]; then
  spoken_chars=$(jq -r '.spoken_char_count // 0' "$CURSOR_FILE" 2>/dev/null || echo 0)
  pending_short=$(jq -r '.pending_short_block // ""' "$CURSOR_FILE" 2>/dev/null || echo "")
else
  # No cursor file = turn had NO tool calls (only Stop fires)
  spoken_chars=0
  pending_short=""
fi

# === Check for Unspoken Tail ===
if (( text_len <= spoken_chars )); then
  # Everything already spoken
  rm -f "$CURSOR_FILE"
  exit 0
fi

# === Extract Tail ===
tail_block="${cleaned_text:$spoken_chars}"

# === Prepend Any Pending Short Block ===
if [[ -n "$pending_short" ]]; then
  tail_block="$pending_short $tail_block"
fi

# === Skip if Only Code/Noise ===
if ! printf '%s' "$tail_block" | grep -qE '[a-zA-Z]{3,}'; then
  rm -f "$CURSOR_FILE"
  exit 0
fi

# === Queue the Tail (with priority) ===
(
  api_key="$(cat "$API_KEY_FILE")"
  to_speak="$tail_block"

  # For tails, apply summarization more aggressively (they're often verbose)
  if [[ "$NO_SUMMARIZE" != "1" ]] && (( ${#to_speak} > SUMMARIZE_OVER )); then
    summary_req="$(jq -nc --arg text "$to_speak" --arg model "$SUMMARY_MODEL" '{
      model: $model,
      messages: [
        {role: "system", content: "Summarize as 1-2 short conversational sentences. Spoken English, no markdown."},
        {role: "user", content: $text}
      ],
      max_tokens: 150,
      temperature: 0.3
    }')"
    summary_resp="$(curl -sS --max-time 15 https://api.openai.com/v1/chat/completions \
      -H "Authorization: Bearer $api_key" \
      -H "Content-Type: application/json" \
      -d "$summary_req" 2>/dev/null)"
    llm_summary="$(printf '%s' "$summary_resp" | jq -r '.choices[0].message.content // empty' 2>/dev/null)"
    [[ -n "$llm_summary" && "$llm_summary" != "null" ]] && to_speak="$llm_summary"
  fi

  # Hard cap
  if (( ${#to_speak} > MAX_CHARS )); then
    to_speak="${to_speak:0:$MAX_CHARS}… continued on screen"
  fi

  # Synthesize. NOTE: the X's MUST be at the END of the mktemp template —
  # macOS mktemp does not expand X's placed before a suffix.
  TMPD="${TMPDIR:-/tmp}"
  MP3_FILE="$(mktemp "$TMPD/claude-tts.XXXXXX")"
  JSON_FILE="$(mktemp "$TMPD/claude-tts-req.XXXXXX")"

  jq -nc --arg input "$to_speak" --arg voice "$VOICE" --arg model "$MODEL" \
    '{model:$model, voice:$voice, input:$input, response_format:"mp3"}' > "$JSON_FILE"

  curl -sS --fail https://api.openai.com/v1/audio/speech \
    -H "Authorization: Bearer $api_key" \
    -H "Content-Type: application/json" \
    -d "@$JSON_FILE" \
    > "$MP3_FILE" 2>/dev/null || { rm -f "$JSON_FILE" "$MP3_FILE"; exit 1; }

  rm -f "$JSON_FILE"

  # The tail is the LAST text of the turn, so it must play LAST: the 'zzz-tail'
  # prefix sorts after the numeric 'pending-<epoch>' markers. macOS has no flock;
  # create the marker atomically (write temp, then mv).
  MARKER_TMP="$(mktemp "$QUEUE_DIR/.marker.XXXXXX")"
  printf '%s' "$MP3_FILE" > "$MARKER_TMP"
  mv "$MARKER_TMP" "$QUEUE_DIR/pending-zzz-tail-$(date +%s)-$$.marker"
  # Self-heal: ensure a worker is running to drain this (it idle-exits and is
  # otherwise only spawned at SessionStart). Idempotent.
  bash "$HOME/.claude/hooks/tts-queue-drainer-oneshot.sh" >/dev/null 2>&1 || true

  # Update cache
  cp "$MP3_FILE" "$HOME/.claude/tts-last.mp3" 2>/dev/null || true
  # Append to rolling history for `/tts replay N` / `/tts list`.
  bash "$HOME/.claude/bin/tts-record.sh" "$MP3_FILE" "$to_speak" 2>/dev/null || true
) >/dev/null 2>&1 &
disown 2>/dev/null || true

# === Cleanup Cursor ===
rm -f "$CURSOR_FILE"

exit 0
