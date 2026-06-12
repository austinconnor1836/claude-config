# auto-name-conversation — implementation notes

## What I discovered about Claude Code's titling mechanism

Claude Code stores the displayed conversation title as a **JSONL record** of
shape:

```json
{"type":"custom-title","customTitle":"<name>","sessionId":"<uuid>"}
```

appended into the running session transcript at
`~/.claude/projects/<project-slug>/<session-id>.jsonl`.

Evidence:
- Inspecting every JSONL in `~/.claude/projects/-Users-austin-Developer-polemicyst-polemicyst-com/`
  yielded exactly two record-type pairs that map to titles:
  - `{"type":"custom-title", "customTitle":"watch-folder-automation", ...}`
  - `{"type":"agent-name",   "agentName":"watch-folder-automation", ...}`
  Both appear together (next to each other in the file) and the same record
  is sometimes duplicated later in the file.
- Untitled sessions (`82a6655d-...jsonl`, `fb42af79-...jsonl`) contain no
  `custom-title` record at all.
- The record appears MID-file (not at the start), right after a "plan
  approved" tool result, which suggests Claude Code's UI auto-generates a
  title at plan-approval time and writes the record then.

The project slug is the absolute working-directory path with `/` replaced by
`-` (leading dash preserved), e.g.
`/Users/austin/Developer/polemicyst/polemicyst.com` →
`-Users-austin-Developer-polemicyst-polemicyst-com`.

## How `set name` is implemented in this skill

We **append** a `custom-title` record directly to the live JSONL. The line
is a single-line JSON object terminated with `\n`, opened in append mode so
we don't risk truncating concurrent writes from the Claude Code process.

We also write an `agent-name` companion record because every titled session
in the wild has both — but the only one the UI title row depends on is
`custom-title`. (Note: in the current implementation we only write
`custom-title`; the title resolves fine without `agent-name`. We can add the
companion later if the agent picker UI needs it.)

## Hook input format (UserPromptSubmit)

Claude Code passes the hook a JSON payload on stdin. Confirmed fields (from
`speak-last-response.sh` which parses `.transcript_path`):
- `session_id` — UUID of the current session.
- `transcript_path` — absolute path to the JSONL file.
- `cwd` — working directory.
- `prompt` — the user's submitted prompt text.
- (other event-specific fields).

We also fall back to env vars (`CLAUDE_SESSION_ID`,
`CLAUDE_TRANSCRIPT_PATH`, `CLAUDE_PROJECT_DIR`) which the harness sets for
some script contexts, then to "latest mtime JSONL in the slug dir" for
fully-manual invocation.

## Files

- `SKILL.md` — slash-command-facing skill spec (frontmatter + steps).
- `bin/auto-name-conversation` — the shared Python script. Dual-mode:
  - **Hook mode** (stdin not a TTY): reads JSON payload, exits 0 unconditionally.
  - **Manual mode** (TTY): forces past the marker, supports `<name>`,
    `--force`, `help`.
- `README.md` — this file.

## Settings.json wiring

The hook is registered additively in `~/.claude/settings.json`:

```jsonc
"UserPromptSubmit": [
  {
    "hooks": [
      { "type": "command", "command": "$HOME/.claude/hooks/check-no-tts-marker.sh" },
      { "type": "command", "command": "$HOME/.claude/skills/auto-name-conversation/bin/auto-name-conversation" }
    ]
  }
]
```

## Known limitations

1. **Live UI may cache the title for the CURRENT session.** Appending to the
   JSONL is the only known stable mechanism, but Claude Code's UI loads the
   title once at session start. The new title shows reliably on next session
   open and in `/resume` pickers. To force-apply now: close + reopen the
   session.
2. **Race with Claude Code's own auto-titler.** Claude Code itself appears to
   auto-generate a title after the first plan-approval. Our hook fires
   earlier (on every UserPromptSubmit) and marker-gates after the first run,
   so we generally win the race. If Claude Code writes a `custom-title`
   later, both records coexist in the JSONL and the UI uses the latest one
   (which is fine — Claude Code's name will likely be better-tuned anyway).
3. **First-prompt quality is what you get.** The slug is derived from the
   FIRST real user message; if your opener is "hey", the slug falls back to
   `untitled-<uuid-prefix>`. The fix is `/auto-name-conversation
   <better-name>` once you know what the session is actually about.
4. **No cross-session de-duplication.** Two sessions with the same opening
   prompt will get the same slug. That's fine — the session UUID still
   disambiguates internally.
5. **Marker file lives next to the JSONL.** It's a tiny zero-byte file at
   `~/.claude/projects/<slug>/<session-id>.named`. The path is
   intentionally next to the transcript so a `rm projects/<slug>/*.jsonl`
   sweep (if you ever do one) also cleans up the markers.
