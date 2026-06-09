---
name: feature-toggle
description: "Flip a persistent on/off switch for any suppressible agent behavior, backed by a marker file under ~/.claude. `/feature-toggle <name> on|off|status` (or `toggle`, the default) sets/clears the marker; every skill or script that performs the side-effect checks the marker and short-circuits when it's off. The generic distillation of per-behavior toggles (artifact-upload, branch-push, voice-readback, notifications). Triggers on `/feature-toggle <name> [on|off|toggle|status]`, 'toggle <behavior> off', 'disable <behavior> for now', 'is <behavior> on?'. NOT for harness settings.json flags (those are config, not a runtime marker)."
allowed-tools: Bash
---

# /feature-toggle — persistent on/off switch via a marker file

A reusable toggle for any **suppressible side-effect** in your workflows — uploading
artifacts, pushing a branch, speaking responses aloud, sending a notification. The switch is
the **presence or absence of a tiny state file** under `~/.claude`. Callers test the file and
skip the side-effect when it's off. State persists across sessions; flip it once and it stays.

Read `methodology/toggle-via-marker-file.md` for the why, the default-sense rule, and the
two-halves (switch + caller-checks) contract.

## Arguments

`/feature-toggle <name> [action]`

- **`<name>`** *(required)* — the behavior key, e.g. `artifact-upload`, `branch-push`,
  `notify`. Maps to marker file `~/.claude/<name>-disabled`.
- **`<action>`** — one of:
  - `on` / `enable` — turn the behavior **on** (clear the marker).
  - `off` / `disable` — turn it **off** (create the marker).
  - `toggle` *(default when action omitted)* — flip current state.
  - `status` — print current state; no change.
- **`help` / `--help` / `-h` / `?`** — print this description + Arguments and stop.

This skill uses the **default-enabled** sense: the marker file is named `<name>-disabled`, so
*absence* = enabled (the natural default) and *presence* = disabled (the explicit opt-out).
For a capability that should default **off** (e.g. progressive rollout), name the behavior so
that "off" is the safe state and ship the marker pre-created — see the methodology doc.

## Steps

### 1. Parse name + action

```bash
NAME="$(printf '%s\n' $ARGUMENTS | awk 'NR==1')"
ACTION="$(printf '%s\n' $ARGUMENTS | awk 'NR==2')"
ACTION="${ACTION:-toggle}"

if [[ -z "$NAME" || "$NAME" == help || "$NAME" == --help || "$NAME" == -h || "$NAME" == "?" ]]; then
  echo "Usage: /feature-toggle <name> [on|off|toggle|status]"
  exit 0
fi

# Sanitize the name to a safe filename slug.
SLUG="$(printf '%s' "$NAME" | tr '[:upper:] ' '[:lower:]-' | tr -cd 'a-z0-9-')"
MARKER="$HOME/.claude/${SLUG}-disabled"
mkdir -p "$HOME/.claude"
```

### 2. Apply the action

```bash
case "$ACTION" in
  on|enable)
    rm -f "$MARKER"
    echo "${SLUG}: ENABLED"
    ;;
  off|disable)
    touch "$MARKER"
    echo "${SLUG}: DISABLED"
    ;;
  toggle)
    if [[ -f "$MARKER" ]]; then rm -f "$MARKER"; echo "${SLUG}: ENABLED";
    else touch "$MARKER"; echo "${SLUG}: DISABLED"; fi
    ;;
  status)
    if [[ -f "$MARKER" ]]; then echo "${SLUG}: DISABLED"; else echo "${SLUG}: ENABLED"; fi
    ;;
  *)
    echo "Unknown action '$ACTION'. Use on|off|toggle|status." >&2
    exit 1
    ;;
esac
```

### 3. Report

Print **only** the single status line the script emits (`<name>: ENABLED` /
`<name>: DISABLED`). No commentary, no follow-up suggestions — a toggle's entire output is its
new state.

## Wiring callers (the other half — required)

The toggle is inert until the skills/scripts that perform the side-effect **check the
marker**. At the top of each side-effect phase, add the guard clause:

```bash
if [[ -f "$HOME/.claude/<name>-disabled" ]]; then
  echo "<name> disabled — skipping. Run /feature-toggle <name> on to re-enable."
  exit 0   # or `return 0` if mid-function
fi
```

Optionally scope it — e.g. only suppress when the working directory is a particular repo —
by ANDing a condition onto the `-f` test:

```bash
if [[ -f "$HOME/.claude/<name>-disabled" ]] && [[ "$(pwd -P)" == "$TARGET_REPO"* ]]; then
  ...
fi
```

Use **one marker per concern** — independent side-effects get independent files so either can
flip without disturbing the other. Document each call site here as you wire it, so the toggle
↔ caller contract stays discoverable.

## Examples

- `/feature-toggle artifact-upload off` — stop uploading evidence artifacts (work stays local).
- `/feature-toggle branch-push on` — re-enable pushing the working branch.
- `/feature-toggle notify` — flip the notification side-effect.
- `/feature-toggle artifact-upload status` — show current state without changing it.
