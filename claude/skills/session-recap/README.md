# session-recap — build notes

This skill summarizes recent Claude Code session activity on this Mac so
parallel sessions don't lose context.

## What got built

- `SKILL.md` — manual entry point `/session-recap [hours] [--this-project|--all-projects]`, plus the canonical help-rule passthrough.
- `bin/recap.py` — dual-mode Python script (manual + hook).
- `~/.claude/settings.json` — added one `SessionStart` hook entry. UserPromptSubmit/Stop hooks left untouched.

## What I learned about the JSONL format

Each session is `~/.claude/projects/<slug>/<uuid>.jsonl`, one JSON object per
line. Record types observed in real sessions on this Mac:

| `type` | What it carries |
|---|---|
| `user` | A user turn; `message.content` is either a string or a list of `{type:"text"\|...}` blocks. |
| `assistant` | An assistant turn; `message.content` is a list that can include `{type:"text"}` and `{type:"tool_use", name, input}` blocks. |
| `custom-title` | What `auto-name-conversation` appends. `{customTitle, sessionId}`. |
| `ai-title` | Claude Code's own auto-derived title. `{aiTitle, sessionId}`. |
| `system` | `subtype` includes `stop_hook_summary`, `turn_duration`. Has `timestamp`. |
| `attachment` | Skill listings, deferred-tools deltas — synthetic context. |
| `mode` / `permission-mode` | Session state snapshots. |
| `file-history-snapshot` | File-backup metadata. |
| `last-prompt` / `queue-operation` / `pr-link` | Misc UI/state. |

**Title resolution priority:** `custom-title` > `ai-title` > first non-synthetic
user prompt (truncated) > `untitled-<short-uuid>`.

**Synthetic user turns to filter** (don't use these as "last user prompt"):
- `<system-reminder>...`, `<local-command-...>`, `<command-...>`, `<task-notification>`, `<tool-...>`
- `[Request interrupted...`, `[Tool result...`
- `[{...` (rendered tool_result list)

**Last activity time:** the script uses `max(last record's timestamp, file mtime)`.
File mtime is the freshest signal when a long-running tool call hasn't yet
emitted a timestamped record.

**Running detection:** mtime within 60 s. Cheap and accurate enough — `lsof`
would be more correct but is way too slow at scale (30+ files).

## What I learned about Claude Code's project slug

Claude Code's slug encoding replaces **both** `/` and `.` in the cwd with `-`.
So `~/Developer/polemicyst/polemicyst.com` becomes
`-Users-austin-Developer-polemicyst-polemicyst-com`. The `.` substitution is
not obvious from a one-look glance — caught it because `--this-project` from
a `.com` directory was returning no sessions until I added `.replace(".", "-")`.

## Hook event + output format used

**Event:** `SessionStart`.

**Why not UserPromptSubmit:** SessionStart fires once at session start which
is *exactly* when we want the recap (before the user's first prompt). It also
supports first-class context injection: plain stdout is automatically added
to the model's starting context. UserPromptSubmit would have required a
per-session marker AND would inject the recap on the *first prompt's* turn,
which is later than ideal.

**Output format:** plain stdout. From the Claude Code hooks docs:

> Plain stdout is directly injected without requiring JSON wrapping.

The script wraps its markdown table in `<session-recap auto-injected by hook>`
and `</session-recap>` tags so the model reads it as ambient context rather
than as a user turn.

The JSON `hookSpecificOutput.additionalContext` form is also supported, but
plain stdout is shorter and sufficient — we don't need the other fields
(`sessionTitle`, `watchPaths`, `reloadSkills`) the JSON form unlocks.

## Hook ↔ manual dispatch

Both modes share the same entry point. The script reads stdin:

- If stdin has a parseable JSON object containing at least one expected hook
  field (`session_id`, `transcript_path`, `cwd`, `hook_event_name`, `source`,
  `prompt`) → **hook mode**.
- Otherwise → **manual mode**.

This is necessary because the Claude Code Bash tool gives skill invocations a
non-TTY but empty stdin (EOF immediately). The naive "is stdin a TTY?" check
that `auto-name-conversation` uses doesn't disambiguate — but checking for an
actual JSON payload with hook-shaped fields does.

## Idempotence

Hook mode writes `~/.claude/projects/<slug>/<session-id>.recap-injected` after
the first successful run. Subsequent SessionStart hooks for the same session
short-circuit in O(1). Each NEW session still gets its own recap because the
marker is keyed by session UUID.

(In practice SessionStart only fires once per session — but the marker is
cheap insurance against a future Claude Code version that calls it on
session-resume too.)

## Failure modes (all silent + exit 0 in hook mode)

- Corrupt JSONL line → try/except per line, skip.
- Empty JSONL → return None from parser, skip the file.
- No `~/.claude/projects/` directory → return empty result.
- No recent sessions → exit 0 with no output (no marker written either, so
  the next session will still get a chance if more sessions show up).
- Any uncaught exception → caught at top of `main()`, printed to stderr as
  an HTML comment, exit 0.

## Known gaps

- **Local Mac only.** Sessions on other machines (other laptops signed into
  the same Anthropic account, claude.ai web/hosted sessions, Anthropic's
  hosted Managed Agents) don't write JSONL to this Mac's `~/.claude/projects/`
  and thus aren't visible. tmux-attached sessions reached over Tailscale ARE
  covered, because the Claude process runs locally.
- **No cost recap.** Activity only — doesn't pull `CostEvent` rows from the
  polemicyst Postgres. Could add a `--with-costs` flag later.
- **Title can lag.** A brand-new session's first recap will show
  `untitled-<short-uuid>` until `auto-name-conversation` writes the
  `custom-title` record on the first user prompt.
- **Lossy slug decode for sessions with no `cwd` records.** When a session
  hasn't yet written a `cwd`-bearing record (very early lifecycle), the
  human-readable project path comes from decoding the slug, which can't
  recover original `.` characters (`polemicyst.com` → `polemicyst/com`).
  Real records carry their `cwd` so steady-state display is correct.
- **MAX_ROWS = 20.** A 24h window with 30+ parallel sessions truncates with
  a `_(+N more)_` footer.
- **Worktree shrapnel.** I collapse `~/Project/.claude-worktrees/<name>/...`
  in the displayed cwd to `~/Project/<worktree>/...` for compactness. The
  original full path is in the per-record cwd, so this is purely a display
  shortening.

## Validation performed

- `python3 -c "import ast; ast.parse(open('bin/recap.py').read())"` — syntax OK.
- `python3 -c "import json; json.load(open('~/.claude/settings.json'))"` (with `~` expanded) — JSON valid; SessionStart hook added; UserPromptSubmit / Stop hooks untouched (2 entries each preserved).
- Manual run produced a 9-row table from real data (current 24h on this Mac).
- Hook mode dispatch verified by piping a synthetic JSON payload — produces the wrapped recap, writes the marker file, and the second call exits silent (0 lines).
- Corrupt JSONL fed via `echo 'not json' > <slug>/bad.jsonl` — script skips the file, rest of run continues.
- `--this-project` filter exercised from `polemicyst.com` — confirmed slug includes the `.` → `-` substitution.
- `help` / `--help` / `-h` / `?` — passthrough to `print_help()` honored.
