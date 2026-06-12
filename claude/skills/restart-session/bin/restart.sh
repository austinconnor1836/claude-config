#!/usr/bin/env bash
# restart-session — save a resume pointer + trigger a Claude restart.
#
# Usage:
#   restart.sh                                     # bare invoke
#   restart.sh --reason "context full"             # with reason
#   restart.sh --summary "pickup line..."          # with composed pickup summary
#   restart.sh install-wrapper                     # install cclaude shell function
#   restart.sh status                              # report last restart + wrapper state
#   restart.sh help | --help | -h | ?              # print help and stop
#
# Exits 0 on success. Never kills the parent claude process.

set -euo pipefail

CLAUDE_HOME="${CLAUDE_HOME:-$HOME/.claude}"
RESTART_TARGET="$CLAUDE_HOME/.restart-target"
RESTART_PENDING="$CLAUDE_HOME/.restart-pending"
LAST_CMD_FILE="$CLAUDE_HOME/.last-restart-command"
HISTORY_LOG="$CLAUDE_HOME/.restart-history.log"
WRAPPER_INSTALLED_MARKER="$CLAUDE_HOME/.restart-wrapper-installed"
SKILL_DIR="$CLAUDE_HOME/skills/restart-session"

# ---------- helpers ----------

short_uuid() {
  # First 8 chars of a UUID, safe for filenames.
  printf '%s' "${1:0:8}"
}

slug_for_cwd() {
  # /Users/austin/Developer/polemicyst/polemicyst.com -> -Users-austin-Developer-polemicyst-polemicyst-com
  # Replace BOTH '/' AND '.' with '-'.
  printf '%s' "$PWD" | sed -e 's|/|-|g' -e 's|\.|-|g'
}

find_session_uuid() {
  if [[ -n "${CLAUDE_CODE_SESSION_ID:-}" ]]; then
    printf '%s' "$CLAUDE_CODE_SESSION_ID"
    return 0
  fi
  # Fallback: most recently modified jsonl in this project's dir.
  local slug
  slug="$(slug_for_cwd)"
  local proj_dir="$CLAUDE_HOME/projects/$slug"
  if [[ -d "$proj_dir" ]]; then
    local newest
    newest="$(ls -t "$proj_dir"/*.jsonl 2>/dev/null | head -1 || true)"
    if [[ -n "$newest" ]]; then
      basename "$newest" .jsonl
      return 0
    fi
  fi
  return 1
}

iso_now() { date '+%Y-%m-%d %H:%M:%S'; }
iso_now_z() { date -u '+%Y-%m-%dT%H:%M:%SZ'; }

# ---------- subcommands ----------

cmd_help() {
  cat <<'EOF'
## /restart-session

Cleanly stop the current Claude conversation, save a "how to resume"
memory pointer, and (optionally, via a one-time shell wrapper) auto-relaunch
Claude with `--resume <session-id>` so the same JSONL thread picks up where
it left off.

## Arguments

  /restart-session                  Save resume pointer + print relaunch instructions.
  /restart-session <reason>         Same, plus record a "Restart reason: ..." line.
  /restart-session install-wrapper  Install `cclaude` shell function for auto-relaunch.
  /restart-session status           Show last restart, wrapper-install state, last command.
  /restart-session help|-h|--help|? Print this help and stop.

Source: ~/.claude/skills/restart-session/SKILL.md
EOF
}

cmd_status() {
  local uuid
  if uuid="$(find_session_uuid)"; then
    printf 'Current session UUID: %s\n' "$uuid"
  else
    printf 'Current session UUID: (could not determine)\n'
  fi
  printf 'Project cwd:          %s\n' "$PWD"
  printf 'Project slug:         %s\n' "$(slug_for_cwd)"
  printf '\n'

  if [[ -f "$WRAPPER_INSTALLED_MARKER" ]]; then
    printf 'Wrapper installed:    yes\n'
    printf '  Installed at:       %s\n' "$(cat "$WRAPPER_INSTALLED_MARKER" 2>/dev/null || true)"
  else
    printf 'Wrapper installed:    no  (use `/restart-session install-wrapper` to enable auto-relaunch)\n'
  fi

  if [[ -f "$RESTART_PENDING" ]]; then
    printf 'Restart pending:      YES (wrapper will fire on next /exit)\n'
  else
    printf 'Restart pending:      no\n'
  fi

  if [[ -f "$LAST_CMD_FILE" ]]; then
    printf 'Last restart command: %s\n' "$(cat "$LAST_CMD_FILE")"
  else
    printf 'Last restart command: (none recorded)\n'
  fi

  printf '\nRecent restart history (last 5):\n'
  if [[ -f "$HISTORY_LOG" ]]; then
    tail -n 5 "$HISTORY_LOG" | sed 's/^/  /'
  else
    printf '  (no history yet)\n'
  fi
}

cmd_install_wrapper() {
  mkdir -p "$CLAUDE_HOME"
  local installed_any=0
  local installed_into=()

  install_into_rc() {
    local rc="$1"
    local snippet="$2"
    local marker="$3"
    if [[ ! -f "$rc" ]]; then
      return 0
    fi
    if grep -Fq "$marker" "$rc" 2>/dev/null; then
      printf '  [skip] %s — already installed\n' "$rc"
      return 0
    fi
    printf '\n%s\n' "$snippet" >> "$rc"
    printf '  [ok]   %s — wrapper appended\n' "$rc"
    installed_into+=("$rc")
    installed_any=1
  }

  # Fish
  local fish_rc="$HOME/.config/fish/config.fish"
  local fish_snippet
  fish_snippet="$(cat <<'EOF'
# >>> restart-session cclaude wrapper >>>
function cclaude
    command claude $argv
    while test -f ~/.claude/.restart-pending
        rm -f ~/.claude/.restart-pending
        set -l target (cat ~/.claude/.restart-target 2>/dev/null)
        if test -n "$target"
            echo "[cclaude] resuming session $target..."
            command claude --resume $target
        else
            echo "[cclaude] .restart-pending was set but .restart-target was empty; aborting auto-resume"
            break
        end
    end
end
# <<< restart-session cclaude wrapper <<<
EOF
)"
  install_into_rc "$fish_rc" "$fish_snippet" "restart-session cclaude wrapper"

  # Zsh
  local zsh_rc="$HOME/.zshrc"
  local sh_snippet
  sh_snippet="$(cat <<'EOF'
# >>> restart-session cclaude wrapper >>>
cclaude() {
  command claude "$@"
  while [ -f "$HOME/.claude/.restart-pending" ]; do
    rm -f "$HOME/.claude/.restart-pending"
    local target
    target="$(cat "$HOME/.claude/.restart-target" 2>/dev/null)"
    if [ -n "$target" ]; then
      echo "[cclaude] resuming session $target..."
      command claude --resume "$target"
    else
      echo "[cclaude] .restart-pending was set but .restart-target was empty; aborting auto-resume"
      break
    fi
  done
}
# <<< restart-session cclaude wrapper <<<
EOF
)"
  install_into_rc "$zsh_rc" "$sh_snippet" "restart-session cclaude wrapper"

  # Bash
  local bash_rc="$HOME/.bashrc"
  install_into_rc "$bash_rc" "$sh_snippet" "restart-session cclaude wrapper"

  if [[ "$installed_any" -eq 1 ]]; then
    printf '%s installed\n' "$(iso_now)" > "$WRAPPER_INSTALLED_MARKER"
    printf '\nWrapper installed. Next steps:\n'
    printf '  1. Open a NEW terminal (or `source` your rc file).\n'
    printf '  2. Launch Claude via `cclaude` instead of `claude`.\n'
    printf '  3. When you /restart-session and then `/exit`, the wrapper auto-relaunches.\n'
    printf '\nTo uninstall: delete the block between the "restart-session cclaude wrapper" markers in your rc file(s).\n'
  else
    printf '\nNothing to do — wrapper was already installed in all detected rc files.\n'
    if [[ ! -f "$WRAPPER_INSTALLED_MARKER" ]]; then
      printf '%s (existing install detected)\n' "$(iso_now)" > "$WRAPPER_INSTALLED_MARKER"
    fi
  fi
}

cmd_restart() {
  local reason=""
  local summary=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --reason) reason="${2:-}"; shift 2 ;;
      --summary) summary="${2:-}"; shift 2 ;;
      *)
        # Positional reason fallback (e.g. `restart.sh "context full"`)
        if [[ -z "$reason" ]]; then reason="$1"; fi
        shift ;;
    esac
  done

  local uuid
  if ! uuid="$(find_session_uuid)"; then
    printf 'ERROR: Could not determine current session UUID.\n' >&2
    printf '  CLAUDE_CODE_SESSION_ID is unset and no .jsonl was found under\n' >&2
    printf '  %s/projects/%s/\n' "$CLAUDE_HOME" "$(slug_for_cwd)" >&2
    exit 1
  fi

  local slug short proj_dir mem_dir mem_index mem_file
  slug="$(slug_for_cwd)"
  short="$(short_uuid "$uuid")"
  proj_dir="$CLAUDE_HOME/projects/$slug"
  mem_dir="$proj_dir/memory"
  mem_index="$mem_dir/MEMORY.md"
  mkdir -p "$mem_dir"
  if [[ ! -f "$mem_index" ]]; then
    printf '# Project Memory\n' > "$mem_index"
  fi

  # Idempotence: if a restart-resume-* memory was written in last 30 minutes, reuse it.
  mem_file=""
  if [[ -d "$mem_dir" ]]; then
    while IFS= read -r f; do
      if [[ -n "$f" ]]; then
        # macOS stat: mtime in epoch seconds
        local mtime now age
        mtime=$(stat -f %m "$f" 2>/dev/null || stat -c %Y "$f" 2>/dev/null || echo 0)
        now=$(date +%s)
        age=$((now - mtime))
        if [[ "$age" -lt 1800 ]]; then
          mem_file="$f"
          break
        fi
      fi
    done < <(ls -t "$mem_dir"/restart_resume_*.md 2>/dev/null || true)
  fi

  if [[ -z "$mem_file" ]]; then
    mem_file="$mem_dir/restart_resume_${short}.md"
  fi

  local jsonl_path="$proj_dir/${uuid}.jsonl"
  local resume_cmd="claude --resume $uuid"
  local now_human now_iso
  now_human="$(iso_now)"
  now_iso="$(iso_now_z)"

  # Write memory file
  {
    printf '%s\n' '---'
    printf 'name: restart-resume-%s\n' "$short"
    printf 'description: "Resume pointer — session restarted on %s"\n' "$now_human"
    printf '%s\n' 'metadata:'
    printf '%s\n' '  type: project'
    printf '%s\n\n' '---'
    printf '# Restart resume pointer\n\n'
    printf -- '- **Session UUID:** `%s`\n' "$uuid"
    printf -- '- **JSONL path:** `%s`\n' "$jsonl_path"
    printf -- '- **Restarted at:** %s\n' "$now_human"
    printf -- '- **Project cwd:** `%s`\n' "$PWD"
    if [[ -n "$reason" ]]; then
      printf -- '- **Restart reason:** %s\n' "$reason"
    fi
    printf '\n'
    printf '## Resume this exact thread\n\n'
    printf '```bash\n%s\n```\n\n' "$resume_cmd"
    printf '## Pickup summary\n\n'
    if [[ -n "$summary" ]]; then
      printf '%s\n\n' "$summary"
    else
      printf '_(no summary provided — see the JSONL above for full context)_\n\n'
    fi
    printf '## Manual pickup in a fresh chat (fallback)\n\n'
    printf 'If you can'\''t `claude --resume`, start a new chat and say:\n\n'
    printf '> Read the memory at `%s` and the JSONL at `%s`, then continue from the pickup summary above.\n' "$mem_file" "$jsonl_path"
  } > "$mem_file"

  # Update MEMORY.md index — append under "## Restart pointers" (create if missing), de-duped.
  local index_line
  index_line="- [restart-resume-${short}](restart_resume_${short}.md) — ${now_human} ($([ -n "$reason" ] && printf '%s' "$reason" || printf 'no reason given'))"
  if ! grep -Fq "restart_resume_${short}.md" "$mem_index" 2>/dev/null; then
    if ! grep -Fq "## Restart pointers" "$mem_index" 2>/dev/null; then
      printf '\n## Restart pointers\n\n' >> "$mem_index"
    fi
    printf '%s\n' "$index_line" >> "$mem_index"
  fi

  # Write restart trigger files
  mkdir -p "$CLAUDE_HOME"
  printf '%s\n' "$resume_cmd" > "$LAST_CMD_FILE"
  printf '%s\n' "$uuid" > "$RESTART_TARGET"
  : > "$RESTART_PENDING"
  printf '%s\t%s\t%s\n' "$now_iso" "$uuid" "${reason:-}" >> "$HISTORY_LOG"

  # Print user-facing instructions
  printf '\n'
  printf 'Resume memory written:\n  %s\n\n' "$mem_file"
  printf 'Resume command saved to:\n  %s\n  Contents: %s\n\n' "$LAST_CMD_FILE" "$resume_cmd"

  if [[ -f "$WRAPPER_INSTALLED_MARKER" ]]; then
    printf 'Wrapper detected (cclaude is installed).\n'
    printf 'Next: type  /exit  in this Claude session.\n'
    printf '      The cclaude wrapper will auto-relaunch with --resume.\n'
  else
    printf 'No shell wrapper installed.\n'
    printf 'Next:\n'
    printf '  1. Type  /exit  to leave this Claude session.\n'
    printf '  2. Run:  %s\n' "$resume_cmd"
    printf '     (also stored in %s for copy-paste)\n' "$LAST_CMD_FILE"
    printf '\n'
    printf 'Tip: run  /restart-session install-wrapper  once to automate step 2 forever.\n'
  fi
}

# ---------- entrypoint ----------

ARG1="${1:-}"
case "$(printf '%s' "${ARG1:-}" | tr '[:upper:]' '[:lower:]')" in
  help|--help|-h|"?")
    cmd_help
    exit 0
    ;;
  install-wrapper)
    cmd_install_wrapper
    exit 0
    ;;
  status)
    cmd_status
    exit 0
    ;;
  *)
    cmd_restart "$@"
    exit 0
    ;;
esac
