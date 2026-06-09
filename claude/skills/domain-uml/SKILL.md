---
name: domain-uml
description: Generate UML class diagrams (Mermaid) for every service's Domain layer and write them to a single markdown file. Covers entities + value objects + relationships + attributes + key public methods, grouped one Mermaid block per service. Triggers on "/domain-uml", "draw the domain", "generate the domain UML", "diagram the entities", or any ask to produce a domain class diagram across a multi-service codebase.
allowed-tools: Bash, Read, Write, Edit
---

Produce a Mermaid `classDiagram` for each service's **Domain layer** and write the combined
result to a single markdown file. One section + one Mermaid block per service so a Markdown/
Mermaid renderer can draw each individually (a single mega-block is unrenderable).

The transferable principle is in `methodology/codebase-mapping.md` (§6–7); this skill is its
structural arm — the behavioral twin is `/map-slices`.

## Configure for your project (placeholders used below)

| Placeholder | Meaning |
|---|---|
| `<CODE_ROOT>` | the directory holding the service repos |
| `<DOMAIN_GLOB>` | how a service's Domain layer is named on disk (e.g. a `*.Domain` project dir, a `domain/` package, a `models/` module) |
| `<OUT_FILE>` | output markdown path (default `<CODE_ROOT>/DOMAIN-UML.md`) |

The steps assume a domain shape of **auditable aggregate roots + value objects + enums**;
adapt the parse rules to your language's class/struct/record syntax.

## Arguments

```
/domain-uml [output-path]
```

- **`[output-path]`** (optional) — absolute path to the output markdown file. Defaults to
  `<OUT_FILE>`. Always overwrite (regenerate from current source).

## Steps

### 1. Discover Domain projects

```bash
find <CODE_ROOT> -maxdepth 4 -type d -name "<DOMAIN_GLOB>" 2>/dev/null \
  | grep -v node_modules | sort
```

Don't hardcode the service list — use whatever the find returns. For each Domain dir, derive
the service display name from its path (e.g. the segment naming the service).

### 2. For each Domain project, enumerate entity files

List the domain source files. Skip:

- **Slim projection / lightweight types** — read-model projections are noise in a domain
  diagram.
- **Bare interfaces** — include only if they carry non-trivial members worth showing;
  otherwise list them in a one-line "Interfaces:" comment under the service heading.
- Generated/assembly metadata and anything under build-output dirs.

Keep all real entities, value objects, enums, and base classes (e.g. an `Auditable` base, an
audit-info value object).

### 3. Parse each file

`Read` each file. Extract:

- **Type declaration** — name, base type, and modifiers (sealed/abstract/record/enum).
- **Public properties** — type + name + nullability. Format as `+Type Name` in Mermaid.
- **Public methods** — skip constructors (mention a dual-constructor creation/persistence
  pattern only if the user asks); skip equality/hash/string overrides unless they carry domain
  logic; keep everything else. Format as `+returnType Name(paramTypes)`.
- **Enums** — list values inline as a `<<enumeration>>` class with each value as a member.
- **Relationships** — every property whose type (stripped of `?`, collection wrappers, arrays)
  is another domain class in the **same service**. Multiplicity:
  - `Foo` / `Foo?` → `1` (or `0..1` if nullable)
  - any collection of `Foo` → `*`
  - the property name becomes the association label.
- **Inheritance** — a base-class arrow (`Base <|-- Derived`) for any non-trivial base.
- **Cross-service references** — a type owned by another service that appears here as a
  foreign-key shape: render it as a node marked `<<external>>` so the reader knows it's an FK
  shape, not an owned entity.

### 4. Emit Mermaid

For each service, produce one fenced block:

````markdown
## Time Entry

```mermaid
classDiagram
    class Timesheet {
        +string Id
        +DateOnly EntryDate
        +decimal Hours
        +TimesheetStatus Status
        +Submit()
        +Approve(User)
        +Reject(User, string reason)
    }
    class TimesheetStatus {
        <<enumeration>>
        Draft
        Submitted
        Approved
        Rejected
    }
    Auditable <|-- Timesheet
    Timesheet "1" --> "1" Employee : Employee
    Timesheet "1" --> "*" TimeEntry : Entries
    Timesheet --> TimesheetStatus : Status
```
````

Keep each service's block self-contained — **don't draw arrows across service boundaries**;
the cross-service `<<external>>` placeholder makes the reference visible without coupling the
diagrams.

If a service's domain is large (>25 classes), split the Mermaid block into logical sub-blocks
under sub-headings (e.g. "Core entities", "Value objects", "Enums"). Don't let a single block
exceed ~25 classes — Mermaid degrades visually beyond that.

### 5. Assemble the output file

```markdown
# Domain UML

_Generated from source on YYYY-MM-DD. Regenerate via `/domain-uml`._

## <Service A>
<mermaid block(s)>

## <Service B>
<mermaid block(s)>

…
```

Order services by approximate domain size, largest first, so the most informative diagrams are
up top. Use today's date from the `currentDate` field, not a hardcoded one.

### 6. Write the file

- Target: the `[output-path]` arg, or `<OUT_FILE>` by default.
- Always overwrite — this file is generated, not hand-edited.
- After writing, run `wc -l` on the output and report: filename, total lines, services
  covered, total class count.

### 7. Report

One short paragraph:

> Wrote `<OUT_FILE>` (NNN lines). Covered N services and M total domain classes. Open in a
> Markdown viewer with Mermaid preview to view.

If any service produced zero classes (parse miss / empty Domain), call that out explicitly so
the user knows it's not a silent skip.

## Notes

- **Stay scoped to the Domain layer.** Don't pull in the application, API, or persistence
  layers — those would balloon the diagram and aren't the domain model.
- **Shared base types** (an audit base, an audit-info value object) are redeclared per service;
  showing them once per service is correct.
- Mermaid class diagrams choke on generic syntax — strip `<T>` from collection types when
  rendering; express the multiplicity on the relationship arrow instead.
- Don't draw enum-value flow or method bodies — class-level structure only.
- This skill regenerates from source every time. The file is not hand-maintained; commit it
  only if the team wants a checked-in snapshot.
- This skill is the **structural** view (the domain class model). For the **behavioral** view
  (use cases + scenarios + traces), use `/map-slices`.

## Help mode

If the argument is `help`/`--help`/`-h`/`?`, print this skill's description and Arguments
section instead of executing.
