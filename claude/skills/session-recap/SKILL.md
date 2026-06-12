---
name: session-recap
description: "Summarize recent Claude Code session activity across all local sessions on this Mac (titles, last user prompt, last tool action, running/idle status, time since last activity). Auto-injected into every new session via a SessionStart hook so context isn't lost across parallel Terminal/iTerm/tmux/Tailscale sessions. Manual invocation: `/session-recap [hours] [--this-project|--all-projects]`. Triggers on `/session-recap`, 'what was I doing in other sessions', 'recap recent sessions', 'show me my parallel work'."
allowed-tools: Bash
---

# /session-recap — recent Claude Code session activity

Surfaces a compact table of every session that touched a JSONL under
`~/.claude/projects/<slug>/<uuid>.jsonl` in the requested window — title,
project, last user prompt excerpt, last assistant tool action, and a
RUNNING/IDLE/RECENT status badge.

Used in two modes:

- **Auto-injection (default)** — a `SessionStart` hook runs the same script on
  every new conversation. The script writes a recap to stdout, and Claude
  Code's harness injects that stdout into the model's starting context. So
  every fresh session opens already knowing what the user was doing in
  parallel sessions in the last 24h. Idempotent per session via a marker file
  (`~/.claude/projects/<slug>/<uuid>.recap-injected`).
- **Manual (`/session-recap`)** — print the same table on demand, with
  optional hour window and project filter.

## Arguments

`/session-recap [<hours>] [--this-project | --all-projects]`

- *(no args)* — last 24 hours, all projects on this Mac.
- **`<hours>`** — override window in hours (e.g. `/session-recap 6` for the
  last 6 hours, `/session-recap 0.5` for the last 30 minutes).
- **`--this-project`** — restrict to sessions whose project slug matches the
  current working directory's slug.
- **`--all-projects`** — explicit form of the default (cross-project).
- **`help` / `--help` / `-h` / `?`** — print description + Arguments and
  stop (per the user-global help rule).

## Steps

Run the helper and print its markdown table output verbatim:

```bash
~/.claude/skills/session-recap/bin/recap.py $ARGUMENTS
```

The script writes a single markdown table to stdout. Do not add commentary or
re-summarize the rows — the table itself is the entire user-facing output.

## How it works

### What gets read

Every `*.jsonl` under `~/.claude/projects/*/` modified within the requested
window. For each session the script extracts:

- **Title** — last `custom-title` record (set by `auto-name-conversation`),
  else last `ai-title` record (Claude Code's own derived title), else the
  first real user message truncated to 50 chars, else `untitled-<short-uuid>`.
- **Project** — the human-readable cwd from any record's `cwd` field
  (falls back to a lossy slug decode if no record has one).
- **Last user prompt** — the most recent non-synthetic `type: user` message,
  with `<system-reminder>`, `<task-notification>`, `<command-...>`, and
  bracketed tool-result wrappers stripped out.
- **Last assistant action** — the most recent `tool_use` block's tool name +
  a short summary of one informative input field (`file_path`, `command`,
  `description`, `query`, ...). If the last assistant turn was text-only,
  shows `(text response)`.
- **Status** — `RUNNING` if file mtime is within 60 s (something is still
  writing); `IDLE` if last activity is within 1 h; `RECENT` otherwise but
  still within the window.
- **When** — relative time (`3m ago`, `2h ago`, `yesterday`, ...).

Rows are sorted by last activity descending; capped at 20 (older rows
collapsed into a `_(+N more)_` line).

### Project slug encoding

Claude Code's project slug replaces **both** `/` and `.` in the working
directory with `-`. So `~/Developer/polemicyst/polemicyst.com` becomes
`-Users-austin-Developer-polemicyst-polemicyst-com`. The skill encodes the
same way for `--this-project` matching.

### Hook wiring

A `SessionStart` hook entry in `~/.claude/settings.json` runs the script with
the harness's JSON payload on stdin:

```jsonc
{
  "type": "command",
  "command": "$HOME/.claude/skills/session-recap/bin/recap.py"
}
```

`SessionStart` hooks have a unique capability: **plain stdout is injected
into the new conversation's context before the first user prompt.** The
script wraps its output in a `<session-recap>` tag so the model reads it as
ambient context rather than a user turn.

The script dual-dispatches by reading stdin: if a parseable JSON object with
hook fields (`session_id`, `transcript_path`, `cwd`, `hook_event_name`,
`source`, `prompt`) is present, it runs in hook mode; otherwise it runs in
manual mode. This is necessary because the Claude Code Bash tool gives skill
invocations a non-TTY but empty stdin (which would otherwise look like a hook
payload).

### Idempotence

Hook mode writes a marker file `~/.claude/projects/<slug>/<sid>.recap-injected`
after the first run. Every subsequent SessionStart for the same session
short-circuits in O(1) — just a `stat()` call. The marker is per-session, so
each NEW session still gets its recap.

### Failure modes

- Corrupt JSONL line → silently skipped (try/except per line).
- Empty JSONL → file skipped entirely.
- Missing `~/.claude/projects/` → returns an empty result, no crash.
- Hook exception → caught and logged to stderr; exits 0 so the user's session
  is never broken.

## Notes / tradeoffs

- **Local Mac only.** This skill reads JSONLs from `~/.claude/projects/` on
  THIS machine. Sessions running on other machines (even your own laptops
  signed into the same Anthropic account) are not visible — those live in
  the cloud and aren't synced to local disk. tmux-attached sessions reached
  over Tailscale ARE covered, because the Claude process runs on this Mac
  and writes JSONL here.
- **Running detection is mtime-based.** The 60 s threshold treats a session
  as RUNNING if its JSONL was written to recently. A session that's idle
  waiting on a long tool call (e.g. a 5-minute build) will appear IDLE for
  the duration, then flip back to RUNNING on the next assistant turn.
- **Title can lag.** `auto-name-conversation` writes the `custom-title`
  record on the first user prompt of a session. The very first recap of a
  brand-new session may show the fallback title (`untitled-<short-uuid>`)
  until the user types their first real prompt.
- **Lossy slug decode.** When a slug has no `cwd` record to decode against,
  the human-readable path is approximated — `.` in dir names becomes `/` in
  the decoded form (`polemicyst-polemicyst-com` → `~/Developer/polemicyst/polemicyst/com`).
  Real records carry their `cwd` so per-row display stays accurate.
- **Cap at 20 rows.** A 24h window with many parallel sessions can easily
  produce 30+ rows. The table caps at 20 with a `_(+N more)_` footer; bump
  `MAX_ROWS` in `recap.py` if you want more.
- **No cost tracking yet.** The script doesn't pull `CostEvent` data even
  though that exists in the polemicyst project — by design this skill is
  about activity, not spend. A `/cost-recap` skill could be added separately.
