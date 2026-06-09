---
name: generalize-config
description: "Distill a project-specific Claude Code file (skill, command, hook, principles doc, or memory) into the portable, project-agnostic claude-config repo — extracting the underlying intelligence/principle and scrubbing every client/stack-specific name and operation. Triggers on '/generalize-config <path>', 'generalize this skill', 'port this into claude-config', 'extract the intelligence from X', 'make this portable'. Produces the runnable agnostic SKILL.md PLUS a methodology doc explaining the principle. NOT skill-export (which bundles one skill verbatim for transfer); this REWRITES to remove project coupling."
---

# /generalize-config — extract the intelligence, strip the project

Take a source Claude Code file that's coupled to a specific project and produce its
portable equivalent in the `claude-config` repo. The governing rule:

> **Mine every file for its transferable principle. Strip the project specifics — but
> NEVER drop the intelligence.** A file mentioning the project's name, database, or tracker
> is not "skip it"; it's "extract the principle and scrub the names."

## Arguments

- **`<path>`** — the source file/dir to generalize (e.g. `~/.claude/skills/verify-ac`).
- **(none)** — generalize the file(s) most recently discussed in the conversation.
- **`help` / `--help`** — print this description + Arguments and stop.

## Where things land

| Source kind | Portable destination |
|---|---|
| A generic skill (no real project coupling) | `claude/skills/<name>/SKILL.md` — near-verbatim, light scrub |
| A skill with project coupling but a generic method | `claude/skills/<name>/SKILL.md` (placeholder table) **+** `methodology/<topic>.md` |
| A pure project-ops skill (start the stack, whitelist a firewall, announce in chat) | extract the **underlying mechanism** (lifecycle, idempotent-append, clipboard-announce) as a generalized skill or, if it's more pattern than procedure, a `methodology/<topic>.md` |
| A principles/constitution doc | `methodology/engineering-principles.md` (+ workflow docs) |
| A memory file | usually NOT ported (codebase-specific); port only the reusable *pattern* it encodes, into a methodology doc |

## Steps

### 1. Read the source and name its principle
Read the file(s) fully. In one sentence, state the transferable idea — the thing that would
help on *any* project. If you can't find one, say so; a pure mechanical project-op with no
reusable pattern is the only legitimate "skip," and you must justify it.

### 2. Classify the coupling
- **Generic** → port nearly verbatim; only scrub stray project nouns.
- **Hybrid** (generic method, project nouns) → generalize with a placeholder table.
- **Pure-ops** → don't port the ops; extract the *mechanism* (the lifecycle, the
  idempotent-append, the decision-tree diagnostic, the toggle-via-marker-file) and write
  that.

### 3. Rewrite — the HARD RULES
- **No project tokens** in the output. Scrub names of the product, services, databases,
  trackers, repos, teammates. Run the leakage check (step 6) before finishing.
- **Anonymize provenance.** "Sourced from story #1234…" → a one-line generic lesson with no
  IDs. Keep the *lesson*, lose the case number.
- **Placeholder table at the top** for genuine project hooks (`<TEST_REPO>`, `<TRACKER>`,
  `<STATE_DIR>`, `<LOCAL_URL>`…). If the skill is fully generic, no table.
- **Keep every hard-won rule.** The NON-NEGOTIABLEs, the guardrails, the edge cases — these
  ARE the intelligence. Generalize their wording, never delete them.
- **Frontmatter:** keep `name`; rewrite `description` (scrub project nouns from the trigger
  phrases too). Keep an `## Arguments` or `## Steps` section for the help convention.
- **Match the exemplars' voice.** Read `claude/skills/codify/SKILL.md` and
  `claude/skills/verify-ac/SKILL.md` + their `methodology/*.md` before writing — mirror their
  structure and register.
- **Rename project-named skills** (`acme-domain-uml` → `domain-uml`).

### 4. Write the methodology doc (for anything beyond a trivial generic port)
One `methodology/<topic>.md` capturing the *why*: the principle, the failure mode it
prevents, the rules in pure form, and an "adapting to your stack" close. The skill is the
implementation; the doc is the transferable idea. Reuse an existing methodology doc when the
new skill is a sibling (e.g. verify-spec shares `evidence-backed-verification.md`).

### 5. Update cross-references
If the new skill belongs in the README's skill list or a methodology index, add it.

### 6. Leakage self-check (NON-NEGOTIABLE)
Before declaring done, scan your output for project tokens — but use a **precise** denylist
of unambiguous tokens (the product name, internal service/database names, the workflow
acronym, teammate names, story-ID patterns). Do **NOT** flag common words that legitimately
appear in generic docs — a UI-selector noun, a generic infra word, a short ambiguous
acronym. False positives train people to bypass the guard. The repo's `githooks/pre-commit`
runs this same check on commit;
make your output pass it.

### 7. Report
List the files written and the one-line principle each captures. Flag anything you were
unsure was project-specific. **Do NOT commit** — the user reviews and commits (the pre-commit
guard will catch leaks at that point as a backstop).

## Guardrails
- Write ONLY under the `claude-config` repo. Never modify the source files.
- Never drop a rule to make scrubbing easier — generalize its wording instead.
- One source file/cluster per invocation unless the user lists several.
- A genuinely un-generalizable pure-op is the only valid skip, and it must be justified out
  loud, not silent.

## Provenance
Born from a bulk extraction of one project's whole Claude setup into a portable repo: the
work of "read a project-coupled file → keep the principle → scrub the specifics → write
skill + methodology doc" was being done by hand per file, so it was encoded once here and
paired with the `pre-commit` leakage guard that enforces the scrub on every commit.
