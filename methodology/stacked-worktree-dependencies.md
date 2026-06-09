# Methodology: stacked-worktree dependencies (build-ahead + active-tracking)

> Implemented by `claude/skills/check-deps` (detect + auto-rebase), `claude/skills/port-dep`
> (execute the manual port), and `claude/skills/sprint-pulse` (periodic status sweep).

## The problem it solves

You're ready to build feature B, but B depends on a teammate's feature A that **hasn't merged
yet**. The naive options are both bad: wait idle until A lands (wasted days), or build B
against a guessed contract and rework it later. There's a third option that's strictly better
when A's code already exists *somewhere* (an open PR, a dev-complete branch): **stack B on
A's branch and build now**, then actively track A until it merges and replant B onto the real
thing.

The cost of doing this carelessly is real, though: a stacked branch silently rots on a stale
base, or a "successful" rebase quietly throws your work away, or you overwrite the teammate's
merged code with your obsolete guess. This methodology is the disciplined version that avoids
all three.

## The core principle: build-ahead on the dependency's branch

When B depends on A and A isn't merged but its code is reachable on a branch (PR open, or
dev-complete), base B's worktree on `origin/<A-branch>` in **every repo B spans**, build B
reusing A's real types, and **hold B's PR**. You get to build immediately against the actual
contract — not a guess — at the cost of an accepted, intra-repo coupling you'll undo at merge.

This is *not* the cross-package-version trap (bumping a shared library version so a downstream
build needs the upstream to merge first — that manufactures a merge-order blocker for no
payoff). Build-ahead couples at the *branch* level inside a repo you control, and the coupling
dissolves the moment A merges and you replant onto the integration branch.

If A has **no branch at all yet** (truly unstarted), you can still build B ahead on a
*speculative predecessor you author yourself* — throwaway commits standing in for A's
not-yet-existent work — provided you label your own commits unmistakably (so the detector can
later tell your work from the scaffold) and treat the scaffold as disposable.

## The standing obligation: ACTIVELY TRACK the dependency

Build-ahead is only sound if paired with active tracking. The moment A's state changes, B must
react:

| A's state change | B's required action |
|---|---|
| **A merged** (PR Completed into the integration branch) | Replant B's commits onto the integration branch, dropping the scaffold/dep commits; rebuild + retest. B's PR becomes openable. |
| **A's branch moved** (new commits since you based on it) | Re-fetch and rebase B onto the updated branch; reconcile any contract drift. |
| **A still open, unchanged** | No action — report B is still stacked + held. |

Never let a stacked branch sit on a stale base. The tracking must be **deterministic, not
eyeballed** — that's what turns "I'll remember to check" into a re-runnable skill that fires on
every resume.

## Resolve dependencies by WORK-ITEM ID, not by author

The single most important correctness rule, and the one most likely to bite:

> **Find the dependency's real state through the work item's own PR/commit artifact links —
> never by filtering PR lists by author or assignee.**

Ownership changes hands. A PR authored by one teammate gets reassigned to another; a story's
work is picked up by whoever's free. An author/assignee filter silently misses the work and you
conclude "not started" when it's already merged. Go through the work item → its linked PRs →
each PR's status.

Corollary: **an empty `git ls-remote` is NOT "no work."** A merged PR typically deletes its
source branch (`deleteSourceBranch`), so the branch is *gone* but the code is *on the
integration branch*. `git ls-remote` only catches **unmerged / pre-PR** branches; always
corroborate against the work-item PR links before declaring a dependency unstarted. Check the
PR *status* (Active / Abandoned / Completed), not just the branch's existence.

## Detection: compute a per-dependency ingest verdict

For each stacked story, in each repo it spans, after a fresh `git fetch`, classify the branch's
commits into the **scaffold/dep block** (the base to drop) and **our story block**, then emit
one verdict:

| Verdict | Meaning | Action |
|---|---|---|
| `MERGED_REBASE_MAIN` | dep PR Completed | auto-rebase: replant story commits onto the integration branch, dropping the scaffold |
| `BRANCH_MOVED_REBASE_DEP` | dep has a real remote branch with new commits | auto-rebase onto `origin/<dep-branch>` |
| `NO_SPECULATIVE` | branch already clean, just behind the base | plain forward rebase |
| `NO_CHANGE` | already current on the right base | nothing to do |
| `NO_REMOTE_DEP` | not merged + no remote branch | **still blocked** — report, don't act |
| `CANNOT_SEPARATE` | scaffold/story commits interleaved | **surface** — replant by hand |

**Classify story commits by YOUR story id, not the dep id.** Your own commits are reliably
labeled (`feat(<story-id>)`); scaffold commits are ad-hoc and unlabeled (`create thing`, `wire
it up`). Keying off the dep id mis-buckets an unlabeled scaffold commit as story work and
produces a wrong verdict.

**Auto-rebase the clean verdicts, surface the rest.** Clean replants (`MERGED_*`,
`BRANCH_MOVED_*`, `NO_SPECULATIVE`) apply automatically — but **always behind a backup tag**,
and **never resolve conflicts unattended**: abort and surface. `NO_REMOTE_DEP` and
`CANNOT_SEPARATE` are reported, never forced.

### The silent-loss trap (the guard that matters most)

A rebase can "succeed" while **silently dropping your story commit as empty** — this happens
when your story commit was built entirely on top of scaffold files that the *real* dependency
replaced. Git produces nothing and HEAD lands exactly on the new base. **Zero story commits
beyond the new base is a SILENT LOSS, not a clean pass.** After every successful rebase, assert
that the count of commits beyond the new base meets the expected story-commit count (and that
`HEAD != newbase`). If it dropped below expectation, hard-reset to the backup tag and surface
as a dropped-story → the work must be re-applied by hand onto the merged structure (the manual
port).

**A green scaffold base does not imply a green real base.** After every rebase, build + unit
test — the dependency's real contract may differ from your stand-in.

## Execution: the manual port (when a clean rebase is impossible)

When build-ahead used a *different structure* than what the dependency actually shipped, the
`--onto` rebase conflicts (renamed/replaced files) or empties the story commit. That's a
**manual port**, and its one inviolable rule:

> **The merged dependency's code on the integration branch is AUTHORITATIVE. Layer your story's
> delta ON TOP of it. NEVER overwrite the dependency's merged files with your obsolete
> speculative versions.**

The port classifies every file your story changed into three buckets — **by existence on the
integration branch, not by git's A/M status**:

- **NEW** — file doesn't exist on the integration branch → pure add; drop it in verbatim from
  the backup tag. Touches nothing of the dependency's.
- **SHARED** — file exists on the integration branch (barrels/index files, DI registries,
  query-key maps, route tables) → **hand-merge only your additive lines INTO the real merged
  version**. Never `checkout` your version of a shared file — that clobbers the dependency.
- **DIVERGENT** — you modified a file that doesn't exist on the integration branch because the
  merged dependency renamed/replaced your speculative target → **re-implement your logic onto
  the real replacement surface**. (A file git calls "Modified" that's *absent* on the
  integration branch is DIVERGENT — its real twin was renamed — not a conflict to force.)

The mechanical shape: reset hard onto the integration branch (the backup tag still holds every
original file as the source for re-applying), then drop in NEW, hand-merge SHARED, re-implement
DIVERGENT, reconcile type/namespace drift against the dependency's *real* merged types, and
build + test. The empty-commit guard still applies — a port that nets zero changes vs the
integration branch means your work was silently absorbed; investigate, don't call it done.

## The periodic status sweep

Stacked dependencies are one input to a broader resume ritual: on every batch-workflow resume,
re-check live tracker state for every in-flight item — parent state, assignee (catches
ownership flips), child-task activity, and dependency predecessors — re-apply the
availability/eligibility gate, classify each item (available / in-review / held / blocked /
dropped / excluded), and reconcile the backbone-of-record. This is **read-mostly bookkeeping**:
it never opens PRs, never advances an item's implementation, never edits product code. It
surfaces what's genuinely actionable and what changed; acting on it is the orchestrator's job.
Ownership flips on something *you already built* are a human decision (drop vs contest) —
surface, don't auto-decide.

## Why this split into three skills

- **Detection** (`check-deps`) is cheap, safe, and should run on every resume — so it's a
  re-runnable pre-phase that auto-ingests the clean cases and hands off the messy ones.
- **The manual port** (`port-dep`) is destructive and case-specific — so it's a separate,
  human-invoked execute arm that the detector *flags* but never performs unattended.
- **The status sweep** (`sprint-pulse`) is pure reconciliation across *all* in-flight work, of
  which stacked dependencies are one slice — so it's read-only and never mutates code.

Keeping detection auto-and-safe, execution manual-and-destructive, and sweeping read-only is
what makes the whole family trustworthy enough to run unattended where it's safe.

## Adapting to your stack

The principle is invariant; map the nouns to your reality:

- **Integration branch** — `develop` / `main` / `trunk`: the branch dependencies merge into.
- **Tracker** — wherever work items live and link to PRs/commits (issue tracker / project
  board). The *artifact-link* lookup (work item → its PRs → each PR's status) is the invariant;
  the API is project-specific.
- **Worktrees** — one git worktree per story per repo under a stable root. Adjust the path
  scheme; the per-(story, repo) iteration is the invariant.
- **Backbone-of-record** — the JSON/file that tracks each story's phase, branch, PRs, and
  `dependsOn` block. Any durable store works; the read-modify-write discipline (never drop a
  completed phase) is the invariant.
- **Commit-labeling convention** — your branch's own commits must be distinguishable from the
  scaffold (e.g. a `feat(<id>)` prefix). Pick a convention and pass the id to the classifier.
