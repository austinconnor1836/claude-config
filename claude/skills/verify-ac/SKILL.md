---
name: verify-ac
description: Verify the acceptance criteria of a user story by generating a real, checked-in end-to-end (e.g. Playwright) test, running it against a local stack, and reporting per-AC pass/fail backed by recorded video evidence. Triggers on "test the AC", "verify the AC", "check if story X is done", "is story X finished", "QA story X", or any request to confirm a user story's UI behavior is complete. Acts as an automated BA/QA — pulls AC from the tracker, drafts a spec using existing page objects, runs it, and emits an evidence-backed verdict. NOT for unit-test verification, code review, or backend-only stories.
allowed-tools: Bash, Read, Glob, Grep, Write, AskUserQuestion
---

Turn a user story's acceptance criteria into a **real, checked-in end-to-end test** in your
team's E2E test repo. Run it. Report per-AC pass/fail from actual test output, backed by
recorded video. Every invocation produces a durable artifact that contributes to the
regression suite — no ad-hoc browser-driving.

## Configure for your project (placeholders used below)

| Placeholder | Meaning |
|---|---|
| `<TEST_REPO>` | path to the E2E test repo (page objects, specs, fixtures) |
| `<UI_REPO>` | path to the app UI repo (the code under test) |
| `<TRACKER>` | the work-item source (issue tracker / project board) + how to fetch an item |
| `<LOCAL_URL>` | the local app URL the tests hit (e.g. `http://localhost:3000`) |
| `<STACK_CHECK>` | the command(s) that prove the local backend + UI are up |
| `<STATE_DIR>` | `~/.local/share/<project>/` — where seed-tracking JSON lives |
| `<EVIDENCE_OPENER>` | the companion skill/command that opens the evidence HTML in a browser |

The methodology in `methodology/evidence-backed-verification.md` is the durable part; the
commands below are one concrete instantiation (Playwright + a localhost stack).

## Inputs
- A work item ID.
- An optional `--open` flag to force-open the evidence HTML in the browser at the end.
  Default is **not** to open (the user keeps the evidence tab pinned and refreshes manually).
- If the work item ID is missing, ask via `AskUserQuestion`.

## Steps

### 0. Pre-flight stack readiness check (NON-NEGOTIABLE)

**Always run this first** — before any tracker fetch, before drafting, before any time
investment. The check is cheap (<5s) and catches the most common foot-gun: running the
verification without having started the local stack. Without this gate, a broken stack
manifests as a multi-minute `beforeEach` timeout, burning time before failing.

Run `<STACK_CHECK>` — typically: backend services responding, the UI returning 200 on
`<LOCAL_URL>`, required ports listening. If any fails: STOP, surface the failure with a
clear remediation ("start the stack first"), do NOT proceed.

**Phantom failures — verify WHICH checkout/branch the dev server is serving BEFORE
debugging source (NON-NEGOTIABLE first check).** If an AC fails as though the feature
"isn't there" or behaves like an older version — a control permanently disabled, a field
missing, an option list empty — and the source on the story branch is clearly correct, do
NOT start reading component internals. **The #1 cause is the dev server serving the WRONG
checkout** (a different branch/worktree than the one with the feature). First check (5s):
inspect the running dev-server process path and the branch it's on; if it's not the story's
checkout, that's the bug — restart from the right one. Only after confirming the served
checkout is correct should you chase a distant second cause like a stale incremental build
cache (`rm -rf .next` or equivalent). *No-source-change + was-passing ⇒ environment, not
source.*

### 1. Pull the story from the tracker
Fetch the work item (`<TRACKER>`). Read: title, area/component, state, the
as-a/I-want/so-that triple, the **acceptance criteria**, and the description.

**Drive off the spec's AC Coverage Map when one exists (NON-NEGOTIABLE).** If the story has
a spec with an `## Acceptance Criteria Coverage Map`, that table — not your own re-parse —
is the authoritative fragment list. Carry **every** fragment forward with its type
(Demonstrated-in-UI · Backend · Convention · Out-of-UI · Context) and disposition
(*Demonstrated* → owe a clip; *Explained* → carry the citation-backed explanation forward).
Reconcile against the live AC: a fragment in the tracker but not the map is a coverage gap
— surface it, don't silently drop it.

If no Coverage Map exists, build the equivalent inline: quote **every** atomic AC fragment
verbatim (split compound lines), assign each a type + disposition. **Every fragment must end
with a disposition — a clip OR a concrete, citation-backed explanation. Silence is a
failure, not a skip.** A non-UI fragment (permissions matrix, infra, doc updates) is
**Explained** — state *where* it's actually covered (which screen, which backend test, which
`path:line`) — never dropped as "out of scope" with no account.

### 2. Resolve the target test directory
Map the story's area/component to a directory under the test repo's `tests/` tree, mirroring
the existing convention. If unsure, list the subdirs and pick the closest; ask if no fit.

### 3. Survey existing infrastructure (read-only)
- Enumerate available **page objects** and **test-data/fixture** shapes.
- Read one or two existing specs in the target directory to learn the conventions (test
  wrapper, login pattern, project naming, fixture usage).
- Read the test runner config to enumerate available projects/environments — derive the
  list, don't hardcode it.

Read the page objects + fixtures you expect to reuse. **Do NOT modify any of these files.**

### 4. Confirm scope with the user (single `AskUserQuestion`)
Present: the parsed AC checklist (numbered, which you'll test vs skip-as-non-UI), the planned
spec path, the page objects you'll reuse, which environment/project to run under, and which
test user/role to log in as. If any AC needs a page-object method or locator that doesn't
exist today: **STOP and ask** whether to draft the page-object addition (separately, for
review) or have the user add it — never silently extend a page object.

### 4.5. Determine + provision the required TEST DATA (NON-NEGOTIABLE)
The stack being up is not enough — most verification runs fail on **missing fixtures**, not
code. Before generating the spec, work out exactly what data the AC needs, confirm it exists,
provision what's seedable, and surface what isn't.

> **PRODUCE THE PRECONDITION VIA THE REAL INPUT PATH — DON'T INJECT THE DETECTOR'S
> READ-SHAPE (NON-NEGOTIABLE).** When the AC is "X shows when condition Y holds," create Y by
> driving the **real user-facing flow that produces Y** (the flow that sets the value, the
> form save that writes the field, the admin screen that configures it), then observe X.
> **NEVER** write the exact internal data shape the implementation's predicate reads (e.g.
> inserting the precise field/flag the indicator code checks) and then assert X — that is
> circular ("teaching to the test"): you've fabricated precisely the inputs the code reads,
> so the assertion is guaranteed by construction and proves only that the detector fires on
> synthetic data, never that the feature works. **Direct DB seeding is allowed ONLY for
> ambient/reference data the feature does not itself produce** (an unrelated record, a lookup
> row) — never for the precise field/flag/status/event whose *production* is the behavior
> under test. Smell test: if your seed writes a value the impl predicate reads by the same
> name/shape, stop — find and drive the real producer. If the real input path genuinely can't
> be driven headlessly, **say so and mark the AC NOT fully verified** — a truthful limitation
> beats a fake-green clip. The tell that you've done this wrong: you keep hand-patching more
> internal fields to make the UI render — that's reverse-engineering the end-state, not
> exercising the flow.

> **COVER EVERY INPUT SOURCE THE AC ENUMERATES — ONE REAL-FLOW CLIP PER SOURCE
> (NON-NEGOTIABLE).** When the AC says a value/state can be produced by more than one flow
> ("the value can come from flow A *and/or* flow B"), each named flow is a *distinct thing to
> prove*. Produce a **separate clip per source**, each driving THAT flow's real producer,
> then observing the outcome. A clip of flow A does not verify flow B; an indicator clip on a
> value that already exists verifies neither. At spec-design time, enumerate the AC's input
> sources and map each to its own `test()` (its own video). If one source can't be driven
> headlessly, mark THAT source NOT fully verified and name it.

Then: enumerate fixtures from AC + impl; check existence read-only first; provision what's
seedable by you (field definitions, a row in the needed state, the value the gate reads —
set via the real flow); distinguish seedable vs **blocked** (depends on another in-flight
story's data) and surface it; and note **one-shot fixtures** (approve/consent flows consume
the fixture — re-seed before each re-run).

### 5. Generate the spec
Write the new file at the resolved path. Follow the repo's conventions (verify by reading
nearby specs first): import existing page objects — never inline raw locators; use `expect()`
assertions — never log-and-pass.

- **Each test must visually focus its evidence in the recorded video.** Use a
  `highlightAndHold` helper (tight assertion + a held ~4s outline on the asserted element) so
  the reviewer sees exactly what was checked, not a generic page tour.
- **The evidence must demonstrate the AC's OUTCOME, not just the triggering action
  (NON-NEGOTIABLE).** For every AC, the hard `expect()` is on the *result the AC promises*
  (the warning appears, the value persisted after reload, the row shows the icon) — NOT on "I
  clicked the thing." A clip that shows the action but never the outcome is **NOT
  verification**. If you can't make the outcome assertion pass, the AC is **not verified** —
  never downgrade to "show the action and call it done."
- **Proving ABSENCE requires the video to show the exact region where the element WOULD be
  (NON-NEGOTIABLE).** An "X is not present" AC is only *visually* verified when the clip
  frames the **specific location** the element would occupy. A `toHaveCount(0)` that passes
  while the region is scrolled off-screen is a true assertion but a worthless clip. Bring the
  would-be location into frame first, assert absence there, then hold the outline on it.
- **Action-succeeds-but-outcome-absent is a FORK, not a pass and not a flake — investigate
  which (NON-NEGOTIABLE).** It's either (a) a **feature bug** — the app genuinely doesn't
  produce the outcome (a real find; report it as an AC failure with the repro), or (b) a
  **test-interaction bug** — the gesture changed the screen but not the state the feature
  reads, so the feature never triggered. Distinguish by reading the impl's outcome logic AND
  opening the trace viewer. Don't loop on blind spec edits; don't present the action-only
  video as progress. (Operationalized as the 3-bucket triage in step 6.1.)

**Decide AC → `test()` grouping FIRST (NON-NEGOTIABLE).** The runner records ONE video per
`test()`, so the number of tests IS the number of videos. Group ACs into one test when they
form a natural narrative (shared state, cascading verification, sequential dependency) — use
`test.step()` per AC to label the timeline without splitting the recording. Split into
multiple tests when they test mutually exclusive states/roles, are functionally independent,
or genuinely benefit from per-AC deep-linking. Default: group by narrative.

**Pacing for human-reviewed videos:** slow the runner's actions (e.g. `slowMo`), and hold the
asserted element on camera with the outline helper for a few seconds. Make the video size
match the viewport aspect ratio — a mismatched size bakes a permanent letterbox bar into
every frame.

After writing, run the repo's lint/format on the new file to match style.

### 6. Run the spec
Run the single spec file explicitly (never the whole suite). For a local-stack run, ensure
the auth-setup and the tests use the **same origin** (`<LOCAL_URL>`) — if auth setup runs at
a different origin than the tests, tokens land where the tests can't read them and the page
renders the login screen. Capture stdout, stderr, exit code. If the run fails for an
**environmental** reason (stack down, tenant unreachable), surface that verbatim and stop —
don't mark an AC failed for an env reason.

### 6.1. Heal-on-failure triage (NON-NEGOTIABLE when a `test()` fails non-environmentally)
Don't jump to a FAIL verdict and don't loop on blind edits. Gather evidence first (open the
trace; read the impl's outcome logic — "for the state the test drove, is the outcome supposed
to fire?"), then classify into exactly one bucket:

| Bucket | Symptom | Action | Verdict |
|---|---|---|---|
| **0 — Selector drift** | Outcome element IS in the DOM but the locator missed it (text/role/test-id moved, timing). | Auto-heal once: re-target the locator **in the new spec only**, re-run. | None if re-run passes — the AC was always satisfied; the spec was stale. |
| **1 — Test-interaction bug** | The gesture changed the screen but not the bound state the feature reads. | Fix the **gesture** in the spec (real interaction, not a synthetic `fill`), re-run; the video must now show the OUTCOME. | None once the outcome renders — but label it "spec interaction was wrong, feature is correct." |
| **2 — Feature bug** | The impl genuinely doesn't produce the outcome for this valid state. | **STOP. Do NOT patch the spec to go green.** A real find. | **AC = FAIL** against the feature, with repro + the impl `file:line` that should have fired. |

**Loop bound (NON-NEGOTIABLE):** at most **two** heal attempts per failing test. After the
second, stop and escalate with: the bucket you believe it is, the trace path, the impl
`file:line` you read, and the locator/state that didn't reconcile. A heal may ONLY edit the
new spec file — never page objects, fixtures, config, or the code under test.

### 6.5. Produce the single-page evidence HTML (NON-NEGOTIABLE)
Each test produces its own video. The deliverable is a **single HTML page** at
`test-results/<story-id>-evidence.html` containing every AC video, titled by AC identifier,
with a one-line "what to look for" caption. Open that one URL — never open per-AC videos as
separate tabs (slugified filenames lose the AC binding).

1. **Get the authoritative AC→video mapping from the JSON reporter** (directory names are
   slugified+truncated; the JSON report has the real test title alongside each attachment).
   When a test lists multiple video attachments (a new tab opened), include ONLY the one for
   the tab where the final assertions ran — drop the idle origin tab's video.
2. **Convert each video → mp4** (re-encode; crop to the content area to remove any letterbox).
   **Trim the leading seed/idle so each clip opens on the first real action (NON-NEGOTIABLE)**
   — seeding fixtures often create the recorded page *before* they seed, so the clip starts
   with tens of seconds of an idle home screen. Probe a few frames, find where the AC flow
   begins, and cut ~1s before it. The reviewer's clip must open on the AC being exercised.
3. **Write `test-results/<story-id>-evidence.html`** — one `<section>` per AC fragment, each
   with an `<h2>` (AC identifier + one-line text), a one-line "what to look for" caption, and
   an autoplay/loop/muted `<video controls>`. **One section per AC Coverage Map fragment —
   Demonstrated AND Explained alike.** Demonstrated fragments get a video; Backend/Convention/
   Out-of-UI/Context fragments get a section with the **Explained** disposition verbatim (the
   cited test, the `path:line`, the system that handles it). A fragment with neither a clip
   nor an explanation gets a red "UNADDRESSED — blocks readiness" callout. The reviewer
   scrolling top-to-bottom must see every fragment and how each is closed.
4. **Open the gallery** (conditional) via `<EVIDENCE_OPENER>`. Default: do NOT auto-open
   (the user keeps a pinned tab and refreshes manually). The HTML must be **static** — no
   `<meta http-equiv="refresh">` / JS auto-reload, which restarts videos mid-playback. Open
   only when `--open` was passed, no evidence file existed before this run (first iteration),
   the user explicitly asks, or this is the final close-out of an end-to-end workflow run.

### 6.6. Iteration gate — user reviews videos, refines (NON-NEGOTIABLE)
After the gallery opens, ENTER A FEEDBACK LOOP. Do NOT proceed to upload / "done" until the
user explicitly approves. Substantive feedback ("the bar is still there", "this clip doesn't
show the AC", "FR-7's video is just the dashboard") is iteration input, not closure. Apply
it (fix the spec → re-run → re-convert → regenerate HTML; or fix the gallery presentation; or
if the *code under test* is broken, say so explicitly — the loop's job is to make the video
show the truth, not mask broken code). Capture new failure modes as memory rules. Only
explicit approval advances to upload.

### 7. Report per-AC pass/fail from real output
Parse the runner's output — PASS/FAIL/SKIP reflects the runner's verdict, never invented or
paraphrased; surface failure messages verbatim with `file:line`. Output a markdown report
with **one row per AC Coverage Map fragment** (Demonstrated and Explained alike), leading with
the completeness assertion (`Coverage: X/X AC fragments addressed — 0 unaddressed`). A
Demonstrated fragment that can't be driven headlessly is **downgraded to EXPLAINED with the
reason**, never reported as unaddressed-by-omission. End with one sentence: "complete — all N
fragments addressed" / "N unaddressed / M failures — see above" / "could not verify — env
blocker."

### 8. Hand off
The new spec is **uncommitted** in the test repo's working tree. Tell the user the absolute
path; they review and commit it. Do not commit on their behalf. If a page-object addition was
drafted, say where it is (also uncommitted, separate commit).

## Guardrails

- **Read but never modify** the shared test infrastructure: page objects, fixtures/entities,
  utils, global setup/teardown, runner config, package manifests, lock files, CI yaml.
- **Only create new files** — one spec per story under `tests/<area>/`. If the path exists,
  ask before overwriting.
- **Never auto-extend page objects.** If an AC needs a missing locator, stop and surface it.
- **Don't fabricate verdicts.** Only report what the runner printed. The trace is the
  artifact, not screenshots-as-proof.
- **Don't fix the code under test.** This skill verifies — failures are flagged, not patched.
- **Don't write to the database** beyond what existing tests already do, unless the user
  explicitly approves a write.
- **Seeds persist until formal handoff — never auto-clean them, and TRACK them
  (NON-NEGOTIABLE).** Any fixture a run creates stays until the story is handed off to BA/QA.
  Record every seed in `<STATE_DIR>/verify-ac-seeds.json` (story → entity id + mutation +
  revert + `handedOff:false`) at the moment you seed; cleanup happens later, after the user
  confirms handoff.
- **Never touch the user's auth state to "fix" upload failures.** Don't delete token caches or
  log the user out. If a write fails while reads work, it's a scope/permission mismatch — say
  so and ask the user to refresh their own login. They own their auth state, not the skill.
- **Don't commit anything.** The user reviews and commits the spec themselves.
- **Help mode.** If the argument is `help`/`--help`/`-h`/`?`, print this skill's description
  and Steps instead of executing.
