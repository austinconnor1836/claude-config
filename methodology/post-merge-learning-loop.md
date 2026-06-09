# Methodology: the post-merge learning loop (mine review threads → codify conventions)

> The transferable pattern behind a skill that, once work actually merges, scans its code-review
> threads for convention-relevant findings and proposes durable rule/memory updates — so a
> lesson from review is captured instead of forgotten.

## The problem it solves

The richest source of "we should always do X / never do Y" lessons is **code review**: a
reviewer says "this should follow the existing pattern," "that version bump isn't warranted,"
"reuse the shared helper." But those lessons are easy to lose:

- Pre-merge they're still *proposals* — the change might be reverted, the thread re-litigated.
  Codifying them too early risks enshrining something that didn't stick.
- Once the PR merges, everyone moves on to the next thing; nobody goes back through the resolved
  threads to extract the durable rule.

The fix is a loop that **waits for the merge** (the signal that a lesson is real), then mines the
review threads and routes each finding to its persistence home — gated on human approval per
finding.

## Why it must be triggered, not event-driven

The merge is an **external event** in a system (the tracker / VCS) that your agent harness can't
subscribe to — there's no hook that fires "on merge." So the loop is **pulled, not pushed**: it
runs as a **pre-phase of starting the next unit of work** ("about to start the next story → first,
did anything I was tracking just merge? if so, harvest its lessons"). This piggybacks the harvest
onto a moment the developer is already at the keyboard, and runs **silently in the common case**
(nothing merged since last check → exit in well under a second).

## The state: an append-only tracked-work ledger

A small state file records each unit of work whose lessons are still pending:

```json
{ "version": 1, "lastChecked": "<iso>",
  "tracked": [ { "id": "…", "branchPattern": "…-*",
                 "startedAt": "…", "codifiedAt": null, "skipped": false } ] }
```

- **Append-only** — entries are never deleted; this is an audit trail.
- `codifiedAt` set when the codification flow finished (or was skipped) → never re-prompted.
- `skipped: true` → the user declined; future scans don't re-surface it.
- Work *start* and the *merge* are decoupled by design: a unit can sit pending for days while its
  reviews run. Recording the start is cheap; the merge check is what gates harvesting.

## The pipeline

### 1. Find merged-since-last-check candidates
Candidates = tracked entries with `codifiedAt == null && !skipped`. For each, check its PRs.
A unit is **ready to harvest** iff **ALL** of its PRs are merged — concretely:

1. at least one PR exists (it actually opened work),
2. every PR shows the *merged* status,
3. every PR has a populated merge-commit ref (guards the brief window where status flips before
   the commit object lands).

Any failure → **skip this run**, leave `codifiedAt: null`, re-evaluate next time. (Check the
*code merged*, not whether the branch/conversation started — those are the decoupled signals.)

### 2. Pull the review threads
For each merged PR, list its threads. **Filter to genuine reviewer feedback that was resolved:**

- drop system/bot-authored threads,
- drop threads the *author* opened (self-notes, informational markers — they already did their
  job),
- keep threads whose final state is a real resolution (fixed / by-design / won't-fix / still-open)
  **and** that have at least one author reply (proof it was actually engaged, not ignored).

For each survivor capture: the reviewer's comment, the author's resolving reply, the file/line,
and the resolution status.

### 3. Categorize each finding
- **Convention-relevant** — names a pattern, naming, layering, principle, "should follow,"
  "reuse the existing," "matches the precedent of X," a sibling-file reference. **These codify.**
- **Bug fix** — a specific defect (null check, missing await, wrong cast, an analyzer-rule fix).
  Code-level, doesn't generalize → don't codify.
- **Cleanup nit** — whitespace, a log-message reword → don't codify.
- **Uncertain** — doesn't fit cleanly → surface it as convention-relevant (a false positive is
  cheaper than a missed lesson).

A **won't-fix** resolution is interesting precisely *because* it's a sanctioned deviation — often
worth codifying as an explicit exception to an existing rule.

### 4. Surface each finding for approval — one at a time
For every convention-relevant/uncertain finding: show the thread (comment + reply), propose
**where it lands** (an existing rule to amend? an existing memory to extend? a new memory?), and
ask the user to choose: *codify as proposed · codify but let me edit the wording · skip
(one-off) · defer (ask again next time)*. **Process findings individually** — each deserves its
own decision, not a batched yes/no.

### 5. Write the approved deltas — through the routing logic
Route each delta to its correct home (see `codify-routing.md`): a process gate → the
principles/constitution doc (bump its version + changelog with the source PR as provenance); a
coding convention → the conventions file; a fact/why → a memory file (+ its index entry). After
writing, re-scan to confirm the deltas landed.

### 6. Update state, report
Mark each processed unit `codifiedAt` (or `skipped`); always advance `lastChecked`. Print a
compact table — units, findings surfaced, codified / skipped / deferred — with each codified
delta's destination and source-thread provenance. Then yield back to the work you were starting.

## The two complementary loops

This **post-merge** loop is the catch-all for lessons that only surface in *review*. Its
companion is the **in-session** loop: when a deviation is caught *as you work* — by a conventions
audit, an evidence-backed verification, a calibration pass, or the user flagging it — codify it
**immediately**, same destinations, same generalize-or-skip judgment, without waiting for a
merge. Together they form a continuous learning loop: catch what you can in-session; let the
post-merge sweep recover the reviewer lessons that only exist once review happened.

## Guardrails

- **Read-only on review/PR data.** Never modify threads, statuses, descriptions, or code as part
  of the harvest — only read.
- **Always ask before writing.** No automatic memorization; one approval per finding.
- **Idempotent.** A harvested unit is never re-prompted; clearing its `codifiedAt` by hand is the
  only way to revisit.
- **Don't block on source errors.** If the tracker/VCS calls fail (auth expired, service down),
  print and yield — the harvest waits for next run; never hold up starting the next work.
- **Generalize, don't transcribe.** Codify the *rule*, not the specific incident; the incident
  becomes the provenance line on the memory, not the rule itself.

## Adapting to your stack

- **Merge signal** — your VCS/tracker's "PR completed + merge commit present" state. The check is
  "all of this unit's PRs merged," not "the branch exists."
- **Tracked-work ledger** — `~/.local/share/<app>/codify-state.json` (or equivalent); append-only.
- **Trigger point** — the start of your next work unit (start-story / start-task), as a silent
  pre-phase.
- **Destinations** — whatever `codify-routing.md` maps to in your setup (principles doc /
  conventions file / memory / skill).
