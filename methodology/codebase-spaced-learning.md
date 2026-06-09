# Methodology: a tutor that quizzes you on your own codebase

> The transferable system behind a project-specific "teacher" skill: an agent-run study
> course over a real codebase, driven by quizzing rather than lecturing, that tracks what
> you've mastered and feeds your wrong answers back into the next session.

## The problem it solves

A large codebase carries thousands of hard-won decisions — layering rules, data-access
traps, naming conventions, the reasons three earlier "optimizations" were reverted. Most of
that knowledge lives in people's heads or scattered across review comments, and it
evaporates when someone leaves. Reading the docs front-to-back doesn't fix it: passive
reading produces recognition ("yes, that looks right") without recall ("here's the rule and
why it exists"). The gap only shows up later, in a review, as a mistake the codebase already
knew not to make.

The fix is to turn the codebase into a **course you get examined on**. An agent already has
the whole corpus in reach — the code, the principles doc, the memory of past incidents, the
merged-PR history. Point it at that corpus and have it run a graduate-style oral exam:
synthesis over memorization, rationale over mechanics, the trade-offs and anti-patterns as
first-class topics. The thing being tested is whether *you* can state a rule, cite where it
lives, explain why it exists, and name how it gets violated.

## The core insight: articulation is the assessment; recognition is only a warm-up

A free-form answer forces synthesis. A multiple-choice click only tests recognition — you
can pick the right option without being able to reconstruct the reasoning. The system keeps
these strictly separated and ranks them:

- **The answer to a real quiz question is always free-form.** Never reduce it to buttons.
  The shape of the user's articulation is the signal of what they do and don't understand,
  and it's what a grading rubric can actually bite on.
- **Buttons are for navigation, not answers.** Mode pick, topic pick, "next question vs hint
  vs mini-lecture vs stop" — those reduce friction without dumbing down the assessment. The
  *answer* never becomes a button.
- **A recognition-level mode (multiple choice) is an explicit, weaker warm-up.** It's good
  for light review, but a perfect score on it never promotes a topic to "mastered." Mastery
  is earned only through free-form articulation. Stating that boundary out loud is what keeps
  the easy mode from quietly substituting for the hard one.

## Where the questions come from (quiz the artifact, never memory)

The non-negotiable sourcing rule: **read the source artifact for each question; do not quiz
from the model's own memory.** Memory drifts and confabulates; a tutor that invents a rule is
worse than no tutor. Each question traces to one of a few canonical source kinds:

| Source | What it yields |
|---|---|
| **The real code** | "Which layer should this handler live in?" — quiz on the *behavior or rule* an identifier encodes, never the identifier in isolation |
| **The principles / constitution doc** | The non-negotiable gates and their numbered rationale |
| **The memory of past incidents** | The non-obvious rules someone was burned by — the highest-value questions, because they're invisible in the code |
| **The work-item / PR history** | Real decisions, *including the ones that were wrong first* (see the retrospective rule below) |
| **A curated rules corpus** | A normalized rule-per-entry file mined from the above (see `parallel-corpus-mining.md`) that seeds 2–3 questions each: state-the-rule, apply-to-a-scenario, spot-the-bug |

Every question carries a concrete citation (`file:line`, a doc section, a rule id, a
work-item or PR number) so the grade can point at ground truth and the learner can go read it.

## The grading rubric: four parts, or it doesn't count

A grad-level answer must hit four things, and the grade names exactly which were present:

1. **State the rule** — the declarative one-liner.
2. **Cite the primary source** — where the rule actually lives.
3. **Explain the rationale** — the incident or principle behind it.
4. **Name an anti-pattern** — how it gets violated, and whether it's ever breakable.

Score it: all four → top mark, escalate difficulty. Rule + citation → acceptable, move on.
Rule only → hint and re-ask at the same level. Confused → stop, mini-lecture, log as weak.

**Generic praise is banned.** "Good answer" is useless feedback; the grade must cite what
specifically was right and what was missed. The rubric *is* the curriculum — it trains the
learner to always reach for rationale and anti-pattern, not just the surface rule.

## The retrospective rule: a wrong-then-fixed decision is the best question

Much of a codebase's real wisdom is in decisions that were wrong on the first pass and
corrected in review. These make the strongest questions, under one hard constraint:

- **Cite both states.** "This originally did X, then was changed to Y after review."
- **The mistake is the lesson** — surface it explicitly, don't bury it.
- **Never present a first-revision design as canonical.** If you don't know what finally
  landed, say so and stop using that case. A tutor that teaches the rejected version is
  actively harmful. When unsure, fall back to the principles/memory sources, which already
  encode the post-review consensus.

## Progress tracking and the feedback loop

The system is a loop, not a one-shot quiz, and a persistent **study log** is what closes it:

- Each session appends a dated entry: topic, difficulty, the score breakdown, which concepts
  came up weak or mastered.
- Two running lists sit at the top — **weak topics** (surfaced first next session) and
  **mastered topics** (deprioritized). A topic earns "mastered" only after a streak of top
  grades in free-form mode; it drops back to weak the moment it's missed again.
- The next session *opens by reading the log* and proposes the weakest stale topic, or the
  next uncovered unit if there are no weak topics. The course self-prioritizes toward what
  you're worst at.

The recognition-mode → free-form handoff makes the loop concrete: the lightweight
multiple-choice mode records each session's wrong answers to a results file; the next
free-form session **auto-detects unprocessed results, re-poses each missed question
conversationally, and grades it against the full four-part rubric.** A button-click that was
merely "wrong" becomes a Socratic follow-up that probes *why*. The cheap mode feeds the
rigorous one; it never replaces it.

## Synthesis modes: once the blocks exist, learn how they connect

Recall and recognition establish the building blocks. A second tier of modes targets
*navigation and synthesis* — how the pieces fit:

- **Vertical-slice walk** — pick one real end-to-end journey and walk the call stack
  layer-by-layer, quizzing at each hop. A per-slice checklist gates promotion to the next.
- **Cross-cutting concern map** — a doc per recurring concern (a fan-out, an auth path, a
  cross-module ordering constraint) with its diagram, the stress points ranked by how often
  they bite, the regression history, and prompts.
- **Failure case study** — one real incident/PR per entry where the *rejected* design and the
  reviewer's exact pushback are the content, with "why was the original wrong" prompts.
- **Personal atlas** — the learner's own externalized mental model, appended to over time.
  Distinct from project memory (facts the agent needs) — the atlas is the human's map.

Each of these is driven from an editable content file, not invented on the fly: the agent
reads the slice/concern/case doc and runs the session from it. Content lives as data so it
can be curated like prose, not buried in code.

## Cost discipline (an architecture constraint worth stating)

A tutor that silently spawns paid API calls to generate questions on demand is a trap. The
sustainable shape is a **static, pre-generated question pool** that the agent grows only when
explicitly invited within a normal session (already-paid-for work), never as an
auto-triggered background charge. Recognition-mode is served from the static pool; depth and
new questions come from the human-in-the-loop chat. State this boundary in the design so a
future change doesn't reintroduce per-question billing.

## Adapting to your stack

The invariant is the loop: *read the artifact → pose a free-form question → grade on the
four-part rubric → log the result → next session opens on the weakest topic → recognition
warm-ups feed the rigorous follow-up.* Map the placeholders to your reality — your
"principles doc" might be an ADR folder, your "memory" a decisions log or a wiki, your "PR
history" a different review system, your "study log" a row in a sheet. The two things you
must not relax: **never quiz from memory** (always read the source), and **never let
recognition stand in for articulation** (multiple choice warms up; it never certifies
mastery).
