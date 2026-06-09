# Methodology: incremental voice readback of agent responses

> Speak an agent's responses **aloud as they're produced** — block-by-block during the turn,
> not just at the end — through a hook-driven audio queue, with condensation, a marker-file
> mute toggle, and a self-healing background worker. Implemented by the `tts` skill +
> `claude/hooks/{speak-new-blocks,speak-tail,tts-queue-worker,tts-queue-drainer-oneshot,
> check-no-tts-marker,tts-stop}.sh` + `claude/bin/{tts-toggle,tts-record.sh}`.

## The problem it solves

You want to *listen* to an agent work — drive on, look elsewhere, multitask — without staring
at the screen. A naive "read the whole response at turn end" hook has two flaws:

1. **Latency.** On a long turn with many tool calls, you hear nothing until the very end, by
   which point the agent has done a dozen things silently.
2. **Wall-of-text.** Raw markdown read verbatim is unlistenable: code fences, file paths,
   bullet salad, headings. You want the *gist*, spoken like a colleague giving a status update.

The fix is to speak **incrementally** (each text block as it's emitted, before each tool call)
and to **condense** long blocks before synthesis — all off the hot path so the turn never
blocks on audio.

## The shape: four hooks + one worker + one queue

The harness exposes lifecycle hooks. Wire the readback to them:

| Hook event | Script | Role |
|---|---|---|
| **PreToolUse** (`matcher: *`) | `speak-new-blocks.sh` | Speak the assistant text emitted since the last spoken point, then advance a cursor. Fires before every tool call → near-real-time playback while tools run. |
| **Stop** | `speak-tail.sh` | Speak the remaining unspoken tail at turn end (and the whole response on tool-free turns). Clears the cursor. |
| **SessionStart** (`matcher: *`) | `tts-queue-drainer-oneshot.sh` | Ensure exactly one queue worker is running (pid-file guard); spawn it if not. |
| **UserPromptSubmit** | `check-no-tts-marker.sh` | Arm a one-shot skip when the prompt contains `--no-tts`/`--no-speak`/`--quiet`. |
| (daemon) | `tts-queue-worker.sh` | Single background worker: drains the queue in order, plays each clip with `mpv`, deletes marker + mp3. Idle-exits after ~5 min. |

The two synth hooks (`speak-new-blocks`, `speak-tail`) are **producers**: they extract text,
condense it, synthesize an mp3, and drop a marker onto a filesystem queue. The worker is the
sole **consumer**: it plays markers in order so clips never overlap. The drainer keeps exactly
one worker alive.

## Why a queue at all — and why on the filesystem

Speaking each block the moment it's produced would overlap audio (block N+1 synthesized while
block N is still playing). A queue serializes playback while keeping synthesis parallel. Make
the queue **a directory of marker files**, each naming a synthesized mp3:

- **Producers** write the marker to a temp name then `mv` it into the queue dir. Rename is
  atomic on one filesystem, so the consumer never reads a half-written marker — **no lock on
  the producer side**.
- **One consumer** (guaranteed by the SessionStart pid-file drainer) sorts the markers, claims
  the first (deletes it = the claim), and plays. One reader → **no lock on the consumer side
  either**.

This one-writer-per-hook / one-reader-worker topology needs **zero locking primitives** —
which matters because macOS has no `flock`. The original design reached for `flock`; the
filesystem-rename trick replaces it with nothing.

**Ordering trick:** in-turn blocks enqueue as `pending-<epoch>-<pid>.marker`; the end-of-turn
tail enqueues as `pending-zzz-tail-<epoch>-<pid>.marker` so it sorts *after* the numeric
markers and always plays last.

## The spoken cursor: speak each delta exactly once

Both synth hooks read the *same* full current-turn text from the transcript JSONL. To avoid
re-speaking what's already been spoken, keep a per-session **cursor**
(`tts-state/cursor-<session-id>.json`) holding `spoken_char_count`. PreToolUse speaks
`text[spoken..]` (the new delta) and advances the count; Stop speaks the unspoken tail and
deletes the cursor. A short trailing fragment without sentence-ending punctuation is *deferred*
(`pending_short_block`) so half-sentences don't get spoken alone — it's prepended to the next
block. Blocks that are only symbols/code are skipped.

## Condensation: never read a wall of text

Before synthesis, transform the block for the ear:

1. **Strip markdown** — drop fenced code blocks (replace with "(code block omitted)"), unwrap
   inline backticks, collapse `[label](url)` → `label`, strip leading list/heading markers.
2. **Explicit summary wins** — if the response has a `## Summary` / `## TL;DR` /
   `## Bottom line` (heading or inline `TL;DR:`), speak *only* that. The model already wrote
   the spoken version; use it instead of re-summarizing. (This heuristic lives in the
   all-in-one variant.)
3. **Condense the long** — above a char threshold (default 800), call a cheap chat model to
   rewrite into 1-3 conversational sentences ("report status to a colleague, no markdown").
4. **Hard cap** — truncate anything still over the max (default 2000 chars) with
   "… continued on screen".

All tunable via env (`*_VOICE`, `*_MODEL`, `*_MAX`, `*_SUMMARIZE_OVER`, `*_SUMMARY_MODEL`,
`*_NO_SUMMARIZE`) so the user picks voice/model/verbosity without editing scripts.

## The mute toggle: a marker file (see toggle-via-marker-file.md)

A persistent on/off switch is one state file, `~/.claude/tts-disabled`: present = muted. Every
hook tests `[[ -f ... ]]` first and exits silently if muted. The `tts-toggle` helper flips it
(`on`/`off`/`toggle`/`status`) and, on `off`, also `killall mpv` so the mute is immediate.
Layered overrides: `CLAUDE_TTS_DISABLE=1` (one-off per-shell mute) and the per-turn prompt
markers (`--no-tts` arms a one-shot `tts-skip-next` flag the next Stop hook consumes).

## Barge-in: stop talking the instant you speak

Two optional guards keep the readback from talking over you:

- **`tts-stop.sh`** — a barge-in command (bind it to your dictation hotkey): kills the
  currently-playing clip *surgically* (by tracked PID, falling back to the worker's
  distinctively-flagged mpv — never a blanket `pkill mpv` that would kill an unrelated video),
  flushes the pending queue, and opens a short **mute window** (`muted-until` epoch file) so a
  clip synthesized mid-dictation is dropped unplayed.
- **`mic-in-use`** — an *optional* helper (not shipped here) that returns success when a mic is
  live; the hooks and worker test it with `-x` and skip speaking while you dictate. Absent →
  the guard is simply skipped.

## Self-healing: respawn the worker on enqueue

The worker idle-exits after ~5 min and is otherwise only spawned at SessionStart — but turns
are often minutes apart, so by enqueue time the worker is usually dead. The symptom of a dead
worker is "the cache updates but you hear nothing, and a `pending-*.marker` lingers." Fix:
**both synth hooks call the drainer after enqueuing** (idempotent — no-ops if a live worker
owns the pid). That one line makes the system self-heal without a cron/daemon.

## State layout (one app-scoped dir)

Everything lives under a single generic dir, `~/.local/share/claude-tts/`:

```
tts-state/cursor-<session-id>.json   # spoken cursor (deleted at turn end)
tts-queue/pending-*.marker           # queued clips (marker → mp3 path)
tts-queue/worker.pid                 # drainer's single-worker guard
tts-queue/playing.pid                # PID of the mpv currently playing (surgical barge-in)
tts-queue/muted-until                # epoch; drop clips while now < this
tts-queue/worker-activity            # heartbeat
tts-queue/worker-shutdown            # optional stop signal
tts-history/clip-*.{mp3,txt}         # rolling last-N spoken clips for replay
```

Plus a couple of dotfiles in `~/.claude/`: `tts-disabled` (mute marker), `tts-skip-next`
(one-shot skip), `tts-last.mp3` (latest clip for quick replay).

## Caveats (carry these forward)

- **Restart to load new hooks.** PreToolUse/SessionStart wiring registers on a fresh session;
  the harness may cache `settings.json` hooks at session start. Mid-session, start the worker
  manually by running the drainer.
- **macOS `mktemp` X placement.** The `X`s must be at the **end** of the template
  (`mktemp .../claude-tts.XXXXXX`). macOS `mktemp` does NOT expand `X`s placed before a suffix
  — it would create one colliding literal file.
- **Granularity is one block per tool call** + the tail. Tool-free turns speak only at Stop.
- **Playback can trail the text** by a few seconds on rapid tool bursts (the queue drains
  serially) — by design.
- **Cost** ≈ one small TTS call per emitted block (a few per turn) + the optional condense
  call — negligible.

## Adapting to your stack

- **TTS provider** — the synth hooks POST to OpenAI `/v1/audio/speech` with a key read from
  `~/.config/openai-tts-key`. Swap the endpoint/auth for any provider that returns audio bytes.
- **Player** — `mpv` is used because it routes through virtual/remote audio devices that
  `afplay`/`ffplay` skip; substitute `afplay`/`mpg123`/`ffplay` if that's not your situation
  (also update the barge-in `pkill` pattern to match).
- **Harness hooks** — the four lifecycle events (turn-start / pre-tool / turn-end /
  session-start) are the integration surface. Any agent harness exposing equivalents can host
  this; the queue + cursor + condensation are harness-agnostic.
- **Secret** — the API key is the one thing that must exist out of band; the hooks no-op
  silently without it, so installing the scripts is safe before the key is provisioned.
