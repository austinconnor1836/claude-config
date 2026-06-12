#!/usr/bin/env bash
#
# Scan ~/.claude/ for skills + principles docs without a counterpart in the
# portable claude-config repo. MVP scope: NEW files only (no drift detection).
#
# Usage: scan.sh [--include-in-sync] [--config-repo <path>]

set -euo pipefail

INCLUDE_IN_SYNC=0
CONFIG_REPO="${CLAUDE_CONFIG_REPO:-$HOME/Developer/claude-config}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --include-in-sync) INCLUDE_IN_SYNC=1; shift ;;
    --config-repo) CONFIG_REPO="$2"; shift 2 ;;
    -h|--help|help|"?")
      cat <<'EOF'
Usage: scan.sh [--include-in-sync] [--config-repo <path>]

  --include-in-sync   Also show files that have a counterpart already.
  --config-repo PATH  Override claude-config path. Default: $CLAUDE_CONFIG_REPO
                      or ~/Developer/claude-config.
EOF
      exit 0
      ;;
    *) echo "error: unknown arg: $1" >&2; exit 1 ;;
  esac
done

CLAUDE_HOME="$HOME/.claude"

if [[ ! -d "$CONFIG_REPO" ]]; then
  echo "error: claude-config repo not found at: $CONFIG_REPO" >&2
  echo "       set CLAUDE_CONFIG_REPO or pass --config-repo <path>" >&2
  exit 1
fi
if [[ ! -d "$CLAUDE_HOME/skills" ]]; then
  echo "error: no ~/.claude/skills/ dir" >&2
  exit 1
fi

NEW_ROWS=()
SYNC_ROWS=()
SKIPPED_BAK=0

# --- Skills ----------------------------------------------------------------
while IFS= read -r skill_dir; do
  name="$(basename "$skill_dir")"

  # Skip backup snapshots.
  if [[ "$name" == *.bak-* || "$name" == *.bak ]]; then
    SKIPPED_BAK=$((SKIPPED_BAK + 1))
    continue
  fi

  local_path="$skill_dir/SKILL.md"
  [[ -f "$local_path" ]] || continue

  remote_path="$CONFIG_REPO/claude/skills/$name/SKILL.md"
  short_local="~/.claude/skills/$name/SKILL.md"

  if [[ -f "$remote_path" ]]; then
    SYNC_ROWS+=("| \`$short_local\` | IN-SYNC | — |")
  else
    NEW_ROWS+=("| \`$short_local\` | NEW | \`/generalize-config ~/.claude/skills/$name\` |")
  fi
done < <(find "$CLAUDE_HOME/skills" -mindepth 1 -maxdepth 1 \( -type d -o -type l \) | sort)

# --- User-global principles ------------------------------------------------
if [[ -f "$CLAUDE_HOME/CLAUDE.md" ]]; then
  remote_principles="$CONFIG_REPO/claude/CLAUDE.md"
  alt_principles="$CONFIG_REPO/methodology/engineering-principles.md"
  if [[ -f "$remote_principles" || -f "$alt_principles" ]]; then
    SYNC_ROWS+=("| \`~/.claude/CLAUDE.md\` | IN-SYNC | — |")
  else
    NEW_ROWS+=("| \`~/.claude/CLAUDE.md\` | NEW | \`/generalize-config ~/.claude/CLAUDE.md\` |")
  fi
fi

# --- Report ----------------------------------------------------------------
echo "## /sync-config-scan — results"
echo
echo "Local: \`$CLAUDE_HOME\`"
echo "Portable: \`$CONFIG_REPO\`"
echo

if [[ ${#NEW_ROWS[@]} -eq 0 ]]; then
  echo "**No new candidates** — everything has a counterpart in claude-config."
else
  echo "**${#NEW_ROWS[@]} new candidate(s)** — exist locally with no counterpart yet:"
  echo
  echo "| Source | Status | Action |"
  echo "| --- | --- | --- |"
  for row in "${NEW_ROWS[@]}"; do echo "$row"; done
fi

echo
if [[ $INCLUDE_IN_SYNC -eq 1 ]]; then
  if [[ ${#SYNC_ROWS[@]} -gt 0 ]]; then
    echo "### Already covered (${#SYNC_ROWS[@]})"
    echo
    echo "| Source | Status | Action |"
    echo "| --- | --- | --- |"
    for row in "${SYNC_ROWS[@]}"; do echo "$row"; done
  fi
else
  echo "_${#SYNC_ROWS[@]} already covered (re-run with \`--include-in-sync\` to list)._"
fi

if [[ $SKIPPED_BAK -gt 0 ]]; then
  echo
  echo "_Skipped $SKIPPED_BAK \`.bak-*\` backup snapshot(s)._"
fi
