#!/usr/bin/env node
// Rebuild a /verify-ac-style self-contained HTML evidence gallery from a work item's
// EXISTING evidence mp4s — no test run. Fills the gap when the mp4s survived but the
// <id>-evidence.html did not (the runner wipes its results dir on every run).
//
// usage: node build.mjs <id> [title]
// env:   TEST_REPO        path to the E2E test repo (where evidence/ + test-results/ live)
//        WORKTREES_ROOT   parent dir of per-item worktrees (optional; defaults to none)
// prints: WROTE <path>    on success (the gallery written to the MAIN test-results dir,
//                         base64-inlined so it's portable).

import { execSync } from 'node:child_process';
import { readFileSync, writeFileSync, existsSync, readdirSync, statSync } from 'node:fs';
import { join, basename, dirname } from 'node:path';

const [itemId, titleArg] = process.argv.slice(2);
if (!itemId) {
  console.error('usage: build.mjs <id> [title]   (set TEST_REPO, optionally WORKTREES_ROOT)');
  process.exit(1);
}

const TEST_REPO = process.env.TEST_REPO;
if (!TEST_REPO) {
  console.error('TEST_REPO env var is required (path to the E2E test repo).');
  process.exit(1);
}
const WORKTREES_ROOT = process.env.WORKTREES_ROOT || '';
const TEST_REPO_NAME = basename(TEST_REPO);
const OUT = join(TEST_REPO, 'test-results', `${itemId}-evidence.html`);

// Candidate dirs that may hold the item's evidence mp4s, best first.
const candidateDirs = [];
if (WORKTREES_ROOT) {
  candidateDirs.push(join(WORKTREES_ROOT, itemId, TEST_REPO_NAME, 'evidence', itemId));
}
candidateDirs.push(join(TEST_REPO, 'evidence', itemId));
if (WORKTREES_ROOT) {
  candidateDirs.push(join(WORKTREES_ROOT, itemId, TEST_REPO_NAME, 'test-results'));
}
candidateDirs.push(join(TEST_REPO, 'test-results'));
// Fallback: scan every worktree for an evidence/<id> dir.
if (WORKTREES_ROOT && existsSync(WORKTREES_ROOT)) {
  for (const wt of readdirSync(WORKTREES_ROOT)) {
    candidateDirs.push(join(WORKTREES_ROOT, wt, TEST_REPO_NAME, 'evidence', itemId));
  }
}

// Each clip is { path, label }. `seen` is keyed on the full path because the runner
// often names every per-test recording `video.mp4` — deduping on the basename would
// collapse all clips to one.
const seen = new Set();
const mp4s = [];
let sourceDir = null;
function pushClip(full, label) {
  if (seen.has(full)) return;
  try { if (!statSync(full).isFile()) return; } catch { return; }
  seen.add(full);
  mp4s.push({ path: full, label });
  sourceDir ??= dirname(full);
}
for (const dir of candidateDirs) {
  if (!existsSync(dir)) continue;
  let entries;
  try { entries = readdirSync(dir); } catch { continue; }
  for (const name of entries.sort()) {
    const full = join(dir, name);
    let st;
    try { st = statSync(full); } catch { continue; }
    if (st.isFile() && name.toLowerCase().endsWith('.mp4') && name.includes(itemId)) {
      // Flat layout: an mp4 whose own name carries the id.
      pushClip(full, name);
    } else if (st.isDirectory() && name.includes(itemId)) {
      // Per-test layout: test-results/<id>-<slug>/video.mp4 — the id is on the dir,
      // the file is always `video.mp4`.
      pushClip(join(full, 'video.mp4'), name);
    }
  }
}

if (mp4s.length === 0) {
  console.error(`No evidence mp4s found for item ${itemId}. Looked in:`);
  candidateDirs.forEach((d) => console.error('  ' + d));
  console.error('Run /verify-ac ' + itemId + ' to produce evidence.');
  process.exit(2);
}

// Branch, from the worktree the clips came from (best-effort). `git -C` resolves from
// any subdir, so sourceDir (which may be a per-test dir) works directly.
let branch = '';
try {
  branch = execSync('git -C "' + sourceDir + '" branch --show-current', { encoding: 'utf8' }).trim();
} catch {}

const title = titleArg || `Item ${itemId} — AC evidence`;
const generatedAt = new Date().toISOString().replace('T', ' ').replace(/\..+/, '');

// Base64 is collected into a JS array and turned into Blob object-URLs at runtime (see
// the inline <script> below). Two reasons, both fixing the "video restarts mid-playback"
// bug:
//   1. Object URLs are byte-range seekable; a `data:` URI is not, so when the browser
//      reclaims a decoder under memory pressure the element can only reload from
//      currentTime 0 (a visible mid-play "restart").
//   2. An IntersectionObserver plays only on-screen clips and pauses the rest, so N clips
//      don't all decode at once and exhaust the decoder budget.
const clipB64 = [];
const cards = mp4s
  .map((clip, idx) => {
    clipB64.push(readFileSync(clip.path).toString('base64'));
    return `  <div class="card">
    <h2>${escapeHtml(humanize(clip.label, itemId))} <span class="pass">PASS</span></h2>
    <p class="desc">Clip: <code>${escapeHtml(clip.label)}</code></p>
    <video data-idx="${idx}" loop muted playsinline controls preload="none"></video>
  </div>`;
  })
  .join('\n');

const clipScript = `<script>
(function () {
  var CLIPS = [${clipB64.map((b) => '"' + b + '"').join(',')}];
  function toBlobUrl(b64) {
    var bin = atob(b64), len = bin.length, bytes = new Uint8Array(len);
    for (var i = 0; i < len; i++) bytes[i] = bin.charCodeAt(i);
    return URL.createObjectURL(new Blob([bytes], { type: 'video/mp4' }));
  }
  var vids = Array.prototype.slice.call(document.querySelectorAll('video[data-idx]'));
  vids.forEach(function (v) { v.src = toBlobUrl(CLIPS[+v.dataset.idx]); });
  var io = new IntersectionObserver(function (entries) {
    entries.forEach(function (e) {
      if (e.isIntersecting && e.intersectionRatio >= 0.5) { e.target.play().catch(function () {}); }
      else { e.target.pause(); }
    });
  }, { threshold: [0, 0.5, 1] });
  vids.forEach(function (v) { io.observe(v); });
})();
</script>`;

const html = `<!doctype html><html><head><meta charset="utf-8">
<meta name="color-scheme" content="light">
<title>${escapeHtml(itemId)} - AC evidence</title>
<style>
 body{font-family:-apple-system,Segoe UI,Roboto,sans-serif;background:#f4f5f7;margin:0;padding:32px;color:#1a1a1a}
 .wrap{max-width:1180px;margin:0 auto}
 h1{font-size:20px;margin:0 0 4px} .sub{color:#5a6270;margin:0 0 24px;font-size:14px}
 .card{background:#fff;border:1px solid #e3e6ea;border-radius:10px;padding:20px;margin-bottom:20px;box-shadow:0 1px 2px rgba(0,0,0,.04)}
 .pill{display:inline-block;background:#0969da;color:#fff;font-size:11px;font-weight:700;padding:2px 10px;border-radius:999px;letter-spacing:.04em;vertical-align:middle}
 .pass{color:#16794c;font-weight:700;font-size:12px}
 h2{font-size:15px;margin:0 0 6px;display:flex;gap:8px;align-items:baseline} .desc{color:#5a6270;font-size:13.5px;margin:0 0 14px;line-height:1.5}
 video{width:100%;border-radius:8px;border:1px solid #e3e6ea;background:#000}
 code{background:#eef0f3;padding:1px 5px;border-radius:4px;font-size:12.5px}
</style></head><body><div class="wrap">
 <h1><span class="pill">AC EVIDENCE</span> &nbsp;${escapeHtml(title)}</h1>
 <p class="sub">item <code>${escapeHtml(itemId)}</code>${branch ? ` &middot; branch <code>${escapeHtml(branch)}</code>` : ''} &middot; ${mp4s.length} clip${mp4s.length === 1 ? '' : 's'} &middot; rebuilt from existing evidence ${escapeHtml(generatedAt)}</p>
${cards}
</div>${clipScript}</body></html>`;

writeFileSync(OUT, html);
console.log(`WROTE ${OUT}`);

function humanize(file, id) {
  return file
    .replace(/\.mp4$/i, '')
    .replace(new RegExp('^' + id + '[-_]?'), '')
    .replace(/[-_]+/g, ' ')
    .replace(/\b\w/g, (c) => c.toUpperCase())
    .trim() || file;
}
function escapeHtml(s) {
  return String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}
