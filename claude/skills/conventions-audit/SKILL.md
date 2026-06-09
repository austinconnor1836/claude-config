---
name: conventions-audit
description: "Lightweight, mid-development conventions check. Audits the changes you're holding right now (the most-recently-active worktree, or a given path) against the SAME catalog the publish gate uses — by reading the canonical SIBLING of each changed file and citing path:line. No work-item id, no PRs, no publish gate; purely informational, read-only. Triggers on `/conventions-audit`, `/audit`, \"audit my changes\", \"does this adhere to conventions\", \"conventions check\", \"is this idiomatic\". NOT the work-item-scoped publish gate and NOT a security audit."
allowed-tools: Bash, Read, Grep, Glob, Agent, Skill
---

Run a fast, read-only conventions audit on the changes you're holding RIGHT NOW — the
mid-development counterpart to the heavier, work-item-scoped publish gate. It answers one
question: *"does this adhere to the patterns, standards, and conventions of the codebase?"* —
with evidence (a canonical-sibling `path:line`), not assertion.

This skill is **read-only**: it never edits, stages, commits, pushes, or touches PRs. It
**reuses the existing check catalog** rather than inventing rules.

The methodology in `methodology/conventions-audit.md` is the durable part; the commands below
are one concrete instantiation (git worktrees + a grep-able rule catalog).

## Configure for your project (placeholders used below)

| Placeholder | Meaning |
|---|---|
| `<REPO_ROOT>` | the workspace root that contains the checkout(s) / worktrees |
| `<DEFAULT_BRANCH>` | the integration branch changes diff against (e.g. `origin/main`) |
| `<CONVENTIONS_FILE>` | the project conventions/coding-standards doc (e.g. `CLAUDE.md`, `CONTRIBUTING.md`) |
| `<PRINCIPLES_DOC>` | the engineering-principles / process-gate doc (defines the severity model) |
| `<AUDIT_CATALOG>` | the concrete, grep-able rule list the publish gate already uses |
| `<PUBLISH_GATE>` | the heavier, work-item-scoped audit that gates "ready for review" |
| `<MEMORY_DIR>` | where emergent-convention lessons live (the `feedback_*` notes) |

## Arguments

- **(no args)** — auto-detect the **most-recently-active worktree** and audit its working-tree
  changes (staged + unstaged + untracked). If that worktree has no uncommitted changes, fall
  back to its commits ahead of `<DEFAULT_BRANCH>`.
- **`<path>`** — a file or directory (absolute, or relative to a repo). Audit only the changes
  under that path, in whichever worktree contains it.
- **`--branch`** — in addition to the working tree, include all commits ahead of
  `<DEFAULT_BRANCH>` on the active worktree's branch.
- **`--worktree <id>`** — force a specific worktree instead of auto-detecting.
- **`help` / `--help` / `-h` / `?`** — print this Arguments section and stop (per the global
  skill-help convention).

## Why this exists

The heavy machinery already exists but is work-item-scoped and gates publishing:
- `<PUBLISH_GATE>` → orchestrates necessity + conventions on a change set's branches/PRs;
  needs a work-item id + open PRs; blocks the transition to "ready for review."
- `<AUDIT_CATALOG>` → the actual rule **catalog** (the numbered, grep-able checks, the
  elevated-scrutiny tier, the ACCEPTABLE whitelist).

What was missing is the *"audit what I just changed, now, before I claim it's done"* pass.
That repeated question — a reviewer asking "does this adhere?" three times in one review — is
the signal it should be a codified, repeatable check.

## Steps

### 0. Help check
If the argument (trimmed, case-insensitive) is `help`/`--help`/`-h`/`?`, print the
`## Arguments` section above and stop. Do nothing else.

### 1. Resolve the scope (which worktree, which files)

- **If `<path>` given:** resolve it, find the enclosing git working tree, and scope to changed
  files under that path.
- **If `--worktree <id>` given:** use that worktree directly.
- **Otherwise auto-detect the most-recently-active worktree.** Enumerate every candidate
  working tree under `<REPO_ROOT>` (main checkouts + each worktree), and rank by activity:
  the newest mtime among uncommitted changed/untracked files, falling back to the last commit
  time when the tree is clean. Pick the top one.

```bash
ROOT=<REPO_ROOT>
python3 - "$ROOT" <<'PY'
import os, subprocess, sys
root = sys.argv[1]
# candidate working trees: main checkouts + every worktrees/<id>/<repo>
cands = []
for d in sorted(os.listdir(root)):
    p = os.path.join(root, d)
    if os.path.isdir(os.path.join(p, '.git')) or os.path.isfile(os.path.join(p, '.git')):
        cands.append(p)
wt = os.path.join(root, 'worktrees')
if os.path.isdir(wt):
    for sid in sorted(os.listdir(wt)):
        for repo in sorted(os.listdir(os.path.join(wt, sid))):
            p = os.path.join(wt, sid, repo)
            if os.path.exists(os.path.join(p, '.git')):
                cands.append(p)

def activity(p):
    # newest mtime among uncommitted changed/untracked files; else last commit time
    try:
        out = subprocess.run(['git','-C',p,'status','--porcelain'],
                             capture_output=True, text=True, timeout=20).stdout.splitlines()
    except Exception:
        out = []
    best, dirty = 0.0, False
    for line in out:
        f = line[3:].split(' -> ')[-1].strip().strip('"')
        fp = os.path.join(p, f)
        if os.path.exists(fp):
            dirty = True
            best = max(best, os.path.getmtime(fp))
    if best == 0.0:
        try:
            ts = subprocess.run(['git','-C',p,'log','-1','--format=%ct'],
                                capture_output=True, text=True, timeout=20).stdout.strip()
            best = float(ts) if ts else 0.0
        except Exception:
            best = 0.0
    return best, dirty

ranked = sorted(((activity(p), p) for p in cands), key=lambda x: x[0][0], reverse=True)
for (ts, dirty), p in ranked[:6]:
    print(f"{ts:.0f}\t{'dirty' if dirty else 'clean'}\t{p}")
PY
```

Announce which worktree was chosen, its branch, and whether the scope is working-tree changes
or `--branch` diff. If the auto-detect is ambiguous (top two timestamps within a few seconds),
say so and show both — let the user pick rather than guess.

Enumerate the changed files: `git -C <wt> status --porcelain` (working tree) and/or
`git -C <wt> diff --name-only <DEFAULT_BRANCH>...HEAD` (with `--branch`). Skip any local-only
files the project never commits (env shims, local proxy config).

### 2. Load the catalog (single source of truth — do NOT invent rules)

Read, in this order, and treat as the rule set:
1. `<PRINCIPLES_DOC>` → the **severity model** (HARD / SOFT / ACCEPTABLE), elevated scrutiny
   for sensitive layers, and any waiver rules.
2. `<AUDIT_CATALOG>` → the concrete, numbered grep-able checks, the role taxonomy, and the
   ACCEPTABLE whitelist.
3. `<CONVENTIONS_FILE>` → the documented coding conventions (its "Common Mistakes" list is a
   HARD floor for the layers it covers).
4. Relevant `<MEMORY_DIR>` `feedback_*` notes — the emergent-convention lessons not written
   anywhere else.

### 3. Audit each changed file against its canonical sibling

The core move (see `methodology/conventions-audit.md`). For every changed file (files in the
project's high-scrutiny layer — e.g. frontend/UI — get **elevated scrutiny**: walk each
numbered rule explicitly):
1. **Find the canonical sibling(s)** — same directory, same component/role family, or the same
   pattern used elsewhere (`grep`/`glob`). Prefer a file the team clearly treats as the
   reference.
2. **Read the sibling end-to-end** (not a skim). Note the exact idiom: imports, naming, guards,
   exception types, hook/handler shape, test-mock patterns, form wiring.
3. **Compare** the changed file against it and against the catalog. For each finding, cite the
   canonical reference as `path:line` and the rule id (a catalog rule, a conventions-file
   bullet, or a principle/memory rule).
4. **Classify**: `HARD` (a principle / explicit MUST-NEVER / catalog HARD / conventions-file
   rule), `SOFT` (cleanup, doesn't block), `ACCEPTABLE` (deviation justified by a whitelisted
   authoritative source quoted verbatim).

For a large diff (≳6 files), fan out one audit subagent per file (each: read file + sibling +
catalog, return a structured verdict) and aggregate. For a small diff, do it inline.

### 4. Report

```
Conventions audit — <worktree path> (<branch>), <scope>

<file 1>
  ✅ matches: <aspect> ← <sibling path:line>
  🟥 HARD: <finding> — should be <X> per <rule id> (<sibling path:line>)
  🟨 SOFT: <finding> — <rule id>
  🟦 ACCEPTABLE: <finding> — <whitelisted source + verbatim quote>
...

Verdict: <H> HARD, <S> SOFT, <A> ACCEPTABLE across <N> files.
```

End with a one-line bottom line: **does it adhere?** If HARD findings exist, say plainly it
does not yet, and list the exact fixes. Never soften a HARD finding into a maybe.

## Guardrails

- **Read-only.** No edits, no staging, no commits, no PR calls. If the user wants fixes
  applied, that's a separate, explicit step.
- **Reuse the catalog; don't freelance.** Findings must map to a rule in the catalog
  (principles / audit catalog / conventions file / memory). A "gut feeling" with no rule is
  not a finding — at most a question.
- **Cite siblings.** Every adherence claim and every finding cites a concrete `path:line`. No
  "this is the convention" without a reference (the whole point is to stop asserting).
- **ACCEPTABLE is source-gated.** Only a whitelisted authoritative source (framework/standard
  docs) can downgrade a finding, with the guidance quoted verbatim.
- **This is not the gate.** It does not block or replace `<PUBLISH_GATE>` — that remains the
  work-item-scoped "ready for review" gate. This is the mid-dev self-check that should make
  the gate boring.
- **UX/rendered-output changes are flagged, never authorized.** If a change alters rendered
  output, surface it for explicit visual approval — don't bless a component swap on convention
  grounds alone.

## Self-check behavior (NON-NEGOTIABLE)

Run this skill on your own changes and report the verdict **before** claiming a change
"adheres", is "done", "fits the conventions", or is ready to commit/push. The user should not
have to ask "does this adhere?" — the audit is the answer, produced proactively.

## Provenance

Codified during a review in which the user asked "does this adhere to the standards and
conventions of the app?" *three times in one review* while a change iteratively converged on
the canonical sibling pattern. Each early assertion of adherence had no sibling evidence and
was wrong. The fix: a lightweight, worktree-aware, sibling-citing pass that reuses the
existing audit catalog at active-changes scope, run proactively as a self-check — so the
repeated question never has to be asked.
