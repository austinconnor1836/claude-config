"""``whoami`` — host / user identity, for sanity-checking the connection."""

from __future__ import annotations

import datetime as dt
import getpass
import shutil
import socket
import subprocess
from typing import Any

from mcp.server.fastmcp import FastMCP

from .. import __version__


def _tailnet_hostname() -> str | None:
    """``scutil --get LocalHostName`` on macOS, ``None`` elsewhere or on error."""
    if shutil.which("scutil") is None:
        return None
    try:
        proc = subprocess.run(
            ["scutil", "--get", "LocalHostName"],
            capture_output=True,
            text=True,
            timeout=2,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired):
        return None
    if proc.returncode != 0:
        return None
    name = (proc.stdout or "").strip()
    return name or None


def register(mcp: FastMCP) -> None:
    @mcp.tool()
    def whoami() -> dict[str, Any]:
        """Identify the host this MCP server runs on.

        Returns ``hostname``, ``tailnet_hostname`` (macOS LocalHostName, the
        prefix used in ``*.tailXXXX.ts.net`` URLs), ``user``, ``timestamp``
        (UTC ISO 8601), and ``mcp_server_version``.

        Useful as a smoke test that the bearer token works and that you've
        reached the expected machine.
        """
        try:
            hostname = socket.gethostname()
        except OSError:
            hostname = "unknown"
        try:
            user = getpass.getuser()
        except Exception:
            user = "unknown"
        return {
            "hostname": hostname,
            "tailnet_hostname": _tailnet_hostname(),
            "user": user,
            "timestamp": dt.datetime.now(dt.timezone.utc).isoformat(),
            "mcp_server_version": __version__,
        }
