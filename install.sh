#!/usr/bin/env bash
# Install claude-config into ~/.claude by symlinking (default) or copying.
#
#   ./install.sh            symlink each item into ~/.claude (default)
#   ./install.sh --copy     copy instead of symlink
#   ./install.sh --dry-run  show what would happen, change nothing
#
# Existing real files at a target are backed up to <name>.bak-<epoch> before replacing.
# A symlink that already points at the right source is left alone (idempotent).
# settings.json is special-cased: installed only if you don't already have one.

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$REPO_DIR/claude"
DEST="$HOME/.claude"

MODE="symlink"
DRY=0
for arg in "$@"; do
  case "$arg" in
    --copy)    MODE="copy" ;;
    --dry-run) DRY=1 ;;
    -h|--help) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown arg: $arg" >&2; exit 1 ;;
  esac
done

say()  { printf '%s\n' "$*"; }
run()  { if [ "$DRY" = 1 ]; then say "  [dry-run] $*"; else eval "$*"; fi; }

backup_if_real() {
  # $1 = target path. If it's a real file/dir (not a symlink we own), back it up.
  local tgt="$1"
  if [ -e "$tgt" ] && [ ! -L "$tgt" ]; then
    local bak="$tgt.bak-$(date +%s)"
    say "  backing up existing $tgt -> $bak"
    run "mv \"$tgt\" \"$bak\""
  elif [ -L "$tgt" ]; then
    run "rm -f \"$tgt\""
  fi
}

link_or_copy() {
  # $1 = source (in repo), $2 = destination (in ~/.claude)
  local src="$1" dst="$2"
  # Skip if already a correct symlink.
  if [ "$MODE" = "symlink" ] && [ -L "$dst" ] && [ "$(readlink "$dst")" = "$src" ]; then
    say "  ok (already linked): $dst"
    return
  fi
  backup_if_real "$dst"
  if [ "$MODE" = "symlink" ]; then
    say "  link $dst -> $src"
    run "ln -s \"$src\" \"$dst\""
  else
    say "  copy $src -> $dst"
    run "cp -R \"$src\" \"$dst\""
  fi
}

say "claude-config installer  (mode=$MODE${DRY:+, dry-run})"
say "repo:  $REPO_DIR"
say "dest:  $DEST"
run "mkdir -p \"$DEST\"/{skills,commands,hooks,bin}"

# Per-item install for the mergeable directories, so this coexists with any
# machine-local skills/commands you keep outside the repo.
for kind in skills commands hooks bin; do
  [ -d "$SRC/$kind" ] || continue
  say ""
  say "== $kind =="
  for item in "$SRC/$kind"/*; do
    [ -e "$item" ] || continue
    link_or_copy "$item" "$DEST/$kind/$(basename "$item")"
  done
done

# Make bin + hook scripts executable (copy mode loses the bit on some systems).
if [ "$DRY" = 0 ]; then
  find "$SRC/bin" "$SRC/hooks" -type f \( -name '*.sh' -o ! -name '*.*' \) -exec chmod +x {} \; 2>/dev/null || true
fi

# CLAUDE.md — single file, link/copy directly.
say ""
say "== CLAUDE.md =="
[ -f "$SRC/CLAUDE.md" ] && link_or_copy "$SRC/CLAUDE.md" "$DEST/CLAUDE.md"

# settings.json — never clobber; install only if absent, else tell the user to merge.
say ""
say "== settings.json =="
if [ -f "$DEST/settings.json" ]; then
  say "  $DEST/settings.json already exists — NOT overwriting."
  say "  Merge the hook wiring from $SRC/settings.json by hand if you want it."
else
  run "cp \"$SRC/settings.json\" \"$DEST/settings.json\""
  say "  installed $DEST/settings.json (review it — secrets are intentionally absent)."
fi

say ""
say "== git leakage guard =="
if [ -d "$REPO_DIR/.git" ] && [ -d "$REPO_DIR/githooks" ]; then
  run "git -C \"$REPO_DIR\" config core.hooksPath githooks"
  run "chmod +x \"$REPO_DIR/githooks\"/* 2>/dev/null || true"
  say "  pre-commit leakage guard armed (git config core.hooksPath githooks)."
else
  say "  skipped (not a git repo or no githooks/ dir)."
fi

say ""
say "done. Restart Claude Code so it re-scans ~/.claude."
