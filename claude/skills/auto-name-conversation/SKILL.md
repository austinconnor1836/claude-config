---
name: auto-name-conversation
description: "Derive and apply a kebab-case title to the current Claude Code conversation by appending a `custom-title` record to the session JSONL. Runs automatically once per session via a UserPromptSubmit hook (idempotent, marker-gated), and can be invoked manually as `/auto-name-conversation [<name>]` to force-rename. Triggers on `/auto-name-conversation`, `/name-conversation`, 'name this conversation', 'title this chat', 'rename this session'."
allowed-tools: Bash
---

# /auto-name-conversation — title the current conversation

Claude Code stores the displayed conversation title as a `custom-title` JSONL
record inside the session transcript at
`~/.claude/projects/<project-slug>/<session-id>.jsonl`. This skill writes that
record from the first real user message (or from an explicit name you pass),
so untitled sessions stop showing up as raw UUIDs.

A `UserPromptSubmit` hook calls the same script every turn; it short-circuits
in O(1) once a marker file exists for the session, so the per-turn overhead
after the first run is a single `stat` call.

## Arguments

`/auto-name-conversation [<name>|--force]`

- *(no args)* — force-derive a title from the first real user message and
  apply it (ignores the per-session marker, so you can re-run after the hook
  has already fired).
- **`<name>`** — set the title verbatim to `<name>` (capped at 60 chars).
  Multi-word names are joined with spaces, e.g.
  `/auto-name-conversation iOS stitch editor v2`.
- **`--force`** / **`force`** — same as no-args; explicit alias.
- **`help` / `--help` / `-h` / `?`** — print this description + Arguments and
  stop (per the user-global help rule).

## Steps

Run the helper and report its single-line output verbatim:

```bash
~/.claude/skills/auto-name-conversation/bin/auto-name-conversation $ARGUMENTS
```

The script prints exactly one line on success
(`auto-name-conversation: set title to '<slug>' (derived|explicit|fallback).`)
or stays silent if nothing changed. Do not add commentary, do not offer to
re-run — a rename's entire user-facing output is its result line.

## How it works

- **Title mechanism**: Claude Code's session UI reads a record of the form
  `{"type":"custom-title","customTitle":"<name>","sessionId":"<sid>"}` from
  the session JSONL. The skill appends one such record to the live JSONL.
  - On session resume, the title appears in the picker.
  - The currently-running session may not pick up the new title live (UI
    cache); next session start will show it.
- **Hook**: `UserPromptSubmit` calls the same script with the harness's JSON
  payload on stdin (`session_id`, `transcript_path`, `cwd`, `prompt`, ...).
  The hook always exits 0 — it must never break a user turn.
- **Idempotence marker**: `~/.claude/projects/<slug>/<session-id>.named`. The
  hook does nothing if this file exists. Manual invocation ignores it.
- **Title derivation**: strip lead-in phrases (`so`, `please`, `can you`,
  `i want to`, `let's`, ...), take the first sentence, keep up to 7
  alphanumeric words, kebab-join them, cap at 60 chars. Falls back to
  `untitled-<uuid-prefix>` when the first prompt is too short or empty.

## Manual override

The manual form is the override path when:
- The hook already named the conversation and you want a better name —
  `/auto-name-conversation a-better-name`.
- The hook misfired before you typed your real first prompt — re-run with
  no args to re-derive from the now-existing prompt content.

## Notes / tradeoffs

- **Live-display caveat**: appending to the JSONL is the only stable way to
  set a title, but Claude Code's UI may cache the in-session title for the
  current session. The new title is reliably visible from the next session
  start onward. If you need it visible NOW, the script will still have
  written the record — just close + reopen the session.
- **"Already named?" check**: the script reads the JSONL for an existing
  `custom-title` record. If one is found and you didn't pass an explicit
  name, the script touches the marker and exits — so you won't overwrite
  a title you (or Claude Code itself) set earlier.
- **One run per session via the marker**: if you'd prefer the hook to keep
  re-deriving until it gets a better prompt, delete
  `~/.claude/projects/<slug>/<session-id>.named` and let the next turn
  re-run. The manual form (`/auto-name-conversation`) ignores the marker.
- **Failure mode**: every failure path in hook mode is silent + exit-0. The
  script never breaks the user's turn even if the JSONL is missing,
  unreadable, or has unexpected fields.

## Wiring

The hook entry is registered in `~/.claude/settings.json` under
`hooks.UserPromptSubmit`:

```jsonc
{
  "type": "command",
  "command": "$HOME/.claude/skills/auto-name-conversation/bin/auto-name-conversation"
}
```

It is additive — it runs alongside the existing `check-no-tts-marker.sh`
hook and does not replace it.
