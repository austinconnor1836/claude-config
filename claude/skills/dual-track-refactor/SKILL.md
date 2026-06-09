---
name: dual-track-refactor
description: >-
  Before planning ANY refactor or performance optimization on existing code, auto-check
  whether it maps to an existing tracked work item and/or a reviewer's (principal
  engineer's) explicitly sanctioned approach — and if so, produce a DUAL-TRACK plan
  instead of a single one: Track A = the sanctioned approach (and whether it's already an
  open PR to shepherd), Track B = your own optimal alternative, gated on reviewer confirm,
  with a conflict ledger. Triggers on phrases like "plan the refactor", "plan out the
  optimization", "let's refactor X", "optimize the query", "improve performance of",
  "rework the handler", "speed up the page", or any request to plan a structural/perf
  change to existing code. The relevance check runs automatically; if no tracked task and
  no reviewer steer exist, it says so and a normal single plan proceeds. NOT for:
  greenfield features with no existing code, pure bug fixes with no design choice, AC
  verification, or trivial edits/renames.
allowed-tools: Bash, Read, Grep, Glob, AskUserQuestion
---

Never plan a refactor or perf optimization in a vacuum. On many teams a principal engineer or
the assigned reviewer sets the *sanctioned* approach on the tracked work item, and overriding
that with your own design — even a measurably better one — gets explicitly rejected on review.
This skill makes the reconciliation automatic: before you design anything, find out whether the
design decision has already been made (or steered) by someone whose sign-off you need.

## Configure for your project (placeholders used below)

| Placeholder | Meaning |
|---|---|
| `<TRACKER>` | the work-item source + how to fetch/search an item and read its approach notes |
| `<CODE_HOST>` | where open PRs live + how to list them and read review threads |
| `<MEMORY>` | the notes store to grep for prior triage of this area (a reviewer steer, a task id) |
| `<REVIEWER>` | the role whose approach is sanctioned — "the reviewer" / a principal engineer; resolve to the actual person on your team |

## Arguments

- **No argument**: infer the area from the current request / branch / files and run the
  relevance check.
- **`<work-item-id>`**: skip discovery, treat this as the tracked task.
- **`<area>`** (e.g. "the schedule fan-out"): scope the tracker/PR/memory search to that area.
- **`help` / `--help` / `-h` / `?`**: print the description + this Arguments section and stop.

## Inputs

Resolve, asking via `AskUserQuestion` only if genuinely ambiguous:
- What code is being refactored/optimized (handler / page / query).
- Which repo(s).
- The performance/structural goal in one sentence.

## Step 1 — Relevance gate (always run first, cheap)

Decide if dual-track treatment applies. Check, in order:

1. **Memory** — grep `<MEMORY>` for the area (the handler name, the feature, the perf symptom).
   Look for a prior triage note naming a task/story id and a reviewer steer.
2. **Tracked work item** — search `<TRACKER>` for the area; read the task description, especially
   a "Recommended target" / "Approach" / revision note. Note any line attributed to `<REVIEWER>`.
3. **Open PR** — list PRs on `<CODE_HOST>` for an existing branch/PR already implementing part of
   this (active or draft). Read its threads for reviewer direction.

**Exit conditions:**
- **No tracked task AND no reviewer steer AND no in-flight PR** → dual-track is NOT relevant. Say
  so in one line ("No tracked task or reviewer steer found for <area>; proceeding with a single
  plan") and produce a normal single plan. **Stop here.**
- **Otherwise** → dual-track IS relevant. Continue.

## Step 2 — Produce the dual-track plan

Output exactly these three sections:

### Track A — Sanctioned approach (the reviewer's way)
- Summarize the approach the task/PR/reviewer prescribes, attributed (e.g. "`<REVIEWER>`:
  chunk/sequential, bounded concurrency").
- State whether it is **already implemented** (open/draft PR + branch). If yes, Track A's plan is
  to *shepherd it to merge*: verify tests/build/merge-status, address review threads — NOT to
  re-design it.
- If not yet implemented, plan it as the reviewer specified, faithfully, without "improving" it.

### Track B — Our optimal alternative (gated)
- The better/structural target (often the task's own "recommended target" that's marked as needing
  reviewer confirm).
- Phase it: **Phase 0 = measure** (capture before-numbers; the change only ships if measured), the
  correctness invariant to assert in tests, query-shape/contract changes called out, layering kept
  clean.
- Mark it **explicitly gated**: "Requires `<REVIEWER>` confirm before implementing — do not start
  Track B over Track A without sign-off." Offer to draft the confirmation ask.

### Conflict ledger
- Bullet every point where A and B diverge, *why we are not silently overriding* (the explicit
  task scope wins over our re-interpretation), and exactly what needs reviewer sign-off to move
  from A to B.

## Step 3 — Hand back, don't auto-implement

Present both tracks + the gate. Never begin Track B implementation over an existing Track A PR
without explicit user + reviewer go-ahead. Track A (landing the sanctioned/interim PR) is the safe
default to recommend first.

## Reporting

Lead with the relevance verdict (relevant / not), then the three sections, then a one-line
recommendation (usually: "land Track A PR #X as interim; Track B pending `<REVIEWER>` confirm").
Cite work-item id, PR id, and the memory note for every claim.

## Provenance

Born from a scar: proposing our own (better) refactor design when the tracked task already carried
the reviewer's sanctioned approach got pushed back on review — the explicit task scope wins over
our re-interpretation. Encoding the reconciliation as an automatic pre-planning gate means we never
again design in ignorance of a decision someone else already made and whose sign-off we need.
