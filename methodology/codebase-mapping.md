# Methodology: map a codebase — slices and structure

> Implemented by `claude/skills/map-slices` (behavioral: use cases + scenarios) and
> `claude/skills/domain-uml` (structural: domain class diagrams).

A working codebase already encodes its own specification — it just isn't written down in any
one place. **Mapping** is the act of recovering that specification from the source: walking
each user-visible capability through every architecture layer, and rendering the domain model
as a diagram. The output is documentation that is *derived*, not authored — so it can be
regenerated whenever the code moves, and it never drifts into fiction because every line of it
traces to a `path:line` you can open.

Two complementary views, same source:

| View | Unit | Artifact | Skill |
|---|---|---|---|
| **Behavioral** | use case (a user-visible capability) | a catalog + Gherkin `.feature` files | `map-slices` |
| **Structural** | domain entity / value object | a class diagram per service | `domain-uml` |

These are the hard-won rules. The recurring failure they prevent is **invented
documentation** — a catalog that asserts a scenario no validator backs, a diagram with a
relationship no field carries, a use case attributed to the wrong work item.

## 1. A use case is one vertical slice, traced through every layer

A **vertical slice** is one user-visible capability traced from the surface it's triggered on
all the way down to where its data lives. The trace is the whole point: a use case you can't
walk end-to-end isn't mapped, it's guessed. Generalize the trace to your stack's layers —
the shape is invariant even when the names differ:

```
<surface/route> → <client call / hook> → <endpoint + verb> → <request handler / controller>
  → <application / use-case handler> → <persistence partition / table / aggregate root>
```

Every arrow is a `path:line` you actually read. A missing arrow is a missing slice. The
**authorization** on the endpoint (a required role, or "any authenticated user" for a bare
read) is the **persona** signal — it tells you *who* the slice is for, which you carry into
the catalog and the Gherkin `As a …` line.

## 2. Evidence over invention — every scenario traces to a real artifact

A use case's **scenarios** are the distinct paths through it: the happy path(s), plus every
way it can deviate. You do not brainstorm these — you *read them off the code*:

| Scenario kind | Source artifact (read it, don't guess) |
|---|---|
| Happy path(s) | the primary success flow, plus any second success variant (first-run vs subsequent, etc.) |
| Validation failure | one per meaningful validator rule → the expected client error |
| Conflict / duplicate | each duplicate-guard exception throw → the conflict status |
| Referenced-entity-not-found | each "referenced X not found" throw → the not-found status |
| Authorization | a required-role endpoint → "wrong role → forbidden"; a bare-auth read → "unauthenticated → unauthorized" |
| Empty / boundary | empty list, no-prior-data, min/default values |

If you assert a conflict scenario with no duplicate-guard throw behind it, you're guessing —
and guessing is exactly what this methodology exists to stop. Every non-happy scenario must
point at a validator rule, an exception site, or an auth attribute you opened.

## 3. Hybrid granularity — group by capability, but never fold an action silently

The readable grain is the **user capability**: a full CRUD family is *one* use case, not five.
But collapsing five endpoints into one row invites silent loss — an archive action quietly
dropped, a list endpoint never cataloged. Two guards keep the collapse honest:

- **Every folded action is enumerated.** Each multi-action use case carries an `Actions:`
  block listing every endpoint it folds (verb + route + handler). That line is the audit trail.
- **Every action still gets its own scenario.** In the Gherkin file, a folded GET/List/archive
  each appears as its own `Scenario:` — the catalog groups, the feature file does not hide.

**Sanity check:** sum the per-use-case action counts and compare to the service's
user-facing endpoint count. A mismatch means a slice is missing or an action got folded
without an entry — reconcile before writing. Internal / event / health endpoints are *not*
use cases; list them separately so their exclusion is explicit, not silent.

## 4. One Gherkin Feature per use case — declarative, business-readable, not executable

Each use case becomes one `Feature:` with the `As a / I want / So that` triple drawn from the
persona and the capability. Scenarios are written in pure business language — no selectors, no
page objects, no implementation detail. They are a **specification artifact**, not a test
suite (your actual E2E runner is almost certainly not Gherkin-driven). The top comment carries
the use-case id, the work-item references, and the endpoint so the file is self-locating.

## 5. Cross-reference every slice to the work items that built it

A slice without provenance is hard to trust and harder to maintain. Match each use case
against the work-item corpus (titles + acceptance criteria + descriptions) by its domain
nouns and verbs, and attach the matching items **with their state** so the reader sees
built-vs-planned. The rule that makes this safe: **never fabricate a work-item id.** A wrong
id renders as a misleading link to an unrelated item; an honest "(none found)" costs nothing.
The granular area usually lives in the item's *title* (e.g. a `"Area | Capability"` prefix),
not a coarse top-level field — match on the part that actually names the slice.

## 6. Structural view: one diagram per service, domain layer only

The domain class diagram is the structural twin of the slice catalog. Scope it tightly:

- **Domain layer only.** Don't pull in the application, API, or persistence layers — they'd
  balloon the diagram and aren't the domain model. The domain owns genuine state and behavior;
  that's what the diagram shows.
- **One self-contained block per service.** Don't draw relationships across service
  boundaries. A type owned by another service that appears here as a foreign-key shape gets a
  node marked with an `<<external>>` stereotype — the reference is visible without coupling the
  diagrams.
- **Structure, not behavior.** Public properties (as typed attributes), key public methods
  (skip constructors, equality/hash/string overrides unless they carry domain logic), enums as
  enumeration nodes, inheritance arrows, and associations with multiplicity derived from the
  property type (a single ref → `1`/`0..1`, a collection → `*`) and labeled by the property
  name. No method bodies, no value-flow.
- **Keep blocks renderable.** Most Mermaid renderers degrade past ~25 classes in one block —
  split a large domain into sub-blocks under sub-headings. Strip generic syntax (`<T>`) from
  collection types; express multiplicity on the relationship arrow instead.

## 7. Generated, not hand-maintained — regenerate, don't edit

Both artifacts are **derived from source on every run** and overwritten. They are snapshots,
not living documents you hand-edit — when the code moves, you regenerate, you don't patch. If
a service or page produces zero output (a parse miss, an empty layer, a UI surface that
yielded no use case), call it out explicitly so the reader knows it's a real gap, not a silent
skip. Commit a snapshot only if the team wants one checked in; otherwise regenerate on demand.

## Adapting to your stack

The skills name one concrete layering — a UI route, a typed data hook, an HTTP endpoint, a
request-handler/controller, an application handler, a persistence partition — and one concrete
domain shape (an auditable aggregate root with value objects). Map those to *your* reality:

| Generic role | Your stack might call it |
|---|---|
| `<surface>` | a page, a screen, a CLI command, a queue consumer |
| `<client call>` | a typed hook, an API client method, an RPC stub |
| `<endpoint>` | a REST route, a GraphQL resolver, a gRPC method |
| `<request handler>` | a controller, a handler, a resolver |
| `<application layer>` | a command/query handler, a service method, a use-case interactor |
| `<persistence>` | a document partition, a table, an aggregate, an event stream |
| `<work-item corpus>` | your issue tracker / board export |
| `<authorization>` | a role attribute, a policy, a scope, a guard |

The *logic is invariant*: trace each use case through every layer you actually read, derive
scenarios from validators/exceptions/auth (never invent them), group by capability while
enumerating every folded action, write one declarative Gherkin Feature per use case,
cross-reference to the work items that built it, and render the domain layer per service.
Only the layer names are project-specific.
