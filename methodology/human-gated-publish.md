# Methodology: the human-gated publish flow (audit-then-publish, never auto-fire)

> The transferable pattern behind a two-step release gate: a **necessity + conventions audit**
> must pass before draft work is allowed to go public, and the publish step itself is **never
> auto-triggered** — a human (or an explicitly human-delegated agent) must issue it.

## The problem it solves

An automated workflow that implements, verifies, and *also publishes its own work for review*
removes the last point at which a human can catch an over-eager or off-convention change before
it consumes a reviewer's attention. Publishing is cheap to do and expensive to undo socially —
a reviewer pinged on half-baked work, a draft promoted before it was really ready. So the
transition **draft → public/active** is treated as a **trust gate**: held by a human until the
upstream automation has *earned* the trust to be let through unattended (and, in practice,
indefinitely — the gate is cheap insurance).

Two independent ideas combine:

1. **A pre-publish audit that must pass** (a quality gate with HARD/SOFT findings).
2. **A publish step that refuses to run on its own** (a human-in-the-loop trigger).

## Idea 1 — the pre-publish audit (two halves, both must pass)

Before anything goes public, run an audit with two distinct lenses. Both must come back with
**zero HARD findings**:

- **Necessity audit** — *is every change actually required?* Each diff hunk must trace to a
  requirement / clarification; no dead code, no opportunistic drive-by refactors riding along,
  no scope the spec doesn't justify. This catches the "while I was in here I also…" creep that
  bloats a review.
- **Conventions audit** — *does every changed file follow the project's standards?* Layering,
  naming, idiomatic patterns, the codified conventions. (See `conventions-audit.md` — the
  read-the-canonical-sibling technique.)

Findings are **graded**, and the grade gates the flow:

- **HARD** — blocks publish. Fix it, or update the spec to record a deliberate exception, then
  re-audit.
- **SOFT** — surfaced, doesn't block.
- **ACCEPTABLE / explained** — a deviation with a documented reason.

Fold in **mechanical conformance checks you can auto-correct** at this stage too (e.g. a
title/format rule with a single right answer): verify it, and *fix it in place* rather than just
flagging — a drift you corrected is not a blocker; a drift you *couldn't* correct is. Be careful
that an auto-correction doesn't itself trip a side effect (e.g. an update call that silently
un-drafts a draft — pass the draft state through unchanged).

The audit **reports a single combined verdict** ("Necessity: N necessary / S soft / H hard;
Conventions: …; combined blockers: …") and then **stops**. It does **not** chain into publish on
success — see Idea 2.

## Idea 2 — publish never auto-fires

The publish action (flip every draft to active/public) has exactly **one** legitimate trigger:
an explicit, human-issued instruction ("publish them," "take them out of draft," the publish
command by name). It is **forbidden** for any other skill — the implement step, the verify step,
the audit step — to call it as a side effect.

When upstream automation reaches the "ready to publish" point, it **surfaces the gate and
stops**: *"Pre-publish audit passed. When you're ready, run the publish step."* It does not cross
the line itself.

> The originating instruction, in the user's words: *until the automation has proven itself
> reliable at fulfilling the full acceptance criteria, it will not auto-trigger publish — the
> human will tell it to publish.* The gate stays human until trust is earned, and "earned" means
> a measurable streak of clean runs, not a vibe.

## Why two ideas and not one

The audit alone isn't enough — a clean audit could still tempt the automation to "just publish,
it passed." The manual trigger alone isn't enough — a human clicking publish on unaudited work
re-introduces the sloppiness the audit prevents. Together they form a **necessary-and-sufficient**
gate: the audit ensures the work *deserves* to be published; the manual trigger ensures a *human*
decides *when*.

## The standard sequence

```
implement        → drafts created (not yet public)
verify           → behavior/AC proven locally (evidence-backed)
PRE-PUBLISH AUDIT → necessity + conventions, both 0-HARD   ← gate 1 (quality)
   …STOP. Surface the gate. Do not continue automatically.
publish (manual) → human triggers; flip draft → active     ← gate 2 (human trust)
post-publish     → resolve automated-reviewer findings, then announce ready-for-review
```

The publish step, once a human *does* trigger it, can carry its own conventions (e.g. enable
auto-complete + delete-the-branch-on-merge so it merges itself once policies pass and leaves no
stale branch) — auto-complete is **not** the same as auto-publish: it still waits on CI and
required reviewers; it just removes a later manual click *after* the human chose to publish.

## Guardrails that define the gate

- **Never auto-trigger publish.** Only an explicit human instruction. Upstream stops and asks.
- **Both audit halves must run, and HARD blocks.** Don't ship past a HARD finding; either fix it
  or amend the spec to make the deviation deliberate, then re-audit.
- **Auto-correct what's mechanical; flag what isn't** — and never let an auto-correction promote
  a draft as a side effect.
- **The spec is authoritative for necessity.** If a requirement's wording changed
  mid-implementation, update the spec *first* so the necessity audit doesn't false-flag, then
  re-run.
- **Audit is read-only on the work** beyond its own narrow auto-corrections; it never publishes.

## Adapting to your stack

- **"Draft → public"** — a PR's draft/ready-for-review flag, a release candidate promotion, a
  changeset moving from staging to a review queue. Whatever your "now humans look at it" line is.
- **Necessity audit** — a diff-vs-requirements check (manual review checklist, or a scripted
  "every hunk maps to a tracked item" pass).
- **Conventions audit** — your lint/standards pass (see `conventions-audit.md`).
- **The human trigger** — a named command the user (or a user explicitly delegating to an agent)
  invokes; everything upstream must stop short of it and print the hand-off line.
- **"Trust earned" criterion** — define it concretely (a streak of clean verified runs) before
  ever loosening the manual gate; default is "stays manual."
