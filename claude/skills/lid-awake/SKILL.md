---
name: lid-awake
description: "(macOS) Toggle whether this Mac stays awake with the LID CLOSED while on the charger, so it remains remoteable (SSH / Screen Sharing / VNC / a remote-desktop client) with NO external display attached. Flips `pmset -c disablesleep` (AC power only — battery sleep is untouched). Triggers on `/lid-awake`, `/lid-awake on|off|toggle|status`, \"keep the lid closed and stay on\", \"clamshell without a monitor\", \"stay awake when I close the lid\", \"let me remote in with the lid shut\". Default action is toggle. Requires sudo (password prompt)."
allowed-tools: Bash
---

# /lid-awake (macOS)

Keep this MacBook fully awake while the lid is closed and it's plugged into power, so you can remote into it (SSH, macOS Screen Sharing, any VNC, any remote-desktop client) without an external display, keyboard, or mouse connected.

Normally macOS sleeps on lid-close unless a display **and** power **and** an input device are all attached (classic clamshell mode). This skill defeats that by setting `pmset -c disablesleep 1`, scoped to **AC power only** — so the machine never sleeps while charging (including lid-closed), but battery behavior is left normal, so unplugging still sleeps as usual.

## Arguments

`lid-awake` accepts one of: `on`, `off`, `toggle`, `status`. If empty, defaults to `toggle`.

- `on` / `enable` — `sudo pmset -c disablesleep 1` (stay awake lid-closed on charger)
- `off` / `disable` — `sudo pmset -c disablesleep 0` (restore normal lid-close sleep)
- `toggle` (default) — flip the current state
- `status` — report current state, no change, no sudo

## Steps

Run the helper script with the argument and report its output verbatim:

```bash
~/.claude/bin/lid-awake-toggle "${ARGUMENTS:-toggle}"
```

The script prints exactly one status line (`Lid-awake (closed-lid on charger): ENABLED` / `DISABLED`). For `on`/`off`/`toggle` it runs `sudo pmset` and will trigger a **password prompt** — if Claude's Bash can't satisfy sudo non-interactively, tell the user to run it themselves in this session with:

```
! ~/.claude/bin/lid-awake-toggle on
```

Do NOT add commentary or follow-up suggestions beyond the status line and (only if needed) the sudo/`!` instruction.

## How it works (for reference)

- **State is the real OS setting**, not a flag file: `pmset -g custom` → AC Power section → `DisableSleep 1` present = enabled, absent = disabled. The script reads exactly that, so `status` always reflects ground truth even if changed outside this skill.
- **AC-scoped (`-c`)**: only applies on charger. On battery the Mac sleeps normally — no drain risk if you forget to turn it off and unplug.
- **Persistent across reboots** — `pmset` writes to the power-management preferences. Run `/lid-awake off` to revert.
- **Thermals**: lid-closed with no external monitor traps heat against the panel. Fine for remote work; avoid pinning the CPU at 100% buried under stuff.

## Prerequisites

- **sudo / admin** — `pmset -c disablesleep` requires root. Toggling on/off prompts for the login password.
- **Wake for network access** (recommended, so the box answers remote connections): `sudo pmset -c womp 1`.
- The remote service you use (Screen Sharing, SSH, a remote-desktop host) must be enabled and set to launch at login.

## Provenance

Sibling of `/dictate` (same close-the-lid-and-remote-in setup). `pmset -c disablesleep 1` is the dependable path on Apple Silicon — the System Settings "prevent automatic sleeping when display is off" checkbox alone does NOT reliably defeat lid-close sleep without an external display.
