# The memory system (template, not content)

This directory documents the file-based memory *convention* — the format and the index — so
you can stand it up for a new project. It deliberately ships **no actual memories**: those are
facts about a specific codebase and don't transfer.

## How it works

Claude reads memory from `~/.claude/projects/<project-slug>/memory/`, where `<project-slug>`
is the project's working-directory path with every `/` replaced by `-` (e.g.
`/Users/you/src/app` → `-Users-you-src-app`). That path is **not** in this repo and is
**not** symlinked by `install.sh` — memory is per-project and per-machine by design.

To start a project's memory:

```bash
SLUG=$(echo "$PWD" | sed 's|/|-|g')
mkdir -p "$HOME/.claude/projects/$SLUG/memory"
cp ~/source/repos/claude-config/memory/MEMORY.template.md \
   "$HOME/.claude/projects/$SLUG/memory/MEMORY.md"
```

Then let `/codify` and the normal memory rules (see `claude/CLAUDE.md`) populate it.

## The two pieces

- **`MEMORY.md`** — the index, loaded into context every session. One line per memory:
  `- [Title](file.md) — one-line hook`. Grouped under `##` section headings. Never put memory
  *content* here — only pointers.
- **`<slug>.md`** — one fact per file, with frontmatter (`name`, `description`,
  `metadata.type`) and a body. `feedback`/`project` facts add `**Why:**` / `**How to apply:**`
  lines. Cross-link with `[[other-memory-name]]`.

Keep `MEMORY.md` small (index entries one line, under ~200 chars). When it grows past a couple
hundred lines, the detail belongs in the topic files, not the index.
