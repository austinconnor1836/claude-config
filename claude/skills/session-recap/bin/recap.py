#!/usr/bin/env python3
"""
session-recap — summarize recent Claude Code session activity on this Mac.

Dual-mode entry point:

  HOOK MODE (SessionStart):
    Invoked by the Claude Code harness at session start with a JSON payload on
    stdin (`session_id`, `transcript_path`, `cwd`, `source`, ...). Writes a
    compact recap of OTHER recent sessions (last 24h, all projects) to stdout.
    Plain stdout from a SessionStart hook is injected into the model's
    starting context. Per-session marker (`~/.claude/projects/<slug>/<sid>.recap-injected`)
    ensures it runs at most once per session. Always exits 0.

  MANUAL MODE (Skill: `/session-recap [hours] [--this-project|--all-projects]`):
    Prints a human-readable table to stdout.

    - `[hours]`           override window in hours (default 24)
    - `--this-project`    restrict to current cwd's project slug
    - `--all-projects`    explicit form of the default
    - `help|--help|-h|?`  print usage and exit

Title resolution priority:
  1. last `custom-title` record (auto-name-conversation)
  2. last `ai-title` record (Claude Code's own derivation)
  3. first real user prompt, truncated
  4. fallback `untitled-<short-uuid>`

Running vs idle heuristic: mtime within last 60s = RUNNING (something is still
writing the JSONL). Otherwise IDLE (within window) or RECENT (within window
but >1h since last activity).
"""
from __future__ import annotations

import json
import os
import re
import sys
import time
from pathlib import Path
from typing import Optional, Tuple

HOME = Path(os.path.expanduser("~"))
PROJECTS_DIR = HOME / ".claude" / "projects"
DEFAULT_HOURS = 24.0
RUNNING_THRESHOLD_S = 60.0       # mtime within 60s -> RUNNING
RECENT_IDLE_THRESHOLD_S = 3600.0  # last activity within 1h -> IDLE, else RECENT
MAX_ROWS = 20
MIN_PROMPT_LEN_FOR_TITLE = 4


# ---------- JSONL parsing ----------

def project_slug_for(cwd: str) -> str:
    """Translate a working-directory path into Claude Code's project slug.
    Claude Code replaces both `/` AND `.` with `-` (so polemicyst.com →
    polemicyst-com). Other separators are passed through."""
    cwd = cwd.rstrip("/")
    return cwd.replace("/", "-").replace(".", "-")


def slug_to_path_hint(slug: str) -> str:
    """Best-effort decode of a Claude Code project slug into a human-readable
    path. The encoding is lossy (paths with `-` in them become ambiguous), so
    we just turn the leading dashes into `/` and shorten the home prefix."""
    if not slug:
        return "?"
    # Slugs always begin with `-` (absolute path leading slash).
    path = "/" + slug.lstrip("-").replace("-", "/")
    home_str = str(HOME)
    if path.startswith(home_str):
        path = "~" + path[len(home_str):]
    # If the decoded path doesn't exist, fall back to a shorter form.
    return path


def extract_text_from_user_content(content) -> str:
    """Pull plain text out of a user message's `message.content` (str or list)."""
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        for c in content:
            if isinstance(c, dict) and c.get("type") == "text":
                return c.get("text") or ""
    return ""


def is_synthetic_user_text(text: str) -> bool:
    """Filter out wrapper/system-reminder turns when looking for 'real' user
    prompts."""
    s = text.lstrip()
    if not s:
        return True
    bad_prefixes = (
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
    return s.startswith(bad_prefixes)


def summarize_tool_use(name: str, inp: dict) -> str:
    """Make a short readable summary of a tool_use entry."""
    if not isinstance(inp, dict):
        return name
    # Common args we recognize.
    for key in ("file_path", "path", "command", "description", "url", "pattern",
                "query", "prompt", "skill"):
        if key in inp and inp[key]:
            val = str(inp[key]).strip().replace("\n", " ")
            if len(val) > 60:
                val = val[:57] + "..."
            return f"{name}({key}={val!r})"
    return name


def parse_jsonl(path: Path) -> Optional[dict]:
    """Walk a session JSONL once and return a dict of useful aggregates.

    Returns None if the file is empty / unreadable / has no useful records.
    Never raises on per-line corruption (silently skips bad lines)."""
    try:
        st = path.stat()
    except OSError:
        return None
    if st.st_size == 0:
        return None

    session_id = path.stem
    first_user_text: Optional[str] = None
    last_user_text: Optional[str] = None
    custom_title: Optional[str] = None
    ai_title: Optional[str] = None
    last_tool_use: Optional[Tuple[str, dict]] = None
    last_assistant_text: Optional[str] = None
    first_ts: Optional[float] = None
    last_ts: Optional[float] = None
    cwd_seen: Optional[str] = None
    user_msg_count = 0

    def ts_to_epoch(ts: str) -> Optional[float]:
        if not ts:
            return None
        try:
            # 2026-06-12T18:14:10.206Z
            import datetime as dt
            if ts.endswith("Z"):
                ts2 = ts[:-1] + "+00:00"
            else:
                ts2 = ts
            return dt.datetime.fromisoformat(ts2).timestamp()
        except Exception:
            return None

    try:
        f = path.open("r", encoding="utf-8", errors="replace")
    except OSError:
        return None
    with f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            try:
                rec = json.loads(line)
            except json.JSONDecodeError:
                continue
            t = rec.get("type")
            ts = rec.get("timestamp")
            ts_e = ts_to_epoch(ts) if ts else None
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
                text = extract_text_from_user_content(msg.get("content")).strip()
                if not text or is_synthetic_user_text(text):
                    continue
                user_msg_count += 1
                if first_user_text is None and len(text) >= MIN_PROMPT_LEN_FOR_TITLE:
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
                            last_tool_use = (
                                c.get("name") or "?",
                                c.get("input") or {},
                            )
                        elif ctype == "text":
                            txt = c.get("text") or ""
                            if txt.strip():
                                last_assistant_text = txt.strip()

    # Fallback timestamps to file mtime/ctime if JSONL had no usable timestamps.
    if last_ts is None:
        last_ts = st.st_mtime
    if first_ts is None:
        first_ts = st.st_birthtime if hasattr(st, "st_birthtime") else st.st_ctime
    # Critically: mtime is the freshest signal of "still being written". Always
    # prefer it for last-activity when it's newer (long-running tool calls may
    # not emit a timestamped record for minutes).
    if st.st_mtime > last_ts:
        last_ts = st.st_mtime

    if (first_user_text is None and last_user_text is None and not custom_title
            and not ai_title and user_msg_count == 0):
        return None

    return {
        "session_id": session_id,
        "path": str(path),
        "slug": path.parent.name,
        "cwd": cwd_seen or slug_to_path_hint(path.parent.name),
        "custom_title": custom_title,
        "ai_title": ai_title,
        "first_user_text": first_user_text,
        "last_user_text": last_user_text,
        "last_tool_use": last_tool_use,
        "last_assistant_text": last_assistant_text,
        "first_ts": first_ts,
        "last_ts": last_ts,
        "user_msg_count": user_msg_count,
        "mtime": st.st_mtime,
        "size": st.st_size,
    }


# ---------- formatting ----------

def short_title(info: dict) -> str:
    if info.get("custom_title"):
        return info["custom_title"]
    if info.get("ai_title"):
        return info["ai_title"]
    text = info.get("first_user_text") or info.get("last_user_text") or ""
    text = text.strip().replace("\n", " ")
    if len(text) > 50:
        text = text[:47] + "..."
    if text:
        return text
    short = info["session_id"].split("-")[0][:8]
    return f"untitled-{short}"


def short_excerpt(text: Optional[str], maxlen: int = 80) -> str:
    if not text:
        return ""
    s = re.sub(r"\s+", " ", text).strip()
    if len(s) > maxlen:
        s = s[: maxlen - 3] + "..."
    return s


def status_badge(info: dict, now: float) -> str:
    age = now - info["mtime"]
    if age < RUNNING_THRESHOLD_S:
        return "RUNNING"
    if age < RECENT_IDLE_THRESHOLD_S:
        return "IDLE"
    return "RECENT"


def relative_time(epoch: float, now: float) -> str:
    delta = now - epoch
    if delta < 0:
        delta = 0
    if delta < 60:
        return f"{int(delta)}s ago"
    if delta < 3600:
        return f"{int(delta // 60)}m ago"
    if delta < 86400:
        return f"{int(delta // 3600)}h ago"
    days = int(delta // 86400)
    if days == 1:
        return "yesterday"
    return f"{days}d ago"


def shorten_cwd(cwd: str) -> str:
    home_str = str(HOME)
    if cwd.startswith(home_str):
        cwd = "~" + cwd[len(home_str):]
    # Collapse worktree shrapnel.
    cwd = re.sub(r"/\.claude-worktrees/[^/]+", "/<worktree>", cwd)
    if len(cwd) > 40:
        # Keep the tail (most informative).
        cwd = "..." + cwd[-37:]
    return cwd


# ---------- collection ----------

def collect_sessions(hours: float, only_slug: Optional[str],
                     exclude_session_id: Optional[str]) -> list[dict]:
    now = time.time()
    cutoff = now - hours * 3600.0
    results: list[dict] = []

    if not PROJECTS_DIR.is_dir():
        return results

    if only_slug:
        slugs = [only_slug] if (PROJECTS_DIR / only_slug).is_dir() else []
    else:
        slugs = [d.name for d in PROJECTS_DIR.iterdir() if d.is_dir()]

    for slug in slugs:
        d = PROJECTS_DIR / slug
        for p in d.glob("*.jsonl"):
            try:
                st = p.stat()
            except OSError:
                continue
            if st.st_mtime < cutoff:
                continue
            info = parse_jsonl(p)
            if info is None:
                continue
            info["is_current"] = (exclude_session_id is not None
                                  and info["session_id"] == exclude_session_id)
            results.append(info)

    results.sort(key=lambda r: r["mtime"], reverse=True)
    return results


# ---------- output: markdown table ----------

def render_markdown(sessions: list[dict], hours: float, *,
                    current_session_id: Optional[str] = None,
                    title: str = "Recent Claude Code sessions") -> str:
    now = time.time()
    if not sessions:
        return f"_No Claude Code sessions active in the last {hours:g}h._\n"

    lines: list[str] = []
    lines.append(f"## {title} (last {hours:g}h)\n")
    lines.append("| Status | Title | Project | Last user prompt | Last action | When |")
    lines.append("|---|---|---|---|---|---|")

    displayed = sessions[:MAX_ROWS]
    for s in displayed:
        title_text = short_title(s)
        if s.get("is_current"):
            title_text = f"_{title_text}_ (this session)"
        last_user = short_excerpt(s.get("last_user_text"), 60)
        if s.get("last_tool_use"):
            tname, tinp = s["last_tool_use"]
            last_action = summarize_tool_use(tname, tinp)
        elif s.get("last_assistant_text"):
            last_action = "(text response)"
        else:
            last_action = "—"
        # Escape pipes for markdown.
        title_text = title_text.replace("|", "\\|")
        last_user = last_user.replace("|", "\\|")
        last_action = last_action.replace("|", "\\|")
        cwd_short = shorten_cwd(s.get("cwd") or "?")
        lines.append(
            f"| {status_badge(s, now)} "
            f"| {title_text} "
            f"| `{cwd_short}` "
            f"| {last_user or '—'} "
            f"| {last_action} "
            f"| {relative_time(s['mtime'], now)} |"
        )

    if len(sessions) > MAX_ROWS:
        lines.append(f"\n_(+{len(sessions) - MAX_ROWS} more sessions in window, not shown)_")

    return "\n".join(lines) + "\n"


# ---------- hook mode ----------

def read_stdin_payload_if_present(timeout_s: float = 0.05) -> Optional[dict]:
    """Try to read a JSON payload from stdin. Returns:
      - dict (possibly empty {}) if stdin had a parseable JSON object -> HOOK
      - None if stdin had no data or non-JSON content                 -> MANUAL

    The distinction matters: when this script is invoked by `bash -c ...` from
    the Claude Code Bash tool, stdin is non-TTY but empty (EOF immediately).
    Only the actual harness hook passes a JSON payload."""
    if sys.stdin.isatty():
        return None
    try:
        import select
        r, _, _ = select.select([sys.stdin], [], [], timeout_s)
        if not r:
            return None
    except Exception:
        return None
    try:
        raw = sys.stdin.read()
    except Exception:
        return None
    if not raw.strip():
        return None
    try:
        obj = json.loads(raw)
    except json.JSONDecodeError:
        return None
    if not isinstance(obj, dict):
        return None
    # Only treat as a hook payload if it has at least one expected hook field.
    expected_fields = {"session_id", "transcript_path", "cwd", "hook_event_name",
                       "source", "prompt"}
    if not (expected_fields & set(obj.keys())):
        return None
    return obj


def recap_marker_path(slug: str, session_id: str) -> Path:
    return PROJECTS_DIR / slug / f"{session_id}.recap-injected"


def run_hook(payload: dict) -> int:
    session_id = payload.get("session_id") or ""
    cwd = payload.get("cwd") or os.getcwd()
    slug = project_slug_for(cwd)

    # Idempotence: at most one injection per session lifetime.
    if session_id:
        marker = recap_marker_path(slug, session_id)
        try:
            if marker.exists():
                return 0
        except OSError:
            pass

    sessions = collect_sessions(
        hours=DEFAULT_HOURS,
        only_slug=None,
        exclude_session_id=session_id or None,
    )
    # Drop the current session from the recap entirely (it's brand new and
    # adds no context).
    sessions = [s for s in sessions if not s.get("is_current")]

    if not sessions:
        # Still touch the marker so we don't re-check every prompt-fallback.
        _touch_marker(slug, session_id)
        return 0

    body = render_markdown(
        sessions,
        hours=DEFAULT_HOURS,
        current_session_id=session_id,
        title="Other recent Claude Code sessions on this Mac",
    )

    # Plain stdout from a SessionStart hook is injected as context. Wrap in a
    # system-reminder-ish block so it reads as ambient context, not as a user
    # turn.
    print("<session-recap auto-injected by hook>")
    print(body)
    print("</session-recap>")

    _touch_marker(slug, session_id)
    return 0


def _touch_marker(slug: str, session_id: str) -> None:
    if not session_id:
        return
    p = recap_marker_path(slug, session_id)
    try:
        p.parent.mkdir(parents=True, exist_ok=True)
        p.touch()
    except OSError:
        pass


# ---------- manual mode ----------

def print_help() -> None:
    print(
        "session-recap — summarize recent Claude Code sessions on this Mac.\n"
        "\n"
        "Usage:\n"
        "  session-recap                # last 24h, all projects\n"
        "  session-recap 6              # last 6h, all projects\n"
        "  session-recap --this-project # restrict to current project slug\n"
        "  session-recap 12 --this-project\n"
        "  session-recap help           # this help\n"
    )


def run_manual(argv: list[str]) -> int:
    args = [a for a in argv if a]
    if any(a.lower() in {"help", "--help", "-h", "?"} for a in args):
        print_help()
        return 0

    hours = DEFAULT_HOURS
    only_this_project = False
    for a in args:
        if a in {"--this-project", "this-project"}:
            only_this_project = True
        elif a in {"--all-projects", "all-projects"}:
            only_this_project = False
        else:
            # Try as a number.
            try:
                h = float(a)
                if h > 0:
                    hours = h
            except ValueError:
                pass  # ignore unknown args

    cwd = os.environ.get("CLAUDE_PROJECT_DIR", "") or os.getcwd()
    only_slug = project_slug_for(cwd) if only_this_project else None
    current_session_id = os.environ.get("CLAUDE_SESSION_ID", "") or None

    sessions = collect_sessions(
        hours=hours,
        only_slug=only_slug,
        exclude_session_id=current_session_id,
    )

    title = "Recent Claude Code sessions"
    if only_this_project:
        title += f" (project: `{slug_to_path_hint(only_slug or '')}`)"
    out = render_markdown(
        sessions,
        hours=hours,
        current_session_id=current_session_id,
        title=title,
    )
    sys.stdout.write(out)
    return 0


def main(argv: list[str]) -> int:
    payload = read_stdin_payload_if_present()
    is_hook = payload is not None
    try:
        if is_hook:
            return run_hook(payload)
        return run_manual(argv[1:])
    except Exception as e:
        # Hook mode must never break the session.
        if is_hook:
            print(f"<!-- session-recap hook error: {e} -->", file=sys.stderr)
            return 0
        print(f"session-recap: error: {e}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
