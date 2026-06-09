---
name: codify
description: "Route a learning/rule/preference to the CORRECT home (engineering-principles doc vs project conventions file vs mechanical lint/audit rule vs memory vs skill vs settings.json hook), then write it there following that destination's rules. Invoke this WHENEVER the user asks to persist a learning — 'remember this', 'add a rule', 'codify this', 'where should this go', 'don't make this mistake again'. It first CLASSIFIES the learning and recommends a primary + any secondary destinations (redirecting when the user named the wrong one, e.g. 'put it in the principles doc' for what is really a coding convention), then applies the edit."
---

# /codify — route a learning to its correct home

The user is trying to persist something they learned (a rule, a convention, a preference, a fact, an automated behavior). This skill decides **where it belongs** before writing it, so learnings stop landing in the wrong place (e.g. a coding convention stuffed into a process-principles doc, or an automated behavior written as a memory the harness can't execute).

**Always run the classification first — even when the user named a destination.** Users often say "add it to the principles doc" for something that is really a code-style convention, or "remember this" for something that needs a settings.json hook. Honor the *intent* (persist the learning durably), not the literal destination, and tell them if you're redirecting and why.

## Destinations (adapt names to your project)

This skill assumes a setup with these persistence homes. Map them to whatever your project actually uses:

| Role | Typical home |
|---|---|
| **Engineering principles / process gates** (non-negotiable workflow rules) | a `constitution.md` / `PRINCIPLES.md` / `ENGINEERING.md` |
| **Coding conventions** (idiomatic patterns, naming, layering) | `CLAUDE.md` (or `.github/copilot-instructions.md`) |
| **Mechanical, grep-able rules that should block CI/publish** | a lint rule / a conventions-audit checklist entry |
| **Facts, rationale, project state, preferences** | a memory file + its index |
| **A named, repeatable procedure** | a new skill |
| **An automated behavior the HARNESS must run on an event** | a `settings.json` hook |

## Arguments

- **(none)** — classify the most recent learning from the conversation.
- **`<text>`** — the learning to codify, stated inline.
- **`help` / `--help`** — print this skill's description + Arguments and stop.

## Step 1 — Restate the learning in one sentence

Pull the specific, generalizable rule out of the conversation (not the one-off incident). If it's vague, sharpen it to a testable "do X / don't do Y / when X then Y" form. Show the user this one-liner.

## Step 2 — Classify against the decision tree (first match wins, but collect ALL that apply)

Ask these in order:

1. **Is it an automated behavior the HARNESS must perform on an event?** ("every time I push, do X"; "after every commit, run Y"; "whenever a file matches Z, do W.") The model cannot guarantee to do these reliably from a memory — they must be a hook.
   → **settings.json hook** (delegate to a config skill if you have one). Memory/conventions can *describe* the intent, but the *mechanism* is the hook.

2. **Is it a multi-step procedure a human/agent triggers by name?** ("a flow that does A then B then C when I say /foo.")
   → **new skill** — but decide WHICH skills dir by **ownership, not habit**:
   - **Personal / cross-project / a workflow preference** (tied to *you*, not a specific codebase) → user-global `~/.claude/skills/<name>/`.
   - **Project-specific AND useful to teammates AND should version with the code it depends on** (encodes endpoints, schemas, ports, domain flows) → the project's checked-in `.claude/skills/<name>/` so it's PR-gated and shared.
   - **Smell test:** "would a teammate cloning the repo want this, and would it break if an endpoint/schema changed?" → yes ⇒ project repo. "Is it about *my* machine/workflow?" → user-global. Don't default to user-global just because that's where older project skills happen to sit.

3. **Is it a non-negotiable WORKFLOW / PROCESS gate, or a top-level engineering principle?** (PR-title rules, pre-push build/test gate, evidence-before-review, publish flow, a layering *principle* at the "where does business logic live" altitude.)
   → **engineering-principles doc** (constitution / PRINCIPLES.md). If versioned, bump the version + add a changelog line.

4. **Is it a concrete CODING convention** — "idiomatic code looks like X, not Y", tied to file/layer/naming patterns? (Where adapters go, DTO shape, hook patterns, date handling, import hygiene, "derived display flags belong in the presentation layer".)
   → **conventions file** (`CLAUDE.md`) under the right pattern heading, with a CORRECT/WRONG pair + a terse "common mistakes" entry.
   → **AND** if the rule is **grep-able** and should *block CI/publish*, also add a **mechanical lint/audit rule** so it's enforced by tooling, not by memory.

5. **Otherwise it's a FACT / "why" / preference / project state** (user role, a decision's rationale, a cost paid, ongoing work, an external pointer).
   → **memory** file + a one-line index entry.

**A learning often lands in two places.** The canonical split: the *rule* goes to its enforcement home (principles / conventions / hook / skill); the *why + cost + the incident that taught it* goes to a memory with `**Why:**` / `**How to apply:**`.

## Step 3 — Confirm the route (one line), redirect if needed

State: `→ <primary destination> [+ <secondary>]` and a one-clause reason. If this differs from what the user literally asked ("you said principles doc, but this is a coding convention → CLAUDE.md, because the principles doc is for process gates not code patterns"), say so plainly. If genuinely ambiguous between two homes, ask the user with `AskUserQuestion` rather than guess.

## Step 4 — Write it, honoring each destination's rules

- **Principles doc** — add/extend the principle, bump the version + add a changelog line, keep the same principle title across the doc. If the file is PR-protected, stage on a branch and open a PR rather than committing to the main branch directly.
- **Conventions file (CLAUDE.md)** — add under the right pattern heading with a CORRECT/WRONG code pair, and a terse numbered entry under a "Common Mistakes" list.
- **Mechanical lint/audit rule** — append the grep/heuristic + the canonical example so it runs in your audit/CI step.
- **Memory** — one fact per file, frontmatter (`name`, `description`, `metadata.type`), body with `**Why:**` / `**How to apply:**` for feedback/project types, `[[links]]` to related memories, convert relative dates to absolute. Add the one-line index pointer. Check for an existing file to update before creating a duplicate.
- **settings.json hook** — delegate to a config skill; don't hand-edit settings unless that skill is unavailable.
- **Skill** — scaffold `<skills-dir>/<name>/SKILL.md` with frontmatter (`name`, `description` with trigger phrases) and an `## Arguments` section.

## Step 5 — Report

List exactly what was written where (file paths), the version delta if any, and any follow-up the user must do (e.g. "principles change needs the PR merged", "want me to add the mechanical audit rule too?").

## Guardrails

- **Classify before writing — never skip to the literally-named destination.**
- **Don't duplicate the full rule into multiple enforcement homes.** One enforcement home + one memory for the why. The same coding rule in both the principles doc and the conventions file is redundancy that drifts.
- **Don't put automated-behavior promises in memory.** "Every time X do Y" that the harness must run is a hook, full stop — a memory can't make it fire.
- **Respect PR-protection.** If a destination file is protected, its edits need a branch + PR, not a direct push.
- **One learning per invocation** unless the user explicitly lists several.

## Provenance

The placement-router idea: decisions about where a learning belongs (principles vs conventions vs memory vs skill vs hook) were being made ad hoc and drifting; encoding the decision tree once and reusing it on every "remember this" request keeps each learning in the one home that actually enforces or surfaces it.
