---
name: spec-driven-workflow
description: "Drive a single work item end-to-end through a gated spec-driven pipeline — specify → grill → plan → tasks → implement → audit → verify-with-evidence → publish — stopping at every human gate and composing the grill / conventions-audit / verify / codify / dependency-ingest skills. Triggers on '/spec-driven-workflow <work-item>', 'run the spec-driven workflow for X', 'take X through the pipeline', 'drive story X end to end'. Single item only — for a batch, run the multi-item shape described in methodology/spec-driven-workflow.md. NOT a one-shot implement (it stops at gates) and NOT verify-ac alone (that's one phase)."
allowed-tools: Bash, Read, Glob, Grep, Write, AskUserQuestion
---

Take one work item from "here's a ticket" to "open for review," through fixed phases that each
produce a durable artifact and each stop at a gate. This skill is an **orchestrator that stops at
every gate** — it never blows past a human decision. The real work happens in the composed skills;
this skill sequences them and enforces the gates.

The transferable process is documented in `methodology/spec-driven-workflow.md`; the engineering
gates it stops at are in `methodology/engineering-principles.md`. The steps below are one concrete
instantiation — placeholder the project-specific tool calls.

## Configure for your project (placeholders used below)

| Placeholder | Meaning |
|---|---|
| `<TRACKER>` | the work-item source + how to fetch an item (id, title, acceptance criteria, child tasks, state) |
| `<SPEC_DIR>` | per-item artifact dir, e.g. `specs/<id>-<slug>/` (holds `spec.md`, `plan.md`, `tasks.md`, `team-questions.md`) |
| `<MAIN_BRANCH>` | the integration branch dependencies merge into (`develop` / `main` / `trunk`) |
| `<BUILD_CMD>` | CI-parity build command(s) per repo profile |
| `<TEST_CMD>` | CI-parity test command(s) per repo profile |
| `<STACK_UP>` | bring up the local app stack for this item's worktree set |
| `<VERIFY>` | the evidence-backed E2E verify skill (`verify-ac` for stories, `verify-spec` for bug fixes) |
| `<STATE_DIR>` | `~/.local/share/<project>/` — where seed-tracking + backbone JSON live |

## Inputs
- A work item ID (the single item to drive). If missing, ask via `AskUserQuestion`.
- This skill drives **one** item. For a batch, follow the three-stage cadence + parallelization
  model in `methodology/spec-driven-workflow.md`.

## Gate discipline (read before running)

The NON-NEGOTIABLE gates — the skill stops at each:
- **The grill REPLACES a generic clarify.** Run the grill **twice** — after specify (pre-plan) and
  after plan (pre-tasks). Ask one question at a time; explore the codebase first and LOCK
  convention-settled answers against precedent instead of asking.
- **Plan approval, pre-implement confirm, and publish are human gates.** Publish is *never*
  auto-triggered — surface it as a next step only.
- **One item's review at a time.** Implementation parallelizes across worktrees; opening for review
  does not. If another item is already in review, HOLD — report this one as ready and wait.
- **Implement plows through to the AC** once design gates are done — pause only for HARD blockers.
- **Stack on a dependency's branch instead of idling**, then actively track it (see Pre-phases).

## Steps

### Pre-phase A — Seed-handoff check
Read `<STATE_DIR>/verify-seeds.json`. For every item with recorded seeds and `handedOff:false`
whose verify is complete, **ask the user once** whether it was formally handed off to QA/BA. On
"yes", run that item's manifest reverts and set `handedOff:true`. On "no", leave it. Verification
seeds persist until handoff because the downstream testers re-exercise the same data. No-op if the
manifest is empty.

### Pre-phase B — Dependency ingest
Run the dependency-ingest skill (e.g. `check-deps`). For every item stacked on a not-yet-merged
dependency, it re-fetches the dependency's state (by **work-item ID**, via its PR/commit links —
never by author), auto-rebases the clean cases behind a backup tag, builds+tests the rebased tree,
and surfaces conflicts/ambiguous splits for a manual port (the `port-dep` skill). Never opens or
publishes PRs. No-op when nothing is dep-blocked. See
`methodology/stacked-worktree-dependencies.md`.

### Phase 0 — Setup
Fetch the work item from `<TRACKER>` (title, acceptance criteria, description, child tasks, state).
Treat **child-task titles as authoritative scope.** Create the branch in each applicable repo off
the latest `<MAIN_BRANCH>` (`<id>-<slug>`, no `feature/` prefix). Append the item to the
backbone-of-record. **Carry the fetched content forward** — phase 1 reuses it, don't re-fetch.

### Phase 1 — Specify (then grill, pass 1)
1. Produce `<SPEC_DIR>/spec.md`, reusing the phase-0 content. **STOP when written — do not
   auto-continue into clarify or plan.**
   - **Build the Acceptance Criteria Coverage Map as part of `spec.md` (NON-NEGOTIABLE).** Before
     melting the AC into requirement bullets, quote **every** atomic AC fragment verbatim (split
     compound lines), assign each one **type** (UI-Demonstrable · Backend · Convention · Out-of-UI ·
     Context) and a **disposition** — *Demonstrated* (a future verify clip) or *Explained* (a
     concrete citation-backed account: a cited test, a `path:line`, the system that handles it, or
     why it is non-actionable). Every requirement traces to a fragment; every fragment appears in
     the map. **No fragment left out; "out of scope" alone is never a disposition.** This map is the
     contract phase 5 verifies against.
2. **Explore the codebase BEFORE grilling** (highest-leverage step). Fan out parallel explore agents
   across each touched repo to answer the spec's open questions — this routinely collapses the grill
   to one or two real forks (convention settles the rest) and reframes scope (a named field is often
   already half-built; check its history). Lock every convention-settled answer against precedent
   and skip asking it.
3. **GATE — grill (pre-plan).** Invoke `grill-me`. Ask only what exploration couldn't settle, one
   question at a time, with a recommended answer. Encode resolved decisions as story-local audit
   rules in `spec.md`; record Resolved Questions + Implementation Notes; send unanswerable
   product/UX calls to `<SPEC_DIR>/team-questions.md` with a TENTATIVE working direction. Don't
   proceed until the user is done AND every Coverage-Map fragment has a settled type + disposition.

### Phase 2 — Plan (then grill, pass 2)
1. Produce `<SPEC_DIR>/plan.md` with an explicit **Constitution Check** section gating each
   engineering principle. Before any shared-package version bump, run the consumer-reference check:
   bump only if a downstream consumer references the changed type as a typed dependency (not if it's
   only read over the wire). See engineering principle XI.
2. **GATE — plan approval + grill (pre-tasks).** Surface the plan for spot-check. **Do NOT
   manufacture grill questions** — if pass 1 + exploration settled the design, say so and present
   heads-ups, not questions. Wait for explicit approval before generating tasks.

### Phase 3 — Tasks
Produce `<SPEC_DIR>/tasks.md` grounded in spec + plan. **Skip mirroring tasks back to the tracker by
default** — the item's existing child tasks are the authoritative breakdown; mirroring duplicates
the board. Only mirror if the user explicitly asks.

### Phase 4 — Implement
1. **GATE — pre-implement confirm.** Ask once before the expensive, edit-heavy phase.
2. On confirmation, implement — let it **plow through to the AC**; pause only for HARD blockers.
   Keep classes of change isolated (story commits vs. conformance refactors vs. review fixes — see
   engineering principle X). Commit **locally**; no push at this stage.
3. **AUTO gate — build + test (NON-NEGOTIABLE).** Run `<BUILD_CMD>` then `<TEST_CMD>` per repo
   profile, reproducing CI's command (not approximating). For a non-trivial change, merge
   `<MAIN_BRANCH>` into the branch and build in CI's config so the local build sees what CI sees.
   Any failure blocks.
4. **AUTO gate — conventions audit (NON-NEGOTIABLE).** Run the `conventions-audit` skill on the
   worktree diff. **HARD findings block** — fix them sibling-cited, rebuild, re-test. See
   `methodology/conventions-audit.md`.

### Phase 5 — Verify with evidence (gates)
1. **GATE — pre-review evidence.** Bring up the stack (`<STACK_UP>` for this item's worktree set —
   never bypass it), then run `<VERIFY> <id>`. Produce the single-page evidence gallery: one clip
   per Coverage-Map fragment, each showing the **outcome** (not the action), driven through the
   **real input path** and the **real UI** (never a back-channel API call). Close out **every**
   fragment — Demonstrated rows get a clip; Backend/Convention/Out-of-UI/Context rows carry their
   spec'd explanation into the gallery. The verdict is **incomplete** (blocks readiness) if any
   fragment has neither a clip nor a concrete explanation. Make every verify decision yourself
   (fixtures, seeding, coverage, drafting page objects, fixing any real feature bug it uncovers) —
   only return to the user at the evidence-review gate. Full rules:
   `methodology/evidence-backed-verification.md`.
2. **GATE — author reviews the evidence (NON-NEGOTIABLE).** Open the gallery (this is the run's
   **final action** — an unopened gallery reads as "no evidence") and **wait** for explicit
   approval. Substantive feedback is iteration input, not closure; silence is not approval.
3. **GATE — publish (ONE item at a time, human-only).** Before surfacing publish, check whether
   another item already has open reviews. If one does, **HOLD** — report this item as verified /
   ready and wait its turn. Otherwise surface the pre-publish audit (necessity + conventions, zero
   HARD) then the publish step — **both human-gated, never auto-fired** — and stop. See
   `methodology/human-gated-publish.md`.

### Post-merge (next resume)
When this item merges, the next resume's Pre-phases harvest its review learnings into the rules
(`codify` + `methodology/post-merge-learning-loop.md`) before promoting the next item.

## Guardrails
- **Stop at every gate.** Never auto-continue past specify, plan approval, pre-implement confirm,
  evidence review, or publish.
- **Resume-safe.** Every phase no-ops when its artifact already exists (branch, spec, plan, tasks,
  commits). Re-invoke freely.
- **No PR opened or published by this skill.** Implementation pushes branches at most; the human
  opens/publishes behind the publish gate — one item at a time.
- **The grill replaces clarify** — two passes, one question at a time, explore-first.
- **Acceptance criteria are the contract.** AC override the description on conflict; the Coverage
  Map closes out every fragment or the item isn't done.
- **Self-improve in-session.** When an audit/verify/review/user flags a generalizable deviation,
  route it to its correct home that same session (the `codify` skill).
- **Help mode.** If the argument is `help`/`--help`/`-h`/`?`, print this skill's description and the
  Steps section instead of executing.
