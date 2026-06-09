---
name: sprint-pulse
description: "Personal resume-reconciliation for a batch / multi-story workflow. Reads the workflow backbone JSON, batch-re-checks every in-flight item's live tracker state (parent state/assignee + child-task activity + dependency predecessors), applies the eligibility gate, classifies each item (available / in-review / held / blocked / dropped / excluded), reconciles the backbone JSON + checkpoint memory + memory index, and surfaces the gate-clear available set plus any decisions. Triggers on `/sprint-pulse`, `/sprint-pulse <N>`, \"pulse the work\", \"re-check the state\", \"what's actually available\", \"reconcile the backbone\". NOT the per-item phase orchestrator and NOT a single-item verify."
allowed-tools: Bash, Read, Edit, Write, ToolSearch
---

# /sprint-pulse — batch-workflow resume reconciliation (personal)

A read-mostly ritual that answers one question on every resume: **given live tracker state
right now, what is genuinely available to work, and what changed since the last checkpoint?** It
does the bookkeeping the per-item orchestrator assumes is already done — it never opens PRs,
never advances an item's implement phase, never edits product code. Output is a classified
status board + a synced backbone, so the human (or the orchestrator) can act.

This is the formalization of the manual resume reconciliation done across a batch of work. It
complements the per-item phase orchestrator; it does not replace it.

## Configure for your project (placeholders used below)

| Placeholder | Meaning |
|---|---|
| `<TRACKER>` | the work-item source (issue tracker / project board) + how to batch-fetch items, their child tasks, and PR state |
| `<BACKBONE>` | the workflow backbone JSON (per-item phases/branches/PRs/evidence/blockers) |
| `<STATE_DIR>` | where the backbone + checkpoint memory live |
| `<MAIN_BRANCH>` | the integration branch (e.g. `develop` / `main`) |
| `<EXCLUDED_OWNER>` | a teammate whose items you never work (a hard exclusion role) |
| `<NEW_STATE>` | the tracker state meaning "not yet started" |

## Arguments
- `<N>` — batch/iteration number. Optional; if omitted, infer from the most recent backbone
  JSON in `<STATE_DIR>` (highest N / newest mtime).
- `help` / `--help` / `-h` / `?` — print this skill's description + Arguments and stop.

## The eligibility gate (authoritative)
An item is **AVAILABLE** only when ALL hold:
1. Parent state == `<NEW_STATE>` (not Active/Resolved/Closed).
2. Parent not assigned to `<EXCLUDED_OWNER>` (HARD, any state).
3. **No child task in an *Active* state.** (New child tasks are fine — even freshly tasked-out,
   even with QA/review-scaffold tasks pre-assigned to teammates. **Mobilization ≠ a gate; only
   active *tasks* are.**)
4. No hard dependency on an unfinished/Active predecessor item (that's a dependency block, not
   mobilization).

Otherwise classify as: **in-review** (open PRs awaiting approval), **held** (PR-ready but
user-paused or waiting its review turn — one-story-PRs-at-a-time), **blocked**
(fixture/design-question/dependency), **dropped** (went Active under a teammate after you built
it), or **excluded** (`<EXCLUDED_OWNER>` / not-your-code).

## Steps

### 1. Load the backbone
Read `<BACKBONE>`. This is the source of truth for per-item phases/branches/PRs/evidence/
blockers. Never drop an already-completed phase when writing back (read-modify-write).

### 2. Batch re-check live tracker state (one round-trip each, parallelize)
Load the tracker tools, then in one parallel batch:
- Batch-fetch all item IDs → state, assignee, title. Catches ownership flips.
- For any item whose availability hinges on child-task activity, fetch it with relations
  expanded → fetch child task states via a second batch (filter to tasks, look for *Active*).
  Also note any predecessor/dependency link to an *Active* item.
- For each **in-review** item, fetch its PR (status, mergeStatus, isDraft, autoComplete) + its
  active (unresolved) review threads = the productive work the one-story gate allows.
- **Stacked-dependency tracking.** For any item whose state records a stacked dependency
  (`stackedOn`: dependency item id + PR id + branch), re-check that dependency's PR:
  - **Merged** → flag REBASE-NOW: fetch the integration branch + rebase the dependent branch
    onto it (dependency files drop out; pick up the final merged shape), re-run the pre-push
    gate. The dependent PR becomes openable (subject to the one-story slot). *(Hand the actual
    rebase to `/check-deps`; if the structure diverged, to `/port-dep`.)*
  - **Branch moved** (new commits on the dependency branch since you based on it) → flag
    RE-FETCH+REBASE the stack onto the update; reconcile contract drift.
  - **Still open, unchanged** → no action; report it's still stacked + held.
  Never let a stacked item rot on a stale base — surface the rebase as a concrete action in the
  report.

### 3. Classify + diff
For each item, compute its class from the eligibility gate against live state, and **diff vs the
backbone**. Flag every change explicitly: ownership flips, newly-active child tasks, PRs that
merged (frees the review slot), new review threads, resolved blockers, new dependencies.
Ownership flips on an item *you already built* are a human decision (drop vs contest) — surface,
don't auto-decide.

### 4. Reconcile (read-modify-write all three)
- **Backbone JSON**: update `updatedAt`, the top `note` (one-paragraph resume summary), and each
  changed item's `status`/`blocker`/notes. Preserve completed phases.
- **Checkpoint memory**: keep the authoritative resume backbone header in sync.
- **Memory index** line for the checkpoint: one line, current classification.

### 5. Report
Emit a compact table (item | class | live state | action) + a plain-language bottom line: what's
gate-clear-available, what's gated on a merge, what needs a human call. If the available set is
empty, say so — do not manufacture work. End by pointing at the next concrete action (usually: a
specific orchestrator invocation for an available item, or "wait for PR #N to merge").

## Notes
- **Never** opens/publishes a PR, advances implement, or edits product code — pure
  reconciliation + classification. Acting on the result is the orchestrator's job.
- Personal-only skill (lives in `~/.claude/skills/`), not checked into any project repo.
- Honors all standing gates: one-story-PRs-at-a-time, the `<EXCLUDED_OWNER>` exclusion, the
  mobilization-is-not-a-gate refinement, and the dependency-predecessor blocker.
- **Help mode.** If the argument is `help`/`--help`/`-h`/`?`, print this skill's description and
  Arguments instead of executing.

See `methodology/stacked-worktree-dependencies.md` for the active-tracking principle the
stacked-dependency step mechanizes; `/check-deps` and `/port-dep` execute the rebases this sweep
only flags.
