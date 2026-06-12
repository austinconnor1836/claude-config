"""Tools that surface Claude Code session metadata.

Two tools:

* :func:`list_recent_sessions` — sessions touched in the last N hours.
* :func:`get_session_summary` — narrative summary of a single session.

Both walk ``~/.claude/projects/*/<uuid>.jsonl`` and only return summaries —
NEVER transcript bodies, NEVER full tool arguments.
"""

from __future__ import annotations

import os
import time
from pathlib import Path
from typing import Any

from mcp.server.fastmcp import FastMCP

from ._common import (
    MAX_LIST_LEN,
    MAX_LONG_STRING_LEN,
    MAX_STRING_LEN,
    PROJECTS_DIR,
    SlugError,
    extract_user_text,
    is_synthetic_user_text,
    iso_from_epoch,
    iter_jsonl,
    slug_to_path_hint,
    summarize_tool_args,
    truncate,
    ts_to_epoch,
    validate_slug,
)

# Patterns we'll grep for in assistant text to flag a "recent decision".
DECISION_PATTERNS = (
    "shipped", "merged pr", "decided to", "agreed to", "going with",
    "we'll go with", "final answer", "decision:",
)


def _resolve_project_slugs(project_slug: str | None) -> list[Path]:
    if project_slug:
        return [validate_slug(project_slug)]
    if not PROJECTS_DIR.is_dir():
        return []
    return [d for d in PROJECTS_DIR.iterdir() if d.is_dir()]


def _parse_session_aggregates(jsonl_path: Path) -> dict[str, Any] | None:
    """Single pass over the JSONL. Returns ``None`` if unusable."""
    try:
        st = jsonl_path.stat()
    except OSError:
        return None
    if st.st_size == 0:
        return None

    custom_title: str | None = None
    ai_title: str | None = None
    first_user_text: str | None = None
    last_user_text: str | None = None
    last_assistant_text: str | None = None
    last_tool: tuple[str, dict] | None = None
    recent_tools: list[tuple[str, dict]] = []
    recent_decision_hints: list[str] = []
    first_ts: float | None = None
    last_ts: float | None = None
    cwd_seen: str | None = None
    msg_count = 0

    for rec in iter_jsonl(jsonl_path):
        if not isinstance(rec, dict):
            continue
        msg_count += 1
        t = rec.get("type")
        ts_e = ts_to_epoch(rec.get("timestamp"))
        if ts_e is not None:
            if first_ts is None or ts_e < first_ts:
                first_ts = ts_e
            if last_ts is None or ts_e > last_ts:
                last_ts = ts_e
        if not cwd_seen and isinstance(rec.get("cwd"), str):
            cwd_seen = rec["cwd"]

        if t == "custom-title":
            ct = rec.get("customTitle")
            if isinstance(ct, str) and ct.strip():
                custom_title = ct.strip()
        elif t == "ai-title":
            at = rec.get("aiTitle")
            if isinstance(at, str) and at.strip():
                ai_title = at.strip()
        elif t == "user":
            msg = rec.get("message") or {}
            text = extract_user_text(msg.get("content")).strip()
            if not text or is_synthetic_user_text(text):
                continue
            if first_user_text is None and len(text) >= 4:
                first_user_text = text
            last_user_text = text
        elif t == "assistant":
            msg = rec.get("message") or {}
            content = msg.get("content")
            if isinstance(content, list):
                for c in content:
                    if not isinstance(c, dict):
                        continue
                    ctype = c.get("type")
                    if ctype == "tool_use":
                        entry = (c.get("name") or "?", c.get("input") or {})
                        last_tool = entry
                        recent_tools.append(entry)
                        if len(recent_tools) > 10:
                            recent_tools = recent_tools[-10:]
                    elif ctype == "text":
                        txt = c.get("text") or ""
                        stripped = txt.strip()
                        if stripped:
                            last_assistant_text = stripped
                            low = stripped.lower()
                            if any(pat in low for pat in DECISION_PATTERNS):
                                recent_decision_hints.append(truncate(stripped, MAX_LONG_STRING_LEN))
                                if len(recent_decision_hints) > 5:
                                    recent_decision_hints = recent_decision_hints[-5:]

    if last_ts is None:
        last_ts = st.st_mtime
    if first_ts is None:
        first_ts = getattr(st, "st_birthtime", None) or st.st_ctime
    if st.st_mtime > last_ts:
        last_ts = st.st_mtime

    if (msg_count == 0 and not custom_title and not ai_title
            and not first_user_text and not last_user_text):
        return None

    return {
        "session_id": jsonl_path.stem,
        "slug": jsonl_path.parent.name,
        "cwd": cwd_seen or slug_to_path_hint(jsonl_path.parent.name),
        "custom_title": custom_title,
        "ai_title": ai_title,
        "first_user_text": first_user_text,
        "last_user_text": last_user_text,
        "last_assistant_text": last_assistant_text,
        "last_tool": last_tool,
        "recent_tools": recent_tools,
        "recent_decision_hints": recent_decision_hints,
        "first_ts": first_ts,
        "last_ts": last_ts,
        "mtime": st.st_mtime,
        "message_count": msg_count,
    }


def _title(info: dict[str, Any]) -> str:
    if info.get("custom_title"):
        return truncate(info["custom_title"], 80)
    if info.get("ai_title"):
        return truncate(info["ai_title"], 80)
    text = info.get("first_user_text") or info.get("last_user_text") or ""
    text = truncate(text, 50)
    if text:
        return text
    return f"untitled-{info['session_id'].split('-')[0][:8]}"


def register(mcp: FastMCP) -> None:
    """Attach session tools to the given FastMCP instance."""

    @mcp.tool()
    def list_recent_sessions(
        hours: int = 24,
        project_slug: str | None = None,
    ) -> dict[str, Any]:
        """List Claude Code sessions touched within the last ``hours`` hours.

        Each entry includes session id, title, project slug + decoded
        project_dir, started_at / last_activity_at, is_running heuristic
        (jsonl mtime within 60s), and message_count.

        NOTE on project_slug decoding: Claude Code's slug replaces BOTH ``/``
        and ``.`` with ``-`` and the mapping is lossy. We use a best-effort
        filesystem-existence heuristic — when no on-disk path matches, the
        decoded project_dir may be incorrect for projects whose directory
        contains ``.`` characters. Pass ``project_slug`` explicitly for
        deterministic behavior.

        Args:
            hours: lookback window in hours (1-720, default 24).
            project_slug: optional filter — e.g.
                ``-Users-austin-Developer-foo`` — must match
                ``^[A-Za-z0-9_.-]+$`` and resolve under
                ``~/.claude/projects/``. Reject otherwise.

        Returns:
            ``{"sessions": [...], "truncated": bool, "queried_at": iso}`` with
            at most 25 sessions (most recent first).
        """
        try:
            hours = int(hours)
        except (TypeError, ValueError):
            return {"error": "hours must be an integer"}
        if hours < 1:
            hours = 1
        if hours > 24 * 30:
            hours = 24 * 30

        try:
            project_dirs = _resolve_project_slugs(project_slug)
        except SlugError as exc:
            return {"error": str(exc)}

        now = time.time()
        cutoff = now - hours * 3600.0
        rows: list[dict[str, Any]] = []
        for pdir in project_dirs:
            try:
                jsonls = list(pdir.glob("*.jsonl"))
            except OSError:
                continue
            for jsonl in jsonls:
                try:
                    st = jsonl.stat()
                except OSError:
                    continue
                if st.st_mtime < cutoff:
                    continue
                info = _parse_session_aggregates(jsonl)
                if info is None:
                    continue
                rows.append({
                    "session_id": info["session_id"],
                    "title": _title(info),
                    "project_slug": info["slug"],
                    "project_dir": info["cwd"],
                    "started_at": iso_from_epoch(info["first_ts"]),
                    "last_activity_at": iso_from_epoch(info["last_ts"]),
                    "is_running": (now - info["mtime"]) < 60.0,
                    "message_count": info["message_count"],
                })
        rows.sort(key=lambda r: r["last_activity_at"] or "", reverse=True)
        truncated = len(rows) > MAX_LIST_LEN
        if truncated:
            rows = rows[:MAX_LIST_LEN]
        return {
            "sessions": rows,
            "truncated": truncated,
            "queried_at": iso_from_epoch(now),
        }

    @mcp.tool()
    def get_session_summary(session_id: str) -> dict[str, Any]:
        """Return a narrative summary of one Claude Code session.

        Searches every project for ``<session_id>.jsonl``. Returns title,
        project_dir, started_at, last_activity_at, message_count,
        current_task (last user prompt + short summary of last tool use),
        recent_tool_uses (last 10 tool names + short arg summary, NEVER full
        arguments), and recent_decisions (assistant lines matching shipped /
        merged / decided / agreed patterns).

        Args:
            session_id: the JSONL stem (UUID). No path components.

        Returns:
            Summary dict, or ``{"error": ...}`` on missing/invalid input.
        """
        if not session_id or not isinstance(session_id, str):
            return {"error": "session_id is required"}
        # Hard sanitize: no path separators, no traversal.
        if "/" in session_id or ".." in session_id or os.sep in session_id:
            return {"error": "session_id must not contain path components"}
        if len(session_id) > 128:
            return {"error": "session_id too long"}

        match: Path | None = None
        if PROJECTS_DIR.is_dir():
            for pdir in PROJECTS_DIR.iterdir():
                if not pdir.is_dir():
                    continue
                candidate = pdir / f"{session_id}.jsonl"
                if candidate.is_file():
                    match = candidate
                    break
        if match is None:
            return {"error": "session not found"}

        info = _parse_session_aggregates(match)
        if info is None:
            return {"error": "session is empty or unreadable"}

        # Current task summary.
        current_task_parts: list[str] = []
        if info.get("last_user_text"):
            current_task_parts.append(
                "prompt: " + truncate(info["last_user_text"], MAX_STRING_LEN)
            )
        if info.get("last_tool"):
            name, inp = info["last_tool"]
            current_task_parts.append("last_tool: " + summarize_tool_args(name, inp))
        current_task = " | ".join(current_task_parts) if current_task_parts else None

        recent_tool_uses = [
            summarize_tool_args(name, inp)
            for (name, inp) in (info.get("recent_tools") or [])
        ]

        return {
            "session_id": info["session_id"],
            "title": _title(info),
            "project_slug": info["slug"],
            "project_dir": info["cwd"],
            "started_at": iso_from_epoch(info["first_ts"]),
            "last_activity_at": iso_from_epoch(info["last_ts"]),
            "message_count": info["message_count"],
            "current_task": current_task,
            "recent_tool_uses": recent_tool_uses,
            "recent_decisions": info.get("recent_decision_hints") or [],
        }
