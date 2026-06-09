# Methodology: the spec-driven workflow (specify → grill → plan → tasks → implement → audit → verify → publish)

> Implemented by `claude/skills/spec-driven-workflow` (the single-item orchestrator). It composes
> the other Tier-2 skills — `grill-me`, `conventions-audit`, `verify-ac` / `verify-spec`,
> `codify`, `check-deps` / `port-dep` — into one gated pipeline, and the engineering gates in
> [`engineering-principles.md`](engineering-principles.md) are the gates it stops at.

The core idea: a work item should not jump straight from "here's a ticket" to "here's a diff."
It moves through a fixed sequence of phases, **each producing a durable artifact and each ending
at a gate** — some automatic (build, audit), some human (plan approval, publish). The orchestrator
*stops at every gate*; it never blows past a human decision. The payoff is that every phase's
output is reviewable on its own, mistakes are caught at the cheapest possible phase, and the same
shape parallelizes cleanly across many items.

This doc is the transferable *process*. The skill is one instantiation of it.

---

## The pipeline

```
              ┌─ artifact ─────────────┐   ┌─ gate ─────────────────────────┐
specify    →  spec.md (+ Coverage Map) │   │ STOP — do not auto-continue     │
grill (1)  →  resolved questions       │   │ HUMAN — pre-plan interrogation  │
plan       →  plan.md (Constitution    │   │                                 │
              Check)                    │   │                                 │
grill (2)  →  sharpened plan            │   │ HUMAN — plan approval           │
tasks      →  tasks.md                  │   │                                 │
implement  →  code + local commits      │   │ AUTO — build+test, then audit   │
audit      →  conventions verdict       │   │ HARD findings block             │
verify     →  E2E test + evidence       │   │ HUMAN — author reviews evidence │
              gallery                    │   │                                 │
publish    →  review opened             │   │ HUMAN — explicit publish only   │
              └────────────────────────┘   └────────────────────────────────┘
```

### Phase: specify
Produces the spec from the work item (reusing the tracker content already fetched at setup — don't
re-fetch). **The non-negotiable deliverable is the Coverage Map**: before melting the acceptance
criteria into requirement bullets, quote *every* atomic AC fragment verbatim (split compound
lines), assign each a type (UI-demonstrable / backend / convention / out-of-UI / context) and a
disposition (Demonstrated → owes a clip; Explained → a citation-backed account). Every requirement
traces back to a fragment; every fragment appears in the map. This is the contract the verify
phase checks against. **Stop when the spec is written** — do not auto-continue into clarify/plan.
*(Engineering principle XIII.)*

### Phase: grill (clarify) — runs TWICE
Replaces a generic "clarify" step. Run a Socratic interrogation **after specify** (pre-plan) and
again **after plan** (pre-tasks). The rules (full detail in
[`socratic-plan-interrogation.md`](socratic-plan-interrogation.md)):
- **Explore the codebase first.** If convention answers the question, LOCK the decision against
  precedent (`path:line`) and skip asking — a question that invites a confidently-wrong answer is
  worse than no question. This step routinely collapses the grill to one or two real forks and
  *reframes scope* (a field a task names is often already half-built).
- **One question at a time**, with your recommended answer; let each answer inform the next.
- **Resolve every branch** of the decision tree — an ambiguous Coverage-Map fragment is a
  question, not a guess.
- **Product/UX questions you can't settle** go to a `team-questions.md` with a TENTATIVE working
  direction + the alternative — record and proceed, don't block.
- Encode resolved architectural decisions as story-local audit rules in the spec, so a later audit
  enforces them.

### Phase: plan
Produces the plan, with an explicit **Constitution Check** section that gates each engineering
principle. Resolve shared-package version-bump decisions here (XI): bump only if a downstream
consumer references the changed type as a typed dependency. **Gate: human plan approval** — surface
the plan; don't manufacture grill questions if exploration already settled the design.

### Phase: tasks
Produces the ordered task list grounded in spec + plan. **Default: do NOT mirror these fine-grained
tasks back to the tracker** — the work item's existing child tasks are the authoritative breakdown;
mirroring duplicates the board. The task file stays a repo-local artifact.

### Phase: implement
Once the design gates are done, **implement plows through to the acceptance criteria** — don't pause
for "blast radius bigger than expected" or "lots of mechanical edits"; only stop for HARD blockers
(unresolvable build/runtime errors, missing info, AC failures needing triage). Commits stay
**local** (no push) at this stage. Keep classes of change isolated (engineering principle X). The
**build + test gate fires automatically** after implement (XVII), then the conventions audit (XVI).

### Phase: audit
The conventions audit runs per changed file against the canonical sibling, citing `path:line`,
grading HARD/SOFT/ACCEPTABLE. **HARD findings block** promote-to-ready; fix them (sibling-cited),
rebuild, re-test. Full method: [`conventions-audit.md`](conventions-audit.md). A *necessity* audit
(every hunk traces to a requirement) joins it at the publish boundary —
[`human-gated-publish.md`](human-gated-publish.md).

### Phase: verify (with evidence)
Run the real, checked-in E2E test against the local stack; produce the single-page evidence
gallery — one clip per Coverage-Map fragment, each showing the *outcome* (not the action), driven
through the *real input path* and the *real UI* (never a back-channel API call), with every
fragment dispositioned. **Gate: the author is the first human to watch the evidence** — the gallery
opens and the workflow *waits* for explicit approval; silence is not approval. The bug-fix sibling
(`verify-spec`) uses a Behavior Coverage Map instead. Full rules:
[`evidence-backed-verification.md`](evidence-backed-verification.md); calibration loop:
[`verification-calibration.md`](verification-calibration.md). **Opening the gallery is the run's
final action** — an unopened gallery reads as "no evidence."

### Phase: publish (human-gated)
**Never auto-fires.** The pre-publish audit (necessity + conventions, zero HARD) must pass, then the
workflow surfaces the gate and stops. Only an explicit human instruction flips draft → in-review.
And only **one item at a time** enters review (XIX). Full pattern:
[`human-gated-publish.md`](human-gated-publish.md).

---

## Pre-phases (run on every resume, before phase 1)

Two read-mostly housekeeping passes keep a long-running batch honest:

- **Learning harvest.** Before starting the next item, scan the most-recently-merged item's
  resolved review threads for convention-relevant findings and route the agreed deltas to their
  homes ([`post-merge-learning-loop.md`](post-merge-learning-loop.md), [`codify-routing.md`](codify-routing.md)).
- **Dependency ingest.** For every item stacked on a not-yet-merged dependency, re-check the
  dependency's state and auto-rebase the clean cases (surface the messy ones for a manual port).
  [`stacked-worktree-dependencies.md`](stacked-worktree-dependencies.md).
- **Seed handoff check.** Verification seeds *persist until formal handoff* (the downstream
  testers re-exercise the same data) — so the only thing to do automatically is *ask*, per item
  with outstanding seeds, whether it was handed off yet, and revert on confirmation.

---

## The parallelization model

Three layers of "parallel," each with a different ceiling — get the ceiling right or you build
contention you can't escape:

1. **Parallel code authoring (cheap, unbounded).** One git worktree per item per repo
   (`worktrees/<id>/<repo>`, branch off the latest integration branch). Worktrees give each item an
   isolated working tree, so concurrent edits and builds never collide. This is the foundation that
   makes everything else parallel-safe. *Defer branch/worktree creation to implement time — grilling
   only needs specs.*

2. **Parallel sub-agent execution (cheap).** Fan out one autonomous agent per item — using the
   in-process agent mechanism, **not** separate cold CLI processes, which can't conduct an
   interactive grill and collide on shared state (spec numbering, the backbone file, codify state).
   Parallelize the *non-interactive prep* of the grill (fetch + explore + draft spec +
   `team-questions.md`), then run **one consolidated human pass** over the genuine forks — the human
   is the one thing that can't parallelize.

3. **Parallel local stacks (NOT solved — by design).** Typically only one app stack runs locally at
   a time (fixed ports, shared peer discovery). So the **verify runs serialize**: stop → switch the
   stack to the item's worktree set → start → verify → repeat. For realistic batch sizes this is
   cheap enough that contention isn't the bottleneck. **Don't invent per-item ports/configs to fake
   coexisting stacks** — that complexity is rejected until there's a real pain point (engineering
   principle VIII).

**The canonical shape, stated once:** *parallelize implementation and spec/test authoring across
worktrees; serialize only the verify runs* (single stack) and the publish/review (single
bottleneck). Apply it every batch run.

### The three-stage cadence (respecting the one real bottleneck: human review)
- **Stage A — parallel first-draft, local-only.** Many items simultaneously run specify → plan →
  tasks → implement in their own worktrees, ending at *local commits, no push, no draft review*.
- **Stage B — manual review, serial.** Exactly one item leaves A and enters review: push, open
  draft, iterate on feedback, attach evidence, pass the gates, merge. The rest keep sitting in A
  untouched by review noise.
- **Stage C — post-merge handoff, FIFO.** When B's item merges: harvest its review learnings into
  the rules, then re-plan the next-in-queue item against the now-updated rules (a *plan diff* the
  human reviews) before promoting it to B. Push is the A→B trigger.

This keeps at most one open review per repo, compounds knowledge across items, and rewards
finishing drafts.

---

## How the skills compose

| Phase / pre-phase | Skill(s) | Methodology doc |
|---|---|---|
| clarify (grill) | `grill-me`, `grill-with-docs` | `socratic-plan-interrogation.md` |
| audit | `conventions-audit` (+ `audit` alias) | `conventions-audit.md` |
| verify (story) | `verify-ac` (+ `ac-evidence`, `build-ac-evidence`, `serve-evidence`) | `evidence-backed-verification.md`, `verification-calibration.md` |
| verify (bug fix) | `verify-spec` | `evidence-backed-verification.md` §10 |
| publish | the pre-publish audit + the publish step | `human-gated-publish.md` |
| learning harvest | `codify`, the post-merge scan | `codify-routing.md`, `post-merge-learning-loop.md` |
| dependency ingest | `check-deps`, `port-dep`, `sprint-pulse` | `stacked-worktree-dependencies.md` |
| refactor planning | `dual-track-refactor` | `dual-track-refactor.md` |

The orchestrator's only job is **sequencing and gate-stopping**; the real work is in the composed
skills.

---

## Guardrails (what makes the pipeline trustworthy)

- **Stop at every gate.** Specify stops before plan; plan stops for approval; implement stops only
  for HARD blockers; verify stops for the author to watch; publish stops for an explicit human go.
- **Resume-safe.** Every phase no-ops when its artifact already exists (branch, spec, plan, tasks,
  commits, spec file). A re-invocation picks up where it left off.
- **No PR opened or published by the orchestrator.** Implementation pushes branches at most; the
  human opens/publishes behind the publish gate — one item at a time.
- **The grill replaces clarify entirely** — two passes, one question at a time, explore-first.
- **Acceptance criteria are the contract.** The Coverage Map is built at specify, the AC override
  the description on conflict (XXI), and verify closes out every fragment or the item isn't done.

---

## Adapting to your stack

- **`<TRACKER>`** — wherever work items + acceptance criteria + child tasks live, and how you fetch
  one. The *AC-is-the-contract* and *child-tasks-are-scope* invariants hold regardless of API.
- **`<SPEC_DIR>`** — where per-item spec/plan/tasks artifacts go (`specs/<id>-<slug>/`). Any durable
  per-item directory works.
- **`<MAIN_BRANCH>`** — your integration branch (`develop` / `main` / `trunk`).
- **`<BUILD_CMD>` / `<TEST_CMD>`** — your CI-parity build and test commands, reproduced (not
  approximated) locally.
- **`<STACK_UP>` / `<VERIFY>`** — how you bring up the local app and run the evidence-backed E2E
  check.
- **The spec-kit phase commands** are one toolchain; the phase *shape* (specify → grill → plan →
  tasks → implement → audit → verify → publish) is the invariant. Map your tools onto it.
