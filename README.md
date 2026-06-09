# claude-config

Portable, project-agnostic Claude Code configuration — the *intelligence* (skills, harness
hooks, engineering methodology) extracted from a heavily project-specific setup, with all
client/stack-specific operations stripped out.

Clone this on any machine and run `install.sh` to wire it into `~/.claude`.

## What's in here

```
claude/          # mirrors ~/.claude — the files Claude Code actually loads
  CLAUDE.md      #   global instructions (generic engineering conventions + memory system)
  settings.json  #   harness settings + hook wiring (secrets stripped; installed only if absent)
  skills/        #   project-agnostic skills (one dir per skill, each with SKILL.md)
  commands/      #   generic slash commands
  hooks/         #   harness hook scripts (e.g. the TTS read-back pipeline)
  bin/           #   helper binaries the skills shell out to
methodology/     # design docs: the WHY behind the Tier-2 skills (verify-with-evidence,
                 #   codify-routing, grill, conventions-audit, the spec-driven workflow…)
memory/          # the memory SYSTEM (format + index convention) as a template — no content
githooks/        # pre-commit leakage guard (blocks any commit reintroducing project tokens)
```

## Keeping it clean + growing it

- **`claude/skills/generalize-config`** is the skill that *produces* this repo: point it at a
  project-coupled Claude file and it extracts the principle, scrubs the specifics, and writes
  the agnostic skill + methodology doc. Use it whenever new intelligence appears on a source
  machine.
- **`githooks/pre-commit`** is the backstop: every commit is scanned for unambiguous
  project-specific tokens and blocked if any leak in. `install.sh` arms it
  (`git config core.hooksPath githooks`). Extend its denylist via a `.config-denylist` file;
  mark an intentional line with a trailing `# config-allow`.

The split is deliberate: `claude/skills/<x>` is the runnable, parameterized implementation;
`methodology/<x>.md` is the transferable principle it encodes. Read the doc to understand it,
run the skill to use it.

## Install

```bash
git clone <your-remote> ~/source/repos/claude-config
cd ~/source/repos/claude-config
./install.sh           # symlink everything into ~/.claude (default)
./install.sh --copy    # copy instead of symlink (no auto-sync, manual re-copy after edits)
./install.sh --dry-run # print what it would do, change nothing
```

Symlink mode keeps `~/.claude/...` pointing at the files in this repo, so edits are
version-controlled in one place and `git pull` on another machine updates them live.
Copy mode duplicates the files (simpler, but the repo and `~/.claude` then drift apart).

Existing non-symlink files at a target path are backed up to `<name>.bak-<timestamp>`
before being replaced. `settings.json` is special-cased: it is installed only if you
don't already have one, because it carries per-machine state — otherwise the installer
prints the keys to merge by hand.

## What was intentionally LEFT OUT

- **Secrets** — auth tokens, API keys (TTS/OpenAI), tracker bearer tokens, webhooks.
  These live in your keychain/env, never in this repo. See `methodology/SETUP.md`.
- **Project-specific ops** — anything wired to a particular stack (database firewalls,
  service start/stop, deploy/release, work-item tracker actions, app-specific seeders).
- **Memory CONTENT** — the format/index convention is here; the facts are not (they're
  about a specific codebase).

## External dependencies

Some skills shell out to tools that must exist on the new machine. See
`methodology/SETUP.md` for the full list (git, gh, ffmpeg, a test runner, etc.).
