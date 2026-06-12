# fleet-dashboard — implementation notes

The user-facing contract lives in `SKILL.md`. This README captures the
investigation that informed the design, the tradeoffs, and the **one-time iOS
setup** the user needs to do once to make the "tap to open Termius" path work.

## How tmux sessions are mapped to Claude session JSONLs

### Primary path: `lsof` on the tmux pane's process tree

The flow:

1. `tmux list-sessions -F '#{session_name}\t#{session_created}\t#{pane_pid}\t#{pane_current_path}'`
   gives us, for the first pane of each session, the foreground process's PID.
2. `pgrep -P <pid>` recursively walks the children to find the `claude` process
   inside the pane (and any sub-tools it spawned).
3. For each PID in that tree, `lsof -p <pid> -Fn` lists every open file. Claude
   writes its session transcript to `~/.claude/projects/<slug>/<uuid>.jsonl`, so
   we filter open-file paths to ones that start with `~/.claude/projects/` and
   end in `.jsonl`, then pick the most recently modified.

This works because the `claude` process keeps the JSONL fd open while the
session is live. The card's `src: lsof` badge in the dashboard reflects this
path was taken.

### Fallback: most-recently-modified JSONL in the cwd's project slug

If `lsof` returns nothing (transient state, the user closed all tools, etc.)
the dashboard falls back to picking the most recently modified `.jsonl` in
`~/.claude/projects/<slug>/` — where `<slug>` is the session's absolute cwd
with `/` replaced by `-` (the same slug rule Claude Code itself uses).

The card shows `src: heuristic` when this path is taken — useful when
debugging "wrong title shown" because it tells you the lsof path failed and
you may have multiple Claude sessions in the same cwd.

### Why not just trust `pane_current_path`?

`pane_current_path` is a tmux-tracked value of the **shell's** cwd, not the
foreground process's. The user can `cd` inside the session and it drifts. Once
we have a real pid we'd rather ask the kernel via `lsof -d cwd` for the
actual `cwd` of the live process. We still fall back to `pane_current_path`
if everything else fails.

## Why the conversation title heuristic uses `custom-title` first

The `/auto-name-conversation` skill (also in `~/.claude/skills/`) appends
records of the form

```json
{"type":"custom-title","customTitle":"…","sessionId":"<uuid>"}
```

to the session JSONL. The dashboard scans every line of the JSONL looking
for the *last* such record (so a renamed conversation wins). If none exists,
it falls back to the first non-synthetic user message text, clipped to ~50
chars. The dashboard explicitly skips messages starting with `<command-`,
`<local-command`, or `<system-reminder>` so synthetic tool / hook messages
don't become titles.

## Termius deep-linking on iOS

Termius supports a custom URL scheme of the form `termius://host/<hostname>`
which launches the app to a saved host. The crucial detail: **the host has
to already exist in Termius**. If it doesn't, the link just opens Termius
to its default screen.

That's why the dashboard does **both** things on the Attach button:

1. **Always copy the literal `ssh <user>@<host> -t 'tmux attach -t <name>'`
   command to the clipboard** via `navigator.clipboard.writeText` (with a
   `document.execCommand('copy')` fallback for older Safari). This works
   even with zero setup — you paste it into any SSH client.
2. **Then try `window.location.href = 'termius://host/<hostname>'`** as a
   secondary navigation. If Termius is installed and the host is saved, you
   land there and just paste; if not, the user-perceived behavior is "page
   reloaded, clipboard has the command" — which is fine.

### One-time iOS setup

For the deep link to land you inside Termius on the right host, on the
iPhone, once:

1. Install Termius from the App Store.
2. In Termius, **Hosts → +** to add a new host:
   - **Alias / hostname**: the Tailscale MagicDNS name shown at the top of
     the dashboard (e.g. `austins-macbook-pro.tailbdd40e.ts.net`).
   - **Username**: `austin` (whatever `whoami` prints on the Mac).
   - **Use Tailscale SSH** — no key needed (Tailscale handles auth).
3. Verify with Termius once: tap the host, you should land in a shell on the Mac.
4. Now `termius://host/<hostname>` from Safari opens Termius to that host.

If you don't want to bother with step 2, the Attach button still works as
"copy the SSH command" — you can paste it into Termius's quick-connect or
any other SSH client.

### Alternative URL schemes considered

- `termius://` (no host) — just opens the app; we use this implicitly when no
  hostname is set (`FLEET_TS_HOSTNAME` unset).
- A custom shortcut via the iOS Shortcuts app — works but requires the user
  to install the shortcut. Clipboard + termius deep-link is the
  lowest-friction path that handles all users.

## One-page layout at 390 × 844 (iPhone portrait)

Above the fold you see:

```
Claude fleet (N)
<hostname>.tailbdd40e.ts.net · user austin
Refresh
[ claude-1 ]
  <title>
  cwd: /Users/austin/Developer/foo
  last activity: 3m ago · uptime: 27m
  [ Attach           ]   ← 56px tall
  [ Copy SSH command ]   ← 44px tall
[ claude-2 ]
  ...
```

- No horizontal scroll: body is `max-width: 720px`, `overflow-x: hidden`,
  body padding 16px, cards are 100%-wide on portrait.
- All buttons ≥ 44 × 44 px (Attach 56 px tall, Copy 44 px).
- Body font 16 px, card title 16 px, meta 13 px (small but readable).
- Cards collapse to two-column at `min-width: 700px` for landscape iPad.
- Dark mode follows `prefers-color-scheme`.

## State files

Under `~/.claude/skills/fleet-dashboard/state/`:

- `server.pid` — pid of the running Python server
- `server.port` — bound port
- `server.log` — server stdout/stderr (debug aid if `start` fails)
- `tailscale-mount-path` — marker that we set up `tailscale serve` so
  `stop` knows to tear it down

Safe to delete the whole directory if anything gets stuck.

## Tradeoffs / gotchas

- **No auth on the dashboard itself** beyond tailnet membership. Tailscale
  serve is private to your tailnet (not funnel), but anyone on it can read
  the page. The page deliberately renders only title + cwd + uptime — no
  transcript content.
- **Refresh is server-side (`<meta refresh content="10">`)**, so attach-
  button-clicks on the page don't navigate away during the refresh. The
  Attach handler uses `setTimeout(..., 200)` before issuing the
  `termius://` navigation to give clipboard.writeText a chance to land
  first.
- **Two Claude sessions in the same cwd will confuse the heuristic
  fallback** — both map to the same project slug and we pick the most
  recently modified JSONL. The lsof path correctly disambiguates them; you
  only see this if lsof failed (look at the `src` badge).
- **`tmux list-sessions` returns the pane-1 pid** — if the user has split
  the window into multiple panes, we only inspect the first one. Since
  `/claude-fleet` creates one-pane sessions, this is correct in practice.
