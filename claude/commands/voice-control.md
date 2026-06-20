---
description: Toggle / restart / heal macOS Voice Control (the non-Wispr "just talk → text → run commands" speech engine). Drives the System Settings Accessibility checkbox (the only path SIP allows), kill -9's a hung listener on restart, and heals a stuck virtual default-input device (the recurring remote↔physical breakage).
allowed-tools: Bash
---

Run the standalone toggle with the user's argument (default `toggle`):

```bash
~/.claude/bin/voice-control $ARGUMENTS
```

Subcommands: `status` · `on` · `off` · `toggle` (default) · `restart` · `diagnose` · `mic` · `restart-audio`.

`diagnose` runs the full decision tree (enabled flag → listener pid → overlay/session → **system default input device** → which input device actually carries the user's voice via a 6s `ffmpeg` signal test → ranked verdict). It prompts the user to talk for ~6s. Start here when "it stopped transcribing."

`restart` is the real fix when Voice Control stops transcribing: it **heals a stuck default input first**, then disables, `kill -9`s the **hung** listener (a soft `kill` is ignored — that's what a prior session got stuck on), and re-enables. If it still won't transcribe after `restart`, the clean reset is a reboot — SIP blocks a full CLI restart of the SIP-protected `VoiceControlUIService`.

`mic` heals **the recurring remote↔physical breakage**: Jump Desktop (and OBS / BlackHole / Loopback) install VIRTUAL input devices, and Jump flips the system default input to "Jump Desktop Microphone" when you connect remotely — but never restores it when you sit down physically, so every app (Voice Control included) hears digital silence. `mic` switches the default input off any virtual device back to your real mic (built-in, or first non-virtual). It leaves an already-real device (e.g. AirPods) alone. Requires `switchaudio-osx` (`brew install switchaudio-osx`).

`restart-audio` runs `sudo killall coreaudiod` (prompts for the password; CoreAudio relaunches in ~2s). Use it when the real mic STILL delivers silence after `mic` — typically right after a reboot, when CoreAudio came up bound to the dead virtual device.

Print only the script's output — no extra commentary.
