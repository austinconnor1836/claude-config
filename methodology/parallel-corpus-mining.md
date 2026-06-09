# Methodology: parallel corpus mining into a deduplicated, ID-stable pool

> The transferable pattern behind two project-specific mining skills (one fanning research
> subagents across a codebase to extract quiz questions, one batch-reading a work-item corpus
> to extract business rules). Both are the same machine: **fan out N workers over disjoint
> slices of a large corpus → each returns structured records in one canonical schema →
> orchestrator dedupes against what exists → appends with block-allocated IDs.** It applies to
> any structured extraction from a corpus too big to read in one pass.

## The problem it solves

You have a corpus too large to process in a single context — a multi-service codebase, a
backlog of thousands of work items, a pile of documents — and you want to distill it into a
curated, growing collection of structured records (rules, questions, facts, test cases,
entities). Doing it serially is slow and the single agent loses the thread halfway through.
Doing it ad-hoc produces duplicates, ID collisions, and inconsistent record shapes that the
downstream consumer can't ingest.

The pattern makes the extraction **parallel, idempotent, and append-safe**, so you can run it
repeatedly over the lifetime of the corpus and each run only adds what's genuinely new.

## The core shape: fan-out → canonical schema → dedupe → block-allocated append

Four invariants, each load-bearing:

### 1. Partition the corpus into disjoint research areas, one worker each

Carve the corpus along its natural seams — one worker per service, per cross-cutting concern,
per UI surface, per process area; or per contiguous index range / sprint / area path for a
flat list. Each worker **owns one slice and reads it thoroughly** (read + grep liberally,
don't rely on excerpts), and returns its records. Disjoint ownership is what lets them run
concurrently without stepping on each other.

Two ways to fan out, depending on corpus kind:

- **Research subagents** (for a codebase / unstructured corpus): spawn N agents in *one*
  message, each with a scoped prompt — its area, its target bucket, its primary tag, the
  output path to write, and a "print DONE when finished" sentinel. Collect on completion
  (notification-driven; don't poll). Each returns ~10 records so the batch stays reviewable.
- **Batch reads** (for a structured corpus like a work-item list): the orchestrator itself
  walks a bounded slice (10–30 items) per run, classifying and extracting inline. No
  subagents needed when the records are short and the corpus is already structured.

### 2. One canonical record schema, validated at the boundary

Every worker emits the **same record shape**, defined once. The orchestrator validates each
incoming record against it and *rejects the malformed ones* rather than letting them corrupt
the pool. Typical reject reasons: not the expected container type, a required field missing,
an enum/index out of range, a citation too vague to be useful ("code", "domain"). Rejections
go to stderr with reasons; the merge proceeds with the valid subset — one bad worker never
fails the whole run.

The schema should force *quality*, not just structure. For an extracted record this means:
a concrete citation (`file:line`, a rule id, a work-item/PR number — never vague), the record
keyed to *behavior or a rule* rather than an identifier in isolation, and for multiple-choice
records, plausible distractors mapped to real misconceptions rather than strawmen.

### 3. Dedupe against everything that already exists

Before appending, load the entire existing pool and build a **normalized key set** — e.g. the
record's prompt or statement, whitespace-collapsed and lowercased. Drop any incoming record
whose key already exists. Hand the existing keys to the workers up front as a **deny-list**,
so they can self-censor and pivot to less-covered corners instead of regenerating known
records. Dedup on *both* sides: workers avoid obvious overlap, the orchestrator catches the
rest. For a near-duplicate that carries a *new source*, prefer enriching the existing record
(append the new citation) over creating a parallel one.

### 4. Block-allocated IDs so appends never collide

IDs must stay globally unique across a pool that's assembled from many files and grown across
many runs. The scheme: **give each bucket its own reserved numeric block** (bucket 1 → 1–999,
bucket 2 → 1000–1999, …) and within a bucket allocate `max(existing_id) + 1`. New buckets
take the next free block. Workers leave the ID as a placeholder (`0`); **only the orchestrator
assigns real IDs**, because only it sees the whole pool. This is what makes the operation
append-only and re-runnable — a new run never has to touch or renumber existing records, and
two buckets can never collide because their blocks don't overlap.

## Idempotency is the whole point

The defining property: **running it again is safe and additive.** A progress/state file
records what's already been processed (last index reached, the set of consumed item ids,
counts per bucket) so a later run picks up where the last left off and never re-mines the same
input. Combined with dedup + block IDs, this means you can run the mine on a schedule, after
every corpus change, indefinitely — each pass only adds the delta. Never auto-rearrange or
renumber existing records to make room; append at the end and let the block scheme keep IDs
clean.

## Multi-round saturation (for the fan-out variant)

When subagents fan out, a single round rarely exhausts the corpus, and too many rounds waste
work. Run **rounds** of (fan out N → merge → measure the delta) with an explicit stopping rule
that fires on *any* of:

- a cumulative new-record target reached,
- a hard round ceiling (safety cap against infinite loops),
- a round that adds fewer than a threshold of net-new records (**saturation** — the corpus is
  tapped out relative to the workers' current scope), or
- a round that produced no worker output at all (transient failure — abort, don't spin).

Between rounds, **rebuild the deny-list** from the just-appended records and relaunch, telling
the workers to pivot to less-mined corners since their surface is shrinking. The
diminishing-returns signal (round 3 fires) is the natural, automatic stopping point.

## Run it autonomously

This is a batch job, not a conversation. Run end-to-end without clarifying questions or
"should I continue?" prompts — fan out, merge, check the stopping criterion, loop or stop,
then print one summary: per-area counts, how many were kept vs dropped-as-duplicate vs
dropped-as-invalid, and the new per-bucket totals. The only human touch points are kicking it
off and (optionally) restricting it to a subset of areas.

## Curation discipline (don't over-classify, don't drop)

When extraction has to *bucket* a record and the right bucket is genuinely ambiguous, route it
to an explicit **unclassified holding bucket** rather than guessing — a wrong confident
classification is harder to find later than an honest "needs sorting." Never silently drop a
record because it didn't fit. And extract the *normalized rule*, not the raw source text:
verbatim source is too long and full of local shorthand; the value is in distilling it to the
canonical shape.

## Adapting to your stack

The invariant: *partition the corpus → one worker per slice → emit one validated schema →
dedupe against existing via a normalized key + deny-list → append with block-allocated IDs →
record progress so re-runs are additive.* Map the placeholders — the corpus (codebase /
backlog / docs), the worker mechanism (parallel subagents vs orchestrator batch reads), the
record schema (questions / rules / facts / test cases), the pool files, and the
progress-state file. The pattern is indifferent to *what* you're extracting; it's a general
recipe for turning a too-big-to-read corpus into a curated, ID-stable, idempotently-growable
collection.
