---
name: commit
description: Stage and commit changes in the current git repo with a well-crafted message. Always asks for approval before committing.
allowed-tools: Bash, Read, Glob, Grep, AskUserQuestion
---

Commit changes in the current git repository. Follow these steps exactly:

## Steps

1. **Gather context** — Run these in parallel using the Bash tool:
   - `git status` to see all untracked and modified files
   - `git diff` to see staged and unstaged changes
   - `git log --oneline -5` to match the repo's commit message style

2. **Analyze changes** — Review all changes and draft a commit message:
   - Summarize the nature of the changes (new feature, bug fix, refactoring, etc.)
   - Keep it concise (1-2 sentences) focusing on the **why**, not the **what**
   - Match the existing commit message style from the git log
   - Do NOT stage files that likely contain secrets (`.env`, `credentials.json`, etc.)

3. **Ask for approval** — Show the user:
   - The list of files that will be staged
   - The proposed commit message
   - Ask for their approval before proceeding

4. **Commit** — Only after approval:
   - Stage the relevant files by name (never use `git add -A` or `git add .`)
   - Create the commit using a HEREDOC format:
     ```bash
     git commit -m "$(cat <<'EOF'
     Commit message here.
     EOF
     )"
     ```
   - If your workflow appends a `Co-Authored-By:` trailer, add it inside the heredoc.

5. **Verify** — Run `git status` after the commit to confirm success. If a pre-commit hook fails, fix the issue and create a NEW commit (never amend).

## Important

- NEVER push to the remote — only commit locally
- NEVER amend existing commits
- NEVER skip hooks (no `--no-verify`)
- NEVER stage `.env`, credentials, or secret files
- Always ask for approval before committing
