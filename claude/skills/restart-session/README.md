# restart-session

The action-completing twin of `/checkpoint`. **Checkpoint saves**; **restart-session saves AND restarts**.

## What it does

1. Saves a `restart_resume_<short-uuid>.md` memory file in the current project's `~/.claude/projects/<slug>/memory/` directory containing the session UUID, the exact `claude --resume <uuid>` command, and a 2-3 sentence pickup summary.
2. Updates the project's `MEMORY.md` with a one-line pointer under `## Restart pointers`.
3. Writes restart-trigger files under `~/.claude/`:
   - `.last-restart-command` — single line, e.g. `claude --resume abc-123`. Copy-paste-able.
   - `.restart-target` — just the UUID.
   - `.restart-pending` — empty marker file. The `cclaude` wrapper checks this on `/exit`.
   - `.restart-history.log` — append-only log: `<iso ts>\t<uuid>\t<reason>`.
4. Prints "how to relaunch" instructions tuned to whether the `cclaude` wrapper is installed.

## Two paths to restart

### Path A — default, zero setup

The skill prints:

```
1. Type  /exit  to leave this Claude session.
2. Run:  claude --resume <uuid>
         (also stored in ~/.claude/.last-restart-command for copy-paste)
```

Works on every shell. The user does the `/exit` themselves.

### Path B — opt-in `cclaude` wrapper (automatic)

Run **once**:

```
/restart-session install-wrapper
```

This appends a `cclaude` shell function to the relevant rc files it can find (`~/.config/fish/config.fish`, `~/.zshrc`, `~/.bashrc`) and writes `~/.claude/.restart-wrapper-installed`.

After that, **launch Claude as `cclaude` instead of `claude`**. When you run `/restart-session` inside a `cclaude` session and then type `/exit`, the wrapper detects `.restart-pending` and auto-relaunches `claude --resume <uuid>`. No copy-paste needed.

The wrapper uses `command claude` so it never recurses if the function name accidentally collides. The `while` loop allows iterating (you can `/restart-session` again from the resumed session and have it restart again).

## How resume works

`claude --resume <session-uuid>` reloads the existing JSONL conversation. Verified via `claude --help` on Claude Code 2.1.x:

```
-r, --resume [value]  Resume a conversation by session ID, or open interactive picker...
```

## Session UUID source of truth

In priority order:

1. `$CLAUDE_CODE_SESSION_ID` env var (set by Claude Code 2.x — preferred).
2. Most recently modified `.jsonl` under `~/.claude/projects/<slug>/`.

## Project slug convention

`~/.claude/projects/<slug>/` is the cwd path with BOTH `/` AND `.` replaced by `-`. The script derives this from `$PWD` directly and never tries to decode a slug.

## Idempotence

If a `restart_resume_*.md` memory file in the current project was modified in the last 30 minutes, the script overwrites it in place. Restarting twice in a row updates one memory file, not two.

## Uninstall

To remove the wrapper:

1. Open `~/.config/fish/config.fish`, `~/.zshrc`, and/or `~/.bashrc`.
2. Delete the block between the two `restart-session cclaude wrapper` marker comments.
3. Delete `~/.claude/.restart-wrapper-installed`.
4. Use `claude` directly instead of `cclaude`.

The skill itself can be uninstalled by deleting `~/.claude/skills/restart-session/`.

## Subcommands

| Command | Effect |
|---|---|
| `/restart-session` | Save memory + write trigger files + print instructions. |
| `/restart-session <reason>` | Same, plus `Restart reason: <reason>` recorded in memory + history. |
| `/restart-session install-wrapper` | Append `cclaude` to detected rc files. Idempotent. |
| `/restart-session status` | Show current UUID, slug, wrapper-install state, pending flag, last command, last 5 history entries. |
| `/restart-session help` (or `--help`/`-h`/`?`) | Print help and stop. |

## Limitations

- **In a fresh shell after `install-wrapper`, you must `source` the rc or open a new terminal** before `cclaude` is defined. Existing shells keep using `claude` (no wrapper) until then.
- **In tmux**, `$SHELL` is whatever you launched tmux with. If you launch a non-default shell inside tmux, the wrapper needs to be installed for THAT shell's rc. `install-wrapper` writes to all three (fish/zsh/bash) so this is usually covered, but if you use a custom shell (nu, xonsh, etc.) you need to install manually.
- **The wrapper only auto-resumes if you launched via `cclaude`.** If you launched via `claude` directly, the `.restart-pending` flag is written but nothing reads it on `/exit` — the user has to manually run the command from `.last-restart-command`.
- **The skill never kills the parent claude process.** It can't from inside a tool call. The user is in control of `/exit`.
- **`--resume` reuses the same JSONL.** Token usage and model context-window state carry over. If you're restarting because the context is full, `--resume` won't reset that — you may instead want `/save-session` + `/clear`. Use `restart-session` when the context is filling but you want continuity, not when the context is past saturation.

## Sibling skills

| Skill | Purpose |
|---|---|
| `/checkpoint` | Save resume marker only. No restart. |
| `/handoff` | Self-contained brief for a fresh chat. Different reader (zero context). |
| `/save-session` | End-of-session hygiene + per-project summary doc. Pre-`/clear`. |
| `/restart-session` (this) | Save + actually trigger the relaunch. |

## Files

| Path | Role |
|---|---|
| `SKILL.md` | Skill definition (frontmatter + steps). |
| `bin/restart.sh` | Main script — handles all subcommands. |
| `bin/cclaude-wrapper.fish` | Standalone fish snippet (for manual install / reference). |
| `bin/cclaude-wrapper.zsh` | Standalone zsh snippet. |
| `bin/cclaude-wrapper.bash` | Standalone bash snippet. |
| `README.md` | This file. |
