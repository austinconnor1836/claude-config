# Engineering principles — a stack-neutral constitution (template)

> **This is a template to adopt and adapt per project, not a finished rulebook to drop in
> verbatim.** It distills the transferable principles from a mature, heavily project-specific
> "constitution" — the gates a team agreed were non-negotiable after paying for each one in a
> review, a regression, or a red pipeline. Keep the *principles*; map the nouns (your layers,
> your tracker, your CI, your test runner) to your reality. Several principles have a dedicated
> companion doc that goes deeper — those are cross-referenced inline.

Each principle is a one-line **statement** plus a short **why**. Some carry a HARD/NON-NEGOTIABLE
marker; that means "blocks done" in the originating team's flow — decide per project whether it's
a hard gate or a guideline. The deliberate omissions (project version/changelog machinery, named
services, story IDs, teammate names, specific tech-stack tables) are the *instantiation*, not the
principle.

---

## Group A — Architecture & layering

### I. Layered separation, one-way dependencies (NON-NEGOTIABLE)
**Business logic lives in the application/domain layer; data access lives in the data layer; HTTP
concerns live at the edge — and dependencies point one way only (edge → application → domain).**
The inner layers must not import framework/IO/persistence types. Mixing layers is the single most
common architectural decay: a query handler that does business decisions, a controller that does
filtering, a domain entity that reaches into the database. Keep each layer doing its one job and
the codebase stays testable and movable. *(Make it audit-grepable: a forbidden `import` of a
persistence/web namespace inside the domain/application tree is a mechanical violation.)*

### II. Thin edges / thin controllers
**The HTTP edge validates input, adapts DTOs, and delegates — it holds no business logic.** A
controller (or resolver, or handler-of-last-resort) that filters, looks up roles, or makes domain
decisions has absorbed logic that belongs one layer in. Inject only the mediator/use-case
boundary, the adapters, and the validators.

### III. Derived display flags belong in the presentation adapter, computed once
**A boolean (or value) that exists only to drive a UI decision — "show this indicator", "is
overdue", "needs attention" — is presentation logic: compute it ONCE server-side in the
domain→DTO adapter and expose it as a DTO property.** Do not re-derive it in the frontend from
raw collections (every surface duplicates the rule and the copies drift), do not put it on the
domain entity (it's a view concern, not domain state), and do not reconstruct state the entity
already holds by replaying an event log — read the entity's own current state. The frontend reads
the flag and renders.

### IV. Per-owner data ownership; cross-boundary flows are explicit contracts (NON-NEGOTIABLE)
**Each service/module owns its own store; nothing reads or writes another's storage directly.**
Cross-boundary data flows through an explicit API call or a published event — never a shared
table. When a feature spans owners, the design must *name* the contract: who owns the source of
truth, whether the consumer queries or subscribes, and how staleness is handled.

### V. RESTful, noun-based resource contracts, kept in sync across the stack
**Endpoints are noun-based resource URLs; request/response types match across frontend and
backend and change together in the same change set.** Multi-word query params follow one casing
convention declared explicitly; multi-value params use repeated params, not delimited strings.
When the API changes, both sides move in lockstep — a contract that's edited on one side only is
a latent break.

### VI. Domain exceptions over boolean status flags
**Operations signal errors by throwing typed exceptions; response payloads don't carry status
flags for the client to interpret.** Distinguish the cases with distinct exception types
(duplicate-of-same-type vs. missing-foreign-reference vs. domain-conflict) and let the client
handle transport-level status codes. A `{ alreadyExported: true }` flag pushes a domain decision
onto every caller; a typed 409 makes it the framework's job.

### VII. No hardcoded IDs; no internalized role checks in shared code
**Look entities up by stable Code/Name at runtime — never embed literal IDs.** The same
late-binding applies to reusable components: a shared component takes role-derived booleans
(`readOnly`, `disabled`) as props rather than calling the auth context itself. *(The one
deliberate exception: role-derived **scope parameters** for data-fetch hooks belong inside the
hook, not lifted to the page — scoping the query is the hook's job; locking the UI is the
caller's.)*

---

## Group B — Scope discipline

### VIII. A change does exactly what its work item says — and no more (NON-NEGOTIABLE)
**The work item's named tasks are authoritative scope.** A clarifying sentence in the description
is a semantic note, not a license to relocate the target — ask before re-architecting. "While I'm
in this file" refactors, optimizations, and cleanups the item doesn't require are a *separate*
item. The cost of scope creep is paid by the reviewer chasing changes that aren't the story.

### IX. Don't generalize across features in the same change
**When a new feature overlaps an existing one, create dedicated types — don't retrofit the
existing ones with nullable params or dispatch branches.** Duplication is a one-time cost;
cross-feature coupling is forever. (Reviewer pushback on *genuine* duplication is still
legitimate — generalize once the pattern is stable, in its own change, not speculatively.)

### X. Isolate classes of change into separate commits (NON-NEGOTIABLE)
**Keep three classes of change in separate commits: story/feature commits (the directed
implementation), conformance refactors (drive-by renames, dedup, formatting, anything outside the
item's file list), and review-feedback fixes.** Mixed commits make "diff the item's files" lie,
and they make a bad refactor un-revertable without unpicking the feature. Isolated scopes let
per-file gates operate per-class-of-change and make `revert` clean.

### XI. Shared-contract version bumps only when a real consumer needs the change (NON-NEGOTIABLE)
**Bump a shared package/contract version only when a downstream consumer will actually reference
the new or changed type as a typed dependency.** Content changing is necessary but not
sufficient — if the only consumer reads the shape over the wire (JSON), the wire contract is the
shape, not the package, and a version bump publishes something nobody installs. An unnecessary
bump manufactures a producer-merges-first ordering and turns the consumer's CI red until the
producer merges — a self-inflicted blocker for no payoff. Verify both: real content change AND a
consumer that references the type, before bumping.

---

## Group C — Verification & evidence

### XII. Prove behavior with watchable evidence, not a green checkmark (NON-NEGOTIABLE)
**Answer "is this actually done?" with proof a human can watch** — a real, checked-in end-to-end
test plus a focused page of video clips, one per acceptance-criteria fragment. The evidence must
show the *outcome the requirement promises*, not just the triggering action; it must drive the
*real input path* that produces the precondition, never inject the detector's read-shape
("teaching to the test"); it must cover *every* input source the requirement enumerates; and
proving *absence* requires framing the exact region the element would occupy. Drive the verified
action through the real UI, on camera — never via a back-channel API call (that proves the
backend, not the user-visible behavior). **Full depth in [`evidence-backed-verification.md`](evidence-backed-verification.md)
and the calibration loop in [`verification-calibration.md`](verification-calibration.md).**

### XIII. Every requirement fragment is typed, mapped, and dispositioned — silence is a failure (NON-NEGOTIABLE)
**Parse the acceptance criteria into atomic fragments; give each a type and a disposition —
either Demonstrated (a clip) or Explained (a concrete, citation-backed account of where it's
covered).** A fragment left with neither is *unaddressed* and blocks readiness exactly as a
failing test does. "Out of scope" alone is never a disposition. This Coverage Map is built at
spec time, sharpened during the grill (an ambiguous fragment is a question, not a guess), and is
the contract verification checks against. The bug-fix analogue is a **Behavior Coverage Map**:
one row per (affected surface, expected behavior) — the symptom now absent + the correct behavior
now present. Same gate. The point is to make partial coverage impossible to miss. *(See
[`evidence-backed-verification.md`](evidence-backed-verification.md) §7, §10a.)*

### XIV. Verification finds; it never fixes
**The detector that proves a thing must not also be the thing that changes it.** The verify step
only creates new test files — it never edits shared page objects, fixtures, config, or the code
under test, and it never fabricates a verdict (only what the runner actually printed). When the
action succeeds but the outcome is absent, that's a *fork* — a feature bug (a real find, report
it) or a test-interaction bug (fix the gesture) — investigate which; never patch the spec to go
green over a real defect.

### XV. Tests track behavior, not code layout
**Every persisted type has a configuration test, every shared utility a unit test, every
form-bound section integration coverage, every critical-path UI flow an evidence-backed E2E
check.** Tests are not negotiating chips when scope tightens. Pin the *framework and shape* (one
assertion library, one mocking approach, a naming convention, arrange-act-assert) so the suite
reads uniformly and the audit can flag deviations.

---

## Group D — Gates & process

### XVI. Conventions audit before promote-to-ready (NON-NEGOTIABLE)
**Every changed file is reviewed against the team's codified standards — by reading the canonical
sibling and citing `path:line`, not by asserting the rule from memory.** Findings are graded
HARD (blocks) / SOFT (surfaced) / ACCEPTABLE (deviation justified by a quoted authoritative
source). A HARD finding is never softened to make the report friendlier. A lightweight version of
this is the mid-development self-check — run it on your own changes *before* claiming "adheres",
so a reviewer never has to ask. **Full method in
[`conventions-audit.md`](conventions-audit.md).**

### XVII. Pre-push build + test gate, in CI's configuration (NON-NEGOTIABLE)
**Every repo a change touches passes its merge-time pipeline locally before the change is pushed
— build, then the test scope CI runs, reproducing CI's command rather than approximating it.**
Type-checking and unit tests are *different* gates (a build can typecheck without running tests).
CI typically builds your branch *merged with the target* in a release config — so merge the
target locally and build that before the final push, or CI fails on target-introduced files your
branch never saw. After every push, confirm two post-push signals: no merge conflict, and the
triggered CI build actually went green. "Local was green so I'm done" without confirming the CI
result is the exact mistake this gate prevents. *(Narrow cosmetic exception: a comment/whitespace/
import-reorder-only diff that changes zero compiled output skips re-verification — but anything
that could alter runtime behavior does not.)*

### XVIII. Human-gated publish — audit-then-publish, never auto-fire (NON-NEGOTIABLE)
**The transition draft → public/in-review is a trust gate held by a human.** A pre-publish audit
(necessity: every change traces to a requirement; plus conventions) must pass with zero HARD
findings, and then the workflow *stops and surfaces the gate* — the publish action has exactly
one trigger: an explicit human instruction. No upstream step (implement, verify, audit) may
publish as a side effect. The gate stays manual until the automation has earned trust through a
measurable streak of clean runs — and "earned" is a concrete criterion, not a vibe. **Full
pattern in [`human-gated-publish.md`](human-gated-publish.md).**

### XIX. One unit of work in review at a time — review is the serial bottleneck
**Implementation parallelizes across worktrees; opening work for review does not.** A single
item's related changes (its UI + service parts) go up together, but the next item *waits its
turn* — never open a second item's review while another is in review, even when several are ready.
Review attention is the scarce resource; an N-way pileup of open reviews dilutes it and floods the
board. *(This was deliberately scoped as a team/personal-workflow rule, not a hard architectural
principle — calibrate to your team's review capacity.)*

### XX. UX-affecting changes require explicit visual approval (NON-NEGOTIABLE)
**A change that alters rendered output is not a refactor — it's a new design decision and needs
explicit visual approval before it's committed.** Swapping an interaction model (native input ↔
popover), dropping or relocating a layout class, changing color/spacing/icon/cursor, or
restructuring conditional rendering all change what the user sees. The build + tests passing does
*not* satisfy this — tests assert text and existence, not visual layout. Present the change
visually, wait for explicit approval (silence is not approval), and if the user pushes back,
revert first then redesign. A swap committed without visual approval is treated as a regression.

---

## Group E — Workflow & dependencies

### XXI. Acceptance criteria override the description on conflict (NON-NEGOTIABLE)
**When a work item's structured acceptance criteria and its free-form description disagree, the
acceptance criteria win** — it's the testable contract verification checks against; the
description is background/intent. Follow the AC, record the divergence in the spec's resolved
questions, and never silently split the difference.

### XXII. Spec-driven pipeline with phase gates
**Work flows specify → clarify(grill) → plan → tasks → implement → audit → verify-with-evidence →
publish, stopping at each human gate.** The clarify step is a Socratic interrogation that resolves
every branch of the decision tree (exploring the codebase first — convention often settles the
question, and a question that invites a confidently-wrong answer is worse than no question). The
full pipeline, its parallelization model, and how the skills compose live in
[`spec-driven-workflow.md`](spec-driven-workflow.md); the grill technique in
[`socratic-plan-interrogation.md`](socratic-plan-interrogation.md).

### XXIII. Stack on a dependency's branch instead of idling — then actively track it
**When an item is blocked only because a dependency hasn't merged but its code exists on a branch,
base the dependent work on that branch and build now — then track the dependency until it merges
and replant onto the integration branch.** Resolve the dependency's state by work-item ID (through
its PR/commit links), never by author/assignee — ownership changes hands, and a merged PR deletes
its branch so an empty `git ls-remote` is *not* "no work". This is accepted intra-repo,
rebase-under-your-control coupling — distinct from the shared-package version trap (XI). **Full
discipline (the silent-loss guard, the manual port) in
[`stacked-worktree-dependencies.md`](stacked-worktree-dependencies.md).**

### XXIV. Route every learning to its correct enforcement home
**"Remember this" is a classification problem with one right answer: hook (automated behavior) /
skill (named procedure) / principles doc (process gate) / conventions file (coding pattern) /
lint-or-audit rule (mechanical block) / memory (fact, why, state).** Enforcement homes differ in
*kind*, not just location — an automated behavior written as a memory silently never fires. Route
before writing; honor intent (persist durably) over literal words (the file the user named). The
rule goes to its enforcement home; the why + the cost + the incident go to a linked memory. **Full
routing logic in [`codify-routing.md`](codify-routing.md); the post-merge harvesting loop in
[`post-merge-learning-loop.md`](post-merge-learning-loop.md).**

### XXV. Self-improve in-session: codify a caught deviation when it's caught
**When an audit, a verification, a review, or the user flags a deviation, evaluate whether it
generalizes and — if so — write the rule into its correct home that same session.** Don't defer
codification to a mythical later pass; the moment of being wrong is the moment the lesson is
sharpest and cheapest to capture. Route it through XXIV.

---

## Sensitive areas (a per-project appendix, not a principle)

Maintain a short list of code regions that **require a designated reviewer before change** — a
query whose perf characteristics are load-bearing, a rate limiter someone tuned deliberately, a
predicate that silently gates a whole class of users. The *practice* (name the traps explicitly so
they're not re-broken) is transferable; the *contents* are entirely project-specific. When a trap
has bitten more than once, encode it as an audit rule so it's caught mechanically, not by
memory.

---

## Adapting this to your project

- **Pick your hard gates.** Not every principle above must be NON-NEGOTIABLE on your team. Decide
  which ones block "done" and which are guidance, and say so explicitly — an unmarked principle is
  ambiguous.
- **Map the nouns.** Your "presentation adapter", your "integration branch", your "tracker", your
  "shared package", your test runner, your CI. The logic is invariant; the destinations are yours.
- **Make HARD rules grepable where you can.** A principle a script can mechanically check (a
  forbidden import, a banned casing, a version-line-only diff) catches violations without the
  agent's cooperation — strictly better than one only a careful reader enforces.
- **Keep the incident memory.** Each principle here was learned by getting it wrong once. When you
  add your own, link the rule to the story of what it cost — a future reader tempted to undo it
  should see the price of the lesson (see XXIV's two-home pattern).
- **Drop the changelog machinery.** The source had per-amendment version numbers and provenance;
  those are a governance choice. Keep the principles; adopt versioning only if your team needs an
  audit trail of *when* a rule changed.
