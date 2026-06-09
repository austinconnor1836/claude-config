---
name: tts
description: "Toggle the Claude Code voice readback (TTS) on or off, or stop/replay/list spoken clips. The hooks call OpenAI TTS and play each response block via mpv; this command flips a state file the hooks check at the start of every turn. Triggers on `/tts`, `/tts on|off|toggle|status|stop|replay [N]|list`, 'mute the readback', 'stop talking', 'replay the last response', 'turn the voice on/off'."
---

# /tts — voice-readback toggle + replay

Toggle the Claude Code voice readback (TTS) on or off. The hooks call OpenAI TTS
and play each response block via `mpv`; this command flips a state file the hooks
check at the start of every turn. Full as-built design — the incremental
PreToolUse/Stop pipeline, the audio queue, the macOS-native flock-free queue,
condensation, the marker toggle — is in `methodology/incremental-tts-readback.md`.

## Arguments

`$ARGUMENTS` is one of: `on`, `off`, `toggle`, `status`, `stop`, `replay [N]`, `list`.
If empty, defaults to `toggle`.

Aliases:
- `on` / `enable` / `unmute`
- `off` / `disable` / `mute` — turns readback off persistently AND kills in-progress speech.
- `stop` / `skip` / `kill` — kills current speech but keeps readback enabled for future turns.
- `replay [N]` / `again` / `repeat` — re-plays the **Nth most-recent** cached clip **without
  re-calling the OpenAI API** (no token cost). `replay` or `replay 1` = the latest;
  `replay 3` = the third most recent. Echoes the clip's text snippet.
- `list` / `history` — list the recent cached clips, newest first, each with an index +
  age + text snippet, so you can pick which `N` to replay.

A rolling history of the last 25 spoken clips is kept at
`~/.local/share/claude-tts/tts-history/` (one `.mp3` + a `.txt` text sidecar each),
captured by the synth hooks alongside `tts-last.mp3` via `~/.claude/bin/tts-record.sh`.
Tune retention with `TTS_HISTORY_KEEP`.

## Steps

Run the helper script with the argument and report its output verbatim:

```bash
~/.claude/bin/tts-toggle $ARGUMENTS
```

Do NOT add commentary, explanation, or follow-up suggestions — the script prints exactly
the status line (`TTS readback: ENABLED` / `TTS readback: DISABLED`) and that is the entire
user-facing output.

## Architecture (incremental readback)

The readback is **incremental**: a PreToolUse hook (`speak-new-blocks.sh`) speaks each new
text block as it's emitted (before each tool call), a Stop hook (`speak-tail.sh`) speaks the
tail, and a single background worker (`tts-queue-worker.sh`, started by the SessionStart
drainer `tts-queue-drainer-oneshot.sh`) drains an audio queue so clips play in order without
overlap. A simpler all-in-one Stop hook (`speak-last-response.sh`) ships retired/unwired for
anyone who prefers turn-end-only speech. See `methodology/incremental-tts-readback.md`.

## How the toggle works (for reference)

- State file: `~/.claude/tts-disabled` (presence = disabled, absence = enabled).
- The hooks check this file first and exit silently if present.
- `off`/`mute` also runs `killall mpv` so any in-progress speech stops immediately.
- The env var `CLAUDE_TTS_DISABLE=1` works as a one-off mute scoped to a single shell.

## Smart condensation (decides what to speak)

The Stop hook picks what to read aloud so it never reads a wall of text:

1. **Explicit summary section**: if the response contains `## Summary`, `## TL;DR`,
   `## Bottom line`, `**Summary**`, `**TL;DR**`, or an inline `TL;DR: …` / `Summary: …`,
   only that section is spoken (case-insensitive). The model already wrote a summary —
   use it. (This heuristic lives in the retired `speak-last-response.sh`.)
2. **Long without a summary**: if the cleaned block exceeds `CLAUDE_TTS_SUMMARIZE_OVER`
   chars (default 800), the hook calls `gpt-4o-mini` to condense into 1-3 conversational
   sentences, then speaks that.
3. **Short**: speak as-is.

Final safety net: anything still longer than `CLAUDE_TTS_MAX` chars (default 2000) is
hard-truncated with "… continued on screen".

Env tuning:
- `CLAUDE_TTS_SUMMARIZE_OVER` — char threshold for condensation (default 800)
- `CLAUDE_TTS_SUMMARY_MODEL` — model for condensation (default `gpt-4o-mini`)
- `CLAUDE_TTS_NO_SUMMARIZE=1` — disable the chat-API condense step; fall back to truncation
- `CLAUDE_TTS_MAX` — hard truncate cap (default 2000)
- `CLAUDE_TTS_VOICE` — TTS voice (default `nova`)
- `CLAUDE_TTS_MODEL` — TTS model (default `gpt-4o-mini-tts`; `tts-1-hd` for higher quality)

## Per-turn skip via prompt marker (no slash command needed)

Append any of these to a user prompt and the readback is skipped for that ONE response only.
Subsequent turns continue normally. No persistent state change.

- `--no-tts` (preferred, CLI-conventional)
- `--no-speak`
- `--quiet`

Wired via a UserPromptSubmit hook (`~/.claude/hooks/check-no-tts-marker.sh`) that detects the
marker and arms a one-shot skip flag (`~/.claude/tts-skip-next`) which the Stop hook honors
and then deletes.

## Examples

- `/tts off` — mute readback persistently (stops current speech AND blocks future)
- `/tts on` — re-enable readback
- `/tts` — flip current state
- `/tts status` — check current state without changing it
- `/tts stop` — skip just this one (kills current speech but keeps future readbacks)
- `/tts replay` — re-play the last response from cached mp3 (no OpenAI call, no token spend)

## Dependencies

- **OpenAI API key** at `~/.config/openai-tts-key` (chmod 600 — a plain text file holding
  only the key). The hooks no-op silently if it's absent.
- `mpv` (playback), `jq`, `curl`. Optional `~/.claude/bin/mic-in-use` for the
  dictation barge-in guard (skipped if absent).
