"""``list_recent_pull_requests`` — recent GitHub PRs for a project."""

from __future__ import annotations

import datetime as dt
import json
import shutil
import subprocess
from pathlib import Path
from typing import Any

from mcp.server.fastmcp import FastMCP

from ._common import (
    MAX_LIST_LEN,
    SlugError,
    iso_from_epoch,
    slug_to_path_hint,
    validate_slug,
)


def _resolve_project_dir(project_slug: str | None) -> Path | None:
    """Return the on-disk project working dir, or ``None`` if not resolvable."""
    if project_slug:
        # validate_slug returns the .claude/projects/<slug> path (NOT the
        # actual repo). We still need to map it to a real working directory.
        validate_slug(project_slug)
        hint = slug_to_path_hint(project_slug)
        # slug_to_path_hint returns either "~/..." or "/...".
        if hint.startswith("~"):
            candidate = Path(hint).expanduser()
        else:
            candidate = Path(hint)
        if candidate.is_dir():
            return candidate
        return None
    # No slug — use cwd.
    return Path.cwd()


def _is_git_repo(p: Path) -> bool:
    return (p / ".git").exists()


def register(mcp: FastMCP) -> None:
    @mcp.tool()
    def list_recent_pull_requests(
        project_slug: str | None = None,
        days: int = 7,
    ) -> dict[str, Any]:
        """List recent GitHub PRs for the project, via ``gh pr list``.

        Returns up to 25 PRs updated within the last ``days`` days. Fails
        gracefully — if ``gh`` isn't installed, the project isn't a git
        repo, or there's no GitHub remote, returns
        ``{"pulls": [], "reason": ...}`` instead of erroring.

        Security: the only shell command executed is ``gh pr list`` with
        a hard-coded argv. No user input is interpolated into the command.

        Args:
            project_slug: optional project slug; defaults to the current
                working directory.
            days: lookback window (1-90, default 7).

        Returns:
            ``{"pulls": [...], "queried_at": iso}`` or
            ``{"pulls": [], "reason": "<why>"}``.
        """
        try:
            days = int(days)
        except (TypeError, ValueError):
            return {"pulls": [], "reason": "days must be an integer"}
        days = max(1, min(days, 90))

        try:
            project_dir = _resolve_project_dir(project_slug)
        except SlugError as exc:
            return {"pulls": [], "reason": str(exc)}
        if project_dir is None or not project_dir.is_dir():
            return {"pulls": [], "reason": "project working directory not found"}
        if not _is_git_repo(project_dir):
            return {"pulls": [], "reason": "not a git repository"}
        if shutil.which("gh") is None:
            return {"pulls": [], "reason": "gh CLI not installed"}

        # Build the date filter.
        cutoff = dt.datetime.now(dt.timezone.utc) - dt.timedelta(days=days)
        cutoff_str = cutoff.strftime("%Y-%m-%d")
        search = f"updated:>{cutoff_str}"

        cmd = [
            "gh", "pr", "list",
            "--state", "all",
            "--limit", str(MAX_LIST_LEN),
            "--search", search,
            "--json", "number,title,state,url,headRefName,baseRefName,author,createdAt,updatedAt,isDraft",
        ]
        try:
            proc = subprocess.run(
                cmd,
                cwd=str(project_dir),
                capture_output=True,
                text=True,
                timeout=15,
                check=False,
            )
        except (OSError, subprocess.TimeoutExpired) as exc:
            return {"pulls": [], "reason": f"gh invocation failed: {type(exc).__name__}"}
        if proc.returncode != 0:
            err = (proc.stderr or "").strip().splitlines()
            reason = err[-1] if err else "gh exited non-zero"
            # gh's "no remote" error often mentions "Could not determine".
            return {"pulls": [], "reason": f"gh: {reason[:200]}"}

        try:
            data = json.loads(proc.stdout or "[]")
        except json.JSONDecodeError:
            return {"pulls": [], "reason": "gh returned non-JSON output"}
        if not isinstance(data, list):
            return {"pulls": [], "reason": "gh returned unexpected shape"}

        pulls = []
        for pr in data[:MAX_LIST_LEN]:
            if not isinstance(pr, dict):
                continue
            author = pr.get("author") or {}
            pulls.append({
                "number": pr.get("number"),
                "title": pr.get("title"),
                "state": pr.get("state"),
                "is_draft": bool(pr.get("isDraft")),
                "url": pr.get("url"),
                "head_branch": pr.get("headRefName"),
                "base_branch": pr.get("baseRefName"),
                "author": author.get("login") if isinstance(author, dict) else None,
                "created_at": pr.get("createdAt"),
                "updated_at": pr.get("updatedAt"),
            })
        return {
            "pulls": pulls,
            "queried_at": iso_from_epoch(dt.datetime.now(dt.timezone.utc).timestamp()),
        }
