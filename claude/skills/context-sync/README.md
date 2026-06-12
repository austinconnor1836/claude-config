# context-sync

A local read-only MCP server (Streamable HTTP) that exposes recent Claude
Code session metadata, project memory, and recent PRs to an MCP client on
the same machine.

## Status

- **Phase 1**: shipped. Binds `127.0.0.1:8770`. Bearer-token auth. Read-only.
- **Phase 2**: deferred. Adds OAuth 2.1 + Tailscale Funnel so claude.ai's
  custom connector UI can call the same tool surface from the cloud. See
  `research/phase0-findings.md` for the design rationale (claude.ai does not
  accept a bare bearer header in connector config).

## First-time setup

```bash
cd ~/.claude/skills/context-sync
python3 -m venv .venv
.venv/bin/pip install "mcp[cli]"
bin/start.sh
```

`start.sh` will generate `state/auth-token` (chmod 0600) on the first run.
Print it with `cat state/auth-token`.

## Smoke test

```bash
TOKEN="$(cat ~/.claude/skills/context-sync/state/auth-token)"

curl -sS http://127.0.0.1:8770/mcp \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -H "Accept: application/json, text/event-stream" \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/call",
       "params":{"name":"whoami","arguments":{}}}'
```

Wrong / missing token → `401 Unauthorized` with
`WWW-Authenticate: Bearer realm="context-sync"`.

## Tools

| Tool | Args | Returns |
| --- | --- | --- |
| `list_recent_sessions` | `hours=24`, `project_slug?` | up to 25 sessions, sorted by `last_activity_at`, with `is_running` flag |
| `get_session_summary` | `session_id` | title, project_dir, current_task, recent_tool_uses (last 10, args summarized to ≤60 chars), recent_decisions |
| `list_recent_pull_requests` | `project_slug?`, `days=7` | up to 25 PRs via `gh pr list`. Empty + `reason` field if `gh` missing / not a repo |
| `get_memory` | `scope`, `project_slug?` | up to 25 memory entries from `~/.claude/projects/<slug>/memory/` or `~/.claude/CLAUDE.md` |
| `whoami` | — | hostname, tailnet hostname (`scutil --get LocalHostName`), user, server version |

All bodies clipped to ~200-500 chars. No transcript content. No full tool
arguments.

## Lifecycle

```bash
bin/start.sh    # idempotent — refuses if PID file points at a live process
bin/stop.sh     # SIGTERM, 5s grace, SIGKILL fallback, removes PID file
bin/status.sh   # running/stopped + url + token-presence (never prints token)
```

## Rotating the token

```bash
bin/stop.sh
rm state/auth-token
bin/start.sh    # generates a fresh 32-byte URL-safe token
```

## What's deferred to Phase 2

- Anything reachable from outside `127.0.0.1` — Tailscale Funnel + an OAuth
  2.1 endpoint set.
- Per-tool ACLs / scopes (Phase 1 trusts any holder of the bearer token).
- Write tools (Phase 1 is read-only by design).

See `research/phase0-findings.md`.
