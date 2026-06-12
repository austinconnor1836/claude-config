---
name: fleet-dashboard
description: Serve a tiny mobile-friendly status page over Tailscale that lists the local tmux Claude fleet (sessions named `claude-N` / `claude-N-M` spawned by `/claude-fleet ... tmux`) and lets you tap to attach to any of them from your iPhone via Termius. Lifecycle mirrors `/serve-evidence` — `start`, `stop`, `status`, `restart`. Triggers on `/fleet-dashboard`, `/fleet-dashboard start|stop|status|restart`, "fleet dashboard", "view my running tmux claudes from my phone", "see the fleet over tailscale". NOT `/claude-fleet` (which spawns the sessions) and NOT `/serve-evidence` (which serves verify-ac galleries).
---

# /fleet-dashboard — see and attach the local tmux Claude fleet from any device

`/claude-fleet ... tmux` creates detached tmux sessions named `claude-1`, `claude-2`, …
(or `claude-N-2`, `claude-N-3` on collision) running `claude` from a specific cwd.
Those processes are real, local to this Mac, and attachable over Tailscale SSH from
any device — they aren't cloud sessions and shouldn't be pretended to be.

This skill stands up a one-page status dashboard that:

- lists every running `claude-*` tmux session,
- shows its conversation title (custom-title record from the session JSONL, or the
  first user message clipped to ~50 chars),
- shows cwd, uptime, and "last activity" (JSONL mtime),
- gives you a single big **Attach** button per card that copies the SSH attach
  command to the clipboard and tries to deep-link Termius.

The page is mobile-first (single column, ≥ 56px tap targets, dark-mode aware) and
self-refreshes every 10 seconds. Tailscale fronts it on tailnet-only HTTPS — no
public funnel.

## Arguments

- `/fleet-dashboard` — same as `status`.
- `/fleet-dashboard start [--port <N>]` — start the dashboard (default port `8765`)
  and expose via `tailscale serve`. Prints the local + tailnet URLs.
- `/fleet-dashboard stop` — kill the server and clear the `tailscale serve` mount.
- `/fleet-dashboard status` — show whether it's running, on which port, and the
  current `tailscale serve` config.
- `/fleet-dashboard restart` — `stop` then `start` (preserves the previous port
  unless you pass `--port`).
- `help` / `--help` / `-h` / `?` — print this description + Arguments and stop.

## How to run

Always invoke the lifecycle script — it handles state files, idempotency, and
tailscale wiring:

```bash
~/.claude/skills/fleet-dashboard/bin/serve.sh {start [--port <N>] | stop | status | restart}
```

After `start`, relay the printed local + tailnet URL to the user verbatim so
they can pin the tailnet URL on their iPhone home screen (Safari → Share → Add
to Home Screen).

## Mechanism

1. **Discover sessions** — `tmux list-sessions -F '#{session_name}\t#{session_created}\t#{pane_pid}\t#{pane_current_path}'`,
   filtered to names matching `^claude-\d+(-\d+)?$`. (Exact inverse of
   `claude-fleet`'s spawn naming.)
2. **Resolve real cwd** — for each session's pane pid, walk its descendant pids
   (`pgrep -P`) and read each one's `cwd` via `lsof -d cwd`. This is more
   reliable than tmux's `pane_current_path`, which can drift if the user `cd`s
   inside the session. Falls back to `pane_current_path` if lsof returns
   nothing.
3. **Map session → JSONL** — for the descendant pids, scan `lsof -p <pid> -Fn`
   for any open file under `~/.claude/projects/.../*.jsonl`; pick the most
   recently modified one. **Best-effort.** If nothing is found, fall back to
   the most recently modified `.jsonl` in the cwd's project slug directory
   (the slug is the absolute cwd path with `/` → `-`).
4. **Read title** — scan the JSONL for the latest `custom-title` record
   (written by the `/auto-name-conversation` skill); else use the first real
   user-message text trimmed to ~50 chars; else `"untitled"`.
5. **Render** — mobile-first HTML/CSS (system font stack, dark-mode-aware,
   single-column on phones, two-column from 700px+). One card per session
   with the Attach button.
6. **Expose** — `tailscale serve --bg <port>` (modern form) or
   `tailscale serve --bg https:443 / http://127.0.0.1:<port>` (older CLI
   fallback).

## State

All persistent state lives at `~/.claude/skills/fleet-dashboard/state/`:

- `server.pid` — pid of the background Python server.
- `server.port` — which port it bound.
- `server.log` — stdout/stderr of the server (for debugging if `start` fails).
- `tailscale-mount-path` — marker that we did set up `tailscale serve` so
  `stop` knows to tear it down.

If anything gets stuck, `rm -rf ~/.claude/skills/fleet-dashboard/state/` and
restart.

## Prerequisites

- `tmux` on `PATH` (`brew install tmux`) — without it, the dashboard renders
  the empty state on every request.
- Tailscale running (`tailscale status` → BackendState `Running`).
- HTTPS certs enabled for the tailnet (Tailscale admin → HTTPS) so
  `*.ts.net` URLs get a cert.
- `tailscale set --operator=$USER` (one-time) so `serve` works without sudo.
- iOS one-time setup for the Termius deep link — see the skill README.

## Notes / tradeoffs

1. **`lsof`-based JSONL discovery is best-effort.** Claude writes to its session
   JSONL with normal file ops, so the fd may or may not be held open at the
   instant we look. When `lsof` finds nothing the dashboard falls back to "most
   recently modified `.jsonl` in the cwd's project slug" — this can pick the
   wrong file if you run multiple Claude sessions in the same cwd. The card's
   `src` badge (`lsof` vs `heuristic`) tells you which path was taken.
2. **Tailscale `serve`, not `funnel`.** Anyone on your tailnet can reach the
   page; nothing is exposed publicly. The skill never invokes `funnel`.
3. **No auth beyond tailnet membership.** Don't add transcript excerpts to the
   page — the rendered payload is title + cwd + uptime + last-activity only.
   No prompts, no tool output, no AC content.
4. **Termius URL scheme is iOS-only** and requires the host to be saved in
   Termius first (see README). The Attach button always also copies the
   literal `ssh ... -t 'tmux attach -t <name>'` to the clipboard so you can
   paste it into any SSH client — Termius deep-link is the second-stage
   nice-to-have, not the only path.
5. **State files** under `~/.claude/skills/fleet-dashboard/state/` persist
   across restarts; nuke them manually if a stale pid file gets in the way.
6. **The dashboard is read-only.** It does not let you kill sessions, run
   commands inside them, or modify anything. Attaching is the only action.
