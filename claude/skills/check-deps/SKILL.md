---
name: check-deps
description: Check whether the teammate-owned dependency stories that your build-ahead / stacked stories sit on are ready to ingest, and auto-rebase the clean ones. For every story marked dependency-blocked (or carrying a `dependsOn` block) in the workflow backbone, it queries the dependency's tracker PR state + git remote, computes a per-story ingest verdict (merged→rebase-onto-main, branch-moved→rebase-onto-branch, no-change, still-blocked, cannot-separate), automatically rebases the worktrees that replant cleanly behind a backup tag, and surfaces conflicts / ambiguous splits for a human. Triggers on `/check-deps`, `/check-deps <story-id...>`, "are our dependencies ready", "did the teammate push their code yet", "can we ingest the dep work", "is story X unblocked", "check the stacked stories". Runs automatically as a batch-workflow pre-phase. NOT acceptance-criteria verification and NOT a PR-merge check.
allowed-tools: Bash, Read, Edit, Write, ToolSearch
---

# /check-deps — dependency-ingest detector for build-ahead / stacked stories

When you build a story ahead of a teammate-owned dependency (see
`methodology/stacked-worktree-dependencies.md`), your branch sits on top of either the
dependency's real branch or a **speculative predecessor you authored** — throwaway commits
standing in for the teammate's not-yet-merged work. The standing obligation is to *actively
track* that dependency and ingest the real thing the moment it lands. This skill makes that
tracking deterministic instead of eyeballed.

It answers: **"Has the teammate pushed code we can now pull into our worktree — and if so,
rebase us onto it."**

## Configure for your project (placeholders used below)

| Placeholder | Meaning |
|---|---|
| `<TRACKER>` | the work-item source (issue tracker / project board) + how to fetch an item's linked PRs/commits |
| `<MAIN_BRANCH>` | the integration branch dependencies merge into (e.g. `develop` / `main`) |
| `<REPO_ROOT>` | the root under which per-story worktrees live |
| `<WORKTREE>` | a worktree path, e.g. `<REPO_ROOT>/worktrees/<story-id>/<repo>` |
| `<BACKBONE>` | the workflow backbone JSON (per-story phases/branches/PRs/blockers) |
| `<STORY_COMMIT_PREFIX>` | the convention that labels your own commits (e.g. `feat(<story-id>)`) so they're distinguishable from scaffold commits |

## Arguments

- `/check-deps` — check **every** story in the backbone whose status is dependency-blocked
  or that carries a `dependsOn` block.
- `/check-deps <story-id> [<story-id> ...]` — check only the named stories.
- `help` / `--help` / `-h` / `?` — print this skill's description + Arguments and stop.

No flag toggles auto-rebase: clean replants are applied automatically (behind a backup tag);
conflicts and ambiguous splits are always surfaced, never forced.

## Inputs (the dependency map)

Single source of truth = the workflow backbone JSON `<BACKBONE>`. Each dependent story carries:

```json
"dependsOn": {
  "id": "<dep-story-id>",
  "owner": "<teammate>",
  "repos": ["<repo-a>", "<repo-b>"],
  "depBranch": "<dep-branch-name>",   // remote branch name once published; null if unknown
  "state": "<last-observed tracker state>",
  "merged": false,
  "remoteBranch": null,                // resolved origin/<branch> if it exists
  "openPR": null,                      // dep PR id once opened
  "lastChecked": null
}
```

If a dep-blocked story has no `dependsOn` block yet, **normalize it first**: read its
`blocker`/`notes` prose, extract the dep id + owner + repos, and write the block. (A dependency
that lives only in prose can't be tracked deterministically — encode it.)

## Procedure

For the selected stories, run these steps. Parallelize the read-only probes across
stories/repos; serialize only the rebases.

### 1. Resolve each dependency's real-world state (tracker + git remote)

Per dependency, in **every repo it spans**:

1. **Fetch.** `git -C <WORKTREE> fetch origin --prune`. Always fetch before judging.
2. **Resolve by STORY ID, never by author/assignee** (NON-NEGOTIABLE). The most reliable
   source is the dependency **work item's own artifact links**: fetch the work item with its
   relations expanded, read the `PullRequestId` links (the dep's PRs) and the "fixed in commit"
   links (pushed commits). Then fetch each PR for `status` (Active / Abandoned / Completed),
   `mergeStatus`, source/target branch. A **Completed** PR into `<MAIN_BRANCH>` ⇒ the dep is
   **merged**. Do NOT filter PR lists by author — ownership changes hands, and an author filter
   silently misses reassigned work.
3. **`git ls-remote` finding NOTHING ≠ "no work."** A merged PR sets `deleteSourceBranch`, so
   the branch is gone but the code is on `<MAIN_BRANCH>`.
   `git ls-remote --heads origin '*<dep-id>*'` only catches *unmerged* / pre-PR branches;
   always corroborate with the work-item PR links (step 2) before concluding a dependency is
   unstarted. Record the exact branch name if one exists.
4. Update the story's `dependsOn` with what you observed: `state`, `merged`, `remoteBranch`,
   `openPR`, `depBranch`, and `lastChecked` (pass the current date in — scripts can't read the
   clock; use the session date).

### 2. Compute the git-side verdict (per repo)

For each repo the story spans, run the helper (it mutates nothing):

```bash
python3 ~/.claude/skills/check-deps/bin/dep-gitcheck.py \
  --worktree <WORKTREE> \
  --our-branch <our-story-branch> \
  --story-id <our-story-id> \
  --dep-id <dep-id> \
  --dep-branch <remote-branch-name-or-empty> \
  --main <MAIN_BRANCH-ref, e.g. origin/develop> \
  --merged <true|false>
```

It classifies our branch's commits into the *speculative dep* block (the base to drop) and our
*story* block, and emits one of:

| Verdict | Meaning | Action |
|---|---|---|
| `MERGED_REBASE_MAIN` | dep PR Completed | auto-rebase: replant story commits onto `<MAIN_BRANCH>`, dropping speculative |
| `BRANCH_MOVED_REBASE_DEP` | dep has a real remote branch with new commits | auto-rebase onto `origin/<depBranch>` |
| `NO_SPECULATIVE` | branch already clean, just behind newbase | plain forward rebase |
| `NO_CHANGE` | already current on the right base | nothing to do |
| `NO_REMOTE_DEP` | not merged + no remote branch | **still blocked** — report, don't act |
| `CANNOT_SEPARATE` | speculative/story commits interleaved | **surface** — replant by hand |

The helper also returns the exact `rebaseCmd` (`git rebase --onto <newbase> <boundary>
<ourBranch>`).

### 3. Act on the verdict

- **Auto-rebase the clean ones** (`MERGED_*`, `BRANCH_MOVED_*`, `NO_SPECULATIVE`):
  1. Tag a backup first: `git -C <WORKTREE> tag <story>-<repo>-prerebase-backup-<date> <ourBranch>`.
  2. Run the helper's `rebaseCmd`.
  3. **If it stops with conflicts** → `git -C <WORKTREE> rebase --abort`, restore is automatic,
     and **surface** that story/repo as conflict-needs-human. Do NOT try to resolve conflicts
     unattended under the pre-phase.
  3b. **Empty-commit / dropped-story guard (MANDATORY).** A rebase can "succeed" while silently
     dropping our story commit as *empty* — when the story commit was built entirely on the
     speculative base files that the real dep replaced, git emits nothing and HEAD lands exactly
     on the new base. **Zero story commits beyond the new base is a SILENT LOSS, not a clean
     pass.** After every successful rebase assert:
     `git -C <WORKTREE> rev-list --count <newbase>..<ourBranch>` ≥ the helper's expected
     `storyCommits` count (and `git rev-parse HEAD != git rev-parse <newbase>`). If it dropped
     below expectation → `git reset --hard <backup-tag>` and **surface** as `DROPPED_STORY` (the
     story must be re-applied manually onto the merged structure — hand off to `/port-dep`).
     Never report a rebase that emptied our work as done.
  4. On success, **build + unit-test** the rebased worktree (the dep's real shape may differ
     from our speculative one) per the pre-push gate. Green ⇒ ready; red ⇒ surface with the
     error (the real dependency's contract diverged from our stand-in).
- **`NO_REMOTE_DEP`** → still blocked on the teammate; report "no remote branch / PR yet" and
  leave the worktree untouched.
- **`CANNOT_SEPARATE`** → surface; the speculative and story commits need a manual interactive
  rebase / cherry-pick.

### 4. Persist + report

- Write the refreshed `dependsOn` blocks (+ `lastChecked`) back to the backbone JSON
  (read-modify-write — never drop an already-completed phase).
- If a story is now fully ingested, green, and on a real base (merged→`<MAIN_BRANCH>`), flip its
  status from dependency-blocked to ready-for-PR (but **do not open the PR** — the
  one-story-at-a-time gate and human publish gate still apply).
- Emit a compact per-story table: dep id/owner → tracker state → git verdict → action taken
  (rebased / blocked / conflict-surfaced) → build result.

## When it runs

- **Standalone**: `/check-deps [<story-id>...]` on demand.
- **Pre-phase**: automatically at the top of the batch workflow (after seed-cleanup, before
  setup), so every resume re-checks the live links and ingests anything that landed since last
  session. Runs silently / no-ops when no story is dep-blocked. This is the mechanical arm of
  the active-tracking obligation.

## Guardrails

- **Never base off / keep our own speculative version once the real one exists** — the whole
  point is to drop the throwaway commits and adopt the teammate's branch.
- **Backup tag before every rebase**; abort-and-surface on conflict.
- **Do not open or publish PRs** from this skill — it only ingests + verifies the base. PR
  publishing stays human-gated.
- **Build + test after every rebase** — a green speculative base does not imply a green real
  base.
- **Build-ahead structure often diverges from the merged reality.** Our speculative scaffold may
  use file paths / module layout the teammate didn't end up shipping (e.g. our `query/pool/` vs
  their merged `query/pools/`; our own grid component vs theirs). When that happens the `--onto`
  rebase **conflicts** or **empties our story commit** — both are `manual-port`, not auto-rebase:
  the story's edits must be **re-applied by hand** onto the real merged structure (hand off to
  `/port-dep`). Surface it with the exact conflicting file list / dropped-commit SHA; do not
  force.
- **Classify our story commits by OUR story id (`<STORY_COMMIT_PREFIX>`), not the dep id.**
  Speculative base commits are ad-hoc and unlabeled (`create thing`, `wire it up`); only our own
  commits carry the story id reliably. Pass `--story-id` to the helper. (Mis-keying on the dep
  id mis-classifies an unlabeled base commit as a story commit and produces a wrong
  `NO_SPECULATIVE` plain-forward rebase that then conflicts.)
- **Help mode.** If the argument is `help`/`--help`/`-h`/`?`, print this skill's description and
  Arguments instead of executing.

See `methodology/stacked-worktree-dependencies.md` for the principle this skill mechanizes.
`/port-dep` is the execute arm for the `manual-port` cases this skill detects but won't perform
unattended.
