---
name: dictate
description: "(macOS) Toggle macOS dictation by synthesizing the Ctrl+Shift+D keystroke locally on the host Mac. Triggers on `/dictate`, the bare word \"dictate\" on its own line, \"toggle dictation\", \"start dictation\", \"stop dictation\", \"turn dictation on\", \"turn dictation off\". Always toggles — same single action regardless of phrasing, since macOS doesn't expose dictation's listening state. Useful when remoted in (e.g. via a remote-desktop app) and the dictation shortcut needs to fire from inside the remote session. Prereqs: dictation shortcut on this Mac set to Ctrl+Shift+D (System Settings → Keyboard → Dictation → Customize) and Accessibility permission for the terminal running Claude Code (System Settings → Privacy & Security → Accessibility)."
allowed-tools: Bash
---

# /dictate (macOS)

Toggle macOS dictation by synthesizing Ctrl+Shift+D as a real keystroke on the host Mac via AppleScript. The trigger originates locally on this Mac, so it bypasses any remote-desktop key-forwarding quirks (e.g., a remote-desktop client dropping modifier-only or special keys).

## Arguments

`dictate` takes no arguments. Each invocation toggles dictation — start if stopped, stop if started. macOS doesn't expose dictation's listening state to the CLI, so distinct `on` / `off` modes aren't supported. If you want explicit stop semantics, just call `/dictate` again.

## Steps

Send Ctrl+Shift+D via AppleScript / System Events, then print a one-line confirmation:

```bash
osascript -e 'tell application "System Events" to key code 2 using {control down, shift down}' && echo "Dictation toggled (Ctrl+Shift+D sent)."
```

Do NOT add commentary, follow-up suggestions, or status guesses — the script can't know whether dictation is now on or off. The one-line echo is the entire user-facing output.

## Prerequisites

- **Dictation shortcut = Ctrl+Shift+D** on this Mac: System Settings → Keyboard → Dictation → Shortcut → Customize → press Ctrl+Shift+D.
- **Accessibility permission** for whatever terminal Claude Code is running in (Terminal, iTerm, Ghostty, etc.): System Settings → Privacy & Security → Accessibility → enable it. Without this, `osascript` will silently no-op or fail.
- **Dictation master switch on**: top of the System Settings → Keyboard → Dictation pane.
- **Microphone source resolved correctly**: typically `Automatic` following System Settings → Sound → Input. For a remote-desktop scenario, that's the remote client's microphone virtual input.

## Provenance

Born from a remote-session troubleshooting thread: remoting from a local MacBook (with locally-paired wireless earbuds) into a host MacBook. Mic audio reaches the host via the remote client's microphone virtual input, and dictation works against it — but the standard dictation shortcuts (double-tap Fn/Control/Right-Cmd) don't forward through the remote client because modifier-only and special keys drop on the wire. A Ctrl+Shift+D combo forwards fine, and this skill provides an alternative trigger path that synthesizes the keystroke locally on the host instead of relying on key-forwarding at all.
