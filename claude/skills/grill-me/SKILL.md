---
name: grill-me
description: Interview the user relentlessly about a plan or design until reaching shared understanding, resolving each branch of the decision tree one at a time. Explores the codebase to answer what convention already settles, sharpens fuzzy terminology, and won't end until every decision has a settled disposition. Triggers on "grill me", "stress-test this plan", "interrogate my design", "poke holes in this", "is this plan solid".
---

# /grill-me — interrogate a plan until every branch is resolved

Interview the user relentlessly about every aspect of a plan or design until you reach a
shared, unambiguous understanding. Walk **down** the decision tree, resolving dependencies
between decisions one at a time. For each question, provide your recommended answer.

The durable methodology lives in `methodology/socratic-plan-interrogation.md`; this skill is
its operational form.

## Arguments

- **(none)** — grill the plan/design currently under discussion.
- **`<topic>`** — grill the named plan or decision.
- **`help` / `--help` / `-h` / `?`** — print this skill's description + Arguments and stop.

## The four standing rules

1. **One question at a time.** Never batch. Ask, wait, let the answer reshape the next
   question. Decisions have dependencies — Q1's answer routinely collapses or reorders the
   rest. For each question, offer your recommended answer.

2. **Explore before asking.** If exploring the codebase answers the question, explore instead
   of asking. When precedent exists, **LOCK the decision against it** (cite `path:line`) and
   move on — surface to the user only when the codebase disagrees with itself or with what the
   user just said. The user can be confidently wrong about their own code; a question that
   invites a wrong answer is worse than none.

3. **"How is field X represented / displayed / shaped?" is a codebase question — never answer
   it from the field's name.** Before locking any decision about a domain field, run two cheap
   checks: (1) the **canonical existing usage** — grep how that same field is already used
   elsewhere; (2) **how it's populated** — read the code that writes it. Names mislead: a
   `title` / `name` / `summary` may be system-generated boilerplate, not user text. LOCK
   against the canonical usage; ask only if it and the populating code genuinely disagree.
   *(Paid for once: a "show both title and body" decision surfaced the system attribution
   string and truncated the real content, when the canonical render had shown body-only all
   along.)*

4. **Resolve every branch before the grill ends** (see below).

## Every decision must have a settled disposition before the grill ends

The grill is **not done** when the plan sounds reasonable. It is done when every branch of the
decision tree has a settled resolution. Walk the plan's claims / requirements / acceptance
fragments **row by row**. For each:

- Assign it a **type** (a thing to be demonstrated · a thing handled out-of-band · a
  convention · context).
- Assign it a **disposition**: either a concrete plan for how it gets satisfied (and later
  verified), or a citation-backed explanation of where/how it's already covered.

Any row whose type or disposition is ambiguous is a **question, not a guess** — resolve it
with the user, or LOCK it against precedent if convention settles it. A row left with neither
a concrete plan nor a concrete explanation is an **unaddressed decision** — it blocks the plan
exactly as a failing check would. **Silence is a failure, not a skip;** "out of scope" alone
is never a disposition — state *how* it's covered or *why* it's genuinely excluded. Partial
coverage — a clause that was never addressed — is the failure this whole exercise exists to
prevent.

## Sharpen the language as you go

- **Challenge against the glossary.** When a term conflicts with the project's documented
  language, call it out immediately rather than quietly adopting the user's usage.
- **Sharpen fuzzy terms.** Propose a precise canonical term for vague/overloaded words ("you
  said 'account' — Customer or User? those differ").
- **Cross-reference with code.** When the user states how something works, check the code; if
  it contradicts the claim, surface it.
- **Probe with concrete scenarios.** Invent specific cases that test the edges — a boundary
  clear in the abstract often blurs when you walk a real case through it.

## Unresolved product / UX / team questions → record, don't block

When a question is a **product/UX/team decision the user can't unilaterally settle** (and
convention doesn't answer it), do NOT stall. Record it (e.g. a `team-questions.md` or the
plan's "Open Questions") with: the question + the context the answer depends on, a **working
direction** chosen so work proceeds, the **alternative** the team might prefer, and a
**TENTATIVE** marker. Encode the working direction in the plan and reference the open question
from it. A pending team-level decision is not a reason to halt an otherwise-actionable plan.

## (Optional) Emit an enforceable rule when a decision constrains the code

When a Q&A resolves a **specific architectural decision** — not a generic convention, but a
choice that constrains how *this* work's code MUST or MUST NOT be written — consider emitting
a checkable rule so a later audit/CI step can enforce it, rather than trusting prose to be
remembered.

**Triggers** (any of these in the resolved answer): "MUST" / "MUST NOT" / "NEVER" / "ONLY" /
"ALWAYS" applied to a code pattern · "sever" / "remove" / "deprecate" applied to existing
logic this work replaces · "X is the source of truth" / "trust X" (⇒ consumers MUST NOT
recompute) · "no longer X" / "stop X" / "X is now Y" (a pattern to flag as a regression) ·
any source-of-truth flip (downstream consumers must read the new source directly).

**How:** propose the rule in one sentence — *"that decision creates a checkable rule —
anything matching `<pattern>` in the files this work changes is a hard finding. Want me to
record it?"* On confirmation, append it where your audit step reads it, in a form like:

```markdown
### R<n> — <one-line rule name>
- **Source:** Q<n> (`<short verbatim quote from the answer>`)
- **Severity:** HARD | SOFT
- **Scope:** changed files matching `<glob list>`
- **Pattern (must NOT appear):** `<regex>`
- **Exceptions:** `<file substrings, or "none">`
- **Recipe:**
  ```bash
  git diff <base> --name-only -- '<scope globs>' \
    | xargs grep -nE "<regex>" 2>/dev/null \
    | grep -vF "<exception file>"
  ```
```

Severity defaults to **HARD**; use SOFT only if the user says so or the decision is
preference-shaped. Do NOT emit a rule when the Q&A only clarifies scope, terminology, or a
factual ambiguity — those aren't enforceable architectural constraints.

*Why prose isn't enough:* a decision recorded only as prose ("the new field is the source of
truth; the old event gets disconnected from the logic") shipped with three files still using
the old derivation — a generic audit had no rule against it and couldn't infer the
work-specific decision from the prose. One auto-emitted rule would have caught all three.

## Guardrails

- **Explore before you ask — and LOCK against precedent when it exists.**
- **One question at a time, always.** Never batch.
- **Don't end while any branch is unresolved.** Every row gets a settled disposition;
  "out of scope" alone is not one.
- **Help mode.** If the argument is `help`/`--help`/`-h`/`?`, print this skill's description
  and Arguments instead of grilling.
