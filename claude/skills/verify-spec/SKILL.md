---
name: verify-spec
description: Run an arbitrary end-to-end (e.g. Playwright) spec you already wrote against the LOCAL stack, then build a single-page HTML video-evidence gallery from the recordings and open it in a browser. Like /verify-ac, but for ad-hoc / bug-fix verification that ISN'T tied to a tracked acceptance-criteria item. Triggers on `/verify-spec <spec-path>`, "verify this spec with evidence", "run the spec and show the video", "prove this fix works in the browser". NOT for tracked-story AC (use /verify-ac) and NOT for merely re-opening an existing gallery (use /ac-evidence).
allowed-tools: Bash, Read, Write, Edit
---

# /verify-spec — evidence-backed verification of an ad-hoc / bug-fix spec

Run an end-to-end spec **you already wrote** against the running local stack and produce
verify-ac-style video evidence (a single self-contained HTML page, opened in a browser) — for
verifying a bug fix or any behavior that **doesn't have a tracked acceptance-criteria item**.

This is the bug-fix sibling of `/verify-ac` (which pulls AC from the tracker) and
`/ac-evidence` (which only re-opens an existing gallery). The two verify skills **share the
methodology in `methodology/evidence-backed-verification.md`** — read it; the durable rules
(verify the outcome not the action, real-input-path not injected state, the coverage map, the
single-page gallery, the iteration gate) are identical. The unit differs: verify-ac's unit is
an **AC fragment**; verify-spec's unit is an **observable behavior the fix changes**.

## Configure for your project (placeholders used below)

| Placeholder | Meaning |
|---|---|
| `<TEST_REPO>` | path to the E2E test repo (specs, page objects, fixtures, seeders) |
| `<LOCAL_URL>` | the local app URL the tests hit (e.g. `http://localhost:3000`) |
| `<STACK_CHECK>` | command(s) that prove the local backend + UI are up (ports listening, UI 200) |
| `<RUN_CMD>` | the runner invocation for a single local spec (env vars + `--project=local`) |
| `<LAUNCHER_RESTART>` | how to rebuild+restart the backend so a code change is live |
| `<STATE_DIR>` | `~/.local/share/<project>/` — stable dir for staged artifacts |
| `<EVIDENCE_OPENER>` | the companion command that opens the gallery (`/ac-evidence`) |
| `<PR_UPLOAD>` | how to attach artifacts to a PR (token + REST), if `--attach-pr` is used |

## Arguments

- **`<spec-path>`** (required): path to the spec, relative to `<TEST_REPO>`.
- **`<label>`** (optional, 2nd arg): basename for the evidence file →
  `test-results/<label>-evidence.html`. Defaults to the spec filename stem.
- **`--title "..."`** (optional): heading for the evidence page. Defaults to the label.
- **`--repro <ref>`** (optional): also capture the ORIGINAL bug on camera by running the
  spec's `[repro]`-tagged test against the pre-fix backend, then restoring. `<ref>` is what to
  diff the backend fix against (a branch or commit). Produces a before/after page. See Step R.
  Requires the spec to tag tests `[repro]` (buggy-behavior assertions) and `[verify]` (fixed).
- **`--attach-pr <id>`** (optional, repeatable): after building evidence, upload the clips +
  a thread linking them to the given PR. Add `--repo <name>` if the PR isn't in the current
  repo. See Step A.
- **`help` / `--help` / `-h` / `?`**: print this skill's description + Arguments and stop.

## Steps

### 0. Pre-flight: local stack must be up (NON-NEGOTIABLE)

Same gate as `/verify-ac` step 0 — cheap (<5s), catches the #1 foot-gun (forgot to start the
stack). Run `<STACK_CHECK>`: backend services responding, UI returns 200 on `<LOCAL_URL>`,
required ports listening. If any fails, STOP with a clear "start the stack first" — don't claim
the behavior is broken.

**If the fix is in a backend service, ensure the stack was (re)started AFTER the code change**
so the running binary actually has the fix. Restart only the affected service with
`<LAUNCHER_RESTART>` (preserve any worktree/stack identifier so you don't clobber a parallel
stack), then wait for its port to listen again before running.

### 0.5 Build the Behavior Coverage Map (NON-NEGOTIABLE)

The bug-fix analogue of verify-ac's AC Coverage Map (see methodology §7). A bug fix has no
FRs/AC, but it changes a set of **observable behaviors** — that's the unit here. Before
running, enumerate them and disposition every one; an affected surface with neither a clip nor
a cited test **blocks readiness** (silence is not coverage).

Derive the behaviors from **two sources**: the **bug report** (the symptom that must now be
absent) and the **fix's diff** (every surface/path it touches — a shared handler that feeds
multiple pages changes the behavior on *each* of them, so one fix can be several behaviors).

Write the map as a table — one row per **(affected surface/path, expected behavior)**,
capturing BOTH halves of the fix: the **symptom now absent** and the **correct behavior now
present**. Disposition each:

- **Demonstrated** — driven through the **real UI flow, on camera**, showing the **action →
  outcome contrast** (precondition visible → user performs the bug-triggering action →
  outcome). Not an end-state alone.
- **Explained** — covered by a **cited unit test** (`file:line`), when a surface genuinely
  can't be shown in the browser (e.g. a pure backend guard). Name the test; don't hand-wave.

| Surface / path | Expected behavior (symptom-absent + correct) | Disposition |
|---|---|---|
| Page A (list) | the deleted item no longer appears | Demonstrated (clip) |
| Page B (list) | same, via the shared handler | Demonstrated (clip) or Explained (handler test) |
| Derived indicator | gone once the item is filtered | Demonstrated (clip) |
| Mutation endpoint | rejects the action on a deleted item | Explained (handler test) + optional UI clip |

Put the map at the top of the evidence page (a "Behavior Coverage" card) so a reviewer sees
every behavior and its disposition — same role as the AC Coverage Map card in `/verify-ac`.

### 0.6 Drive the verified action through the real UI — NEVER the API (NON-NEGOTIABLE)

verify-spec (like verify-ac) verifies a fix **the way a user hits it**, so the
**action/behavior under test is performed through the real UI, on camera** — clicking the
control, typing into the field, opening the modal. A direct API/DB call for the thing you're
proving is the **inject-the-precondition anti-pattern** (methodology §2): it proves the
backend, not the user-visible fix, and leaves the action **off-camera** so the clip shows
nothing happening.

- **The thing you're proving = UI only.** If the bug is "deleted item still shows," the
  *deletion* must be a UI action, filmed — then observe the list. Do **not** delete it via an
  API call.
- **Only the inert backdrop = API seed.** Workspace, a parent record, a template, a baseline
  item to then act on — ambient precondition data the fix doesn't itself produce — may be
  API-seeded **in setup, off the recorded clip**. If the seed *is* the behavior under test,
  that's the anti-pattern, not seeding.
- **No dead air — the clip MUST open on the first real action (NON-NEGOTIABLE).** Seeding
  fixtures often create the recorded page *before* they seed, so tens of seconds of API setup
  get filmed with the browser idling on a home screen. You usually can't move that out of the
  recording (the auth token comes from the page), so **trim the leading seed/idle off the
  mp4** — see Step 2.5. A reviewer must never sit through the seed.

### 1. Run the spec against the local project

```bash
<RUN_CMD>   # e.g. BASE_URL=<LOCAL_URL> ENV=dev npx playwright test <spec-path> --project=local
```

- **The env/origin must be set correctly** so auth-setup and the tests use the **same origin**
  (`<LOCAL_URL>`) — if auth setup runs at a different origin, tokens land where tests can't
  read them and the page renders the login screen. The credentials the runner needs
  (test-user username/password, workspace) come from the env file the local project loads;
  without them auth-setup fails. Use the dedicated **test user's** credentials — never the
  developer's own login.
- The runner typically **wipes the whole `test-results/` dir at the start of every run**, so a
  saved session is recreated each time — don't rely on a session persisting across runs, and
  don't point a no-deps config at that file expecting it to survive.
- Pass the spec file path **explicitly**; never run the whole suite.

Capture stdout/exit code. If it fails for an **environmental** reason (stack down, auth),
surface verbatim and stop — don't claim the behavior is broken.

**Tag tests so phases can be selected.** Title fixed-behavior tests `[verify] ...` and
buggy-behavior tests `[repro] ...`; select a phase with `-g "\[verify\]"` / `-g "\[repro\]"`. A
`[repro]` test asserts the *undesirable* behavior (e.g. `expect(after).not.toEqual(before)`) so
it PASSES on the buggy backend and FAILS on the fixed one — intended; it's only ever run under
`--repro`.

**Exercise the bug across multiple inputs.** If the user edited several fields, the spec should
too — loop over ≥3 distinct cells (different rows AND columns); if the bug is "wrong after
refresh," reload after *each* edit and re-assert structure + that cell's persisted value. One
edit can pass by luck; several across different columns is the real proof.

### 2. Convert each test's video to mp4 — STASH OUTSIDE `test-results/`

A `video: on` recording yields one `test-results/<slug>/video.webm` per test. **The runner
wipes the entire `test-results/` dir at the start of every run** — so if you'll run the spec
again (any `--repro` phase, any later run), convert and copy the mp4s to a dir OUTSIDE
`test-results/` (e.g. `<STATE_DIR>/<label>-evidence/`) **immediately**, or the next run deletes
them. That same wipe deletes a previously-built `<label>-evidence.html` in `test-results/` —
fine when you regenerate it at the end, but never leave it as your only copy across a rerun.

```bash
mkdir -p <STATE_DIR>/<label>-evidence
cd <TEST_REPO>/test-results
for d in $(ls -td *-local 2>/dev/null); do
  [ -f "$d/video.webm" ] || continue
  ffmpeg -y -i "$d/video.webm" -c:v libx264 -pix_fmt yuv420p -movflags +faststart \
    "<STATE_DIR>/<label>-evidence/$d.mp4" >/dev/null 2>&1
  echo "stashed $d.mp4"
done
```

The dir name is the slugified test title — match it to caption correctly.

### 2.5 Trim the leading seed/idle so the clip opens on the first real action (NON-NEGOTIABLE)

The raw mp4 starts with recorded **seeding dead air** (the browser idling on a home screen
while the backdrop is API-seeded). Cut it so the embedded clip opens on the first real user
action. Don't guess the cut blindly — **find it from frames**:

```bash
mp4=<STATE_DIR>/<label>-evidence/<slug>.mp4
ffprobe -v error -show_entries format=duration -of default=nk=1:nw=1 "$mp4"   # total length
# Extract probe frames and Read the PNGs: the seed sits on the idle home screen; the action
# begins when the app navigates to the feature, opens the modal, etc.
for t in 15 25 30 35 40; do ffmpeg -hide_banner -loglevel error -ss $t -i "$mp4" -frames:v 1 \
  <STATE_DIR>/<label>-evidence/probe_$t.png; done
# Pick START = ~1s before the first action frame, then re-encode (frame-accurate):
ffmpeg -hide_banner -loglevel error -ss <START> -i "$mp4" -c:v libx264 -pix_fmt yuv420p \
  -movflags +faststart "${mp4%.mp4}-trim.mp4"
```

Embed the **`-trim.mp4`**, not the raw mp4. Verify by grabbing the first frame of the trimmed
clip and confirming it shows the action/navigation, NOT the idle home. (The deeper fix —
seeding in a non-recorded `beforeAll` context so there's nothing to trim — is a framework
change; until then, trimming is mandatory.)

### 3. Build ONE self-contained evidence HTML page

Write `test-results/<label>-evidence.html` as a **single self-contained file** — the videos
must be **embedded inline as base64 `data:video/mp4;base64,...` URIs**, NOT referenced as
external `src="foo.mp4"`. "One html with the videos in it" means the file plays on its own if
moved/copied anywhere; an HTML that points at sibling mp4s is wrong. Generate it with a small
script:

```bash
python3 - <<'PY'
import base64, pathlib
def b64(p): return base64.b64encode(pathlib.Path(p).read_bytes()).decode()
clips = {"UI — what it proves": "<label>-0.mp4", "API — what it proves": "<label>-1.mp4"}
cards = "".join(f'<div class="card"><h2>{t}</h2><video controls preload="metadata" '
                f'src="data:video/mp4;base64,{b64(f)}"></video></div>' for t,f in clips.items())
pathlib.Path("<label>-evidence.html").write_text(f"<!doctype html><meta charset=utf-8>...{cards}...")
PY
```

Each clip card needs: a short title (what it proves), a **PASS/FAIL** line, and a one-line
"what to look for" caption. Lead with a scenario card, a root-cause/summary card, and the
**Behavior Coverage Map** card from Step 0.5 (every affected behavior + its
Demonstrated/Explained disposition) — so a reviewer sees that every surface the fix touches is
accounted for, not just the one that was easy to film. There must be a Demonstrated clip per
behavior marked Demonstrated. One page only — never open per-clip mp4s as separate tabs. Delete
the loose intermediate mp4s once embedded.

For assertion-only tests (API checks with no meaningful visuals), still include the clip but
say so in the caption ("assertion-driven; runs in the background of this clip").

### Fixture selection — pick data that actually exercises the bug (NON-NEGOTIABLE)

Before writing the spec, confirm the target record reproduces the *scenario the user
described*, not a degenerate one. If a symptom only appears with multiple columns/rows/roles, a
record with one can't demonstrate it — re-read the user's description and match it. Query the
data store (read-only) to find a fixture that fits, then **assert the multiplicity in the spec
itself** (e.g. `expect(headers.length).toBeGreaterThanOrEqual(5)`) so a thin fixture fails
loudly instead of silently proving nothing.

### Fixture seeding — when the test user has no suitable data, SEED it (NON-NEGOTIABLE)

If the repro needs a record the automation user can't reach (empty dashboard, no editable
record, no entry), **do NOT skip verification, and do NOT switch to a developer account.** SEED
the fixture as a setup phase of the spec, through the **app's own input paths** (API POST / the
real create flow), never direct DB writes (same seeding-fidelity rule as verify-ac, methodology
§2). The test repo usually already has a seeding layer — reuse it, don't reinvent:

- **API seeders** that create the ambient backdrop (a workspace + parent record + template +
  a record in the needed state) via the real service API.
- **Ready-made fixtures** the spec depends on by destructured arg; these regenerate a fresh
  custom workspace per run.
- **Point the UI at the seeded workspace** after seeding (the seeders use a regenerated custom
  workspace) before navigating — otherwise the page still shows nothing — then reach the record
  by its returned id (direct URL) or by finding its row.

Seeding is part of the spec (a `beforeAll`/fixture dependency), so the run is self-contained and
repeatable. **Tear down** what you seeded when practical (custom-workspace fixtures self-clean),
but never let teardown gate the verdict. The failure this prevents: abandoning the browser proof
because the automation user's dashboard was empty, when the right move was to seed an editable
record via the create API.

### 4. Open it in a browser (MANDATORY close-out)

Open the gallery via `<EVIDENCE_OPENER>` (or `open -a "<browser>" <path>`). Print the absolute
path. After this, `<EVIDENCE_OPENER> <label>` re-opens it without re-running.

**Opening the gallery is non-optional — it is the run's final action.** The verification is not
"done" until the gallery is open; producing the HTML but leaving it closed reads as "no
evidence." When one batch run verified **multiple** bugs, build + open **every** gallery (one
per target). The only substitute is an explicitly headless/no-display context (cron) — there,
report the path(s) instead.

### Step R. `--repro <ref>` — capture the original bug too (before/after)

To show the undesirable behavior on camera, run the spec against the pre-fix backend, then
restore. Order matters: capture the FIXED clips first (canonical data), stash them, then go
buggy — the repro mutates data and the runner wipes `test-results/` each run.

1. **Fixed phase (current state):** run `-g "\[verify\]"`, convert + stash mp4s to
   `<STATE_DIR>/<label>-evidence/after-*.mp4`.
2. **Go buggy:** back up the fixed source file, revert it to `<ref>` (`git show <ref>:<path>` →
   write, or hand-edit the one hunk), then rebuild+restart the affected backend service with
   `<LAUNCHER_RESTART>` (preserve any worktree/stack identifier). Wait for the service port to
   listen again.
3. **Repro phase:** run `-g "\[repro\]"` (asserts the bug present → passes on the buggy
   backend), convert + stash to `<STATE_DIR>/<label>-evidence/before-*.mp4`.
4. **Restore:** copy the backed-up fixed source back, rebuild+restart, wait for the port. Verify
   the source shows the fix before leaving.
5. **Build before/after evidence:** one self-contained HTML with a red-bordered "Before — bug
   reproduced" card (the repro clip) and green-bordered "After — fixed" cards. Open it.

Caveats to surface: the repro run permanently mutates the dev fixture (the in-place fix won't
move it back); if the `[verify]` assertions are order-agnostic (stability, not a specific order)
this is harmless, but offer to reset the fixture. Two backend rebuilds happen — only the targeted
service changes; sibling worktree services are untouched if the stack identifier is preserved.

### Step A. `--attach-pr <id>` — upload evidence to the PR

Attach the clips to the pull request so reviewers see the proof inline. Mirrors verify-ac's
upload. The PR must already exist (a bug fix is often still uncommitted — open the PR first or
run this later).

```bash
# <PR_UPLOAD>: get a bearer token for the tracker API, then for each mp4:
#   1) PUT the mp4 as a PR attachment
#   2) POST a thread linking the uploaded attachment(s) (use the returned url/_links)
```

Respect any project gate that controls whether evidence is attached (e.g. a `/pr-attach`
toggle). Honor a "push the test repo's own branch" gate ONLY for the test repo's branch —
uploading artifacts to a *backend* PR is a separate action. If `--attach-pr` is given but no PR
exists yet, say so and offer to open the PR first rather than failing silently. Don't reference
cross-repo PRs in the thread body (a `#NNNN` ref renders as a wrong tracker link).

## Spec-authoring guardrails

- **Reproduce the user's LITERAL gesture with real input events, and cover EVERY input modality
  (NON-NEGOTIABLE).** The repro describes a human action — perform *that* action, with real
  events, not a programmatic shortcut that lands on the same value by a different path:
  - **Typing means typing.** Use `pressSequentially(...)` / `press("Backspace")`. Do **not**
    use `fill(...)` or `evaluate(el => el.value = ...)` to stand in for typing — `fill()` sets
    the value and fires one change event, bypassing the per-keystroke path the bug often lives
    in (e.g. backspacing a date field to empty produced `new Date('')`), and on camera it just
    blinks instead of showing a human type. The reviewer must SEE the reported gesture.
  - **One control, many input paths → exercise all of them.** A date field can be typed into
    AND set via its picker; a combobox can be typed or selected; a field can be pasted. A fix
    that works for one path can still be broken for another. Verify each path the user could
    use, in the same clip, and label each.
  - **Map the gesture to the bug's code path before writing the step.** Does my action traverse
    the exact handler the fix touches (the input's `onChange` on each keystroke incl. the empty
    value)? If a shortcut skips it, the green clip proves nothing.
  - **Verify each input method as a FULL loop: input → Save/commit → RELOAD → confirm persisted
    (NON-NEGOTIABLE).** "The field accepts input without crashing" is not the bar. For EACH
    method: perform the input, click Save, reload (navigate back to the same record), assert the
    value persisted in the correct field — then the next method. A method can accept input live
    yet fail to save, save the wrong value, or look right until refresh; only save+reload+re-read
    proves it. Refresh **between** methods so each starts from persisted state, not stale form
    state.
  - **When a control's literal gesture isn't automatable, SAY SO — never fake it.** Some
    controls can't be driven by their real gesture (a framework-controlled native
    `<input type=date>` ignores per-key events — only `fill()` moves it; its OS calendar popup
    isn't in the DOM). When the literal "type" vs "pick" gestures converge to the same
    automatable action, state that explicitly in the caption and to the user — do not present one
    `fill()` as two distinct gestures, and do not silently substitute `fill()` for "typing" while
    claiming the typing path is shown. If the distinct on-camera gestures are genuinely needed,
    that's a tooling limitation to surface, not a clip to fabricate.
- **Normalize volatile values in assertions.** When asserting grid/column *order* or *identity*,
  strip live figures the edit legitimately changes (e.g. a total embedded in a header). Compare
  structure, not the number you just edited.
- **Bound every cleanup step** (`fill`/`blur`/`waitForResponse`/`click`) with a timeout and
  wrap in try/catch. An un-timed `waitForResponse` in a restore block will hang the test past
  its real assertions and report a false failure.
- **Capture an API-level assertion when the bug is backend-shaped.** A `page.request.get/patch`
  against the service (bearer captured from any outgoing app request) is deterministic and
  immune to UI-render flakiness — often the strongest proof, with the UI clip as the visual
  companion.
- **Restore shared dev fixtures** you mutate, but treat the restore as best-effort — never let
  it gate the verdict.
- **When the bug is "looks wrong live but correct on refresh," add a hard reload to the spec.**
  After the edit + live assertion, reload, navigate back, and re-assert both the structure
  AND that the edited value persisted in the *same* cell — target that cell by its exact
  form-field `name`, not `.first()`, so you're reading the same position post-reload. This
  reproduces the user's own reproduction and proves persistence, not just transient render state.

## Provenance

Codified after a budget-grid column-reorder bug fix where there was no tracked AC to drive
`/verify-ac` but the user still wanted a browser-opened video proof. The flow — run-spec →
webm→mp4 → single self-contained evidence HTML → open in a browser — is verify-ac's
evidence-gallery steps extracted for ad-hoc specs. Extended with `--repro` before/after capture
(run the spec against the reverted backend to film the original bug), multi-input + per-edit
refresh coverage, and `--attach-pr` to upload the clips to the PR.
