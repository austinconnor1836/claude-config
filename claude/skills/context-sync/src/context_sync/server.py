"""context-sync MCP server — Phase 1 entrypoint.

Binds 127.0.0.1:8770 only. Gates every request behind ``Authorization:
Bearer <token>`` (token at ``state/auth-token``). Exposes five read-only
tools.

Run as:

    python -m context_sync.server

or via the lifecycle scripts under ``bin/`` (start.sh / stop.sh / status.sh).
"""

from __future__ import annotations

import sys

import uvicorn
from mcp.server.fastmcp import FastMCP

from .auth import BearerAuthMiddleware, TOKEN_PATH, load_or_create_token
from .tools import memory, prs, sessions, whoami

HOST = "127.0.0.1"
PORT = 8770


def build_mcp() -> FastMCP:
    """Construct the FastMCP server and register every tool module."""
    mcp = FastMCP(
        "context-sync",
        instructions=(
            "Read-only access to local Claude Code session metadata, project "
            "memory, and recent PRs. All tools return JSON summaries — no "
            "transcript bodies or full tool arguments."
        ),
        host=HOST,
        port=PORT,
        json_response=True,
        stateless_http=True,
    )
    sessions.register(mcp)
    prs.register(mcp)
    memory.register(mcp)
    whoami.register(mcp)
    return mcp


def main() -> int:
    token = load_or_create_token()
    mcp = build_mcp()
    app = mcp.streamable_http_app()
    app.add_middleware(BearerAuthMiddleware, expected_token=token)
    sys.stderr.write(
        f"context-sync MCP server listening on http://{HOST}:{PORT}/mcp\n"
        f"auth-token file: {TOKEN_PATH}\n"
    )
    sys.stderr.flush()
    uvicorn.run(
        app,
        host=HOST,
        port=PORT,
        log_level="warning",
        access_log=False,
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
