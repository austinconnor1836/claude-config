---
name: serve-evidence
description: Serve verify-ac / verify-spec HTML evidence galleries over Tailscale so you can watch the AC/bug-fix video evidence from another device (phone, laptop) on your tailnet — instead of only opening them locally in a browser. The galleries are self-contained HTML (videos embedded as base64), so it stages them into a stable dir (the runner's results dir gets wiped on every run), runs a localhost static file server, and exposes that port via `tailscale serve` (tailnet-only HTTPS + MagicDNS, NOT public funnel). Triggers on `/serve-evidence`, `/serve-evidence <id...>`, `/serve-evidence stop|status`, "serve the evidence over tailscale", "view the evidence on my phone". NOT /ac-evidence (opens a gallery locally) and NOT /verify-ac|/verify-spec (which produce the galleries).
---

# /serve-evidence — view evidence galleries on another device via Tailscale

The `/verify-ac` and `/verify-spec` galleries (`test-results/<id>-evidence.html`) are
**self-contained HTML** with the mp4s embedded as base64 (see
`methodology/evidence-backed-verification.md` §8/§11). That makes them trivially serveable: a
static file server + `tailscale serve` exposes them across your tailnet so you can review from a
phone or another laptop — no app stack, no asset resolution.

This complements the "open the gallery" close-out of `/verify-ac` and `/verify-spec`: instead of
(or in addition to) opening a browser on this machine, serve the galleries and open the tailnet
URL on whatever device you're holding.

## Configure for your project (placeholders used below)

| Placeholder | Meaning |
|---|---|
| `<TEST_RESULTS>` | the runner's results dir holding `*-evidence.html` (wiped each run) |
| `<STATE_DIR>` | `~/.local/share/<project>/` — the stable staging dir + pid file live here |
| `<PORT>` | the localhost port the static server binds (default 8899; override via env) |

The mechanism script (`bin/serve-evidence.sh`) reads `<TEST_RESULTS>` and `<STATE_DIR>` from
env (`TA_RESULTS`, `SERVE_DIR`) so nothing is hardcoded.

## Arguments

- `/serve-evidence` — stage **all** current `*-evidence.html` from `<TEST_RESULTS>` and serve
  them; print the tailnet URLs.
- `/serve-evidence <id> [<id> ...]` — stage and serve only the named galleries.
- `/serve-evidence status` — show the static-server + `tailscale serve` state and what's staged.
- `/serve-evidence stop` — stop the static server and clear the `tailscale serve` config.
- `help` / `--help` / `-h` / `?` — print this description + Arguments and stop.

## Mechanism

Runs `bin/serve-evidence.sh {start [<id>...] | stop | status}`:

1. **Stage** — copy the requested (or all) `*-evidence.html` from `<TEST_RESULTS>` into a
   **stable** dir `<STATE_DIR>/evidence-served/` (because the runner **wipes its results dir at
   the start of every run** — serving from there would vanish on the next verify). Also writes
   an `index.html` linking each gallery.
2. **Serve** — `python3 -m http.server <PORT> --bind 127.0.0.1 --directory <served dir>` in the
   background (pid tracked at `<STATE_DIR>/evidence-server.pid`), idempotent.
3. **Expose** — `tailscale serve --bg <PORT>` (tailnet-only HTTPS at the MagicDNS name; falls
   back to the explicit `https:443 / → http://127.0.0.1:<PORT>` mapping on older CLIs).
4. **Print** — the tailnet URLs: `https://<host>.<tailnet>.ts.net/<id>-evidence.html`.

Open those on any device signed into the same tailnet.

## Prerequisites
- Tailscale running on this machine (`tailscale status` → BackendState `Running`).
- HTTPS certs enabled for the tailnet (Tailscale admin → HTTPS) so `*.ts.net` gets a cert.
- The CLI may need `tailscale set --operator=$USER` once so `serve` works without sudo.
- `tailscale serve` is **tailnet-only** (private to your devices) — it is NOT `tailscale funnel`
  (which would publish to the public internet); this skill never uses funnel.

## Guardrails
- Serve over Tailscale only — **never** expose evidence (which can contain real workspace data
  in the recorded UI) to the public internet / funnel.
- Staging copies are throwaway; `stop` leaves them in place (re-`start` restages the latest).
  Delete `<STATE_DIR>/evidence-served/` to purge.

## Provenance
Built to review a batch of bug-fix verify-spec galleries from another device. Sibling of
`/ac-evidence` (local browser open). The key enabler is that the galleries are already
self-contained base64-HTML — no app or asset server needed, just a static file server fronted by
the tailnet.
