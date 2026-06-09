#!/usr/bin/env python3
"""classify-port.py — triage a stacked story's files for a manual port onto a
now-merged dependency.

When `/check-deps` says a dependency merged but `ingest = manual-port` (your
build-ahead used a different structure than what merged, so auto-rebase conflicts
or empties your commit), this buckets every file your story commit(s) changed into
the three port categories, by comparing against the merged integration branch:

  NEW        — file does NOT exist on the integration branch -> a pure add; safe to
               drop in verbatim from the backup tag (`git checkout <tag> -- <path>`).
               Touches nothing of the dependency's merged code.
  SHARED     — file EXISTS on the integration branch (barrels/index files, DI
               registries, query-key maps, route tables) -> HAND-MERGE your additive
               lines INTO the real merged version. NEVER overwrite it (that would
               clobber the dep).
  DIVERGENT  — your commit MODIFIED a file that does NOT exist on the integration
               branch, because the merged dependency renamed/replaced your speculative
               target -> RE-IMPLEMENT your logic onto the real replacement surface.

It mutates nothing. Run after re-pointing onto the integration branch is decided;
feed the buckets to the port procedure in SKILL.md.
"""
import argparse, json, subprocess


def git(repo, *args):
    return subprocess.run(["git", "-C", repo, *args], capture_output=True, text=True)


def on_main(repo, main_ref, path):
    return git(repo, "cat-file", "-e", f"{main_ref}:{path}").returncode == 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--worktree", required=True)
    ap.add_argument("--base", required=True,
                    help="speculative boundary sha: the tip of the dep commits we DROP "
                         "(your story commits are everything after this)")
    ap.add_argument("--tip", required=True, help="your story branch tip (ref or sha)")
    ap.add_argument("--main", default="origin/main",
                    help="merged integration branch ref (e.g. origin/develop)")
    args = ap.parse_args()
    repo, main_ref = args.worktree, args.main

    r = git(repo, "diff", "--name-status", f"{args.base}..{args.tip}")
    if r.returncode != 0:
        print(json.dumps({"error": r.stderr.strip()}, indent=2)); return

    new, shared, divergent = [], [], []
    for line in r.stdout.splitlines():
        if not line.strip():
            continue
        parts = line.split("\t")
        status, path = parts[0], parts[-1]   # handle rename (R100\told\tnew) -> take new
        exists = on_main(repo, main_ref, path)
        if exists:
            shared.append({"status": status, "path": path})
        elif status.startswith("A"):
            new.append({"status": status, "path": path})
        else:  # modified/renamed a file the merged dep replaced
            divergent.append({"status": status, "path": path})

    out = {
        "base": args.base, "tip": args.tip, "main": main_ref,
        "counts": {"new": len(new), "shared": len(shared), "divergent": len(divergent)},
        "NEW_dropin": new,
        "SHARED_handmerge": shared,
        "DIVERGENT_reimplement": divergent,
    }
    print(json.dumps(out, indent=2))


if __name__ == "__main__":
    main()
