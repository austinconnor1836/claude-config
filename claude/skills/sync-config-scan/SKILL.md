---
name: sync-config-scan
description: "Scan ~/.claude/ for skills + principles docs that exist locally but have NO counterpart in the portable claude-config repo, so nothing you've built drifts out of sync over time. MVP scope: detects NEW files only — drift on already-ported files is intentionally not covered (the generalized form rewrites content, so byte-diff is noisy). Emits a copy-paste-ready `/generalize-config <path>` per NEW row. Triggers on `/sync-config-scan`, `/scan-config`, 'what skills do I have that aren't in claude-config yet?', 'find unported skills', 'sync the configs', 'audit my claude config against claude-config'. NOT a porter (that's /generalize-config) and NOT a drift detector for already-ported files."
allowed-tools: Bash
---

# /sync-config-scan — find local Claude config that hasn't been ported yet

Walks `~/.claude/skills/` and `~/.claude/CLAUDE.md`, cross-references each entry against the
`claude-config` repo's mirror layout (`claude/skills/<name>/SKILL.md` and
`claude/CLAUDE.md` / `methodology/engineering-principles.md`), and reports anything that
exists locally with **no counterpart yet**. Pair with [`/generalize-config`](../generalize-config/SKILL.md)
to do the actual port.

The MVP is **NEW-only**: a file with a same-named counterpart is reported `IN-SYNC` even if
the contents have drifted. The rationale is in [`methodology/sync-config-scan.md`](#tradeoffs)
(short version: `generalize-config` rewrites the file, so byte-diff against the generalized
version produces too much noise to be useful without a per-skill content-hash stamp). That
upgrade is described under "Future" below.

## Arguments

`/sync-config-scan [option]`

- **(none)** — run the scan with defaults and print the NEW-rows table.
- **`--include-in-sync`** — also list rows already covered, for verification.
- **`--config-repo <path>`** — override the claude-config repo path. Default reads the
  `CLAUDE_CONFIG_REPO` env var, falling back to `$HOME/Developer/claude-config`.
- **`help` / `--help` / `-h` / `?`** — print this description + Arguments and stop.

## How to run

1. Parse args from the user's invocation.
2. Run the scan script:
   ```bash
   ~/.claude/skills/sync-config-scan/bin/scan.sh [--include-in-sync] [--config-repo <path>]
   ```
3. The script prints a table; relay its output verbatim. Don't add commentary unless the
   user asks for it — the table is the answer.

## What's scanned

| Source | Counterpart in claude-config |
| --- | --- |
| `~/.claude/skills/<name>/SKILL.md` | `claude/skills/<name>/SKILL.md` |
| `~/.claude/CLAUDE.md` | `claude/CLAUDE.md` |

## What's deliberately skipped

- **`*.bak-*` and `*.bak`** — backup snapshots of older skill versions, not real candidates.
- **Plugin skills** under `~/.claude/plugins/` — those have their own distribution path.
- **`~/.claude/projects/<slug>/memory/*`** — per-project memories are not portable; the
  reusable *patterns* in them belong in `methodology/`, but spotting which is patterns vs
  noise is `/generalize-config`'s job, not this scanner's.
- **`settings.json` / `settings.local.json`** — environment-specific config (paths, hook
  command lines). Covered by `/update-config`, not portable as-is.

## Output shape

A markdown table, one row per scanned source:

```
| Source | Status | Action |
| --- | --- | --- |
| ~/.claude/skills/foo/SKILL.md | NEW | /generalize-config ~/.claude/skills/foo |
| ~/.claude/skills/bar/SKILL.md | IN-SYNC | — |
| ~/.claude/CLAUDE.md | IN-SYNC | — |
```

When `--include-in-sync` is omitted, IN-SYNC rows are suppressed and a count is shown
instead.

## Tradeoffs (why MVP is NEW-only)

`/generalize-config` intentionally rewrites the file — scrubs project nouns, anonymizes
provenance, restructures into the methodology pattern. The byte content of
`~/.claude/skills/foo/SKILL.md` vs `claude/skills/foo/SKILL.md` will never match after a
port, by design. So `diff` reports false drift on every file.

Correct drift detection requires a per-file marker (e.g. a `last-synced-from:` frontmatter
field on the generalized version, holding the SHA of the local source at port time). The
scanner could then say "the local source has changed since the last port — consider
re-running." That's a real feature, but it requires modifying `/generalize-config` to write
the stamp during the port, and back-stamping every already-ported skill — too much for v1.

For now, NEW-only handles the common case (a skill you built last month and forgot to port)
and the IN-SYNC label is a soft signal — "this name exists in both places; sanity-check it
manually if you suspect drift."

## Future

- **Drift detection via `last-synced-from:` stamp** — see Tradeoffs above.
- **Scan per-project `.claude/skills/`** — currently scopes to user-global only. For
  project-local skills the convention from `/generalize-config` is "extract the reusable
  pattern, leave the project-bound op behind," so a scanner would need to surface them
  separately as "consider whether the pattern is portable."
- **Auto-batch `/generalize-config` on the NEW list** — once accuracy is trusted, this
  could become a one-shot "port everything that's new" command. Not before manual review
  on a few runs, though — premature automation here ports junk.
