---
name: train
description: Supervised calibration loop for verification video evidence. Walk a story's verification evidence clip-by-clip; for each acceptance criterion, Claude states exactly what the video proves and the user adjudicates verified / not-verified-with-reason. Not-verified gaps get fixed (re-run that AC) and, when generalizable, codified so the same over-claim doesn't recur. Tracks a running accuracy scorecard. Triggers on `/train`, `/train <story-id>`, "train me on the evidence", "supervise my verification", "did I actually verify the AC", "grade my verify". NOT for running the verification itself (that's the verify skill) and NOT for merely re-opening the gallery (that's the evidence-opener).
allowed-tools: Bash, AskUserQuestion, Read, Write, Edit
---

Human-in-the-loop calibration for the **pre-review evidence gate**. The verification skill
produces video evidence and *I* assert each acceptance criterion (AC) passes — but the
dangerous failure is **over-claiming**: asserting an AC is proven when the clip doesn't
actually demonstrate it (a programmatic `fill()` shown as a real gesture, no
persistence-after-reload, the wrong field, the clip ending before the assertion). `/train`
closes that gap with the user as ground truth, and turns each correction into a durable rule.

This skill **only adjudicates and codifies** — it never re-runs the test harness itself (that's
the verify skill) and never re-records video.

## Configure for your project (placeholders used below)

| Placeholder | Meaning |
|---|---|
| `<EVIDENCE_DIR>` | where the per-story `*-evidence.html` galleries live (the verify skill's output dir) |
| `<TRACKER>` | the work-item source — how to fetch a story's AC list |
| `<EVIDENCE_OPENER>` | the companion skill/command that opens an evidence HTML in the browser |
| `<VERIFY_SKILL>` | the verification skill that re-runs a single AC and re-records video |
| `<SCORECARD>` | the calibration-log file (a memory note); created on first run and indexed |
| `<CONVENTION_HOMES>` | where a recurring over-claim rule gets codified (principles doc / verification memories) |

## Arguments

- **`<story-id>`** (e.g. `4231`): train against `<story-id>-evidence.html`.
- **No argument**: use the most recently modified `*-evidence.html` in `<EVIDENCE_DIR>`.
- **`help` / `--help` / `-h` / `?`**: print the description + this Arguments section and stop.

## Steps

1. **Resolve + open the evidence.** Same resolution the evidence-opener uses: if a story id was
   given, target `<EVIDENCE_DIR>/<story-id>-evidence.html`; otherwise take the most recently
   modified `*-evidence.html`. Open it in the browser. If no evidence exists, **stop** and point
   the user at the verify skill — there is nothing to adjudicate without a gallery.

2. **Enumerate the ACs + my claims.** Pull the story's ACs from `<TRACKER>` (or the spec's
   acceptance scenarios) and pair each with the clip(s) in the gallery. For **each AC**, write a
   one-line **claim**: *what I assert the video proves*, naming the gesture and the assertion
   (e.g. "AC-3: types `2026-04-15` into Received Date → clicks Save → reloads page → the value is
   still shown → therefore persisted"). Be specific about the gesture (real type vs `fill()`),
   the save, the reload, and the final assertion. Vague claims ("the field works") are themselves
   a finding — sharpen before asking.

3. **Adjudicate ONE AC at a time.** For each AC, present the claim and ask the user via
   `AskUserQuestion`:
   - **Verified** — the clip shows exactly that.
   - **Not verified — gesture faked / missing** (e.g. `fill()` presented as typing; a control's
     real gesture wasn't driven).
   - **Not verified — assertion missing** (e.g. no reload, no persistence check, clip ends early,
     wrong field/page).
   - **Not verified — other** (user explains).
   The user can always add a free-text reason. Never batch ACs into one question; let an earlier
   verdict inform the next.

4. **On a "not verified" verdict:**
   a. Record the gap precisely (AC, the claim, what the user said was missing/faked).
   b. **Fix it**: surface the corrected verification step needed (e.g. "drive each input method
      through input→Save→reload→assert-persisted; for a native control whose keystrokes aren't
      driver-controllable, state the limitation rather than presenting one `fill()` as two
      gestures"). Offer to re-run `<VERIFY_SKILL> <id>` for that AC. **Do not mark the story
      Ready** while any AC is unverified.
   c. **Codify if generalizable**: if the gap is a *recurring* over-claim pattern (not a one-off
      story quirk), propose a codified delta into `<CONVENTION_HOMES>` — the placement routing is
      the codify skill's job. Most belong in the existing verification memories (the
      "exercise every input path through the full loop" rule, the "verify the outcome not the
      action" rule), or a new one if it's a genuinely new pattern. Ask before writing
      (per-finding); promote to a top-level principle only if it rises to that altitude.

5. **Update the scorecard.** Append to `<SCORECARD>` (create it the first time, and index it):
   - a dated row per session: story id, ACs adjudicated, verified count, not-verified count, and
     the recurring-pattern tags hit (e.g. `faked-gesture`, `no-reload`, `wrong-field`).
   - a running list of the top recurring over-claim patterns, so the next verification pre-empts
     them.

6. **Report.** Print: per-AC verdicts, the gaps found, what was fixed / queued for re-run, any
   codified deltas, and the updated accuracy (verified / total this session, and lifetime from the
   scorecard).

## Guardrails

- **Never marks a story Ready / promotes a PR.** A "not verified" AC blocks promotion exactly
  like a failing build — surface it, don't paper over it.
- **Adjudication is the user's, not mine.** I sharpen the claim and propose the verdict's
  consequences; the user decides verified/not. Silence is not "verified."
- **Doesn't run the harness or re-record.** Re-running is the verify skill; re-opening is the
  evidence-opener. This skill reads the existing gallery and adjudicates.
- **Codify only with per-finding approval.** A one-off story quirk is fixed, not memorized; only
  recurring over-claim patterns become durable rules.
- **Honesty over throughput.** The whole point is catching my over-claims — if a claim is shaky,
  say so and downgrade it before the user has to.

## Provenance

Proposed by a user mid-sprint while reviewing verification evidence: *would it be beneficial to
have a skill that lets me supervise the output you provide in the html video artifacts by telling
you whether you actually verified the AC or not?* It operationalizes the existing pre-review
evidence gate as a supervised calibration loop, building on the canonical over-claim scar —
presenting one programmatic `fill()` as two distinct real gestures.
