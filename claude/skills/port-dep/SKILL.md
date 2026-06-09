---
name: port-dep
description: Incorporate a now-MERGED teammate dependency into a stacked/build-ahead story when a clean rebase is impossible — the "manual port" that /check-deps flags as `ingest = manual-port`. Use when the dependency story has merged to the integration branch but your build-ahead used a DIFFERENT structure than what shipped, so `git rebase --onto` conflicts (renamed/replaced files) or silently empties your story commit. It re-points your branch onto the real merged code (authoritative base, never overwritten), classifies your story's files into NEW (drop-in) / SHARED (hand-merge additive) / DIVERGENT (re-implement onto the merged replacement), applies each bucket, then builds + unit-tests. Triggers on `/port-dep <story-id>`, "incorporate the merged dependency", "port our work onto the merged dep", "manual port", "rebase is impossible, reimplement on the merged code", "the dep merged with a different structure". NOT /check-deps (that DETECTS readiness + auto-rebases the clean ones); this EXECUTES the messy manual port /check-deps hands off. NOT a fresh feature build.
allowed-tools: Bash, Read, Edit, Write
---

# /port-dep — incorporate a merged dependency into a stacked story (manual port)

`/check-deps` detects when a dependency is ready and auto-rebases the *clean* ones. When it
instead returns `ingest = manual-port` — the dependency merged but your build-ahead's structure
diverged from what shipped, so a rebase conflicts or empties your story commit — **this skill
executes that port.**

The one inviolable rule (the failure mode this skill exists to prevent):

> **The merged dependency's code on the integration branch is AUTHORITATIVE. We layer our
> story's delta ON TOP of it. We NEVER overwrite the dependency's merged files with our obsolete
> speculative versions.**

## Configure for your project (placeholders used below)

| Placeholder | Meaning |
|---|---|
| `<TRACKER>` | the work-item source + how to read an item's linked PRs |
| `<MAIN_BRANCH>` | the integration branch the dependency merged into (e.g. `origin/develop` / `origin/main`) |
| `<WORKTREE>` | a worktree path, e.g. `<REPO_ROOT>/worktrees/<story-id>/<repo>` |
| `<STORY_COMMIT_PREFIX>` | the convention labeling your own commits (e.g. `feat(<story-id>)`) |
| `<BUILD_TEST>` | the per-repo build + unit-test commands (the pre-push gate) |

## Arguments

- `/port-dep <story-id>` — port that story onto its now-merged dependency.
- `help` / `--help` / `-h` / `?` — print this description + Arguments and stop.

## Preconditions

- The dependency PR(s) are **Completed** (verify by story id via the work-item PR artifact
  links — never by author/assignee; ownership changes hands).
- Your story branch carries: speculative dep commits (the base to drop) + your story commits
  (`<STORY_COMMIT_PREFIX>`), and a backup tag exists
  (`<story>-<repo>-prerebase-backup-<date>` — `/check-deps` makes it; if not, tag now).

## Procedure (per repo the story spans)

### 1. Triage your story's files against the merged base
Run the classifier (mutates nothing):
```bash
python3 ~/.claude/skills/port-dep/bin/classify-port.py \
  --worktree <WORKTREE> \
  --base <speculative-boundary-sha>   # tip of the dep commits we DROP \
  --tip  <our-story-branch> \
  --main <MAIN_BRANCH>
```
It buckets every changed file into:
- **NEW_dropin** — doesn't exist on the integration branch → pure add.
- **SHARED_handmerge** — exists on the integration branch (barrels/index files, DI registries,
  query-key maps, route tables, registries) → our lines merge IN.
- **DIVERGENT_reimplement** — we modified a file the merged dep renamed/replaced → re-implement
  our logic onto the real replacement surface.

### 2. Re-point the branch onto the real merged code
`git -C <WORKTREE> fetch origin -q` then `git -C <WORKTREE> reset --hard <MAIN_BRANCH>`. The
backup tag still holds every original file — that's our source for steps 3–5.

### 3. NEW → drop in verbatim
For each NEW_dropin path: `git -C <WORKTREE> checkout <backup-tag> -- <path>`. These don't exist
on the integration branch, so this overwrites nothing of the dependency's.

### 4. SHARED → hand-merge our additions INTO the real file
For each SHARED_handmerge file, open the integration branch's **real** version and **insert only
our additive lines** (the import, the DI registration line, the barrel `export`, the query-key
entry, the route entry) at the right spot — typically right after the dependency's own analogous
line. Diff our original (`git show <backup-tag>:<path>`) to see exactly what we added;
transplant just those lines. **Never** `git checkout` our version of a SHARED file — that
clobbers the dependency.

### 5. DIVERGENT → re-implement onto the merged replacement
For each DIVERGENT file, read our original (`git show <backup-tag>:<path>`) to recover the
*intent/logic*, read the merged replacement surface on the integration branch, and re-apply the
logic there. (Example: our editable-cell logic lived in our speculative `management-grid`
component; the merged dependency replaced it with a `management-cell` + `-columns` split, so the
cell editing is re-implemented onto those.)

### 6. Reconcile types + build + test
- Fix namespace/type drift: our new files referenced our speculative versions of the dep's
  types; re-point them at the **real** merged types (read the dep's merged entity/DTO/hook and
  match its shape, base classes, constructors, keys).
- Don't add an import/`using` that duplicates global imports / existing barrels.
- **Build + unit-test** (`<BUILD_TEST>`). A green speculative base does not imply a green real
  base; the dep's real contract may differ from our stand-in.
- **Empty-commit guard** still applies: after staging, confirm our story changes are actually
  present (non-empty diff vs the integration branch) — a port that nets zero changes means our
  work was silently absorbed/lost; investigate, don't call it done.

### 7. Report (do NOT commit/push/PR)
Per repo: build result, test counts, the three bucket lists, every place our code had to change
to fit the real dep types, and an explicit confirmation that **no dependency-owned file was
overwritten** (only NEW added + SHARED additively edited + DIVERGENT re-implemented). Leave PR
opening to the human (one-story gate + human publish step).

## Guardrails
- **Authoritative base = the merged dep on the integration branch.** Layer on top; never
  overwrite.
- **Backup tag is the source of truth for our originals** — reset is safe because the tag
  preserves everything.
- **Parallelize across repos** (one agent per repo) when the story spans several, but pin the
  cross-repo contract (endpoint route + DTO field names) first so the UI and backend ports stay
  in sync.
- **NEW vs SHARED is decided by existence on the integration branch, not by git's A/M status** —
  a file git calls "Modified" that is absent on the integration branch is DIVERGENT (its real
  twin was renamed), not a conflict to force.
- **Help mode.** If the argument is `help`/`--help`/`-h`/`?`, print this description + Arguments
  instead of executing.

Sibling of `/check-deps` (detection + auto-rebase). This is the execute arm for its
`manual-port` verdict. See `methodology/stacked-worktree-dependencies.md` for the principle.
