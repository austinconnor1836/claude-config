"""context-sync MCP server — Phase 1.

Read-only MCP server exposing Claude Code session metadata, project memory,
and recent PRs to a local MCP client. Phase 1 binds 127.0.0.1:8770 only and
gates every request behind a single bearer token stored at
``~/.claude/skills/context-sync/state/auth-token``.

Phase 2 (deferred) will wrap this server in OAuth 2.1 + Tailscale Funnel so
claude.ai can call it. See ``research/phase0-findings.md``.
"""

__version__ = "0.1.0"
