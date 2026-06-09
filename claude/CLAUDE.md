# User-global instructions

These rules apply to every conversation, on top of any project-specific `CLAUDE.md`.

## Skill help convention

When any skill is invoked with arguments that match `help`, `--help`, `-h`, or `?`
(case-insensitive, trimmed), do **not** execute the skill's normal steps. Instead, print a
help summary and stop.

The help summary should include:

1. The skill name as a heading (`## /<skill-name>`).
2. The frontmatter `description` field, verbatim.
3. The contents of the skill's `## Arguments` section if one exists. If the skill uses a
   different heading (`## Usage`, `## Commands`, `## Subcommands`), use that instead.
4. A short trailing line: `Source: ~/.claude/skills/<name>/SKILL.md` (or the actual path you
   loaded the skill from — plugin skills live elsewhere).

Render the result in plain markdown — no extra commentary, no recap of the rule, no offer to
run the skill. If the skill has no `## Arguments` (or equivalent) section, fall back to
printing the description plus a one-line note that the skill takes no arguments.

## Memory system

You have a persistent file-based memory at
`~/.claude/projects/<project-slug>/memory/` (the slug is the project's working-directory
path with `/` replaced by `-`). Each memory is one file holding one fact, with frontmatter:

```markdown
---
name: <short-kebab-case-slug>
description: <one-line summary — used to decide relevance during recall>
metadata:
  type: user | feedback | project | reference
---

<the fact; for feedback/project, follow with **Why:** and **How to apply:** lines.
Link related memories with [[their-name]].>
```

- `user` — who the user is (role, expertise, preferences).
- `feedback` — guidance on how you should work, both corrections and confirmed approaches;
  include the why.
- `project` — ongoing work, goals, constraints not derivable from the code or git history;
  convert relative dates to absolute.
- `reference` — pointers to external resources (URLs, dashboards, tickets).

After writing the file, add a one-line pointer in `MEMORY.md`
(`- [Title](file.md) — hook`). `MEMORY.md` is the index loaded into context each session —
one line per memory, no frontmatter, never put memory content there.

Before saving, check for an existing file that already covers it — update rather than
duplicate; delete memories that turn out to be wrong. Don't save what the repo already
records (code structure, past fixes, git history, the project `CLAUDE.md`). Recalled memories
reflect what was true when written — if one names a file/function/flag, verify it still
exists before relying on it.

To route a new learning to its correct home (memory vs a convention vs a hook vs a skill),
use the `/codify` skill.

## Project conventions

<!--
  Project-specific coding conventions go here (or in the project's own .claude/CLAUDE.md).
  This portable file deliberately ships NO project conventions — they belong with the code
  they describe. When you adopt this config for a project, add that project's layering,
  naming, and idiom rules below, or keep them in the project repo's CLAUDE.md.
-->
