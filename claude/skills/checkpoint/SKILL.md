---
name: checkpoint
description: Save a pointer to the current conversation as a project memory so a future session can resume where this one left off. Triggers on phrases like "checkpoint this", "save this conversation", "bookmark where we are", "save this thread", "I need to step away — save state", or any request to persist a resume-here marker. Captures the conversation JSONL path plus a short context note (what we were doing, what's pending, exact pause point). NOT for general note-taking — use only when the user is pausing mid-task.
allowed-tools: Bash, Read, Write, Edit
---

Save a resume-here marker for the current conversation as a project memory. Use when the user is pausing mid-task and wants to come back to this exact thread later.

## Sibling skill — `/restart-session`

`checkpoint` is **save-only** — it writes the memory pointer and stops. The user re-launches Claude later (whenever) by following the memory.

`/restart-session` is the **action-completing twin** — it does what `checkpoint` does PLUS writes restart-trigger files under `~/.claude/` AND prints (or auto-runs, via opt-in `cclaude` wrapper) the relaunch command. Use `/restart-session` when the user wants to **immediately** relaunch (context filling, model swap, clean reset mid-task). Use `checkpoint` when the pause is open-ended ("I'm walking away, may come back tomorrow").

## Steps

### 1. Locate the current project's memory directory

The project memory dir is `~/.claude/projects/{slug}/memory/` where `{slug}` is the working directory path with `/` replaced by `-`.

```bash
SLUG=$(pwd | sed 's|/|-|g')
MEMORY_DIR="$HOME/.claude/projects/$SLUG/memory"
ls "$MEMORY_DIR/MEMORY.md" 2>/dev/null || echo "No memory dir for this project — create $MEMORY_DIR first"
```

If the dir doesn't exist, create it and seed an empty `MEMORY.md`. Don't fail the skill on this.

### 2. Find the current conversation JSONL

The active conversation is the most recently modified `.jsonl` in `~/.claude/projects/{slug}/`:

```bash
ls -t "$HOME/.claude/projects/$SLUG"/*.jsonl 2>/dev/null | head -1
```

Capture the absolute path. If there are no jsonl files, stop and tell the user — something is wrong with their setup.

### 3. Compose the context note YOURSELF — don't ask the user

You are the one who knows what just happened in this conversation. Without prompting, draft a short memory body covering:

- **What we were doing** — one-line summary of the task.
- **Where we left off** — the exact pause point. Be concrete (file paths, tool calls in flight, URLs open, awaiting input from X).
- **What's already settled** — decisions, scope, env, accounts, auth — anything we don't want to re-ask next time.
- **What's still pending** — the unfinished checklist.
- **Followup worth offering** — only if there's a natural one. Skip otherwise.

Keep it under ~30 lines. The reader is future-you, with full project context but zero memory of this conversation.

### 4. Write the memory file

Filename pattern: `project_checkpoint_{short_slug}.md` where `{short_slug}` is a 2-4 word kebab-case summary of the task.

Frontmatter:
```markdown
---
name: {short title}
description: {one-line — what this checkpoint is for, so future sessions match it on intent}
type: project
---
```

Body: include the **Conversation file:** path on its own line near the top, then the context note from step 3.

### 5. Update MEMORY.md index

Add a line under the most relevant existing section, or create a "## Checkpoints" section if none fits. Format:

```markdown
- [{short title}](project_checkpoint_{short_slug}.md) — {one-line hook with the pause point}
```

Don't duplicate — if a checkpoint memory for the same task already exists, update it in place rather than adding a new one.

### 6. Confirm

Reply with the conversation file path and the memory file path. One short sentence on how to resume. Don't summarize the saved content back at the user.

## Guardrails

- **Don't ask the user what to write.** They're pausing — they want to walk away. Compose the note from conversation context.
- **Don't include secrets** — tokens, passwords, MFA codes — in the memory body.
- **Don't checkpoint trivial chats.** If the conversation has no in-flight task, tell the user there's nothing to resume and suggest a regular memory instead.
