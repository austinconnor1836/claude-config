---
name: restart-session
description: Cleanly stop the current Claude Code conversation, save a "how to resume" memory pointer, and (optionally, via a one-time shell wrapper) auto-relaunch Claude with `--resume <session-id>` so the same thread picks up where it left off. Use when the context window is filling, when switching models mid-task, or when a clean reset is wanted without losing the thread. The action-completing twin of `/checkpoint` — checkpoint SAVES the marker, restart-session SAVES the marker AND triggers the actual restart. Triggers on `/restart-session`, `/restart-session <reason>`, `/restart-session install-wrapper`, `/restart-session status`, "restart this session", "context window is getting full, restart", "save and relaunch", "switch model mid-task".
allowed-tools: Bash, Read, Write, Edit
---

# /restart-session

Stop the current Claude conversation cleanly, drop a resume pointer in project memory, and relaunch Claude so the same JSONL thread resumes — same context, same files, but a fresh model run.

## Sibling skills — when to use which

| Skill | What it does | When |
|---|---|---|
| `/checkpoint` | Saves a memory pointer to this JSONL thread. **Does not restart.** | You're walking away. Future-you may or may not come back. |
| `/handoff` | Writes a self-contained brief for a **fresh** chat (zero context). | A different agent / new chat picks up; the JSONL gets abandoned. |
| `/save-session` | End-of-session hygiene + per-project summary doc. Pre-`/clear`. | The session is OVER. You're going to `/clear`. |
| `/restart-session` (this) | Saves the resume pointer **AND** triggers an actual relaunch of `claude --resume <uuid>` in this same terminal. | Context is filling / model swap / clean reset — but you want to keep going on the same thread immediately. |

This skill is the action-completing twin of `/checkpoint`. Internally it does the same memory-write that `/checkpoint` does (richer body with the resume command + 2-3 sentence pickup), then layers the restart trigger on top.

## Arguments

- `/restart-session` — save resume memory, write `~/.claude/.last-restart-command`, print instructions for the user to type `/exit` and paste the relaunch command. Default approach (works without setup).
- `/restart-session <reason>` — same, with `Restart reason: <reason>` appended to the memory body. Useful future archaeology.
- `/restart-session install-wrapper` — install a `cclaude` shell function in fish + zsh + bash rc files so that next time the user runs `cclaude`, restarts happen automatically (the user just types `/exit` and the wrapper relaunches).
- `/restart-session status` — show the last restart attempt, whether the wrapper actually fired, and whether the wrapper is installed.
- `help` / `--help` / `-h` / `?` — print this skill's description + Arguments and stop.

## The hard problem

Claude can't kill itself from inside a tool call. Three approaches:

- **A. Print instructions** (always works, zero setup) — default.
- **B. Shell wrapper** (`cclaude`) — user opts in once with `install-wrapper`. After that, the skill drops a flag file and the wrapper auto-relaunches when the user `/exit`s.
- **C. AppleScript keystroke injection** — rejected as too fragile.

We ship **A as the default** and **B as opt-in**. Detection: if `~/.claude/.restart-wrapper-installed` exists, the skill prefers the wrapper path (sets the flag file and tells the user just to `/exit`); otherwise it falls back to the copy-paste path.

## Steps

### 1. Help short-circuit

If `$ARGS` (case-insensitive, trimmed) matches `help`, `--help`, `-h`, or `?`, print the description and the Arguments section and stop.

### 2. Dispatch to bin/restart.sh

The Bash glue is small. Invoke:

```bash
bash ~/.claude/skills/restart-session/bin/restart.sh "$@"
```

The script handles all subcommands (`install-wrapper`, `status`, bare invocation with optional `<reason>`).

### 3. Compose the resume-pickup summary YOURSELF before invoking the script

Before running `restart.sh`, derive a 2-3 sentence pickup summary describing:

- **What we were doing** — the current task in one line.
- **Where we are** — last concrete action (file edited, agent running, PR opened).
- **What to do next on resume** — the exact pickup command/question.

Pass this summary via the `--summary` flag so it lands in the memory body:

```bash
bash ~/.claude/skills/restart-session/bin/restart.sh \
  --summary "We were mid-build on the restart-session skill. Just finished the SKILL.md draft. On resume, run the validation tests in bin/restart.sh." \
  ${REASON:+--reason "$REASON"}
```

You write this — never ask the user. The whole point is they don't want to think; they want to keep going.

### 4. Print the user-facing instructions exactly as the script emitted them

The script outputs both the memory file path and the next-action instructions. Reply with **exactly** what it printed — short, no extra commentary, no recap of the body.

## Idempotence

If a `restart-resume-*` memory file in the current project's memory dir was modified in the last 30 minutes, UPDATE it in place rather than creating a new one. The script handles this — pass the same session UUID and it finds the existing file.

## What gets written to memory

Filename: `restart_resume_<short-uuid>.md` under `~/.claude/projects/<project-slug>/memory/`.

Frontmatter:

```markdown
---
name: restart-resume-<short-uuid>
description: Resume pointer — session restarted on <YYYY-MM-DD HH:MM>
metadata:
  type: project
---
```

Body includes:

- Session UUID + JSONL path
- The exact resume command: `claude --resume <uuid>`
- A 2-3 sentence pickup summary (composed by Claude, passed via `--summary`)
- Optional `Restart reason:` line
- "Manual pickup" instructions for a fresh-chat fallback

A pointer line is appended to the project's `MEMORY.md` under a `## Restart pointers` section.

## What gets written to disk

- `~/.claude/.last-restart-command` — single-line: `claude --resume <uuid>`. The user pastes/runs this after `/exit`.
- `~/.claude/.restart-target` — same UUID, single line. The wrapper reads this.
- `~/.claude/.restart-pending` — empty marker file. Wrapper deletes this after firing.
- `~/.claude/.restart-history.log` — append-only log: `<ISO ts>\t<uuid>\t<reason>` for the `status` subcommand.

## Project-slug convention (important)

The slug for `~/.claude/projects/` is the cwd path with **both `/` and `.` replaced by `-`**.

`/Users/austin/Developer/polemicyst/polemicyst.com` → `-Users-austin-Developer-polemicyst-polemicyst-com`.

Decoding is lossy (you can't tell `foo.bar/baz` from `foo/bar.baz` from the slug). The script reads `$PWD` directly and never tries to decode a slug.

## Session UUID source of truth

In priority order:

1. `$CLAUDE_CODE_SESSION_ID` env var — set by Claude Code 2.x. **Preferred.**
2. Most recently modified `~/.claude/projects/<slug>/*.jsonl` — fallback for older builds.

If neither works, the script halts with a clear error.

## Guardrails

- **Don't ask the user what to write in memory.** They're restarting — compose the pickup summary from conversation context yourself.
- **Don't include secrets** in the memory body.
- **Don't restart trivially.** If the conversation has no in-flight work (just finished a Q&A), say so and suggest `/checkpoint` instead — restarting an empty thread is noise.
- **Don't touch other agents' worktrees.** The slug is derived from `$PWD`; don't traverse up.
- **The skill never kills the parent claude process.** It only prepares state and prints instructions. The user is in control of the actual `/exit`.

## Notes

- Confirmed on this Mac: `CLAUDE_CODE_SESSION_ID` is set by Claude Code 2.1.x.
- Confirmed: `claude --resume <uuid>` resumes the existing JSONL (per `claude --help`).
- The wrapper function name is `cclaude` (chosen to avoid colliding with the official `claude` binary).
- The wrapper only auto-resumes once per restart — it deletes `.restart-pending` after firing, so an unrelated future `/exit` doesn't unexpectedly relaunch.
