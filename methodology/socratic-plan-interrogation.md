# Methodology: Socratic plan interrogation

> Implemented by `claude/skills/grill-me` and `claude/skills/grill-with-docs`.

Before a plan is implemented, it should survive being *interrogated* — every decision
pulled into the open, every branch of the decision tree resolved, every fuzzy term
sharpened. The goal is shared, unambiguous understanding of the plan, reached by asking the
right questions in the right order — not by approving a plausible-sounding draft.

These are the hard-won rules. Most were learned by getting them *wrong* first.

## 1. Explore before asking — convention often settles the question

The first rule: if exploring the codebase answers the question, **explore instead of
asking.** Don't burn the user's time confirming what `grep` already settles. When precedent
exists, **LOCK the decision against that precedent** (cite `path:line`) and move on — only
surface it to the user if the codebase genuinely disagrees with itself or with what the user
just said.

This is not laziness-avoidance; it's accuracy. The user can be *confidently wrong* about
their own codebase, and a question that invites a wrong answer is worse than no question.

## 2. "How is X represented / displayed / shaped?" is a codebase question — never answer it from a name

Before locking any decision about a domain field — how to display it, format it, validate
it, what it contains — verify what the field *actually holds* with two cheap checks:

1. **The canonical existing usage.** Grep how that same field is already rendered/used
   elsewhere. There is almost always a precedent.
2. **How it's populated.** Read the code that *writes* the field.

Field names mislead. A `title` / `name` / `summary` may be system-generated boilerplate, not
user text; a `status` may be derived, not stored. If you skip these checks and ask the user
"show the title, the body, or both?", you can get a confidently-wrong answer — the user
trusts the name too. LOCK against the canonical usage; only ask if the canonical usage and
the populating code genuinely disagree.

*The lesson, paid for once:* a field was grilled to "display both the title and the body,"
but the title was a system-generated `"{Type} note added by {Name}"` string — so the cell
showed the attribution boilerplate and truncated the real content out of view, while the
canonical render elsewhere had shown the body only the whole time.

## 3. One question at a time — let each answer inform the next

Never batch questions. Ask one, wait for the answer, and let it shape what you ask next.
Decisions in a plan have dependencies; the answer to Q1 frequently collapses, reframes, or
reorders Q2..Qn. Batching forfeits that — you ask questions that are already answered, or ask
them in an order that makes the user resolve the same tension twice. Walk *down* the decision
tree, resolving dependencies between decisions as you go.

For each question, **provide your recommended answer** — the grill is a dialogue between two
informed parties, not an interrogation that extracts from a blank slate.

## 4. Resolve every branch of the decision tree before the grill ends

The grill is not done when the plan "sounds reasonable." It is done when **every** branch of
the decision tree has a settled resolution. Walk the plan's claims/requirements/fragments
row by row; any one whose disposition is ambiguous is a **question, not a guess** — resolve
it with the user, or LOCK it against precedent if convention settles it. A branch left with
neither a concrete plan nor a citation-backed account is an **unaddressed decision** — it
blocks the plan exactly as a failing check would. "Out of scope" is never a disposition by
itself; state *how* it's covered or *why* it's genuinely excluded.

This row-by-row completeness is the whole point: partial coverage — a clause that was never
addressed — is the failure this exercise exists to prevent.

## 5. Some questions aren't yours to settle — record them, don't block

When a question is a **product / UX / team decision** that neither you nor the user can
unilaterally settle, and convention doesn't answer it, do **not** stall the whole plan.
Record it (a `team-questions.md` or equivalent) with: the question and the context the answer
depends on, a **working direction** chosen so work can proceed, the **alternative** the team
might prefer, and a **TENTATIVE** marker. Encode the working direction in the plan and
reference the open question from it. A team-level decision pending is not a reason to halt a
plan that is otherwise actionable.

## 6. Sharpen the language as you go — challenge against the glossary

A plan stated in fuzzy terms hides its disagreements. When the user uses a vague or
overloaded word, propose a precise canonical term ("you're saying 'account' — do you mean the
Customer or the User? those are different things"). When a term conflicts with the project's
documented language, call it out immediately rather than quietly adopting the user's usage.
And when the user states how something works, **cross-reference the code** — if the code
contradicts the claim, surface it ("your code cancels whole orders, but you just said partial
cancellation is possible — which is right?").

Stress-test relationships with **concrete scenarios** invented to probe the edges. A boundary
that's clear in the abstract often blurs the moment you walk a specific case through it.

## 7. Capture decisions where they belong, inline — but sparingly

When the grill resolves a term, capture it *right then* in the glossary — don't batch.
When it resolves a genuinely architectural decision, consider recording it durably (an ADR,
a story-local rule that a later audit can enforce). But offer durable records **sparingly** —
an architectural decision record earns its keep only when the decision is **hard to reverse**,
**surprising without context**, AND **the result of a real trade-off**. If any of the three
is missing, skip it: an easily-reversed decision will just be reversed, an unsurprising one
prompts no "why," and a forced choice has nothing to record.

The glossary is a glossary — definitions of what terms *are*, devoid of implementation
detail. It is not a spec, a scratchpad, or a decision log; those have their own homes.
