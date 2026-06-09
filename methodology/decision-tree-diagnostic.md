# Methodology: the read-only decision-tree diagnostic

> The transferable pattern behind a skill that answers "**why is symptom X happening across the
> system?**" by walking a likelihood-ordered decision tree, gathering `file:line` + data evidence
> at each branch, and emitting a **ranked root cause + concrete fix** — without ever mutating code
> or data.

## The problem it solves

Some failures are *systemic* rather than local: "multiple users see an empty list," "the report
is blank for a whole segment," "everyone's X is missing." There are several plausible causes, and
the naive response — start reading code at a random entry point, or worse, start *changing* things
to see what helps — wastes time and can make the situation worse.

A diagnostic skill encodes the **expert's triage**: the ordered set of hypotheses a senior
engineer would check, *which evidence settles each one*, and *what to do* once it's confirmed. It
turns a panicky open-ended hunt into a deterministic walk that ends with a cited verdict.

## The five properties of a good diagnostic skill

1. **Read-only — non-negotiable.** It investigates and *reports*; it never edits code, writes
   data, restarts services, or "tries a fix." A diagnostic that mutates is a liability: it can
   destroy the evidence of the very bug it's chasing, or paper over it. The output is a diagnosis
   plus a hand-off to whoever (or whatever skill) applies the fix.

2. **Branch first on the cheapest, most-discriminating question.** The first branch should split
   the hypothesis space the most for the least effort. "Which surface / which segment / one entity
   or many?" is usually that question — different surfaces and segments fail for *different*
   reasons, so identifying which one collapses most of the tree immediately. Ask the human up
   front (one consolidated question) for the few facts that route the walk.

3. **Likelihood-ordered hypotheses, each a self-contained branch.** Enumerate the root causes
   **ranked by probability** for the reported shape of the symptom, and make each one a branch you
   can *confirm or rule out* with specific evidence. Don't interleave; finish a branch before
   moving on. Front-load the "this explains the most reports" causes (a shared gate, an
   identity-mapping mismatch) ahead of the long-tail edge cases.

4. **Every claim cites evidence — `file:line` or a query result.** A branch is only "confirmed"
   when backed by a concrete artifact: the predicate at `path:line` that over-filters, the row
   count from a read-only query, the network observation that the call never fired. No theorizing
   without the receipt. This is what makes the verdict trustworthy and the fix targetable.

5. **Every branch ends in an action or an escalation.** Confirm a cause → state the concrete fix
   (the code change with `file:line`, the data correction, or the team/owner to escalate to when
   the cause lives in a compiled dependency you can't read). Never leave a branch dangling at
   "might be this."

## The structure of the tree

```
Step 0  — Scope/route (cheap, always first): gather the few discriminating facts; pick a branch.
            "Many entities, all surfaces affected"  → jump to the systemic branches (identity / config)
            "One segment, one surface"              → jump to that surface's specific branch
            "Won't render at all / spinner / 401"   → WRONG SKILL — that's an outage, redirect.
Step 1..N — One branch per ranked root cause. Each: read the relevant code (cite file:line) →
            run a read-only confirming query/observation → fix direction or escalation.
Report   — Single ranked verdict: most-likely cause + its evidence + the concrete fix +
            anything undeterminable and why.
```

Two routing subtleties worth building in:

- **Distinguish your symptom from a neighbor symptom and redirect.** "Empty list when data is
  expected" is a different problem from "the page won't load at all" (an auth/stack outage). Name
  the neighbor explicitly in Step 0 and bounce it to the right skill rather than diagnosing the
  wrong thing.
- **Map surfaces to their distinct backend paths up front.** If the same user-visible symptom is
  served by several independent code paths (three list pages, three different
  controller→query→store chains), tabulate them — identifying *which path* is the first real
  discriminator, because they fail for unrelated reasons.

## Evidence discipline — confirm in the data, don't theorize from code alone

The strongest diagnostics pair **code reading** with a **read-only query against the live data
store** (or a network observation in the browser):

- Read the predicate / filter / gate that *could* exclude the data, and quote it `path:line`.
- Then **query the store read-only** to see what the affected entity actually has — and check it
  against that predicate by hand. "The code *would* drop tasks whose status moved past the user's
  step" becomes "confirmed: this user's tasks are all in status Y, the predicate requires X."
- For frontend gates, the discriminator is often **"did the request even fire?"** — a blank view
  with *no network call* is a client-side gating bug (an `enabled:` guard, an empty dependency);
  a call that *returns `[]`* is server-side. That single observation cleaves the tree.

A prior memory often already holds the confirmed root cause + the agreed fix for a recurring one —
cross-reference it (and check whether a fix branch/work item already exists) before re-deriving or
re-implementing.

## Why encode this as a skill at all

The value is the **captured triage order and the evidence recipe per branch** — the institutional
knowledge of "for *this* symptom, here are the suspects in order, and here's exactly what proves
each." That knowledge otherwise lives in one or two people's heads and gets re-derived, slowly and
inconsistently, every time the symptom recurs. The skill makes it repeatable, evidence-backed, and
safe (read-only), so anyone — or any agent — can run the senior engineer's diagnosis.

## Adapting to your stack

- **Symptom** — any *systemic* "X is wrong/missing across the system" question with multiple
  plausible causes. (Single-entity, one-off bugs don't need a tree — just debug them.)
- **Branches** — your ranked hypotheses for *that* symptom: a shared filter/gate, an
  identity/permission mapping, a config/tenant mismatch, an over-broad exclusion, a data-shape /
  casing issue, a client-side render gate. Order them by how many reports each explains.
- **Evidence sources** — your code (cite `file:line`), your data store (read-only queries), the
  network panel, logs. Pair code-reading with a data confirmation on every branch.
- **Escalation targets** — when the cause is in a compiled/owned-elsewhere component you can't
  read or fix, name the owning team and what they need (a captured token, a claim-mapping config).
- See `claude/skills/diagnose/SKILL.md` for a generic scaffold that turns this methodology into an
  authorable skill for any one symptom.
