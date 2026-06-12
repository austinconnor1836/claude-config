"""Bearer-token auth for the context-sync MCP server (Phase 1).

The auth token is a 32-byte URL-safe random value persisted at
``~/.claude/skills/context-sync/state/auth-token`` with ``0600`` permissions.
The first call to :func:`load_or_create_token` generates it if missing.

The Starlette middleware :class:`BearerAuthMiddleware` rejects every request
that does not carry ``Authorization: Bearer <token>`` matching the stored
token. Rejections return a small JSON 401 with ``WWW-Authenticate: Bearer``
(no body containing the expected token, no stack trace).
"""

from __future__ import annotations

import os
import secrets
from pathlib import Path

from starlette.middleware.base import BaseHTTPMiddleware
from starlette.requests import Request
from starlette.responses import JSONResponse, Response

SKILL_ROOT = Path(os.path.expanduser("~")) / ".claude" / "skills" / "context-sync"
STATE_DIR = SKILL_ROOT / "state"
TOKEN_PATH = STATE_DIR / "auth-token"


def load_or_create_token() -> str:
    """Return the persistent bearer token, creating it on first call.

    The token is 32 URL-safe random bytes (~43 chars). File mode 0600.
    Idempotent — concurrent calls may race on creation but always converge to
    the same value because we read-after-write.
    """
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    if TOKEN_PATH.exists():
        token = TOKEN_PATH.read_text(encoding="utf-8").strip()
        if token:
            return token
    token = secrets.token_urlsafe(32)
    # Write atomically with 0600 perms.
    tmp = TOKEN_PATH.with_suffix(".tmp")
    tmp.write_text(token, encoding="utf-8")
    os.chmod(tmp, 0o600)
    tmp.replace(TOKEN_PATH)
    os.chmod(TOKEN_PATH, 0o600)
    return token


class BearerAuthMiddleware(BaseHTTPMiddleware):
    """Reject requests lacking ``Authorization: Bearer <expected_token>``.

    Constant-time comparison via :func:`secrets.compare_digest`. The error
    body is intentionally minimal — never echoes the supplied token, never
    leaks a stack trace.
    """

    def __init__(self, app, expected_token: str) -> None:  # type: ignore[no-untyped-def]
        super().__init__(app)
        self._expected = expected_token

    async def dispatch(self, request: Request, call_next) -> Response:  # type: ignore[override]
        header = request.headers.get("authorization", "")
        if not header.lower().startswith("bearer "):
            return _unauthorized("missing bearer token")
        supplied = header[len("Bearer "):].strip()
        if not supplied or not secrets.compare_digest(supplied, self._expected):
            return _unauthorized("invalid bearer token")
        return await call_next(request)


def _unauthorized(detail: str) -> JSONResponse:
    return JSONResponse(
        {"error": "unauthorized", "detail": detail},
        status_code=401,
        headers={"WWW-Authenticate": 'Bearer realm="context-sync"'},
    )
