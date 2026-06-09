#!/usr/bin/env python3
"""dep-gitcheck.py — git-side dependency-ingest detector for one (worktree, repo).

Given a build-ahead / stacked story worktree whose branch sits on top of a
*speculative* predecessor you authored for a teammate-owned dependency story,
decide whether the teammate's real work is now ready to ingest, and compute the
exact `git rebase --onto` plan to replant ONLY your story commits on the new base
(dropping the throwaway speculative-dependency commits).

It does NOT mutate anything. `git fetch` must already have run. The caller
(SKILL.md procedure) reads the JSON verdict, executes clean rebases behind a
backup tag, and surfaces everything else.

Verdicts (per repo):
  MERGED_REBASE_MAIN       dep PR merged -> rebase your story commits onto the integration branch
  BRANCH_MOVED_REBASE_DEP  dep has a real remote branch with commits you haven't ingested
  NO_CHANGE                already current on the right base; nothing to do
  CANNOT_SEPARATE          speculative vs story commits aren't a clean prefix/suffix split -> human
  NO_REMOTE_DEP            dep not merged AND no remote branch yet -> still blocked-on-teammate
  NO_SPECULATIVE           branch carries no speculative dep commits (already clean) -> just rebase fwd
"""
import argparse, json, re, subprocess, sys


def git(repo, *args):
    return subprocess.run(
        ["git", "-C", repo, *args],
        capture_output=True, text=True
    )


def rev_parse(repo, ref):
    r = git(repo, "rev-parse", "--verify", "--quiet", ref)
    return r.stdout.strip() if r.returncode == 0 else None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--worktree", required=True, help="path to the repo worktree")
    ap.add_argument("--our-branch", required=True, help="your story branch name")
    ap.add_argument("--dep-id", required=True, help="dependency story id")
    ap.add_argument("--story-id", default="", help="YOUR story id — used to classify"
                    " your story commits (subjects matching `(<story-id>)` / the id). Strongly"
                    " preferred: your commits are reliably labeled (e.g. `feat(<story-id>)`),"
                    " whereas speculative scaffold commits are ad-hoc ('create thing', 'wire it"
                    " up') and do NOT contain the dep id. Falls back to dep-id matching if omitted.")
    ap.add_argument("--dep-branch", default="", help="dep remote branch name (no origin/ prefix); '' if none")
    ap.add_argument("--main", default="origin/main", help="integration branch ref (e.g. origin/develop)")
    ap.add_argument("--merged", default="false", help="true if the dep PR is Completed/merged")
    args = ap.parse_args()

    repo = args.worktree
    out = {
        "repo": repo,
        "ourBranch": args.our_branch,
        "depId": args.dep_id,
        "depBranch": args.dep_branch or None,
        "merged": args.merged.lower() == "true",
        "verdict": None,
        "newbase": None,
        "boundarySha": None,
        "storyCommits": [],
        "speculativeCommits": [],
        "rebaseCmd": None,
        "note": None,
    }

    if rev_parse(repo, args.our_branch) is None:
        out["verdict"] = "CANNOT_SEPARATE"
        out["note"] = f"branch {args.our_branch} not found in {repo}"
        print(json.dumps(out, indent=2)); return

    main_ref = args.main
    if rev_parse(repo, main_ref) is None:
        out["verdict"] = "CANNOT_SEPARATE"
        out["note"] = f"{main_ref} not found (did you fetch?)"
        print(json.dumps(out, indent=2)); return

    dep_ref = f"origin/{args.dep_branch}" if args.dep_branch else None
    dep_exists = dep_ref is not None and rev_parse(repo, dep_ref) is not None

    # Resolve the new base we want our story commits to sit on.
    if out["merged"]:
        newbase = main_ref
    elif dep_exists:
        newbase = dep_ref
    else:
        out["verdict"] = "NO_REMOTE_DEP"
        out["note"] = (f"dep {args.dep_id} not merged and no remote branch "
                       f"{dep_ref or '(none supplied)'} -> still blocked on teammate")
        print(json.dumps(out, indent=2)); return
    out["newbase"] = newbase

    # Commits unique to our branch vs the integration branch, oldest-first.
    mb = git(repo, "merge-base", main_ref, args.our_branch).stdout.strip()
    log = git(repo, "log", "--reverse", "--format=%H%x1f%s", f"{mb}..{args.our_branch}")
    commits = []
    for line in log.stdout.splitlines():
        if not line.strip():
            continue
        sha, subj = line.split("\x1f", 1)
        commits.append((sha, subj))

    # Preferred: classify by YOUR story id — your commits are reliably labeled,
    # the speculative base commits are ad-hoc and unlabeled. A commit is a STORY commit
    # iff it matches the story id; everything else (the leading block) is base-to-drop.
    # Fallback (no --story-id): a commit is SPECULATIVE iff it matches the dep id.
    story_mode = bool(args.story_id)
    story_pat = re.compile(rf"(?<!\d){re.escape(args.story_id)}(?!\d)") if story_mode else None
    dep_pat = re.compile(rf"(?<!\d){re.escape(args.dep_id)}(?!\d)")
    spec, story = [], []
    seen_story = False
    interleaved = False
    for sha, subj in commits:
        if story_mode:
            is_story = bool(story_pat.search(subj))
        else:
            is_story = not bool(dep_pat.search(subj))
        if is_story:
            seen_story = True
            story.append({"sha": sha[:12], "subject": subj})
        else:
            if seen_story:
                interleaved = True  # a base commit AFTER story commits -> not a clean prefix
            spec.append({"sha": sha[:12], "subject": subj})

    out["speculativeCommits"] = spec
    out["storyCommits"] = story

    if not spec:
        # No speculative commits to drop — our branch is already clean; a plain
        # forward rebase onto the new base is all that's needed (if behind).
        ahead_behind = git(repo, "rev-list", "--left-right", "--count",
                           f"{newbase}...{args.our_branch}").stdout.split()
        behind = int(ahead_behind[0]) if len(ahead_behind) == 2 else 0
        if behind == 0:
            out["verdict"] = "NO_CHANGE"
            out["note"] = "no speculative commits and already up to date with newbase"
        else:
            out["verdict"] = "NO_SPECULATIVE"
            out["rebaseCmd"] = f"git -C {repo} rebase {newbase} {args.our_branch}"
            out["note"] = f"branch is {behind} behind {newbase}; plain forward rebase"
        print(json.dumps(out, indent=2)); return

    if interleaved or not story:
        out["verdict"] = "CANNOT_SEPARATE"
        out["note"] = ("speculative and story commits are interleaved or no story "
                       "commits found — replant manually (cherry-pick / interactive rebase)")
        print(json.dumps(out, indent=2)); return

    # Clean split: speculative commits are the oldest contiguous block; story
    # commits follow. Boundary = tip (newest) speculative commit.
    boundary = spec[-1]["sha"]
    out["boundarySha"] = boundary

    out["verdict"] = "MERGED_REBASE_MAIN" if out["merged"] else "BRANCH_MOVED_REBASE_DEP"
    out["rebaseCmd"] = (f"git -C {repo} rebase --onto {newbase} {boundary} {args.our_branch}")
    out["note"] = (f"replant {len(story)} story commit(s) onto {newbase}, dropping "
                   f"{len(spec)} speculative {args.dep_id} commit(s)")
    print(json.dumps(out, indent=2))


if __name__ == "__main__":
    main()
