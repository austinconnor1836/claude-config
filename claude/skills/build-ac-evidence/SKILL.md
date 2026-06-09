---
name: build-ac-evidence
description: Rebuild a verify-ac-style self-contained HTML evidence gallery for a work item from its EXISTING evidence mp4s — no test re-run. Fills the gap when the per-clip mp4s survived (under a worktree's evidence/<id>/ dir) but the <id>-evidence.html gallery was never written or got cleaned. Triggers on `/build-ac-evidence`, `/build-ac-evidence <id>`, "rebuild the evidence page", "make the evidence html from the videos", "the evidence html is missing but the videos exist". NOT /verify-ac (which re-runs the spec) and NOT /ac-evidence (which only opens an already-existing gallery).
allowed-tools: Bash
---

# /build-ac-evidence — rebuild the gallery from surviving mp4s, no re-run

Rebuild the single-page HTML evidence gallery for a work item from the mp4 clips that already
exist on disk, then open it in a browser. This is the lightweight middle ground between
`/ac-evidence` (opens an existing gallery, builds nothing) and `/verify-ac` (re-runs the test
to regenerate everything). Use it when the clips are present but the `<id>-evidence.html` page
is gone — because the runner **wipes its results dir on every run** (so a gallery left only
there vanishes), or it was never written.

It shares the gallery format and the single-page principle with `/verify-ac` and `/verify-spec`
(see `methodology/evidence-backed-verification.md` §8 and §11). It does NOT re-derive AC prose
— it has no work-item context, so card titles are humanized from the mp4 filenames.

## Configure for your project (placeholders used below)

| Placeholder | Meaning |
|---|---|
| `<TEST_REPO>` | path to the E2E test repo (where evidence/ and test-results/ live) |
| `<WORKTREES_ROOT>` | parent dir of per-item worktrees, if you use them; else just `<TEST_REPO>` |
| `<EVIDENCE_OPENER>` | the command/browser that opens the gallery (`/ac-evidence`, `open -a`) |

The generator `build.mjs` (in this skill's dir) takes the test-repo path and worktrees root via
env vars (`TEST_REPO`, `WORKTREES_ROOT`) so nothing is hardcoded — set them for your layout.

## Arguments

- **`<id>`** (e.g. a work-item / bug id): required. The item whose evidence mp4s to assemble.
- **`[title]`** (optional): a custom gallery heading. Defaults to `Item <id> — AC evidence`.
- **`help` / `--help` / `-h` / `?`**: print this skill's description + Arguments and stop.

## How it works

- Generator: `build.mjs` in this skill's dir (Node, no npm deps).
- Searches, best-first, for the item's `*.mp4` clips:
  1. `<WORKTREES_ROOT>/<id>/<test-repo-name>/evidence/<id>/`
  2. `<TEST_REPO>/evidence/<id>/` (main checkout)
  3. the `test-results/` dirs of both (handles the `…/<id>-<slug>/video.mp4` layout)
  4. fallback: any `<WORKTREES_ROOT>/*/…/evidence/<id>/`
  Only files whose name (or whose parent test-results dir) contains the id are included — one
  card per clip — so unrelated items' videos never leak in.
- **Base64-inlines** each mp4 into a self-contained HTML (portable — no sidecar files), styled
  to match the `/verify-ac` gallery. Videos are wired through Blob object-URLs + an
  IntersectionObserver (plays only on-screen clips) so N embedded clips don't all decode at
  once and "restart mid-playback" under decoder pressure.
- Writes to the **main** checkout's `test-results/<id>-evidence.html` so `/ac-evidence <id>`
  finds it afterward.

## Steps

1. Build the gallery:
   ```bash
   OUT=$(TEST_REPO=<TEST_REPO> WORKTREES_ROOT=<WORKTREES_ROOT> \
     node "$(dirname "$0")/build.mjs" <id> 2>&1)
   echo "$OUT"
   ```
   On success it prints `WROTE <path>`. On failure (no mp4s found) it lists where it looked —
   relay that and point the user at `/verify-ac <id>`.

2. Open it in a browser:
   ```bash
   path=$(printf '%s\n' "$OUT" | sed -n 's/^WROTE //p')
   [ -n "$path" ] && <EVIDENCE_OPENER> "$path"
   ```

3. Report the path + clip count, and note this is a **rebuild from existing mp4s** (no fresh
   test run, so it reflects whenever the clips were recorded — not necessarily current code).

## Guardrails

- **Don't run the test, ffmpeg, or re-record.** This skill only assembles existing mp4s. If
  clips are stale or missing, that's `/verify-ac`'s job.
- **One item at a time.** Only clips whose filename (or test-results dir) contains the id are
  included, so unrelated items' videos never leak into the gallery.
- **No per-AC prose.** Unlike `/verify-ac`, this can't narrate "what each clip proves" (it has
  no AC context) — card titles are humanized from the mp4 filenames. For the rich descriptions,
  that's a full `/verify-ac <id>` run.

## Provenance

Codified after a story where `/ac-evidence` found the clips on disk (under
`evidence/<id>/…`) but no `<id>-evidence.html` — the gallery had never been written to
`test-results/`. Re-running the whole `/verify-ac` spec just to regenerate a viewer was
overkill, so this skill rebuilds the gallery straight from the surviving mp4s.
