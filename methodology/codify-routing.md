# Methodology: routing a learning to its correct home

> Implemented by `claude/skills/codify`.

## The problem it solves

When you tell an agent "remember this," the learning can land in any of several places —
and most of them are *wrong* for any given learning. Put a coding convention in a
process-principles doc and it's buried where no one enforces it. Put an automated behavior
in a memory file and it silently never fires, because a memory is passive text the model
*might* read, not something the harness *runs*. Over time, learnings scatter, duplicate,
and drift out of sync.

The fix is to treat "where does this go?" as a **classification problem with one right
answer (occasionally two)**, decided *before* writing — not as "write it wherever the user
pointed."

## The core insight: enforcement homes differ in KIND, not just location

Each persistence home enforces a learning through a different mechanism:

| Home | How it actually changes behavior |
|---|---|
| **Hook** (settings.json) | The harness *executes* it on an event. The only home that *guarantees* an automated action happens. |
| **Skill** | A named procedure the agent runs on request. Deterministic steps, invoked by name. |
| **Principles doc** | A gate the agent is told to honor every run. Process-level, high-altitude. |
| **Conventions file** | Idiomatic patterns the agent imitates while writing code. |
| **Lint/audit rule** | Tooling mechanically blocks the violation in CI/pre-publish. The only home that catches a violation *without the agent's cooperation*. |
| **Memory** | Passive recall: facts, rationale, state. Surfaces *why*, never *enforces*. |

The classification mistake that hurts most: **an automated behavior written as a memory.**
"Every time I push, refresh the PR description" cannot live in a memory — the model won't
reliably remember to do it. It is a hook or it does not exist.

## The decision tree (first match wins, collect all that apply)

1. Automated behavior on an event? → **hook**.
2. Named multi-step procedure? → **skill** (user-global if it's about *you*; project repo if it's about *the code* and teammates need it).
3. Non-negotiable process gate / top-level principle? → **principles doc**.
4. Concrete coding convention? → **conventions file** (+ a **lint rule** if it's grep-able and should block CI).
5. Otherwise a fact / why / state / preference? → **memory**.

## The two-home pattern

A learning born from an incident usually splits:

- The **rule** goes to its enforcement home (hook / skill / principles / conventions / lint).
- The **why + the cost + the incident that taught it** goes to a **memory**, linked to the rule.

This keeps the enforcement home terse and actionable while preserving the story that
justifies it — so a future reader who's tempted to undo the rule can see what it cost to
learn. Don't duplicate the *full rule* into two enforcement homes; that's the drift trap.

## Why route before writing

Honor the user's *intent* (persist this durably) over their *literal words* (which file).
People reach for the home they last used, not the one that fits. Redirecting — and saying
why in one clause — is the whole value of the skill. If it's genuinely ambiguous between
two homes, ask; don't guess.

## Adapting to your stack

The skill names a generic set of homes. Map them to your reality: maybe your "principles
doc" is an ADR folder, your "lint rule" is an ESLint plugin or a custom audit script, your
"conventions file" is a `CONTRIBUTING.md`. The *routing logic* is invariant; only the
destinations are project-specific.
