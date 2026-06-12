# cclaude — drop-in wrapper around `claude` that auto-resumes on /restart-session.
#
# To install manually, append the function below to ~/.zshrc.
# Or just run:  /restart-session install-wrapper
#
# Usage:
#   cclaude            # same as `claude`
#   cclaude --resume X # passes args through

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
