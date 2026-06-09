---
name: diagnose
description: "Author and run a READ-ONLY, decision-tree root-cause diagnostic for a systemic \"symptom X across the system\" question — multiple users/entities affected, several plausible causes. Walks a likelihood-ordered tree, gathers file:line + data evidence at each branch, and emits a ranked root cause + concrete fix WITHOUT mutating code or data. Triggers on `/diagnose`, \"why is X empty/missing/broken for everyone\", \"root-cause this systemic symptom\", \"multiple users report X\". NOT for a single one-off bug (just debug it), NOT acceptance-criteria verification, NOT \"the page won't load at all\" (that's an outage). Use this as the SCAFFOLD to write a symptom-specific diagnostic skill."
allowed-tools: Bash, Read, Grep, Glob, AskUserQuestion
---

# /diagnose — read-only decision-tree root-cause diagnostic (scaffold)

A generic frame for answering **"why is symptom X happening across the system?"** by walking a
likelihood-ordered decision tree, confirming each branch with `file:line` + data evidence, and
ending in a **ranked root cause + concrete fix** — never mutating anything.

This is both **runnable** (fill in the symptom and go) and a **scaffold**: to make a durable
diagnostic for a recurring symptom, copy this into a symptom-specific skill (`diagnose-<symptom>`)
and bake in the surface map, the ranked causes, and the evidence queries for *that* symptom.

The governing principle is in `methodology/decision-tree-diagnostic.md` — read it; the five
properties (read-only, branch-cheapest-first, ranked self-contained branches, cite-evidence,
end-in-action) are the contract this skill implements.

## Configure for your symptom (placeholders used below)

| Placeholder | Meaning |
|---|---|
| `<SYMPTOM>` | the systemic complaint, e.g. "empty list where data is expected" |
| `<SURFACES>` | the distinct user-visible surfaces that can show the symptom (often several, each with its own backend path) |
| `<CODE_ROOTS>` | the repo path(s) holding the relevant code paths |
| `<DATA_STORE>` | the read-only data source to confirm against (DB/API), + how to query it |
| `<RANKED_CAUSES>` | the hypotheses, ordered by how many reports each explains |
| `<NEIGHBOR_SYMPTOM>` | the look-alike that's a *different* problem → which skill handles it |
| `<ESCALATION>` | who owns a cause you can't read/fix from here (compiled dep, auth pipeline) |

## Arguments

Optional, space-separated — the skill asks for whatever it needs via `AskUserQuestion`.

- `<surface>` — which surface shows the symptom (if there are several).
- `<scope>` — one entity/user or many; any shared trait (one segment? one tenant? new entities?).
- `<identifiers>` — the affected entity/user id(s), the tenant/workspace, etc. — what the
  confirming queries need.
- `help` / `--help` / `-h` / `?` — print this description + Arguments and stop.

## Step 0 — Scope and route (cheap, ALWAYS first)

The cheapest, most-discriminating branch. Ask (one consolidated `AskUserQuestion` if not supplied):

- **Which surface** is showing `<SYMPTOM>`? (enumerate `<SURFACES>`; or "more than one")
- **One entity/user or many?** Any shared trait (a segment, a tenant, recency)?
- **The identifiers** the confirming queries will need.

Then route — and **redirect look-alikes**:

- **Many entities, all surfaces affected** → jump to the *systemic* branches first (identity /
  permission mapping, then config/tenant). Don't waste time on per-entity edge cases.
- **One segment, one surface** → jump to that surface's specific branch.
- **One entity, one surface** → the surface-specific over-filtering / data-shape branches.
- **`<NEIGHBOR_SYMPTOM>` (e.g. won't render at all / infinite spinner / 401)** → WRONG SKILL.
  That's an outage/auth problem, not this symptom — name the right skill and stop.

If the symptom is served by several independent backend paths, **tabulate them first** — the
surface→path map is itself the first real discriminator (each path fails for unrelated reasons):

| Surface | Entry (UI/hook) | Endpoint | Backend path (controller → query → store) |
|---|---|---|---|
| `<surface A>` | … | … | … |
| `<surface B>` | … | … | … |

## Steps 1..N — one branch per ranked cause (likelihood order)

For **each** hypothesis in `<RANKED_CAUSES>`, front-loaded by how many reports it explains, run
the same three-move branch. Finish a branch before starting the next; don't interleave.

### a. Read the suspect code — cite `file:line`
Open the predicate / filter / gate / mapping that *could* produce `<SYMPTOM>` and quote it with
`path:line`. (Use `find_symbol` / `find_referencing_symbols` if a symbol-level toolchain is
available; otherwise Grep + Read.) State, precisely, *what condition would exclude the data*.

### b. Confirm in the data — READ-ONLY query / observation
Run a read-only query against `<DATA_STORE>` (or a browser network observation) to see what the
affected entity *actually* has, then check it against the predicate **by hand**:

- "The code drops entities whose status moved past the user's step" → query the entity's status →
  "confirmed: all in status Y; predicate requires X."
- **For client-side gates, the discriminator is "did the request even fire?"** — a blank view with
  **no** network call = a frontend gating bug (an `enabled:` guard, an empty dependency list); a
  call that **returns empty** = server-side. That one observation cleaves the tree.

Never theorize from code alone — a branch is only "confirmed" with the receipt (the row count, the
network entry, the `file:line`).

### c. End in a fix direction or an escalation
- **Confirmed** → state the concrete fix: the code change with `file:line`, the data correction,
  or — if the cause lives in a compiled/owned-elsewhere component (`<ESCALATION>`) — the team to
  escalate to and exactly what they need (a captured token, a claim-mapping config). **First check
  whether a fix branch/work item already exists** before proposing a re-implementation.
- **Ruled out** → say what evidence ruled it out, move to the next branch.

Cross-reference prior memory: a recurring symptom often already has a confirmed cause + agreed fix
recorded — reuse it instead of re-deriving.

## Reporting — a single ranked verdict

End every run with:

1. **Most-likely root cause** + the `file:line` evidence + which segment it hits.
2. **The query result / network observation** that confirmed it.
3. **The concrete fix direction** (code change with `file:line`, data correction, or escalation
   target).
4. **Anything undeterminable** and *why* (e.g. a compiled adapter whose claim mapping can't be
   read from source — needs a captured token or the owning team).

Every claim cites `file:line` or a query result. This skill **diagnoses and hands off**; it does
not apply the fix.

## Guardrails

- **READ-ONLY — non-negotiable.** Never edit code, write data, restart services, or "try a fix."
  A mutating diagnostic can destroy the evidence of the bug it's chasing. Output = diagnosis + a
  hand-off to whoever/whatever applies the fix.
- **Branch cheapest-first.** Step 0 (surface/scope) before any code reading — it collapses most of
  the tree for almost no effort.
- **Ranked, self-contained branches.** Order causes by probability; finish one before the next.
- **Cite evidence for every claim.** No `file:line` or query result ⇒ it's a hypothesis, not a
  finding — say so.
- **Redirect the neighbor symptom.** If it's actually `<NEIGHBOR_SYMPTOM>`, name the right skill
  and stop — don't diagnose the wrong problem.
- **Help mode.** `help` / `--help` / `-h` / `?` → print the description + Arguments and stop.

## Authoring a symptom-specific diagnostic from this scaffold

To turn this into a durable `diagnose-<symptom>` skill:

1. **Name the symptom and its neighbor** in the `description` (with trigger phrases), and the
   neighbor's correct skill in the NOT-clauses.
2. **Fill the surface→path table** — the distinct code paths that can produce the symptom.
3. **Write the ranked-causes list** as a short "what this playbook codifies" section — each cause
   one line, ordered by how many reports it explains, with the `file:line` of its suspect code.
4. **Bake the confirming query per branch** — the exact read-only query/observation that settles
   that branch, with the fields to compare.
5. **Record the escalation targets** for causes outside this repo.
6. Keep all five guardrails verbatim — they're what make the skill safe and trustworthy.

## Provenance

Generalized from a concrete diagnostic that root-caused a "whole segment of users sees an empty
list" symptom: the value wasn't the one symptom but the *shape* — a read-only walk of
likelihood-ordered hypotheses, each confirmed with code `file:line` + a read-only data query, each
ending in a fix or escalation. Encoded here as a reusable scaffold so the senior-engineer triage
for any systemic symptom can be authored once and re-run safely.
