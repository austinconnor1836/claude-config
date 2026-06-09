---
name: ac-evidence
description: Open an existing AC video-evidence HTML gallery (the single-page gallery produced by /verify-ac or /verify-spec) in a browser. Accepts ONE OR MORE ids — `/ac-evidence 429 618` opens both. Triggers on `/ac-evidence`, `/ac-evidence <id> [<id> ...]`, "open the evidence page", "show the AC videos", "open the verify-ac evidence". Useful between verify-ac iterations to re-watch the videos without re-running the test.
allowed-tools: Bash
---

# /ac-evidence — re-open an existing evidence gallery, build nothing

Open the AC video-evidence HTML for one or more work items in a browser. The gallery is
produced by `/verify-ac` / `/verify-spec` (or rebuilt by `/build-ac-evidence`). This skill is
the pure opener — it resolves the gallery path and opens it; it never runs a test, ffmpeg, or
regenerates anything (see `methodology/evidence-backed-verification.md` §8/§11 for the gallery
itself).

A gallery can live in either of two places depending on whether the item ran from the main
checkout or a per-item worktree:

- `<TEST_REPO>/test-results/<id>-evidence.html` (main checkout, flat layout)
- `<WORKTREES_ROOT>/<id>/<test-repo-name>/evidence/<id>/index.html` (worktree, per-item)
- `<WORKTREES_ROOT>/<id>/<test-repo-name>/test-results/<id>-evidence.html` (worktree, flat)

This skill resolves whichever exists (newest wins) for each id.

## Configure for your project (placeholders used below)

| Placeholder | Meaning |
|---|---|
| `<REPO>` | parent dir containing the test repo (and worktrees, if any) |
| `<BROWSER>` | the browser the galleries are tuned for (autoplay/loop/muted + light scheme) |

## Arguments

- **No argument**: open the single most-recently-modified gallery found anywhere under the repo
  (main checkout + all worktrees).
- **One or more `<id>`** (e.g. `429`, `429 618 630`): resolve and open EACH item's gallery.
  Report per-id: opened (with path) or not-found (with the evidence files that DO exist). A
  missing id does not abort the others.
- **`help` / `--help` / `-h` / `?`**: print this skill's description + Arguments and stop.

## Steps

1. Resolve + open each requested item's gallery, searching the main checkout and worktrees:
   ```bash
   REPO=<REPO>
   IDS="${ARGUMENTS:-}"

   resolve_one() {  # echo newest gallery html for id $1, or nothing
     find "$REPO" \( -path "*evidence/$1/index.html" -o -name "$1-evidence.html" \) \
       -type f 2>/dev/null | xargs -r ls -t 2>/dev/null | head -1
   }

   if [ -z "$IDS" ]; then
     EV=$(find "$REPO" \( -path "*evidence/*/index.html" -o -name "*-evidence.html" \) \
            -type f 2>/dev/null | xargs -r ls -t 2>/dev/null | head -1)
     [ -z "$EV" ] && { echo "No evidence files found. Run /verify-ac <id> first."; exit 1; }
     open -a "<BROWSER>" "$EV"; echo "Opened: $EV"
   else
     for id in $IDS; do
       EV=$(resolve_one "$id")
       if [ -n "$EV" ]; then open -a "<BROWSER>" "$EV"; echo "Opened $id: $EV";
       else
         echo "No evidence for $id. Existing evidence ids:"
         find "$REPO" \( -path "*evidence/*/index.html" -o -name "*-evidence.html" \) \
           -type f 2>/dev/null \
           | sed 's|.*/\([0-9]\{2,\}\)[-/].*|  \1|; s|.*/evidence/\([0-9]\{2,\}\)/index.html|  \1|' \
           | sort -u
       fi
     done
   fi
   ```

2. Print the per-id confirmations so the user can copy any path.

## Guardrails

- **Tune for the gallery's target `<BROWSER>`** — the galleries assume that browser's video
  behavior (autoplay + loop + muted + playsinline) and a light color scheme. If the user
  explicitly asks for the default browser, fall back to plain `open "$EV"`.
- **Don't regenerate anything.** This skill only opens existing HTML. Stale/missing videos →
  point at `/verify-ac` (iteration loop + regeneration) or `/build-ac-evidence` (rebuild the
  gallery from existing mp4s).
- **Don't shell out beyond `find`/`ls`/`open`** — no curl, no test runner, no ffmpeg.
- **Multiple ids are intentional** — open one browser tab per requested id. Only the **no-arg**
  case collapses to the single newest page (don't fan out when the user gave no id).

## Provenance

Codified after a verify-ac session where re-opening the same gallery between iterations was
frequent. Extended to accept **multiple ids** in one invocation and to resolve galleries in
**worktree** layouts (`<WORKTREES_ROOT>/<id>/.../evidence/<id>/index.html`), since per-item
worktree runs don't always land in the main checkout.
