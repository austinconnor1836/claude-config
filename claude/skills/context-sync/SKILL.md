---
name: context-sync
description: Run a local read-only MCP server (127.0.0.1:8770) that exposes recent Claude Code sessions, project memory, and recent PRs over Streamable HTTP for an MCP client to consume. Phase 1 — bearer token on loopback, no public exposure. Triggers on `/context-sync`, `/context-sync start|stop|status|restart|rotate-token|print-token`, "start the context sync MCP server", "stop the context-sync server", "expose my recent Claude sessions to an MCP client", "rotate the context-sync token". NOT a remote-exposed connector — that's Phase 2 (Tailscale Funnel + OAuth, deferred).
---

# /context-sync — local MCP server for Claude Code state

A loopback-only Model Context Protocol (Streamable HTTP) server that surfaces
**read-only** snapshots of this Mac's Claude Code state to an MCP client:

- `list_recent_sessions(hours, project_slug?)` — sessions touched in the window
- `get_session_summary(session_id)` — title, current task, recent tools, recent decisions
- `list_recent_pull_requests(project_slug?, days)` — `gh pr list` over the project's repo
- `get_memory(scope, project_slug?)` — entries from `~/.claude/projects/<slug>/memory/` or `~/.claude/CLAUDE.md`
- `whoami()` — host / tailnet hostname / user / server version

All tools return JSON. No transcript bodies. No full tool arguments. List
responses capped to 25. Strings clipped to sensible lengths.

### Phase scope

| Phase | Status | Surface | Auth |
| --- | --- | --- | --- |
| **Phase 1 (this skill)** | shipped | `127.0.0.1:8770` only | bearer token in `Authorization: Bearer <token>` |
| **Phase 2** | deferred | Tailscale Funnel | OAuth 2.1 + PKCE (claude.ai connector UI requires it) |

See `research/phase0-findings.md` for the Phase 2 design rationale (claude.ai
custom-connector UI does not accept a raw bearer header; OAuth is the only
spec-compliant path for public exposure).

## Arguments

- `/context-sync` or `/context-sync status` — print whether the server is
  running, on which port, and whether the auth-token file exists.
- `/context-sync start` — start the server in the background and bind
  `127.0.0.1:8770`. Generates `state/auth-token` (chmod 0600) on first run.
- `/context-sync stop` — graceful SIGTERM via PID file; SIGKILL fallback.
- `/context-sync restart` — `stop` then `start`.
- `/context-sync rotate-token` — `stop`, delete `state/auth-token`, `start`
  (which generates a fresh token).
- `/context-sync print-token` — print the bearer token to stdout (only echo
  to a trusted terminal; never paste into a remote chat).
- `help` / `--help` / `-h` / `?` — print this description + Arguments and stop.

## How to run

The lifecycle scripts handle PID files, idempotency, and the venv:

```bash
~/.claude/skills/context-sync/bin/start.sh
~/.claude/skills/context-sync/bin/status.sh
~/.claude/skills/context-sync/bin/stop.sh
```

`start.sh` requires the bundled venv at
`~/.claude/skills/context-sync/.venv` (created once with
`python3 -m venv .venv && .venv/bin/pip install "mcp[cli]"`). The README
covers first-time setup.

## Calling the tools (smoke test)

```bash
TOKEN="$(cat ~/.claude/skills/context-sync/state/auth-token)"

# whoami — confirm reachable + auth works
curl -sS http://127.0.0.1:8770/mcp \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -H "Accept: application/json, text/event-stream" \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"whoami","arguments":{}}}'

# list_recent_sessions, last 1h
curl -sS http://127.0.0.1:8770/mcp \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -H "Accept: application/json, text/event-stream" \
  -d '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"list_recent_sessions","arguments":{"hours":1}}}'
```

Missing or wrong token → HTTP **401** with
`WWW-Authenticate: Bearer realm="context-sync"`.

## Notes

### Security model (Phase 1)

- **Loopback only.** `uvicorn.run(host="127.0.0.1", port=8770)` — nothing on
  the LAN, the tailnet, or the public internet can reach this port. That's
  the primary security guarantee.
- **Bearer token** as a defense-in-depth secondary check. 32 URL-safe random
  bytes, stored at `state/auth-token` (chmod 0600), compared with
  `secrets.compare_digest`. Rotate with `bin/start.sh rotate-token`-equivalent
  (stop, `rm state/auth-token`, start).
- **Read-only.** Every tool either reads a file under `~/.claude/projects/`
  or shells out to **exactly two** hard-coded commands: `gh pr list ...` and
  `scutil --get LocalHostName`. No tool writes any file. No tool executes a
  caller-supplied string.
- **Path sandboxing.** `project_slug` arguments are matched against
  `^[A-Za-z0-9_.-]+$` and resolved against `~/.claude/projects/` before any
  read. Anything that escapes returns a clean error, not a stack trace.
- **No transcript bodies.** Tools return titles, summaries, last-prompt
  snippets (clipped to ~200 chars), and short tool-name+arg-summary lines
  (clipped to ~60 chars). Full message content never leaves the server.

### Project-slug decoding caveat

Claude Code derives project slugs by replacing **both `/` and `.`** with `-`,
so `polemicyst.com` and `polemicyst/com` collide. `list_recent_sessions` uses
a best-effort heuristic — it tries the dashed path, then progressively
collapses the trailing dashes into dots and checks the filesystem. The
returned `project_dir` may be wrong for projects whose directory contains
`.` characters and whose path does not exist on this machine. Pass
`project_slug` directly when you need determinism.

### What lives where

```
~/.claude/skills/context-sync/
├── SKILL.md
├── README.md
├── .venv/                       # python3 -m venv .venv (bundled mcp SDK)
├── research/phase0-findings.md  # Phase 2 OAuth design rationale
├── src/context_sync/
│   ├── server.py                # FastMCP + uvicorn entrypoint
│   ├── auth.py                  # BearerAuthMiddleware
│   └── tools/
│       ├── _common.py           # slug validation, JSONL parsing, truncation
│       ├── sessions.py          # list_recent_sessions, get_session_summary
│       ├── prs.py               # list_recent_pull_requests
│       ├── memory.py            # get_memory
│       └── whoami.py            # whoami
├── bin/{start,stop,status}.sh
└── state/
    ├── auth-token               # 0600, generated on first start
    └── server.pid               # while running
```

Source: ~/.claude/skills/context-sync/SKILL.md
