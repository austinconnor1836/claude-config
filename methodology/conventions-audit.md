# Methodology: audit a change against its canonical sibling

> Implemented by `claude/skills/conventions-audit` (and its thin alias, `audit`).

The goal is to answer one question — *"does this change adhere to the patterns, standards,
and conventions of the codebase?"* — with **evidence a reviewer can verify in one click**
(a `path:line` citation to the file the team already treats as the reference), not with an
assertion you have to trust.

These are the hard-won rules. Most were learned by *asserting adherence and being wrong*.

## 1. Most conventions are EMERGENT — the source of truth is the sibling, not the docs

A written conventions file documents only a fraction of a codebase's real standards. A
project built over many iterations by many hands accumulates conventions that live nowhere
but in the code: a naming idiom, a defensive guard every handler opens with, a preferred
overload, an error-message phrasing, a form-wiring pattern. Documenting all of them would be
both endless and stale by the time it's written.

So the **canonical sibling is the source of truth.** Before judging a changed file, find the
file(s) of the same *role* (same directory first, then same component family, then the same
pattern used elsewhere) and read them. A "clean" verdict that didn't open a sibling can only
certify *"doesn't violate the written rules"* — which is not the same as *"is idiomatic."*

The inverse holds when *writing* new code: the right reference is the sibling, not the docs.
Adding a handler to a directory? Read 2–3 handlers already there and match their structural
choices line-for-line. Don't invent; copy and adapt.

## 2. Read the sibling end-to-end, then diff structurally

A skim doesn't surface emergent conventions. Open at least two siblings of the same role
*fully* and note the exact idioms: imports, naming, argument guards, exception types,
predicate idioms, async suffixes, accumulation style, parameter ordering, test-mock shape,
form binding. Then diff every structural element of the changed file against that baseline
and label each MATCH or DRIFT. The verdict must name *which* sibling was consulted —
unconsulted siblings mean an uncertified file.

## 3. Cite `path:line` for every claim — adherence AND finding

Every "this matches the convention" and every "this drifts" must point at a concrete
`path:line` in the canonical reference. The whole purpose of the audit is to stop *asserting*
the convention and start *showing* it. "This is how we do it" with no citation is not a
finding — at most a question. A finding with no rule behind it (no written rule, no sibling
precedent) is a gut feeling, not a finding.

## 4. HARD vs SOFT vs ACCEPTABLE — and never soften a HARD finding

Classify each finding by severity so the reader knows what blocks and what's polish:

| Severity | Meaning | Effect |
|---|---|---|
| **HARD** | Violates a non-negotiable principle, an explicit MUST/MUST-NEVER, or a documented convention. | Blocks "done." Must be fixed. State plainly that it does **not** yet adhere. |
| **SOFT** | A cleanup / idiom drift that doesn't block. | Worth fixing, won't fail the change. |
| **ACCEPTABLE** | A deviation justified by a quoted, authoritative source (framework/standard docs). | Allowed, *only* with the source guidance quoted verbatim. |

Never downgrade a HARD finding to a "maybe" to make the report friendlier. If HARD findings
exist, the bottom line is "does not adhere yet" plus the exact fixes — not a hedge.

## 5. Mid-development self-check ≠ the publish gate

There are two distinct audits, and conflating them wastes the heavy one:

- **The mid-dev self-check** (this methodology): lightweight, read-only, scoped to *the
  changes you're holding right now*, no work-item id, no PRs, purely informational. Its job
  is to answer "does this adhere?" *before* you claim a change is done — so the question
  never has to be asked by a reviewer.
- **The publish gate** (a heavier, work-item-scoped check): runs against a change set's
  branches/PRs, gates the transition to "ready for review," and may bundle additional checks
  (necessity, security, etc.).

The self-check **reuses the publish gate's catalog** — it does not invent a parallel rule
set — but runs it early and cheap. Done well, the self-check makes the publish gate *boring*:
nothing new turns up because you already audited mid-stream.

## 6. Read-only — auditing is not fixing

The audit *finds*; it never edits, stages, commits, or pushes. Applying the fixes is a
separate, explicit step. (Same separation-of-concerns as verification: the detector that
proves a thing must not also be the thing that changes it.) A UX/rendered-output change in
particular is *flagged for human visual approval*, never blessed on convention grounds alone.

## 7. Run it proactively as a self-check

The strongest version of this isn't waiting to be asked. Run the audit on your *own* changes
and report the sibling-cited verdict **before** claiming a change "adheres," is "done," or is
ready to commit. The audit is the answer to "does this adhere?" — produce it unprompted. The
signal that this needed codifying: a reviewer asking "does this adhere to the conventions?"
*three times in one review* while the change iteratively converged on the canonical pattern.

## Adapting to your stack

The skill names generic homes — a conventions file, a principles doc, an audit catalog. Map
them to your reality (a `CONTRIBUTING.md`, an ADR folder, an ESLint config, a custom audit
script). The *logic is invariant*: find the canonical sibling, read it fully, diff
structurally, cite `path:line`, classify HARD/SOFT/ACCEPTABLE, never soften a HARD. Only the
destinations are project-specific.
