# Methodology: supervised verification calibration

> Implemented by `claude/skills/train`. Sibling of `methodology/evidence-backed-verification.md` —
> that doc produces the evidence; this one *grades the agent's reading of it*.

## The problem it solves

An agent that produces verification evidence and *also* judges whether that evidence proves the
acceptance criteria is grading its own homework. The dangerous failure isn't a red test — a red
test is honest. It's the **over-claim**: the agent asserts an AC is proven when the clip doesn't
actually demonstrate it. The clip shows the *action* but not the *outcome*; a programmatic field
write is narrated as a real keystroke; there's no reload so "persisted" is unproven; the clip ends
one frame before the assertion; it's the wrong field entirely.

Over-claims are insidious because the artifact *looks* complete — there's a video, there's a green
verdict, the gallery scrolls top to bottom. Only a human who actually watches each clip against the
specific claim catches the gap. `/train` is the structured loop that makes that human review happen
and converts each catch into a rule.

## The core insight: calibration is a separate act from verification

Running the test and judging the evidence are two different jobs, and folding them into one agent
removes the adversary. Calibration re-introduces it:

- **The agent states a falsifiable claim per AC** — not "the field works" but "types X → Save →
  reload → value still shown → therefore persisted." A vague claim can't be adjudicated; sharpening
  it is itself the first finding.
- **The user is ground truth, one AC at a time.** The user — not the agent — decides verified vs
  not. Silence is never "verified." Adjudicating one AC at a time lets an earlier verdict inform the
  next (once you've seen one faked gesture, you look harder at the rest).
- **A "not verified" verdict blocks promotion exactly like a failing build.** It is surfaced and
  fixed (re-run that AC), never papered over.

## The over-claim taxonomy

Most over-claims fall into a small set of named buckets — naming them is what makes them catchable
and codifiable:

| Bucket | What it looks like | The honest version |
|---|---|---|
| **Faked / missing gesture** | A programmatic value-set narrated as a user typing/clicking; a real control's gesture never driven | Drive the real gesture, or state plainly that the control isn't driver-controllable |
| **Missing assertion** | Action shown, promised outcome never asserted (no reload → "persisted" unproven; clip ends early; element off-camera) | Assert on the outcome the AC promises, in frame, held on camera |
| **Wrong target** | Right action on the wrong field / page / record | Re-target to exactly what the AC names |
| **Synthetic precondition** | The exact state the impl reads was injected, so the detector fires by construction | Produce the precondition via the real user flow |

These map one-to-one onto the evidence rules in `evidence-backed-verification.md` — calibration is
the enforcement loop for that doc.

## The codify-on-recurrence rule

Not every gap is worth memorizing. A one-off story quirk is *fixed* and forgotten. But a gap that
**recurs** — the same over-claim pattern across stories — is a calibration defect in the agent, and
it gets codified (routed to its correct home by the codify skill) so the next verification run
pre-empts it. The discipline: fix every gap, codify only the recurring pattern, and ask before
writing each rule.

## The scorecard: track accuracy over time

A running log — one dated row per session (ACs adjudicated, verified, not-verified, the pattern
tags hit) plus a top-N list of recurring over-claim patterns — turns calibration from a one-off into
a trend. Lifetime accuracy (verified / total) is the headline metric; the top recurring patterns are
the pre-flight checklist the *next* verification consults before claiming anything. The scorecard is
how you know whether the agent is actually getting more honest or just being corrected the same way
forever.

## Boundaries

The calibration loop **only adjudicates and codifies**. It never re-runs the test harness (that's
the verify skill) and never merely re-opens the gallery (that's the evidence-opener). It never marks
a story Ready or promotes a PR — that gate stays human. Keeping it read-only-plus-codify is what
keeps it honest: a calibrator that could also re-record video could quietly re-record until the clip
matched the claim, which is the original sin in a new costume.

## Adapting to your stack

The skill names placeholders — the evidence directory, the tracker, the verify skill, the scorecard
file, the codify destinations. Map them to your reality: your "evidence gallery" might be a CI
artifact bundle, your "tracker" a different board, your "scorecard" a row in a sheet. The invariant
is the loop: *claim per AC → user adjudicates → fix gaps → codify recurrences → log accuracy*. The
adversarial separation between producing evidence and grading it is the whole point; don't collapse
it back into one step to save a round-trip.
