#!/usr/bin/env bash
# Claude Code UserPromptSubmit hook: detect an inline "--no-tts" marker on the
# user's prompt and arm a one-shot skip flag the Stop hook (speak-tail.sh) will
# honor and then clear.
#
# Markers supported (any of these, anywhere in the prompt, surrounded by
# whitespace or at line boundaries):
#   --no-tts      preferred, CLI-conventional
#   --no-speak    synonym
#   --quiet       synonym
#
# Skip flag: ~/.claude/tts-skip-next (one-shot: deleted after the Stop hook
# fires once).
set -u

payload="$(cat)"
prompt="$(printf '%s' "$payload" | jq -r '.prompt // empty' 2>/dev/null)"
[[ -z "$prompt" ]] && exit 0

if printf '%s' "$prompt" | grep -qE -- '(^|[[:space:]])(--no-tts|--no-speak|--quiet)([[:space:]]|$)'; then
  touch "$HOME/.claude/tts-skip-next"
fi
exit 0
