# Methodology: evidence-backed acceptance verification

> Implemented by `claude/skills/verify-ac` (and its bug-fix sibling, verify-spec).

The goal is to answer "is this user story actually done?" with proof a human can *watch*,
not with a green checkmark you have to trust. The artifact is a real, checked-in end-to-end
test plus a single page of focused video clips — one per acceptance-criteria fragment.

These are the hard-won rules. Most were learned by getting them *wrong* first.

## 1. Verify the OUTCOME, not the action

The single most common self-deception: a clip that shows the *triggering action* (you
reassigned the role, you toggled the switch) but never the *promised result* (the warning
dialog, the recalculated value, the new icon). That is **not verification** — it's a clip of
you using the app. Every assertion must land on the result the AC promises. If you can't make
the outcome assertion pass, the AC is not verified. Never downgrade to "show the action and
call it done."

## 2. Produce the precondition via the REAL input path — never inject the detector's read-shape

When the AC is "X appears when condition Y holds," it is tempting to reach into the database
and write exactly the field/flag the implementation checks, then assert X appears. This is
**circular** — "teaching to the test." You've fabricated precisely the inputs the code reads,
so X is guaranteed by construction; you've proven the detector fires on synthetic data, not
that the feature works.

Instead, **drive the real user-facing flow that produces Y** (the check-in that sets the
value, the form save that writes the field), then observe X. Direct seeding is allowed only
for *ambient/reference data the feature doesn't itself produce* (an unrelated record, a lookup
row) — never for the precise state whose *production* is the behavior under test.

The tell that you've gone wrong: you keep hand-patching more internal fields to make the UI
render. That's reverse-engineering the end-state, not exercising the flow. If the real input
path can't be driven headlessly, *say so and mark the AC not fully verified* — a truthful
limitation beats a fake-green clip.

## 3. Cover EVERY input source the AC enumerates

If the AC says a value "can come from flow A and/or flow B," each named flow is a separate
thing to prove. One clip per source, each driving that source's real producer. A clip of flow
A does not verify flow B; an indicator clip on a pre-existing value verifies neither. Map each
source to its own recorded test at design time.

## 4. Proving ABSENCE requires framing the empty region

"X is not present" is only *visually* proven when the clip frames the exact location X would
occupy. An assertion that the element count is zero, passing while that region is scrolled
off-screen, is true but worthless as evidence — the element is merely off-camera, not
shown-absent. Bring the would-be location into frame, assert absence there, hold the outline
on it.

## 5. Action-succeeds-but-outcome-absent is a FORK — investigate which branch

When the steps complete but the outcome never renders, it is exactly one of:

- **Feature bug** — the app genuinely doesn't produce the outcome. This is a *real find*; the
  verification did its job. Report it as an AC failure with the repro and the impl `file:line`.
- **Test-interaction bug** — the gesture moved the screen but not the state the feature reads
  (a controlled component's visual changed while its bound value didn't), so the feature never
  triggered. Fix the gesture, not the feature.

Distinguish them by *reading the impl's outcome logic* ("for the state I drove, is it supposed
to fire?") AND *opening the trace viewer* (did the bound state actually change?). Never loop on
blind spec edits, and never present the action-only clip as progress while this is unresolved.

This generalizes into a **3-bucket heal triage** on any non-environmental failure: selector
drift (auto-heal the locator once, in the spec only), test-interaction bug (fix the gesture,
label it), or feature bug (stop — report FAIL, do not patch the spec to go green). Bound the
loop: at most two heal attempts, then escalate with the trace path and the impl line you read.
The bound exists because the failure mode it prevents — a 15-cycle blind-edit burn — is real.

## 6. Pre-flight the stack, and suspect the ENVIRONMENT before the source

Run a cheap (<5s) readiness check before any real work: backend up, UI returns 200, ports
listening. The most common foot-gun is verifying against a stack that isn't running, which
shows up as a multi-minute timeout.

And when a feature "isn't there" but the source is clearly correct: **the dev server is almost
certainly serving the wrong checkout/branch.** Check the running process's path and branch
*first* — before reading a single line of component internals. No-source-change + was-passing
⇒ environment, not source. A stale incremental build cache is a distant second cause; only
chase it after confirming the served checkout is right.

## 7. The AC Coverage Map: every fragment typed and dispositioned

Parse the AC into atomic fragments (split compound lines). Give each a **type**
(Demonstrated-in-UI · Backend · Convention · Out-of-UI · Context) and a **disposition**: a
video clip, or a concrete citation-backed explanation of where it's covered (which screen,
which backend test, which `path:line`). **Silence is a failure, not a skip.** "Out of scope
for UI" with no account is a gap. A non-UI fragment is *Explained*, never dropped. The report
leads with `Coverage: X/X fragments addressed — 0 unaddressed`; readiness requires zero
unaddressed.

## 8. The evidence gallery: one focused page, one clip per fragment

The runner records one video per test, so *the number of tests is the number of videos*.
Group ACs into one test when they form a narrative (shared state, cascading checks); split
when they're independent or test mutually exclusive states. The deliverable is a **single HTML
page** — one section per fragment, each video titled by AC identifier with a one-line "what to
look for." Demonstrated fragments get a video; Explained ones get a section stating the
disposition; unaddressed ones get a red callout. Scrolling top-to-bottom shows every fragment
and how each is closed.

Production details that matter: hold the asserted element on camera with a temporary outline
for a few seconds (a 4-second blur proves nothing); slow the runner so actions are visible;
match the video size to the viewport aspect (a mismatch bakes in a permanent letterbox bar);
and **trim the leading seed/idle** so the clip opens on the first real action, not on tens of
seconds of an idle home screen the fixtures were building behind.

## 9. The iteration gate: the author is the first human to watch

After the gallery opens, *stop and wait for the user to review*. This feedback loop — not the
test passing — is the point. The author watching their own evidence is how "is it really done"
actually gets answered. Only explicit approval advances to upload/handoff. No autonomous "looks
good to me, proceeding."

## 10a. The bug-fix variant: a Behavior Coverage Map instead of an AC Coverage Map

Implemented by `claude/skills/verify-spec` (an ad-hoc spec not tied to a tracked AC item).
Everything above still holds — same gallery, same outcome-not-action rule, same iteration gate
— but the *unit* changes. An AC fragment becomes an **observable behavior the fix changes**.

Derive those behaviors from **two sources**: the **bug report** (the symptom that must now be
absent) and the **fix's diff** (every surface/path it touches). A shared handler that feeds two
pages changes the behavior on *both* — so one fix is often several behaviors, and the easy one
to film is rarely the only one. Build a **Behavior Coverage Map**: one row per *(affected
surface, expected behavior)*, capturing both halves — the symptom now **absent** and the correct
behavior now **present** — each dispositioned *Demonstrated* (real-UI clip showing the action →
outcome contrast) or *Explained* (a cited unit test, for a pure backend guard you can't film). A
surface with neither blocks readiness; silence is not coverage. Put the map at the top of the
gallery, exactly as the AC Coverage Map sits atop the verify-ac gallery.

One sharpening of §1/§2 for bug fixes: **the action under test goes through the real UI, on
camera — never the API.** If the bug is "deleted item still shows," the *deletion* is a filmed UI
click, then you observe the list; deleting via an API call proves the backend, not the
user-visible fix, and leaves the clip showing nothing happen. The API may seed only the inert
backdrop, in setup, off the recorded clip.

## 10b. The gallery is an artifact: rebuild and serve it without re-running

The gallery is a **self-contained HTML file with the mp4s embedded as base64** — which makes it
a durable, portable artifact independent of the run that produced it. Two cheap capabilities
fall out of that, each its own skill:

- **Rebuild from surviving clips, no re-run** (`claude/skills/build-ac-evidence`). The runner
  typically wipes its results dir at the start of *every* run, so a gallery left only there
  vanishes on the next verify — but the per-test mp4s often survive elsewhere (a worktree's
  `evidence/<id>/`). Reassembling the HTML from those clips is far cheaper than re-running the
  whole spec just to regenerate a viewer. It loses the per-fragment prose (no AC context), so
  card titles are humanized from filenames; for the rich narration, re-run the full verify.
- **Serve it to another device** (`claude/skills/serve-evidence`). Because the HTML is
  self-contained, a plain static file server fronted by a private mesh VPN (tailnet-only, never
  a public funnel) lets you watch the evidence on a phone or second laptop — no app stack, no
  asset resolution. Stage the galleries into a *stable* dir first (the results dir gets wiped),
  then serve that. Real workspace data can appear in the recorded UI, so keep it tailnet-private.

A pure *opener* (`claude/skills/ac-evidence`) rounds out the family: it only resolves and opens
an existing gallery — no test, no ffmpeg, no regeneration — for re-watching between iterations.

## 11. Guardrails: verify, don't repair

The skill verifies; it never fixes. It only creates new spec files; it never modifies shared
page objects, fixtures, config, or the code under test. It never fabricates a verdict (only
what the runner printed). Seeds it creates **persist** until formal handoff (they're the BA/QA
fixture) and are tracked in a state file. And it never touches the user's auth state to force
an upload through — a write that fails while reads work is a permission scope issue to surface,
not a cache to clear.
