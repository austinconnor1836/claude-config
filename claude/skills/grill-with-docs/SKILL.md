---
name: grill-with-docs
description: A grilling session that challenges your plan against the project's existing domain model and documented decisions, sharpens terminology, and updates the docs (a CONTEXT glossary, ADRs) inline as decisions crystallise. Triggers on "grill me with the docs", "stress-test this against our domain language", "check this plan against our ADRs/glossary", "does this fit our domain model".
---

# /grill-with-docs — grill a plan against the domain model + documented decisions

This is `/grill-me` with **domain awareness**. It runs the same relentless, one-question-at-a-
time interrogation, but it also reads the project's documented language and decisions, flags
where the plan conflicts with them, and **updates those docs inline** as decisions settle.

The interrogation methodology is in `methodology/socratic-plan-interrogation.md`; the standing
rules from `/grill-me` (one question at a time · explore before asking · verify field
contents from the code, not the name · resolve every branch before ending · record team
questions instead of blocking) **all apply here unchanged**. This skill adds the
documentation layer on top.

## Arguments

- **(none)** — grill the plan under discussion against the project's docs.
- **`<topic>`** — grill the named plan/decision.
- **`help` / `--help` / `-h` / `?`** — print this skill's description + Arguments and stop.

## Configure for your project

| Placeholder | Meaning |
|---|---|
| `<CONTEXT_FILE>` | the domain glossary (default `CONTEXT.md` at repo root) |
| `<ADR_DIR>` | where Architecture Decision Records live (default `docs/adr/`) |

Defaults match the layout below; override only if your project differs.

## Domain awareness — find the existing docs first

During the codebase exploration that every grill does anyway, also locate the documented
domain language and decisions.

**Single context (most repos):** one `CONTEXT.md` at the root.

```
/
├── CONTEXT.md
├── docs/
│   └── adr/
│       ├── 0001-event-sourced-orders.md
│       └── 0002-postgres-for-write-model.md
└── src/
```

**Multiple contexts:** a `CONTEXT-MAP.md` at the root lists each context, where its
`CONTEXT.md` lives, and how they relate.

```
/
├── CONTEXT-MAP.md
├── docs/adr/                          ← system-wide decisions
└── src/
    ├── ordering/
    │   ├── CONTEXT.md
    │   └── docs/adr/                   ← context-specific decisions
    └── billing/
        ├── CONTEXT.md
        └── docs/adr/
```

Inference: if `CONTEXT-MAP.md` exists, read it to find the contexts and infer which one the
current topic belongs to (ask if unclear). If only a root `CONTEXT.md` exists, single context.
If neither exists, create a root `CONTEXT.md` **lazily** — only once the first term is
resolved. Same for `<ADR_DIR>`: create it only when the first ADR is actually needed.

## During the session

### Challenge against the glossary
When the user uses a term that conflicts with `<CONTEXT_FILE>`, call it out immediately:
"your glossary defines 'cancellation' as X, but you seem to mean Y — which is it?"

### Sharpen fuzzy language
When the user uses a vague or overloaded term, propose a precise canonical term: "you're
saying 'account' — do you mean the Customer or the User? those are different things."

### Discuss concrete scenarios
Stress-test domain relationships with specific invented scenarios that probe edge cases and
force precision about the boundaries between concepts.

### Cross-reference with code
When the user states how something works, check whether the code agrees. On a contradiction,
surface it: "your code cancels entire orders, but you just said partial cancellation is
possible — which is right?"

### Update the glossary inline
When a term is resolved, update `<CONTEXT_FILE>` **right then** — don't batch. Follow
[CONTEXT-FORMAT.md](./CONTEXT-FORMAT.md). The glossary must be **totally devoid of
implementation detail** — it is a glossary of what terms *are*, not a spec, scratchpad, or
decision log.

### Offer ADRs sparingly
Only offer to record an ADR when **all three** are true:

1. **Hard to reverse** — changing your mind later carries meaningful cost.
2. **Surprising without context** — a future reader will wonder "why did they do it this way?"
3. **The result of a real trade-off** — there were genuine alternatives and you picked one for
   specific reasons.

If any of the three is missing, skip it. Use [ADR-FORMAT.md](./ADR-FORMAT.md).

## Guardrails

- Inherit every `/grill-me` guardrail (explore before asking, one question at a time, no
  ending while a branch is unresolved).
- **The glossary stays a glossary** — no implementation details, no spec content.
- **Create docs lazily** — never scaffold empty `CONTEXT.md` / `<ADR_DIR>` files speculatively.
- **ADRs are rare** — all three tests must hold.
- **Help mode.** If the argument is `help`/`--help`/`-h`/`?`, print this skill's description
  and Arguments instead of grilling.
