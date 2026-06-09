#!/usr/bin/env bash
# Claude Code PreToolUse hook: speak newly-emitted assistant text blocks.
#
# Fires BEFORE each tool call. Extracts assistant text emitted since the last
# "spoken" block, queues it for TTS, and updates the cursor. Speech plays in
# parallel with tool execution via the queue worker.
#
# State file: ~/.local/share/claude-tts/tts-state/cursor-<session-id>.json
# Queue dir:  ~/.local/share/claude-tts/tts-queue/
#
# Requires: an OpenAI API key in ~/.config/openai-tts-key (chmod 600 — a plain
#   text file holding only the key), plus jq, curl, mpv. Synthesis and the
#   condense step both hit api.openai.com; no key file = the hook no-ops silently.
#
# Env vars (shared with speak-tail.sh):
#   CLAUDE_TTS_VOICE, CLAUDE_TTS_MODEL, CLAUDE_TTS_MAX,
#   CLAUDE_TTS_SUMMARIZE_OVER, CLAUDE_TTS_SUMMARY_MODEL, CLAUDE_TTS_NO_SUMMARIZE

set -u

# === Skip Conditions ===
SKIP_NEXT="$HOME/.claude/tts-skip-next"
[[ -f "$SKIP_NEXT" ]] && { rm -f "$SKIP_NEXT"; exit 0; }

[[ -f "$HOME/.claude/tts-disabled" ]] && exit 0
[[ "${CLAUDE_TTS_DISABLE:-0}" == "1" ]] && exit 0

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

[[ -z "$text" || "$text" == "null" ]] && exit 0

# === Markdown Cleanup ===
clean_markdown() {
  awk 'BEGIN{in_block=0} /^```/{in_block=!in_block; if(in_block==0) print "(code block omitted)"; next} {if(!in_block) print}' \
    | sed -E 's/`([^`]+)`/\1/g; s/\[([^]]+)\]\([^)]+\)/\1/g; s/^[*-] //; s/^#+ //'
}

cleaned_text="$(printf '%s' "$text" | clean_markdown)"
text_len=${#cleaned_text}

# === Load or Init Cursor ===
if [[ -f "$CURSOR_FILE" ]]; then
  spoken_chars=$(jq -r '.spoken_char_count // 0' "$CURSOR_FILE" 2>/dev/null || echo 0)
  pending_short=$(jq -r '.pending_short_block // ""' "$CURSOR_FILE" 2>/dev/null || echo "")
else
  spoken_chars=0
  pending_short=""
fi

# === Check for New Text ===
if (( text_len <= spoken_chars )); then
  # No new text (e.g., we rewound or the response hasn't grown)
  exit 0
fi

# === Extract New Block ===
new_block="${cleaned_text:$spoken_chars}"

# === Batch Short Blocks ===
# If the new block is short and doesn't end with strong punctuation, defer it.
if (( ${#new_block} < 50 )) && \
   ! printf '%s' "$new_block" | grep -qE '[.!?;:$]'; then
  # Defer and save state
  jq -n --arg count "$text_len" --arg pending "$new_block" '{spoken_char_count: ($count | tonumber), pending_short_block: $pending}' > "$CURSOR_FILE"
  exit 0
fi

# === Prepend Pending ===
if [[ -n "$pending_short" ]]; then
  new_block="$pending_short $new_block"
fi

# === Skip if Only Code/Noise ===
if ! printf '%s' "$new_block" | grep -qE '[a-zA-Z]{3,}'; then
  # Just symbols, code delimiters, etc.
  jq -n --arg count "$text_len" '{spoken_char_count: ($count | tonumber), pending_short_block: ""}' > "$CURSOR_FILE"
  exit 0
fi

# === Queue TTS Request ===
(
  api_key="$(cat "$API_KEY_FILE")"
  to_speak="$new_block"

  # Optionally summarize (same as speak-tail.sh)
  if [[ "$NO_SUMMARIZE" != "1" ]] && (( ${#to_speak} > SUMMARIZE_OVER )); then
    summary_req="$(jq -nc --arg text "$to_speak" --arg model "$SUMMARY_MODEL" '{
      model: $model,
      messages: [
        {role: "system", content: "Condense to 1-2 short conversational sentences. Focus on key points. No bullets, no markdown. Plain spoken English."},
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

  # Synthesize to temp mp3. NOTE: the X's MUST be at the END of the mktemp
  # template — macOS mktemp does not expand X's placed before a suffix.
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

  # Queue the synthesized audio. macOS has no flock; create the marker
  # atomically (write temp, then mv) so the worker only sees complete markers.
  MARKER_TMP="$(mktemp "$QUEUE_DIR/.marker.XXXXXX")"
  printf '%s' "$MP3_FILE" > "$MARKER_TMP"
  mv "$MARKER_TMP" "$QUEUE_DIR/pending-$(date +%s)-$$.marker"
  # Self-heal: the worker idle-exits after a few minutes and is otherwise only
  # spawned at SessionStart, so it's usually dead by the time a hook enqueues.
  # Ensure one is running (idempotent: the drainer no-ops if a live worker
  # already owns the pid).
  bash "$HOME/.claude/hooks/tts-queue-drainer-oneshot.sh" >/dev/null 2>&1 || true

  # Update cache file (last.mp3 is now the latest block)
  cp "$MP3_FILE" "$HOME/.claude/tts-last.mp3" 2>/dev/null || true
  # Append to rolling history for `/tts replay N` / `/tts list`.
  bash "$HOME/.claude/bin/tts-record.sh" "$MP3_FILE" "$to_speak" 2>/dev/null || true
) >/dev/null 2>&1 &
disown 2>/dev/null || true

# === Update Cursor ===
jq -n --arg count "$text_len" --arg pending "" '{spoken_char_count: ($count | tonumber), pending_short_block: $pending}' > "$CURSOR_FILE"

exit 0
