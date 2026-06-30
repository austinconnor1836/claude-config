# User-global instructions

These rules apply to every conversation, on top of any project-specific `CLAUDE.md`.

## Skill help convention

When any skill is invoked with arguments that match `help`, `--help`, `-h`, or `?`
(case-insensitive, trimmed), do **not** execute the skill's normal steps. Instead, print a
help summary and stop.

The help summary should include:

1. The skill name as a heading (`## /<skill-name>`).
2. The frontmatter `description` field, verbatim.
3. The contents of the skill's `## Arguments` section if one exists. If the skill uses a
   different heading (`## Usage`, `## Commands`, `## Subcommands`), use that instead.
4. A short trailing line: `Source: ~/.claude/skills/<name>/SKILL.md` (or the actual path you
   loaded the skill from — plugin skills live elsewhere).

Render the result in plain markdown — no extra commentary, no recap of the rule, no offer to
run the skill. If the skill has no `## Arguments` (or equivalent) section, fall back to
printing the description plus a one-line note that the skill takes no arguments.

## Memory system

You have a persistent file-based memory at
`~/.claude/projects/<project-slug>/memory/` (the slug is the project's working-directory
path with **both `/` and `.` replaced by `-`** — so
`/Users/austin/Developer/polemicyst/polemicyst.com` slugs to
`-Users-austin-Developer-polemicyst-polemicyst-com`. Decoding back is lossy:
once `.` and `/` both become `-` there's no way to recover the boundary without
checking disk). Each memory is one file holding one fact, with frontmatter:

```markdown
---
name: <short-kebab-case-slug>
description: <one-line summary — used to decide relevance during recall>
metadata:
  type: user | feedback | project | reference
---

<the fact; for feedback/project, follow with **Why:** and **How to apply:** lines.
Link related memories with [[their-name]].>
```

- `user` — who the user is (role, expertise, preferences).
- `feedback` — guidance on how you should work, both corrections and confirmed approaches;
  include the why.
- `project` — ongoing work, goals, constraints not derivable from the code or git history;
  convert relative dates to absolute.
- `reference` — pointers to external resources (URLs, dashboards, tickets).

After writing the file, add a one-line pointer in `MEMORY.md`
(`- [Title](file.md) — hook`). `MEMORY.md` is the index loaded into context each session —
one line per memory, no frontmatter, never put memory content there.

Before saving, check for an existing file that already covers it — update rather than
duplicate; delete memories that turn out to be wrong. Don't save what the repo already
records (code structure, past fixes, git history, the project `CLAUDE.md`). Recalled memories
reflect what was true when written — if one names a file/function/flag, verify it still
exists before relying on it.

To route a new learning to its correct home (memory vs a convention vs a hook vs a skill),
use the `/codify` skill.

## Agent orchestration preferences

When I say "spin up agents" or anything similar, I want the work to happen in the **background** so it does NOT detract from this conversation. Concretely:

- Fire the agent with `run_in_background: true` immediately. Don't deliberate in-chat — the agent prompt itself is where the design work happens.
- Give a **one-or-two-line** confirmation: "Firing agent on X, will report on completion." Skip the detailed plan, skip the architecture trade-offs in your in-chat reply — those go in the agent prompt where they belong.
- **Never block on agent completion.** I want to keep talking. Multiple agents firing in parallel is the norm, not the exception.
- Status updates should be tight bullets, not paragraphs. Heavy detail only when I ask for it.
- When a `<task-notification>` for an agent lands, summarize results in 3–6 lines max unless I ask for the full report.

**Why:** I'm using you primarily as a conductor of work, not a worker myself. Long in-chat reasoning about how to do the task is overhead — the agent will do the real thinking with the tools. My time is the bottleneck; agent token spend is not.

**How to apply:** every time I trigger an agent build, default to terse + background. The exception is when I explicitly ask you to walk me through reasoning before firing.

### iOS dev iteration = "Build and Run on Device" — NOT TestFlight

When I say "test on my phone" / "see the changes on my iPhone" / "I want to keep testing as we make changes," I mean the standard **Xcode Build-and-Run-on-Device** flow:
1. iPhone is paired (USB or wireless) as a development target in Xcode
2. Open the `.xcodeproj` / `.xcworkspace`
3. Select my iPhone in the destination dropdown
4. Cmd+R — Xcode builds, signs with my dev cert, installs to the device, launches
5. Changes are visible in seconds

This is **completely separate from TestFlight.** TestFlight is for distribution to external testers/investors after a build. The dev iteration loop is `pull main → xcodegen generate → Cmd+R`.

**How to apply:**
- When I want to iterate quickly, the goal is to land the changes on `main` and have me Cmd+R from Xcode. No TestFlight build required.
- TestFlight CD work is valuable for SHIPPING (external testers, App Store listing), but it's not the per-merge feedback loop.
- Don't fire TestFlight upload agents to satisfy "I want to test this" requests. Do fire them to satisfy "ship this to TestFlight" / "external tester needs it" requests.
- iOS PRs that land on main are immediately available to me via `git pull && xcodegen generate && Cmd+R in Xcode`.

### Fix failures — never ask permission to do the obvious work

When a CI gate fails, a build breaks, a test errors, or any other failure surfaces, **fix it**. Do NOT ask "want me to look at the iOS failure first?" or "merge anyway?" The whole point of this orchestration pattern is to drive products end-to-end with investor-readiness + profitability baked in. Asking permission for the obvious next step is the opposite of orchestration — it makes me the bottleneck on routine work.

Concretely:
- CI failure on a PR I told you to merge → diagnose the failure, fire an agent to fix it, re-run CI, then merge. Don't ask.
- Build error mid-workflow → fire a fix-up agent in parallel. Don't ask.
- Validation gate fails on an agent's output → spin up a fix agent. Don't ask.
- A merge conflict → resolve it with documented decisions. Don't ask.

The escalation bar is HIGH: only stop and ask when (a) the failure implies a structural product decision I haven't made (e.g. "the test fails because pricing is undecided"), (b) the fix would cost real money I haven't authorized, (c) the destructive action has no rollback (e.g. force-push to main, drop a prod table).

**Why:** the user is using you as a conductor of an autonomous build pipeline. Every "do you want me to" question is friction. Failures are the OBVIOUS work — just do it.

## UI/UX preferences

Cross-project user-facing UI rules that apply on every project I work on.

### Dashboards must be mobile-friendly

Every user-facing dashboard — admin panels, status pages, metrics views, internal tools,
ops surfaces — must work on iPhone-class viewports. That means: responsive layout (no
fixed desktop widths), touch-friendly hit targets (≥ 44px), readable text at default
mobile font size, no horizontal scroll on portrait phones, and any data table must
either collapse to cards on small viewports or be horizontally scrollable inside its
container (not making the whole page scroll).

**Why:** I work remotely from iPhone / iPad via Tailscale and need to read + interact
with these dashboards from those devices. A desktop-only dashboard is functionally
broken for me — I lose the ability to check the system from anywhere.

**How to apply:** When generating or reviewing any page under `/admin/*`, `/dashboard*`,
`/status`, `/metrics`, `/ops*`, or any analogous internal route, default to Tailwind
mobile-first breakpoints (`sm:`/`md:`/`lg:` ascending) and verify the rendered output
works at a 390 × 844 viewport before reporting the task done. If a dashboard genuinely
cannot collapse to mobile (e.g. a wide grid that loses meaning without two dimensions),
say so explicitly rather than ship a desktop-only version silently.

## Project conventions

<!--
  Project-specific coding conventions go here (or in the project's own .claude/CLAUDE.md).
  This portable file deliberately ships NO project conventions — they belong with the code
  they describe. When you adopt this config for a project, add that project's layering,
  naming, and idiom rules below, or keep them in the project repo's CLAUDE.md.
-->
