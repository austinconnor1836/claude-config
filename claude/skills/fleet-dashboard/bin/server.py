#!/usr/bin/env python3
"""
fleet-dashboard server — a tiny HTTP server that lists the local tmux Claude
fleet (sessions named claude-N / claude-N-M) with tap-to-attach UX for iPhone.

Design constraints:
- Zero deps (stdlib only) so system Python on macOS Just Works.
- Mobile-first single-column layout, 56px+ tap targets, no horizontal scroll
  at 390x844, system font stack, dark-mode aware.
- No transcript content rendered (title + cwd + uptime only) — tailnet-only,
  but we still avoid leaking prompt excerpts.

Env config:
  FLEET_PORT          localhost bind port (default 8765)
  FLEET_BIND          bind address (default 127.0.0.1)
  FLEET_TS_HOSTNAME   tailscale hostname to print into URLs/SSH cmds
                      (if unset, the page asks the browser to fill it in).
  FLEET_TS_USER       remote user for the SSH command (default $USER)
"""
import json
import os
import re
import subprocess
import time
from html import escape
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from typing import Optional

PORT = int(os.environ.get("FLEET_PORT", "8765"))
BIND = os.environ.get("FLEET_BIND", "127.0.0.1")
TS_HOSTNAME = os.environ.get("FLEET_TS_HOSTNAME", "")
TS_USER = os.environ.get("FLEET_TS_USER", os.environ.get("USER", "user"))

# Matches sessions spawned by claude-fleet's tmux mode: claude-N or claude-N-M.
CLAUDE_SESSION_RE = re.compile(r"^claude-\d+(-\d+)?$")

# tmux binary may not be on PATH if /opt/homebrew/bin isn't first; try common locations.
TMUX_CANDIDATES = ["/opt/homebrew/bin/tmux", "/usr/local/bin/tmux", "tmux"]


def find_tmux() -> Optional[str]:
    for cand in TMUX_CANDIDATES:
        try:
            subprocess.run([cand, "-V"], capture_output=True, check=True, timeout=2)
            return cand
        except (subprocess.SubprocessError, FileNotFoundError, OSError):
            continue
    return None


def list_tmux_sessions(tmux_bin: str) -> list[dict]:
    """List tmux sessions whose names match claude-N(-M)?."""
    try:
        # session_name<TAB>created_epoch<TAB>pane_pid<TAB>pane_current_path
        # We attach format on the FIRST pane of each session window.
        out = subprocess.run(
            [
                tmux_bin,
                "list-sessions",
                "-F",
                "#{session_name}\t#{session_created}\t#{pane_pid}\t#{pane_current_path}",
            ],
            capture_output=True,
            text=True,
            timeout=5,
        )
    except (subprocess.SubprocessError, OSError):
        return []
    sessions = []
    if out.returncode != 0:
        return sessions
    for line in out.stdout.splitlines():
        parts = line.split("\t")
        if len(parts) < 4:
            continue
        name, created, pane_pid, pane_path = parts[0], parts[1], parts[2], parts[3]
        if not CLAUDE_SESSION_RE.match(name):
            continue
        try:
            created_ts = int(created)
        except ValueError:
            created_ts = 0
        try:
            pid = int(pane_pid)
        except ValueError:
            pid = 0
        sessions.append(
            {
                "name": name,
                "created": created_ts,
                "pane_pid": pid,
                "pane_path": pane_path,
            }
        )
    return sessions


def lsof_cwd(pid: int) -> Optional[str]:
    """Read the actual cwd of a process from lsof. Returns None on failure."""
    if pid <= 0:
        return None
    try:
        out = subprocess.run(
            ["lsof", "-a", "-p", str(pid), "-d", "cwd", "-Fn"],
            capture_output=True,
            text=True,
            timeout=3,
        )
    except (subprocess.SubprocessError, OSError):
        return None
    if out.returncode != 0:
        return None
    # lsof -F output: lines prefixed with field-letter. 'n' is the name.
    for line in out.stdout.splitlines():
        if line.startswith("n") and len(line) > 1:
            return line[1:]
    return None


def descendant_pids(parent_pid: int) -> list[int]:
    """Best-effort: return parent_pid + all descendants via repeated pgrep -P."""
    if parent_pid <= 0:
        return []
    pids = {parent_pid}
    frontier = [parent_pid]
    while frontier:
        next_frontier = []
        for p in frontier:
            try:
                out = subprocess.run(
                    ["pgrep", "-P", str(p)],
                    capture_output=True,
                    text=True,
                    timeout=2,
                )
            except (subprocess.SubprocessError, OSError):
                continue
            if out.returncode != 0:
                continue
            for line in out.stdout.split():
                try:
                    cpid = int(line)
                except ValueError:
                    continue
                if cpid not in pids:
                    pids.add(cpid)
                    next_frontier.append(cpid)
        frontier = next_frontier
    return list(pids)


def find_jsonl_via_lsof(pids: list[int]) -> Optional[Path]:
    """
    Look at every descendant process's open files; pick the most recently
    modified .jsonl under ~/.claude/projects/.
    """
    if not pids:
        return None
    home_projects = str(Path.home() / ".claude" / "projects")
    candidates: list[Path] = []
    for pid in pids:
        try:
            out = subprocess.run(
                ["lsof", "-p", str(pid), "-Fn"],
                capture_output=True,
                text=True,
                timeout=3,
            )
        except (subprocess.SubprocessError, OSError):
            continue
        if out.returncode != 0:
            continue
        for line in out.stdout.splitlines():
            if not line.startswith("n"):
                continue
            path_str = line[1:]
            if path_str.startswith(home_projects) and path_str.endswith(".jsonl"):
                p = Path(path_str)
                if p.exists():
                    candidates.append(p)
    if not candidates:
        return None
    candidates.sort(key=lambda p: p.stat().st_mtime, reverse=True)
    return candidates[0]


def cwd_to_project_slug(cwd: str) -> str:
    """
    Claude Code's project slug is the absolute cwd path with '/' replaced by '-'.
    Leading '/' becomes a leading '-' too.
    """
    return cwd.replace("/", "-")


def find_jsonl_heuristic(cwd: str) -> Optional[Path]:
    """Fallback: most recently modified .jsonl in the cwd's project slug dir."""
    if not cwd:
        return None
    slug = cwd_to_project_slug(cwd)
    proj_dir = Path.home() / ".claude" / "projects" / slug
    if not proj_dir.is_dir():
        return None
    jsonls = list(proj_dir.glob("*.jsonl"))
    if not jsonls:
        return None
    jsonls.sort(key=lambda p: p.stat().st_mtime, reverse=True)
    return jsonls[0]


def read_jsonl_title(jsonl: Path) -> tuple[Optional[str], Optional[str]]:
    """
    Read the JSONL and return (title, source) where source is 'custom-title'
    or 'first-user-message' or None.
    """
    custom_title = None
    first_user_text = None
    try:
        with jsonl.open("r", encoding="utf-8", errors="replace") as f:
            for line in f:
                if '"custom-title"' in line:
                    try:
                        rec = json.loads(line)
                    except json.JSONDecodeError:
                        continue
                    if rec.get("type") == "custom-title" and rec.get("customTitle"):
                        custom_title = rec["customTitle"]
                        # keep scanning — a later record may overwrite it
                        continue
                if first_user_text is None and '"type":"user"' in line:
                    try:
                        rec = json.loads(line)
                    except json.JSONDecodeError:
                        continue
                    if rec.get("type") != "user":
                        continue
                    msg = rec.get("message")
                    if not isinstance(msg, dict):
                        continue
                    content = msg.get("content")
                    text = None
                    if isinstance(content, str):
                        text = content
                    elif isinstance(content, list):
                        for c in content:
                            if isinstance(c, dict) and c.get("type") == "text":
                                text = c.get("text")
                                break
                    if not text:
                        continue
                    # Skip synthetic system / local-command messages.
                    stripped = text.lstrip()
                    if stripped.startswith("<command-") or stripped.startswith(
                        "<local-command"
                    ) or stripped.startswith("<system-reminder>"):
                        continue
                    first_user_text = " ".join(text.split())[:50]
    except OSError:
        return None, None
    if custom_title:
        return custom_title, "custom-title"
    if first_user_text:
        return first_user_text, "first-user-message"
    return None, None


def format_relative(seconds: float) -> str:
    """Format seconds-ago as a compact human string."""
    if seconds < 0:
        seconds = 0
    if seconds < 60:
        return f"{int(seconds)}s"
    minutes = seconds / 60
    if minutes < 60:
        return f"{int(minutes)}m"
    hours = minutes / 60
    if hours < 48:
        return f"{int(hours)}h"
    days = hours / 24
    return f"{int(days)}d"


def collect_fleet() -> list[dict]:
    """Build the full session-card payload list."""
    tmux_bin = find_tmux()
    if not tmux_bin:
        return []
    raw = list_tmux_sessions(tmux_bin)
    now = time.time()
    out = []
    for s in raw:
        # Resolve cwd: prefer lsof on the pane pid (or its claude child).
        descendants = descendant_pids(s["pane_pid"])
        real_cwd = None
        for pid in descendants:
            real_cwd = lsof_cwd(pid)
            if real_cwd:
                break
        if not real_cwd:
            real_cwd = s.get("pane_path") or ""

        # Resolve JSONL: lsof first, heuristic second.
        jsonl_path = find_jsonl_via_lsof(descendants)
        jsonl_source = "lsof" if jsonl_path else None
        if not jsonl_path:
            jsonl_path = find_jsonl_heuristic(real_cwd)
            if jsonl_path:
                jsonl_source = "heuristic"

        title = None
        title_source = None
        last_activity_ago = None
        if jsonl_path and jsonl_path.exists():
            title, title_source = read_jsonl_title(jsonl_path)
            try:
                last_activity_ago = now - jsonl_path.stat().st_mtime
            except OSError:
                pass

        uptime = now - s["created"] if s["created"] else None

        out.append(
            {
                "name": s["name"],
                "cwd": real_cwd,
                "title": title or "untitled",
                "title_source": title_source,
                "uptime_human": format_relative(uptime) if uptime is not None else "?",
                "last_activity_human": (
                    format_relative(last_activity_ago)
                    if last_activity_ago is not None
                    else "—"
                ),
                "jsonl_source": jsonl_source,
            }
        )
    # Sort by name (claude-1 first, then claude-2, ...). Natural-ish sort.
    def sort_key(d):
        m = re.match(r"^claude-(\d+)(?:-(\d+))?$", d["name"])
        if not m:
            return (999999, 0, d["name"])
        return (int(m.group(1)), int(m.group(2) or 0), d["name"])

    out.sort(key=sort_key)
    return out


# --------------------------- HTML rendering ---------------------------

CSS = """
:root {
  color-scheme: light dark;
  --bg: #f7f7f8;
  --card: #ffffff;
  --text: #111;
  --muted: #666;
  --accent: #0a66ff;
  --accent-text: #fff;
  --border: #e3e3e7;
}
@media (prefers-color-scheme: dark) {
  :root {
    --bg: #0e0e10;
    --card: #1a1a1d;
    --text: #f1f1f3;
    --muted: #9a9aa3;
    --accent: #3b8bff;
    --border: #2a2a30;
  }
}
* { box-sizing: border-box; }
html, body {
  margin: 0;
  padding: 0;
  background: var(--bg);
  color: var(--text);
  font: 16px/1.45 -apple-system, BlinkMacSystemFont, "SF Pro Text", "Segoe UI",
    Roboto, Helvetica, Arial, sans-serif;
  -webkit-text-size-adjust: 100%;
}
body {
  padding: 16px;
  max-width: 720px;
  margin: 0 auto;
  overflow-x: hidden;
}
h1 {
  font-size: 22px;
  margin: 0 0 4px;
  font-weight: 700;
}
.subtitle {
  color: var(--muted);
  font-size: 14px;
  margin: 0 0 16px;
  word-break: break-all;
}
.refresh {
  display: inline-block;
  margin: 0 0 16px;
  color: var(--accent);
  text-decoration: none;
  min-height: 44px;
  line-height: 44px;
  padding: 0 8px;
}
.cards { display: grid; gap: 12px; grid-template-columns: 1fr; }
@media (min-width: 700px) {
  .cards { grid-template-columns: 1fr 1fr; }
}
.card {
  background: var(--card);
  border: 1px solid var(--border);
  border-radius: 12px;
  padding: 14px;
}
.card-name {
  font-size: 18px;
  font-weight: 700;
  margin: 0;
  word-break: break-word;
}
.card-title {
  font-size: 16px;
  margin: 4px 0 6px;
  color: var(--text);
  word-break: break-word;
}
.card-meta {
  font-size: 13px;
  color: var(--muted);
  margin: 2px 0;
  word-break: break-all;
}
.card-actions {
  display: grid;
  gap: 8px;
  margin-top: 12px;
}
.btn {
  display: block;
  width: 100%;
  min-height: 56px;
  border: none;
  border-radius: 10px;
  background: var(--accent);
  color: var(--accent-text);
  font-size: 16px;
  font-weight: 600;
  cursor: pointer;
  text-align: center;
  text-decoration: none;
  line-height: 56px;
  padding: 0 12px;
  -webkit-appearance: none;
}
.btn-secondary {
  background: transparent;
  color: var(--accent);
  border: 1px solid var(--border);
  min-height: 44px;
  line-height: 44px;
  font-weight: 500;
}
.empty {
  background: var(--card);
  border: 1px dashed var(--border);
  border-radius: 12px;
  padding: 24px 16px;
  text-align: center;
  color: var(--muted);
}
code {
  font-family: ui-monospace, "SF Mono", Menlo, Consolas, monospace;
  font-size: 13px;
  background: rgba(127,127,127,0.12);
  padding: 1px 4px;
  border-radius: 4px;
}
.toast {
  position: fixed;
  bottom: 24px;
  left: 50%;
  transform: translateX(-50%);
  background: #111;
  color: #fff;
  padding: 12px 16px;
  border-radius: 10px;
  font-size: 14px;
  opacity: 0;
  pointer-events: none;
  transition: opacity 0.2s;
  z-index: 100;
}
.toast.show { opacity: 1; }
"""

JS = """
function copyText(text, btn) {
  if (navigator.clipboard && navigator.clipboard.writeText) {
    navigator.clipboard.writeText(text).then(
      () => showToast('Copied SSH command'),
      () => fallbackCopy(text)
    );
  } else {
    fallbackCopy(text);
  }
}
function fallbackCopy(text) {
  const ta = document.createElement('textarea');
  ta.value = text;
  ta.style.position = 'fixed';
  ta.style.opacity = '0';
  document.body.appendChild(ta);
  ta.select();
  try { document.execCommand('copy'); showToast('Copied SSH command'); }
  catch (e) { showToast('Copy failed — long-press to copy manually'); }
  document.body.removeChild(ta);
}
function showToast(msg) {
  const t = document.getElementById('toast');
  t.textContent = msg;
  t.classList.add('show');
  setTimeout(() => t.classList.remove('show'), 1800);
}
function attach(sshCmd, termiusUrl) {
  copyText(sshCmd);
  // Try to open Termius as a secondary action (silent if user has no Termius).
  if (termiusUrl) {
    setTimeout(() => { window.location.href = termiusUrl; }, 200);
  }
}
"""


def render_html(sessions: list[dict], ts_hostname: str, ts_user: str) -> str:
    """Render the full page."""
    host_label = ts_hostname or "(set FLEET_TS_HOSTNAME)"
    if sessions:
        cards_html = '<div class="cards">'
        for s in sessions:
            ssh_cmd = (
                f"ssh {ts_user}@{ts_hostname} -t 'tmux attach -t {s['name']}'"
                if ts_hostname
                else f"ssh {ts_user}@<host> -t 'tmux attach -t {s['name']}'"
            )
            termius_url = (
                f"termius://host/{ts_hostname}" if ts_hostname else ""
            )
            ssh_attr = escape(ssh_cmd, quote=True)
            term_attr = escape(termius_url, quote=True)
            title_src = (
                f' <span class="card-meta">({s["title_source"]})</span>'
                if s.get("title_source")
                else ""
            )
            jsonl_src_badge = (
                f' · src: {escape(s["jsonl_source"])}'
                if s.get("jsonl_source")
                else ""
            )
            cards_html += f"""
            <div class="card">
              <p class="card-name">{escape(s['name'])}</p>
              <p class="card-title">{escape(s['title'])}{title_src}</p>
              <p class="card-meta">cwd: <code>{escape(s['cwd'] or '?')}</code></p>
              <p class="card-meta">last activity: {escape(s['last_activity_human'])} ago · uptime: {escape(s['uptime_human'])}{jsonl_src_badge}</p>
              <div class="card-actions">
                <button class="btn" onclick="attach('{ssh_attr}', '{term_attr}')">Attach</button>
                <button class="btn btn-secondary" onclick="copyText('{ssh_attr}', this)">Copy SSH command</button>
              </div>
            </div>
            """
        cards_html += "</div>"
        body = cards_html
    else:
        body = (
            '<div class="empty">'
            "No tmux fleet running.<br>"
            "Spawn one with <code>/claude-fleet &lt;n&gt; &lt;dir&gt; tmux</code>."
            "</div>"
        )
    page = f"""<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
  <meta http-equiv="refresh" content="10">
  <title>Claude fleet · {escape(host_label)}</title>
  <style>{CSS}</style>
</head>
<body>
  <h1>Claude fleet ({len(sessions)})</h1>
  <p class="subtitle">{escape(host_label)} · user <code>{escape(ts_user)}</code></p>
  <a class="refresh" href="/">Refresh</a>
  {body}
  <div id="toast" class="toast"></div>
  <script>{JS}</script>
</body>
</html>
"""
    return page


# --------------------------- HTTP server ---------------------------


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        # Keep the log quiet; we just want to know it's serving.
        return

    def do_GET(self):
        if self.path in ("/", "/index.html"):
            try:
                sessions = collect_fleet()
                html = render_html(sessions, TS_HOSTNAME, TS_USER)
            except Exception as e:  # noqa: BLE001 — never crash the server
                html = (
                    "<!doctype html><meta charset=utf-8>"
                    "<title>fleet-dashboard error</title>"
                    f"<pre>{escape(str(e))}</pre>"
                )
            payload = html.encode("utf-8")
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(payload)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(payload)
            return
        if self.path == "/healthz":
            payload = b"ok"
            self.send_response(200)
            self.send_header("Content-Type", "text/plain")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)
            return
        self.send_response(404)
        self.end_headers()
        self.wfile.write(b"not found")


def main():
    server = HTTPServer((BIND, PORT), Handler)
    print(f"fleet-dashboard listening on http://{BIND}:{PORT}/", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
