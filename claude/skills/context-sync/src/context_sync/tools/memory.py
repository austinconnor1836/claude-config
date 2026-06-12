"""``get_memory`` — return the user/project memory entries Claude Code uses."""

from __future__ import annotations

import re
from pathlib import Path
from typing import Any

from mcp.server.fastmcp import FastMCP

from ._common import (
    HOME,
    MAX_LIST_LEN,
    MAX_LONG_STRING_LEN,
    PROJECTS_DIR,
    SlugError,
    truncate,
    validate_slug,
)

MEMORY_INDEX_NAME = "MEMORY.md"
USER_GLOBAL_CLAUDE_MD = HOME / ".claude" / "CLAUDE.md"

# Light-touch frontmatter parser — handles `name`, `description`,
# `metadata.type` only. We don't depend on PyYAML.
FRONTMATTER_RE = re.compile(r"^---\s*\n(.*?)\n---\s*\n(.*)$", re.DOTALL)


def _parse_frontmatter(text: str) -> tuple[dict[str, Any], str]:
    """Return (frontmatter-dict, body). Empty dict if no frontmatter."""
    m = FRONTMATTER_RE.match(text)
    if not m:
        return {}, text.strip()
    fm_text, body = m.group(1), m.group(2)
    fm: dict[str, Any] = {}
    current_parent: str | None = None
    for raw in fm_text.splitlines():
        line = raw.rstrip()
        if not line.strip():
            continue
        if not line.startswith(" "):
            # top-level key
            if ":" in line:
                key, _, val = line.partition(":")
                val = val.strip()
                key = key.strip()
                if val:
                    fm[key] = val
                    current_parent = None
                else:
                    # parent of a nested block, e.g. "metadata:"
                    fm[key] = {}
                    current_parent = key
        else:
            # nested under last parent
            if current_parent and ":" in line:
                key, _, val = line.partition(":")
                parent = fm.get(current_parent)
                if isinstance(parent, dict):
                    parent[key.strip()] = val.strip()
    return fm, body.strip()


def _read_memory_dir(memory_dir: Path) -> list[dict[str, Any]]:
    """Parse every ``.md`` file in ``memory_dir`` except the index, in
    name order, capped to ``MAX_LIST_LEN``.
    """
    out: list[dict[str, Any]] = []
    if not memory_dir.is_dir():
        return out
    for path in sorted(memory_dir.iterdir()):
        if not path.is_file() or path.suffix != ".md":
            continue
        if path.name == MEMORY_INDEX_NAME:
            continue
        try:
            text = path.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        fm, body = _parse_frontmatter(text)
        meta = fm.get("metadata") if isinstance(fm.get("metadata"), dict) else {}
        out.append({
            "name": fm.get("name") or path.stem,
            "description": truncate(fm.get("description") or "", MAX_LONG_STRING_LEN),
            "type": (meta.get("type") if isinstance(meta, dict) else None) or "unknown",
            "body": truncate(body, MAX_LONG_STRING_LEN),
            "source_file": path.name,
        })
        if len(out) >= MAX_LIST_LEN:
            break
    return out


def _read_user_global() -> list[dict[str, Any]]:
    """Slice the user-global ``~/.claude/CLAUDE.md`` into ``##``-headed
    sections. Each section becomes one "entry" with ``type='user'``.
    """
    if not USER_GLOBAL_CLAUDE_MD.is_file():
        return []
    try:
        text = USER_GLOBAL_CLAUDE_MD.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return []
    sections: list[dict[str, Any]] = []
    current_title: str | None = None
    current_body: list[str] = []

    def flush() -> None:
        if current_title is None:
            return
        body = "\n".join(current_body).strip()
        sections.append({
            "name": re.sub(r"\s+", "-", current_title.strip().lower())[:64],
            "description": truncate(current_title, MAX_LONG_STRING_LEN),
            "type": "user",
            "body": truncate(body, MAX_LONG_STRING_LEN),
            "source_file": "~/.claude/CLAUDE.md",
        })

    for line in text.splitlines():
        if line.startswith("## "):
            flush()
            current_title = line[3:].strip()
            current_body = []
        elif line.startswith("# "):
            # Top-level title — ignore, but reset the buffer.
            flush()
            current_title = None
            current_body = []
        else:
            if current_title is not None:
                current_body.append(line)
    flush()
    return sections[:MAX_LIST_LEN]


def register(mcp: FastMCP) -> None:
    @mcp.tool()
    def get_memory(
        scope: str = "project",
        project_slug: str | None = None,
    ) -> dict[str, Any]:
        """Return Claude Code's persistent memory entries.

        Two scopes:

        * ``scope='user'`` — sections of ``~/.claude/CLAUDE.md`` (the
          user-global instructions). ``project_slug`` is ignored.
        * ``scope='project'`` — entries from
          ``~/.claude/projects/<slug>/memory/`` (each ``.md`` file is one
          memory). Requires ``project_slug``.

        Each entry: ``name``, ``description``, ``type``
        (``user|feedback|project|reference``), and a truncated ``body``.
        Capped to 25 entries; bodies clipped to ~500 chars.

        Args:
            scope: ``"user"`` or ``"project"``.
            project_slug: required for ``scope="project"``.

        Returns:
            ``{"scope": ..., "project_slug": ..., "entries": [...]}`` or
            ``{"error": ...}``.
        """
        if scope == "user":
            return {
                "scope": "user",
                "project_slug": None,
                "entries": _read_user_global(),
            }
        if scope != "project":
            return {"error": "scope must be 'user' or 'project'"}
        if not project_slug:
            return {"error": "project_slug is required when scope='project'"}
        try:
            project_dir = validate_slug(project_slug)
        except SlugError as exc:
            return {"error": str(exc)}
        memory_dir = project_dir / "memory"
        return {
            "scope": "project",
            "project_slug": project_slug,
            "entries": _read_memory_dir(memory_dir),
        }
