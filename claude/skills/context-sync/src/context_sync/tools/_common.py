"""Shared helpers for the context-sync tools.

Path-sandboxing, project-slug decoding, JSONL parsing, and string truncation
all live here so every tool follows the same rules.
"""

from __future__ import annotations

import datetime as dt
import json
import os
import re
from pathlib import Path
from typing import Any

HOME = Path(os.path.expanduser("~"))
PROJECTS_DIR = HOME / ".claude" / "projects"

# Allow letters, digits, dot, dash, underscore. NOTE: real Claude Code slugs
# never contain `.` (it's replaced with `-`), but we permit it here so the
# regex is just a "safe filename character" check, not a slug-format check.
SLUG_RE = re.compile(r"^[A-Za-z0-9_.\-]+$")

MAX_LIST_LEN = 25
MAX_STRING_LEN = 200
MAX_LONG_STRING_LEN = 500


class SlugError(ValueError):
    """Raised when a caller-supplied project slug fails validation or
    escapes the projects directory."""


def validate_slug(slug: str) -> Path:
    """Validate a project slug and return its resolved on-disk path.

    Rejects anything that:
      - is empty
      - contains characters outside the safe set
      - resolves outside ``~/.claude/projects/``
      - does not point at a real directory

    The error is a :class:`SlugError` with a one-line reason — never a
    stack trace, never the raw input echoed beyond what's safe.
    """
    if not slug or not isinstance(slug, str):
        raise SlugError("project_slug is required")
    if len(slug) > 256:
        raise SlugError("project_slug too long")
    if not SLUG_RE.match(slug):
        raise SlugError(
            "project_slug contains illegal characters (allowed: A-Z a-z 0-9 . _ -)"
        )
    candidate = (PROJECTS_DIR / slug).resolve()
    projects_root = PROJECTS_DIR.resolve()
    # Must resolve to a child of projects_root (or projects_root itself isn't valid).
    try:
        candidate.relative_to(projects_root)
    except ValueError as exc:
        raise SlugError("project_slug resolves outside projects directory") from exc
    if candidate == projects_root:
        raise SlugError("project_slug must name a project, not the root")
    if not candidate.is_dir():
        raise SlugError("project_slug does not match any known project")
    return candidate


def slug_to_path_hint(slug: str) -> str:
    """Best-effort decode of a Claude Code project slug into a human-readable
    path.

    Claude Code replaces BOTH ``/`` AND ``.`` with ``-`` when building a slug,
    so the encoding is lossy. We:

      1. Try every interpretation by checking the filesystem — if a `.` form
         exists (e.g. `polemicyst.com`), prefer it.
      2. Fall back to treating all dashes as path separators.
      3. Collapse the ``$HOME`` prefix to ``~`` for display.
    """
    if not slug:
        return "?"
    # Strip the leading dashes (they were the leading slash of an absolute path).
    body = slug.lstrip("-")
    naive = "/" + body.replace("-", "/")
    # Greedy heuristic: walk the segments and check if joining the last
    # two-or-three with `.` instead of `/` produces an existing path.
    segments = naive.strip("/").split("/")
    best = naive
    # Try collapsing the last 1..3 dashes into dots (one dot at a time, both
    # the rightmost and progressively earlier positions). This handles
    # `polemicyst.com`, `nyc-day-planner.ios`, etc.
    for collapse in _candidate_paths(segments):
        if Path(collapse).exists():
            best = collapse
            break
    home_str = str(HOME)
    if best.startswith(home_str):
        return "~" + best[len(home_str):]
    return best


def _candidate_paths(segments: list[str]) -> list[str]:
    """Yield candidate filesystem paths from a naive segment split, trying
    progressively more aggressive `/` -> `.` collapses near the end.
    """
    out: list[str] = []
    n = len(segments)
    if n == 0:
        return out
    # Build candidates collapsing the last K boundaries into dots:
    # k=1: only the last `/` becomes `.` (handles `polemicyst.com`)
    # k=2,3: last two/three `/`s become `.`s (rare but cheap to try)
    for k in range(1, min(n, 4)):
        head = segments[: n - k]
        tail = ".".join(segments[n - k:])
        candidate = "/" + "/".join([*head, tail]) if head else "/" + tail
        out.append(candidate)
    return out


def truncate(s: str | None, maxlen: int = MAX_STRING_LEN) -> str:
    """Collapse whitespace and clip ``s`` to ``maxlen`` characters."""
    if not s:
        return ""
    flat = re.sub(r"\s+", " ", s).strip()
    if len(flat) > maxlen:
        flat = flat[: maxlen - 3] + "..."
    return flat


def ts_to_epoch(ts: str | None) -> float | None:
    """Parse an ISO-8601 timestamp (with ``Z`` or offset) to UNIX epoch."""
    if not ts or not isinstance(ts, str):
        return None
    try:
        ts2 = ts[:-1] + "+00:00" if ts.endswith("Z") else ts
        return dt.datetime.fromisoformat(ts2).timestamp()
    except Exception:
        return None


def iso_from_epoch(epoch: float | None) -> str | None:
    if epoch is None:
        return None
    try:
        return dt.datetime.fromtimestamp(epoch, tz=dt.timezone.utc).isoformat()
    except Exception:
        return None


def extract_user_text(content: Any) -> str:
    """Extract plain text from a user message's ``content`` (str or list)."""
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        for c in content:
            if isinstance(c, dict) and c.get("type") == "text":
                return c.get("text") or ""
    return ""


SYNTHETIC_PREFIXES = (
    "<system-reminder",
    "<local-command-",
    "<command-",
    "<command_",
    "<task-notification",
    "<task-",
    "<tool-",
    "[Request interrupted",
    "[Tool result",
    "[{",
)


def is_synthetic_user_text(text: str) -> bool:
    s = (text or "").lstrip()
    if not s:
        return True
    return s.startswith(SYNTHETIC_PREFIXES)


def summarize_tool_args(name: str, inp: Any) -> str:
    """Render a short, NON-SENSITIVE summary of a tool_use entry.

    NEVER returns full arguments — caps at ~60 chars and only picks
    well-known fields. Used by ``list_recent_sessions`` and
    ``get_session_summary``.
    """
    if not isinstance(inp, dict):
        return name
    for key in (
        "file_path", "path", "command", "description", "url", "pattern",
        "query", "prompt", "skill",
    ):
        val = inp.get(key)
        if val:
            sval = str(val).strip().replace("\n", " ")
            if len(sval) > 60:
                sval = sval[:57] + "..."
            return f"{name}({key}={sval!r})"
    return name


def iter_jsonl(path: Path):
    """Yield parsed JSON records from a JSONL file, silently skipping bad lines."""
    try:
        f = path.open("r", encoding="utf-8", errors="replace")
    except OSError:
        return
    with f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            try:
                yield json.loads(line)
            except json.JSONDecodeError:
                continue
