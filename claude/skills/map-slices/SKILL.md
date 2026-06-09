---
name: map-slices
description: Map every vertical slice (use case) of ONE service/area and emit two cross-referenced artifacts — a markdown catalog (use case → scenarios, traced surface → client-call → endpoint → request-handler → application-layer → persistence-partition) and Gherkin .feature files (one Feature per use case, Scenarios for happy path + variations + errors). Each slice is cross-referenced to the work items that built it. Triggers on "/map-slices <service>", "map the vertical slices", "map use cases and scenarios", "catalog the slices for X", "what are the use cases in service Y". One service per run — for the whole app, run it per service. NOT the domain class diagram (that's /domain-uml) and NOT acceptance-criteria verification (that's /verify-ac).
allowed-tools: Bash, Read, Write, Edit, Grep, Glob, Agent
---

Map the **vertical slices** of one service into a catalog of **use cases** (user-visible
capabilities, each traced end-to-end through the stack) and **scenarios** (the distinct paths
through a use case — happy path, validation failures, permission denials, empty/duplicate
states). Cross-reference every slice to the work items that built it. Emit a markdown catalog
**and** Gherkin `.feature` files.

The transferable principle is in `methodology/codebase-mapping.md`; the commands below are one
concrete instantiation (a layered service: UI route → typed hook → HTTP endpoint → request
handler → application handler → persistence partition).

## Configure for your project (placeholders used below)

| Placeholder | Meaning |
|---|---|
| `<UI_REPO>` | the app UI repo (routes/pages, data hooks) |
| `<SERVICE_REPO>` | a backend service repo (endpoints, handlers, persistence) |
| `<WORK_ITEM_CORPUS>` | a local export of the issue tracker / board (list of `{id, title, state, area, ac, description}`) used to cross-reference slices |
| `<OUT_DIR>` | output directory for the generated artifacts (default `./vertical-slices/`) |

The **architecture layers** below are generic. Map them to your stack's real names (see the
table at the end of `methodology/codebase-mapping.md`):

| Generic layer | Where it lives |
|---|---|
| `<surface>` | a UI route/page (and the modals/drawers it opens) — the use-case entry point |
| `<client-call>` | the typed data hook / API client method the surface invokes |
| `<endpoint>` | the HTTP route + verb (+ its authorization) |
| `<request-handler>` | the controller / handler that receives the request |
| `<application-layer>` | the command/query handler that holds the business logic |
| `<persistence>` | the document partition / table / aggregate the data lives in |

## Arguments

```
/map-slices <service> [--out <dir>]
```

- **`<service>`** (required) — which service/area to map. Fuzzy-match against the repos you
  have: accept the short name, the repo name, or the UI area. Discover the set dynamically
  rather than hardcoding it — e.g. enumerate `<SERVICE_REPO>` candidates and derive each one's
  display name and UI-area glob from its path.
- **`--out <dir>`** (optional) — output directory. Defaults to `<OUT_DIR>`.

If `<service>` is missing or ambiguous, list the discovered set and ask which one (one
question). Don't map all services in a single invocation — that's what per-service runs are
for; offer to loop if asked.

## Output layout

```
<OUT_DIR>/
├── README.md                      # index: each service, its use-case count, last-mapped date
├── <service>.md                   # the catalog for this service (use cases + scenarios + traces + work-item refs)
└── <service>/features/
    ├── <uc-slug>.feature          # one Gherkin Feature per use case
    └── ...
```

## Steps

### 1. Resolve the service

Map the argument to `{display name, repo dir, UI-area glob(s)}`. Confirm the repo dir exists.
Derive the **persistence partition prefix(es)** for the service later from its handlers — read
them, don't guess.

### 2. Sweep the code (fan out if large)

For a small service do this inline; for a large one consider one `Agent` per layer in
parallel. Collect, for THIS service only:

- **Surfaces** — `Glob` the UI route files under `<UI_REPO>` for this area. Each page (and each
  modal/drawer it opens) is a candidate use-case entry point.
- **Client calls** — the data hooks / API-client methods referenced by those pages. The hook
  name names the operation (`useExport…`, `useGet…`).
- **Endpoints + request handlers** — the controller/handler files under `<SERVICE_REPO>`. Read
  the route attribute, the verb, and the **authorization** (a required role, or "any
  authenticated user" for a bare read). The authorization IS the persona signal.
- **Application handlers** — the `{Verb}{Entity}Command` / `Get{Entity}Query` each request
  handler delegates to. This names the use case.
- **Persistence handlers + partitions** — the data-layer query/command handlers; read the
  partition-key shape.
- **Validators + domain exceptions** — validator rules and exception-throw sites in the
  application/domain layer. These are the raw material for the **non-happy scenarios** (each
  validation rule → a failure scenario; each exception → an error scenario with its status).

**Granularity — HYBRID (the standard):** the catalog groups by **user capability** (a CRUD
family = one use case, readable), but **every endpoint action gets its own Gherkin scenario**
so nothing is hidden behind a collapse. So "Manage X" is ONE catalog row, but its `.feature`
file has a distinct scenario for create / update / archive / get / list. To keep the collapse
honest, each multi-action use case MUST carry an **`Actions:`** enumeration listing every
folded endpoint (verb + route + handler) — that line is the audit trail proving the catalog
didn't drop an action.

Sanity check: sum the per-use-case `Actions:` counts and compare to the service's user-facing
endpoint count (total handlers minus internal/event/health). If they don't match, a slice is
missing or an action got silently folded — reconcile before writing.

A use case = one user-visible capability. A single read/aggregate endpoint is its own use
case; a CRUD family is one use case spanning its verbs. Internal/event/health endpoints
(routes containing `/internal/`, `/events/`, `*-health`) are NOT use cases — list them in a
separate "Internal / cross-service" table.

### 3. Cross-reference work items

For each use case, find the work items that built or touched it in `<WORK_ITEM_CORPUS>` (list
of `{id, title, state, area, iteration, changed, ac, description}`). The granular area is
usually the **title prefix before a `|`** (e.g. `"Area | Capability"`), not a coarse top-level
`area` field.

Match by the slice's domain nouns/verbs against `title` + `ac` + `description`. Example query:

```bash
python3 - <<'PY'
import json, re
items = json.load(open('<WORK_ITEM_CORPUS>'))
terms = [r"export", r"bill", r"timesheet"]   # per use case — your slice's domain terms
pat = re.compile("|".join(terms), re.I)
for s in items:
    blob = f"{s['title']} {s.get('ac','')} {s.get('description','')}"
    if pat.search(blob):
        print(s['id'], '|', s['state'], '|', s['title'])
PY
```

Attach the matching work-item ids (with state) to the use case. Prefer the item whose title
prefix names the slice. If none match, write `Items: (none found)` — **don't fabricate ids**.
Note `state` so the reader sees planned-vs-built.

### 4. Derive scenarios

For each use case, enumerate scenarios from the evidence — **don't invent**:

- **Happy path(s)** — the primary success flow (and any second success variant, e.g.
  "first-run (no prior)" vs "subsequent run").
- **Validation failures** — one per meaningful validator rule (not-null, range, format) →
  expected client error (e.g. 400).
- **Conflict / duplicate** — each duplicate-guard exception throw → expected conflict (e.g.
  409).
- **Referenced-entity-not-found** — each "referenced X not found" throw → expected not-found
  (e.g. 404).
- **Authorization** — if the action requires a specific role, a "wrong role → forbidden (403)"
  scenario; if it's a bare authenticated read, an "unauthenticated → unauthorized (401)"
  scenario.
- **Empty / boundary state** — empty list, no prior data, min/default values.

Tag each with a glyph in the catalog: ✅ happy, ⚠️ conflict/duplicate, ❌ validation, 🔎
not-found, 🔒 auth, ◻️ empty/boundary.

### 5. Write the markdown catalog — `<service>.md`

```markdown
# Vertical Slices — <Service Display Name>

_Generated from source + work-item corpus on YYYY-MM-DD via `/map-slices <service>`. Regenerate to refresh._

Service: `<SERVICE_REPO>` · UI area `<area>/` · persistence partitions `<prefix-{key}>`, …

| Use case | Persona | Scenarios | Items |
|---|---|---|---|
| [UC-01 Export records downstream](#uc-01) | Operations | ✅✅ ⚠️ 🔒 | #1054 (Closed), #1092 (New) |
| … | | | |

---

## UC-01 — Export records downstream  <a id="uc-01"></a>

**Persona:** Operations (requires the contributor role)
**Trace:** `<surface>` export page → `<client-call>` useExportRecords → `POST {workspace}/record-exports` → `<request-handler>` ExportRecordsController → `<application-layer>` ExportRecordsCommandHandler → `<persistence>` `record-{ws}-{ownerId}`
**Items:** #1054 _Records Export_ (Closed) · #1092 _Export Adjustments_ (New)

**Scenarios**
- ✅ **First export, no prior** — no previous export exists → start boundary defaults to the minimum, returns `{ exportedCount }`.
- ✅ **Subsequent export** — prior export exists → start = lastExport.end + 1.
- ⚠️ **Already exported** — range overlaps an existing export → duplicate-guard exception → **409 Conflict**.
- 🔒 **Wrong role** — caller lacks the contributor role → **403**.
```

One `##` section per use case. Keep the trace on one line, arrow-separated, with `file:line`
anchors where a reader would want to jump (request handler, application handler). Order use
cases roughly by user-facing prominence (primary list/dashboard views first, admin/config CRUD
last).

For any multi-action use case, include an **`Actions:`** block enumerating every folded
endpoint so the hybrid collapse is auditable:

```markdown
**Actions (5):**
- `POST {workspace}/service-codes` → AddServiceCodeController
- `PUT {workspace}/service-codes/{id}` → UpdateServiceCodeController
- `DELETE {workspace}/service-codes/{id}` → ArchiveServiceCodeController
- `GET {workspace}/service-codes/{id}` → GetServiceCodeController
- `GET {workspace}/service-codes` → ListServiceCodesController
```

Put the action count in the summary-table header too (e.g. "16 use cases / 26 actions / 35
scenarios"), so the reader sees both grains at a glance.

### 6. Write Gherkin — `<service>/features/<uc-slug>.feature`

One `Feature:` per use case. **Every endpoint action in the use case's `Actions:` block gets
at least one happy `Scenario:`** (this is the hybrid guarantee — a folded GET/List must still
appear as its own scenario), plus the non-happy scenarios from step 4. These are a
**documentation/spec artifact** — your E2E runner is almost certainly not Gherkin-driven, so
these aren't executed by it. Keep them declarative and business-readable (no
page-object/selector detail).

```gherkin
# UC-01 · items: #1054, #1092 · POST {workspace}/record-exports
Feature: Export records downstream
  As an Operations user
  I want to export approved records to the downstream system
  So that they flow downstream without manual re-entry

  Background:
    Given I am signed in with the Operations contributor role

  Scenario: First export when no prior export exists
    Given no export has ever been run for the workspace
    When I export records through end date "2026-05-31"
    Then the export start date is the minimum date
    And the response reports the exported record count

  Scenario: Range already exported
    Given an export already covers end date "2026-05-31"
    When I export records through end date "2026-05-31"
    Then the request is rejected with 409 Conflict

  Scenario: Caller lacks the required role
    Given I am signed in without the Operations contributor role
    When I export records through end date "2026-05-31"
    Then the request is rejected with 403 Forbidden
```

Slug = kebab of the use-case title (`export-records-downstream.feature`). Top comment carries
the UC id, work-item refs, and endpoint so the file is self-locating.

### 7. Update the index — `README.md`

Maintain a single index table across services (read-modify-write; don't clobber other
services' rows):

```markdown
# Vertical Slices

Per-service catalogs of use cases + scenarios, cross-referenced to work items. Regenerate a service with `/map-slices <service>`.

| Service | Use cases | Scenarios | Last mapped |
|---|---|---|---|
| [Time Entry](time-entry.md) | 9 | 31 | 2026-06-04 |
| [Project Management](project-management.md) | … | … | … |
```

Use today's date from the `currentDate` context field, not a hardcoded one.

### 8. Report

One short paragraph: which service, N use cases / M scenarios, how many slices got a
work-item match vs `(none found)`, the catalog path, and the feature-file count. Explicitly
flag any use case with **no scenario beyond happy path** (likely under-explored validators)
and any surface that produced **no use case** (possible coverage gap) so the reader knows it's
not a silent skip.

## Notes

- **One service per run.** For the whole app, run per service. Offer to loop if the user asks;
  don't fan a single invocation across all services (the output is per-service files anyway).
- **Don't fabricate work-item ids.** A `(none found)` is honest; a wrong `#NNNN` renders as a
  misleading work-item link.
- **Evidence over invention** for scenarios — every non-happy scenario must trace to a
  validator rule, an exception throw, or an authorization attribute you actually read. If you
  assert a 409 with no duplicate-guard exception behind it, you're guessing.
- **Persona** comes from the authorization on the endpoint action plus the UI area's audience,
  consistent across the catalog.
- **Cross-service slices** (e.g. a page in service A that reads data owned by service B) — list
  under the service that OWNS the data, and add a one-line "see also" under the consuming
  service. Don't duplicate the full slice.
- These files are generated, not hand-maintained. Commit them only if the team wants a
  checked-in snapshot; regenerate rather than edit.
- This skill catalogs **behavioral** slices (use cases/scenarios). For the **structural**
  domain model, use `/domain-uml`. For verifying a slice actually works in the browser, use
  `/verify-ac`.

## Help mode

If the argument is `help`/`--help`/`-h`/`?`, print this skill's description and Arguments
section instead of executing.
