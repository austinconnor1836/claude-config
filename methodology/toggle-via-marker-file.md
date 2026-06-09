# Methodology: toggle a behavior via a marker file

> The transferable mechanic behind a family of `on | off | status` toggle skills: the
> **presence or absence of a small state file** is the entire feature flag. Implemented
> generically by `claude/skills/feature-toggle`.

## The problem it solves

Agentic workflows accumulate **side-effects you sometimes want to suppress** — uploading
artifacts, pushing a branch, speaking responses aloud, sending a notification. You don't want
to delete the capability; you want a **persistent, cross-session switch** that any number of
skills can consult before doing the side-effect, and that a human (or the agent) can flip
with one command.

A memory note can't do this: "remember not to push" is passive text the model *might* recall.
An env var can't do it durably: it dies with the shell. The switch has to be **state on disk
that every caller checks deterministically** — and the simplest such state is a file that
either exists or doesn't.

## The mechanic: presence = one state, absence = the other

A single marker file under a known state dir is the flag.

- **File present → feature is in the marked state.** (Usually "disabled.")
- **File absent → feature is in the default state.** (Usually "enabled.")

That's it. No parsing, no contents — `[[ -f "$MARKER" ]]` is the whole read. `touch` sets it,
`rm -f` clears it. The check is a one-liner every caller can inline with zero dependencies:

```bash
if [[ -f "$HOME/.claude/<feature>-disabled" ]]; then
  echo "<feature> disabled — skipping. Run /<feature-toggle> on to re-enable."
  exit 0   # or `return 0` mid-function
fi
```

### Choose the default by which sense you name the file

The filename encodes the default through the *absence* state:

- Name it `<feature>-disabled` → **default enabled** (no file out of the box; the file's
  presence is the opt-*out*). Use when the side-effect is normally wanted and you occasionally
  suppress it.
- Name it `<feature>-enabled` → **default disabled** (the file's presence is the opt-*in*).
  Use when the side-effect is normally *unwanted* — e.g. a capability in progressive rollout
  that should stay off until deliberately turned on. (Ship the marker file pre-created so the
  default is genuinely off.)

Pick the sense so that the *risky* state requires an explicit file, and the safe default is
the simple `-f` test's negative.

## The three (or four) actions

A toggle skill exposes a tiny verb set, defaulting to `toggle`:

| Action | Effect |
|---|---|
| `on` / `enable` | clear the marker (or set it — depending on filename sense) → feature on |
| `off` / `disable` | set the marker → feature off |
| `toggle` *(default)* | flip current state |
| `status` | print current state; **no change** |

Keep the user-facing output to a single status line — `<feature>: ENABLED` /
`<feature>: DISABLED`. A toggle is not a place for narration.

## The two halves: the switch and the checks

This is the part that's easy to get wrong. A toggle skill has **two responsibilities split
across two kinds of file**:

1. **The toggle skill itself** only flips the marker and reports state. It does *not* contain
   the suppressed logic.
2. **Every caller that performs the side-effect** checks the marker at the top of its
   side-effect phase and short-circuits if suppressed. The toggle is useless unless the
   callers honor it.

So shipping a toggle means **two edits**: write the toggle skill, *and* add the guard clause
to each skill/script that does the thing. Document the call sites in the toggle skill ("Where
the check belongs") so the contract is discoverable and future side-effect sites get wired in.

```
toggle skill          →  touch / rm the marker, print status        (sets the flag)
side-effect callers   →  `[[ -f $MARKER ]] && { echo …; exit 0; }`  (read the flag)
```

## Independence: one marker per concern

Each suppressible side-effect gets its **own** marker file, never a shared multi-state one.
"Suppress artifact upload" and "suppress branch push" are independent decisions; modeling them
as two files (`<a>-disabled`, `<b>-disabled`) lets either flip without touching the other and
keeps each guard clause a trivial `-f` test. Resist the urge to build one config file with
flags — the value of the pattern is its near-zero-complexity read.

## Why this beats the alternatives

- **vs. a memory note:** deterministic. The harness/skill *tests a file*; it doesn't rely on
  the model remembering an instruction.
- **vs. an env var:** persistent across sessions and shells. Flip it once; it stays flipped
  until you flip it back. (An env var like `<FEATURE>_DISABLE=1` is still fine as a *one-off*,
  single-shell override layered on top.)
- **vs. a config key:** zero parsing, zero schema, atomic to set/clear, trivially inspectable
  (`ls`), and impossible to half-write.

## Adapting to your stack

- **State dir** — `~/.claude/` for agent-behavior toggles, or `~/.local/share/<app>/` for
  app-scoped ones. Just be consistent so callers find the marker.
- **Helper script (optional)** — a 20-line `<feature>-toggle [on|off|toggle|status]` that
  does the `touch`/`rm`/`-f` dance, so the skill wrapper is one line and every toggle behaves
  identically. The generic version is `claude/skills/feature-toggle`.
- **Guard clause** — copy the one-liner into each side-effect site. Optionally scope it (e.g.
  only suppress when the working directory is a particular repo) by ANDing an extra condition
  onto the `-f` test.
- **The marker is the API.** Anything — a skill, a hook, a shell script, another agent — can
  participate just by testing the file. That universality is the point.
