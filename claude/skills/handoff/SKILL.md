---
name: handoff
description: Write a self-contained briefing for handing this conversation off to a fresh Claude session (or another agent). Pocock-style — terse, scannable, the reader has zero context and must pick up cold. Triggers on "/handoff", "hand this off", "hand this conversation off", "brief the next session", "make a handoff doc", "write a handoff", "pass this to another chat". NOT for pausing-and-resuming-this-same-thread — that's `/checkpoint`.
allowed-tools: Bash, Read, Write, Edit
---

# /handoff

Write a self-contained briefing for the next Claude session (or another agent) to pick up this conversation cold.

Distinct from its sibling:

| Skill | Purpose | Reader |
|---|---|---|
| `/checkpoint` | Save a resume-here marker for **this same JSONL thread** | Future you, replaying this conversation |
| `/handoff` (this skill) | Self-contained brief for a **fresh chat** | A new agent with zero context |

## Arguments

`<optional one-line context hint>` — overrides the auto-derived title if you want to steer it. Example: `/handoff focus on the partition-key bug, skip the auth tangent`.

## Steps

### 1. Locate the project memory dir and the current conversation JSONL

```bash
SLUG=$(pwd | sed 's|/|-|g')
PROJECT_DIR="$HOME/.claude/projects/$SLUG"
HANDOFFS_DIR="$PROJECT_DIR/handoffs"
mkdir -p "$HANDOFFS_DIR"
JSONL=$(ls -t "$PROJECT_DIR"/*.jsonl 2>/dev/null | head -1)
```

If no JSONL exists, halt and tell the user the conversation file can't be located.

### 2. Compose the brief YOURSELF — don't interrogate the user

You know what happened in this conversation. The user is handing it off — they want to walk away. Draft a brief covering the sections below. Keep total length under ~60 lines. Be concrete: file paths with line numbers, work-item/issue IDs, branch names, exact pending tool calls.

**Required sections** (in this order):

- **Goal** — one line. What is the next session trying to accomplish?
- **Context** — 2-4 lines. Why does this matter? What's the surrounding system / stakeholder / deadline? Anything the reader needs to not-misread the goal.
- **Done** — bullet list. Decisions reached, code shipped, files modified, tests run. Each bullet is concrete (path:line, commit hash, PR number, exact tool result).
- **In flight** — what's mid-execution. Files partially edited, tool calls paused, an external job awaiting response. Each entry names the exact state.
- **Next** — ordered list. The concrete actions the next agent should take, in order. The first item should be unambiguous enough to start without re-reading the rest.
- **Gotchas** — things NOT to redo, paths already explored that dead-ended, constraints the next agent might miss, sibling conventions to respect. This is where you save the next session from repeating dead-end attempts.
- **Key artifacts** — branch name, PR/work-item IDs, file paths, URLs, log file paths, any external IDs the next agent will need.

**Optional sections** (include only if relevant):

- **Open questions** — anything you couldn't resolve and the user must decide.
- **Loaded context summary** — only if the conversation pulled in unusual context (mined a corpus, watched a video, loaded a large doc) that the next session can't easily re-derive.

### 3. Write the brief to disk

Filename pattern:

```
$HANDOFFS_DIR/handoff_YYYY-MM-DD_HHMMSS_{short-slug}.md
```

`{short-slug}` is 2-4 kebab-case words summarizing the goal (e.g. `verify-ac10`, `cosmos-pk-rebuild`, `rename-handoff-skill`).

Frontmatter:

```markdown
---
created: {ISO timestamp}
source_conversation: {absolute JSONL path}
short_slug: {short-slug}
---
```

Then the brief body, starting with `# Handoff: {one-line title}`.

### 4. Print the resume instructions

After writing, output:

```
Handoff written to: <absolute path>

To resume in a new chat:
  Read the handoff at <absolute path> and continue from the "Next" section.
```

Do **not** dump the brief back inline — the user asked for it on disk; they'll read it from the file. Print the file path + the one-line resume command, nothing more.

## Guardrails

- **Don't ask the user what to put in the brief.** They're handing off because they're done thinking about this thread. Compose from conversation context.
- **Don't include secrets** — tokens, PATs, MFA codes, webhook URLs, connection strings. If the next session needs a secret, name the env var or keychain entry, not the value.
- **Don't write a thin brief just to comply.** If there's no real in-flight task (e.g., a wrapped-up Q&A), tell the user there's nothing to hand off and suggest `/checkpoint` (for a marker) or no action at all. A handoff brief with empty "In flight" and "Next" is noise.
- **Don't merge with `/checkpoint`.** A handoff is **outward-facing** (assume zero context); a checkpoint is **inward-facing** (assume the JSONL will be replayed). Different reader, different shape. If the user wants both, run `/checkpoint` separately.
- **Avoid restating the conversation chronologically.** Sections are organized by *next-agent need*, not by *what happened when*. "We tried X, then Y, then Z" is not a useful brief; "Next: do Z. Gotchas: X and Y already failed because ___" is.
- **No emojis, no decorative headers.** This is read by a model and skimmed by a human under time pressure.

## Pocock-style cues

The pattern this skill follows (sometimes called "agent handoff" in the TypeScript / AI-tooling community, articulated by Matt Pocock among others) emphasizes:

1. **Self-containment over completeness.** The brief should let the next agent act without re-reading the source conversation. A pointer to the JSONL is included as a fallback, not as the primary contract.
2. **Action-first ordering.** "Next" comes before "What we tried" because the reader's first question is "what do I do?", not "what happened?".
3. **Explicit gotchas.** A handoff that doesn't warn about dead-ends costs the next session those same hours.
4. **Concrete refs over prose.** `src/foo/bar.ts:42` and `PR #1234` beat "the auth helper we discussed earlier."
5. **One-line resume command at the bottom.** The user copy-pastes it into the new chat. Keep it stable so muscle-memory builds.

See `methodology/handoff-briefing.md` for the principle behind this skill.
