---
name: claude-fleet
description: Spawn N Terminal.app shells, each starting the Claude Code CLI (`claude`) in a given directory. Useful for parallelizing work across multiple Claude sessions on the same repo. Layouts: `windows` (default, one window each), `tabs` (one window, Cmd+T'd tabs), `tmux` (detached tmux sessions remote-attachable over SSH/Tailscale). Triggers on `/claude-fleet <n> <directory> [windows|tabs|tmux]`, "spawn N claude shells", "open 4 claudes in /path/to/repo", "fleet of claudes", "remote-controllable claude shells".
---

# /claude-fleet

Spawn N Terminal.app shells, each running `claude` from a given directory.

## Arguments

`<n> <directory> [layout]`

- `n` — positive integer, number of shells to spawn
- `directory` — path each shell starts in (absolute or relative; resolved to absolute)
- `layout` — `windows` (default), `tabs`, or `tmux`:
  - `windows` — one new Terminal window per shell
  - `tabs` — one window, Cmd+T's the rest as tabs
  - `tmux` — creates N detached tmux sessions named `claude-1`..`claude-N` and opens a Terminal window per session that attaches. Sessions **survive closing the window** and are **attachable from any device on your tailnet** via `ssh <host> -t 'tmux attach -t claude-N'`. The script prints the exact remote-attach commands after spawning.

## How to run

1. Parse the args from the user's invocation. If `n` or `directory` is missing, ask the user for the missing values (one short question) instead of guessing.
2. Run the helper script:
   ```bash
   ~/.claude/skills/claude-fleet/bin/spawn.sh <n> <directory> [layout]
   ```
3. For `windows` / `tabs`, report what was spawned in one sentence.
4. For `tmux`, the script prints the remote-attach commands; relay them verbatim so the user can paste them into Termius / another shell.

## Notes

- The script validates `n` is a positive integer and that `directory` exists; it exits non-zero with an error otherwise.
- `tabs` mode uses System Events keystrokes (Cmd+T) — the running terminal needs Accessibility permission (System Settings → Privacy & Security → Accessibility) for that to work. `windows` and `tmux` modes do not.
- `tmux` mode requires `tmux` on PATH (`brew install tmux`). Session names collide-safely — if `claude-1` already exists from a prior run, the new one becomes `claude-1-2`, then `claude-1-3`, etc.
- The script assumes `claude` is on the PATH of the new shell. If the user's shell rc doesn't put it there, the spawned shells will print "command not found" — fix by ensuring `claude` is on PATH in the relevant shell's rc.
