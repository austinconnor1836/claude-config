#!/usr/bin/env bash
# Claude Code Stop hook: read the last assistant text aloud via OpenAI TTS.
#
# RETIRED single-shot variant — superseded by the incremental pipeline
# (speak-new-blocks.sh PreToolUse + speak-tail.sh Stop + the queue worker), which
# starts speaking mid-turn instead of only at turn end. Kept because it carries
# the "explicit-summary-section" condensation heuristic in full, and because it's
# a simpler all-in-one Stop hook you can wire instead of the queue if you don't
# want incremental playback. NOT wired by default.
#
# Pipeline:
#   stdin (Stop hook payload) -> extract transcript_path
#   -> jq the FULL current turn's assistant text from the JSONL transcript
#   -> strip fenced code blocks + inline backticks + markdown noise
#   -> SMART CONDENSATION:
#        a. If response has an explicit "## Summary" / "## TL;DR" /
#           "## Bottom line" section, use ONLY that section.
#        b. Else if response > SUMMARIZE_OVER chars, ask gpt-4o-mini to
#           condense into 2-3 conversational sentences.
#        c. Else speak as-is.
#   -> hard-cap to MAX_CHARS as a final safety net (truncate with "… continued on screen")
#   -> POST to OpenAI /v1/audio/speech (model+voice configurable)
#   -> stream the mp3 straight into mpv (afplay/ffplay don't route through some
#      virtual/remote audio devices; mpv does)
#
# Kill in-progress speech: `killall mpv`
#
# Env overrides:
#   CLAUDE_TTS_VOICE           (default: nova — try alloy, echo, fable, onyx, shimmer)
#   CLAUDE_TTS_MODEL           (default: gpt-4o-mini-tts — or tts-1 / tts-1-hd)
#   CLAUDE_TTS_MAX             (default: 2000 chars — hard truncate cap)
#   CLAUDE_TTS_SUMMARIZE_OVER  (default: 800 chars — summarize via gpt-4o-mini above this)
#   CLAUDE_TTS_SUMMARY_MODEL   (default: gpt-4o-mini)
#   CLAUDE_TTS_NO_SUMMARIZE=1  skip the chat-API summarization step (fall back to truncate)
#   CLAUDE_TTS_DISABLE=1       skip without erroring
#
# Requires: ~/.config/openai-tts-key (chmod 600 — a plain text file holding only
#   the OpenAI API key), jq, curl, mpv.

set -u

# One-shot skip: armed by check-no-tts-marker.sh when the user's prompt
# contained --no-tts / --no-speak / --quiet. Consumed (deleted) on this turn
# so the next turn behaves normally.
SKIP_NEXT="$HOME/.claude/tts-skip-next"
if [[ -f "$SKIP_NEXT" ]]; then
  rm -f "$SKIP_NEXT"
  exit 0
fi

# Persistent toggle via state file (managed by `tts-toggle` / `/tts off`)
# OR per-shell env var (for one-off muting in a specific shell).
[[ -f "$HOME/.claude/tts-disabled" ]] && exit 0
[[ "${CLAUDE_TTS_DISABLE:-0}" == "1" ]] && exit 0

API_KEY_FILE="$HOME/.config/openai-tts-key"
[[ ! -f "$API_KEY_FILE" ]] && exit 0

VOICE="${CLAUDE_TTS_VOICE:-nova}"
MODEL="${CLAUDE_TTS_MODEL:-gpt-4o-mini-tts}"
MAX_CHARS="${CLAUDE_TTS_MAX:-2000}"
SUMMARIZE_OVER="${CLAUDE_TTS_SUMMARIZE_OVER:-800}"
SUMMARY_MODEL="${CLAUDE_TTS_SUMMARY_MODEL:-gpt-4o-mini}"
NO_SUMMARIZE="${CLAUDE_TTS_NO_SUMMARIZE:-0}"

# Stop-hook payload via stdin: extract transcript path.
payload="$(cat)"
transcript="$(printf '%s' "$payload" | jq -r '.transcript_path // empty' 2>/dev/null)"
[[ -z "$transcript" || ! -f "$transcript" ]] && exit 0

# Capture the FULL current turn's response (text from every assistant event
# after the most recent text-bearing user prompt). Normalizes .message.content
# which the harness writes as a string for simple messages and as an array of
# content blocks for rich ones.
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

# Markdown-to-spoken cleanup: drop fenced code blocks, unwrap inline backticks,
# collapse [label](url) → label, strip leading list/heading punctuation.
clean_markdown() {
  awk 'BEGIN{in_block=0} /^```/{in_block=!in_block; if(in_block==0) print "(code block omitted)"; next} {if(!in_block) print}' \
    | sed -E 's/`([^`]+)`/\1/g; s/\[([^]]+)\]\([^)]+\)/\1/g; s/^[*-] //; s/^#+ //'
}

# Detect an explicit summary section in the RAW text (before markdown stripping).
# Matches: "## Summary", "### Summary", "## TL;DR", "## TLDR", "## Bottom line",
# "**Summary**", "**TL;DR**", "TL;DR: <inline>", "Summary: <inline>" — case-insensitive,
# at line start. Uses tolower() because BSD awk (macOS) lacks IGNORECASE.
#
# Heading sections (## Summary): consume until the next "## " heading.
# Inline markers (TL;DR: foo): consume the rest of the line + following lines
# until a blank line (the marker introduces a short paragraph).
summary_raw="$(printf '%s' "$text" | awk '
  {
    low = tolower($0)
  }
  mode == "heading" && /^##+ / { exit }
  mode == "inline" && /^[[:space:]]*$/ { exit }
  mode != "" { print; next }
  low ~ /^##+[[:space:]]*(summary|tl;?dr|bottom[[:space:]]+line)[[:space:]]*:?[[:space:]]*$/ { mode = "heading"; next }
  low ~ /^\*\*(summary|tl;?dr|bottom[[:space:]]+line)\*\*:?[[:space:]]*$/ { mode = "heading"; next }
  low ~ /^(tl;?dr|summary):[[:space:]]*/ {
    mode = "inline"
    sub(/^[Tt][Ll];?[Dd][Rr]:[[:space:]]*/, "")
    sub(/^[Ss]ummary:[[:space:]]*/, "")
    print
    next
  }
')"

if [[ -n "$summary_raw" ]]; then
  spoken="$(printf '%s' "$summary_raw" | clean_markdown)"
else
  spoken="$(printf '%s' "$text" | clean_markdown)"
fi

# Build JSON request file ahead of background pipeline.
TMPD="${TMPDIR:-/tmp}"
JSON_FILE="$(mktemp "$TMPD/claude-tts-req.XXXXXX")"
TEXT_FILE="$(mktemp "$TMPD/claude-tts-text.XXXXXX")"
MP3_FILE="$HOME/.claude/tts-last.mp3"
printf '%s' "$spoken" > "$TEXT_FILE"

# Kill any in-progress playback so consecutive turns don't queue up.
killall mpv 2>/dev/null

# Background pipeline: (optional) summarize → synthesize → play.
# Hook returns immediately so it doesn't block Claude Code's turn-end.
(
  api_key="$(cat "$API_KEY_FILE")"
  to_speak="$(cat "$TEXT_FILE")"
  rm -f "$TEXT_FILE"

  # If above the summarize threshold AND we didn't already extract an explicit
  # summary section, ask gpt-4o-mini to condense.
  if [[ "$NO_SUMMARIZE" != "1" ]] \
     && [[ -z "$summary_raw" ]] \
     && (( ${#to_speak} > SUMMARIZE_OVER )); then
    summary_req="$(jq -nc --arg text "$to_speak" --arg model "$SUMMARY_MODEL" '{
      model: $model,
      messages: [
        {role: "system", content: "You condense an assistant response into 2-3 short conversational sentences that can be read aloud quickly. Focus on key actions taken, decisions, or findings. Skip code details and file paths. No bullets, no markdown, no headings — just plain spoken English. Speak as if reporting status to a colleague."},
        {role: "user", content: $text}
      ],
      max_tokens: 200,
      temperature: 0.3
    }')"
    summary_resp="$(curl -sS --max-time 20 https://api.openai.com/v1/chat/completions \
      -H "Authorization: Bearer $api_key" \
      -H "Content-Type: application/json" \
      -d "$summary_req" 2>/dev/null)"
    llm_summary="$(printf '%s' "$summary_resp" | jq -r '.choices[0].message.content // empty' 2>/dev/null)"
    [[ -n "$llm_summary" && "$llm_summary" != "null" ]] && to_speak="$llm_summary"
  fi

  # Final hard cap (failsafe if summarization was skipped/failed).
  if (( ${#to_speak} > MAX_CHARS )); then
    to_speak="${to_speak:0:MAX_CHARS}… continued on screen"
  fi

  jq -nc --arg input "$to_speak" --arg voice "$VOICE" --arg model "$MODEL" \
    '{model:$model, voice:$voice, input:$input, response_format:"mp3"}' > "$JSON_FILE"

  # Stream synthesis straight into the player so playback begins at first-byte
  # (~1s) instead of after the whole file downloads. `tee` forks the SAME bytes
  # into the replay cache, so tts-last.mp3 stays valid for replay. --fail makes
  # curl exit non-zero (emitting nothing) on an API error, so mpv never tries to
  # play an error JSON. --no-cache stops mpv adding readahead delay before first
  # sound. --audio-channels=stereo up-mixes mono so it plays in BOTH ears.
  curl -sS --fail https://api.openai.com/v1/audio/speech \
    -H "Authorization: Bearer $api_key" \
    -H "Content-Type: application/json" \
    -d "@$JSON_FILE" \
    | tee "$MP3_FILE" \
    | mpv --no-video --really-quiet --no-cache \
          --profile=low-latency --audio-channels=stereo -
  rm -f "$JSON_FILE"
  # Note: MP3_FILE is intentionally NOT deleted — kept for replay.
) >/dev/null 2>&1 &
disown 2>/dev/null || true

exit 0
