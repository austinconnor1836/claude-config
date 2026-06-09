# Methodology: dual-track refactor planning

> Implemented by `claude/skills/dual-track-refactor`.

## The problem it solves

You're asked to refactor a handler or speed up a query, and you do what a capable engineer does:
design the best approach you can and plan it. Then review rejects it — not because it's wrong, but
because **the design decision was already made by someone else**. The tracked work item carried a
sanctioned approach (often from a principal engineer or the assigned reviewer), and quietly
substituting your own — even a measurably better one — overrode a call that wasn't yours to make.

The failure isn't bad engineering. It's planning in ignorance of an *existing decision*. The fix is
a cheap pre-planning gate: before designing anything, find out whether the design is already
steered, and if so, plan *both* the sanctioned way and your alternative — explicitly, side by side,
with the override gated on sign-off.

## The core insight: a refactor's design may not be yours to choose

For greenfield code, the best design wins and you just propose it. For a refactor of *existing*
code that someone owns or reviews, the design space is often already constrained by:

- a **tracked work item** whose description prescribes an approach,
- a **reviewer's explicit steer** ("do it chunked/sequential, not all-at-once"),
- an **in-flight PR** already implementing part of it.

Any of these means the right first move is not "design freely" but "reconcile." Silently overriding
a sanctioned approach with your own optimal one is the specific mistake this skill prevents — and
it's a mistake precisely because your alternative might genuinely be better, which makes the
temptation to just-do-it strongest.

## The relevance gate runs first, and it's cheap

Three lookups, in order — memory, then the tracker, then open PRs — answer one question: *has the
design of this change already been decided or steered?*

- **No tracked task AND no reviewer steer AND no in-flight PR** → there's no decision to reconcile
  with. Say so in one line and proceed with a normal single plan. Dual-track is overhead you skip.
- **Any of them present** → dual-track applies.

Running the gate first means dual-track treatment is *automatic when relevant and invisible when
not* — you don't pay the ceremony on a greenfield change.

## The two tracks

### Track A — the sanctioned approach (the reviewer's way)
Plan the approach the task/PR/reviewer prescribes, faithfully, *without "improving" it*. The
critical branch: **if it's already an open/draft PR, Track A is to shepherd that PR to merge** —
verify build/tests/merge-status, address review threads — NOT to re-design it. Re-designing an
in-flight sanctioned PR is the override in disguise.

### Track B — your optimal alternative (gated)
Plan the better/structural target you'd choose if it were yours. Phase it so it's *defensible*:
Phase 0 is **measure** (capture before-numbers; a perf change only ships if measured), then the
correctness invariant the tests must assert, the contract/query-shape changes called out, layering
kept clean. Mark Track B **explicitly gated**: it does not start over Track A without reviewer
sign-off. Offer to draft the confirmation ask — make requesting the override a one-click action, so
the path to your better idea is *get it sanctioned*, not *just build it*.

## The conflict ledger

The third artifact is what makes the dual track honest: a bullet for every point where A and B
diverge, *why we are not silently overriding*, and exactly what needs sign-off to move from A to B.
The ledger turns a private "I think mine is better" into a reviewable diff of approaches the reviewer
can actually adjudicate. It's the difference between overriding a decision and *proposing* to change
it.

## The default recommendation

Hand both tracks back; never auto-implement Track B over an existing Track A PR. The safe default to
recommend first is almost always: **land Track A as the interim, Track B pending confirm.** This
respects that shipping the sanctioned approach now and proposing the better one through the front
door beats blocking on a design argument — and it keeps the reviewer's authority over the design
intact while still surfacing your alternative.

## Adapting to your stack

The skill names placeholders — the tracker, the code host, the memory store, the reviewer role. Map
them to your reality: your "reviewer" might be a tech lead, an RFC process, or a CODEOWNERS entry;
your "tracked work item" a ticket, an issue, or an ADR. The invariant is the sequence: *gate for an
existing decision → if present, plan both the sanctioned way and your alternative → gate the
alternative on sign-off → ledger the conflicts → recommend landing the sanctioned interim first.*
The reviewer's name is incidental; the deference to an already-made design decision is the point.
