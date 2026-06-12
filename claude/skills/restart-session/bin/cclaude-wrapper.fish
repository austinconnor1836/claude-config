# cclaude — drop-in wrapper around `claude` that auto-resumes on /restart-session.
#
# To install manually, append the function below to ~/.config/fish/config.fish.
# Or just run:  /restart-session install-wrapper  (writes the same block).
#
# Usage from then on:
#   cclaude            # same as `claude`
#   cclaude --resume X # passes args through
# When you /restart-session inside that Claude session and then /exit, the
# wrapper sees ~/.claude/.restart-pending and auto-relaunches with --resume.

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
