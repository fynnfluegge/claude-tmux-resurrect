#!/usr/bin/env bash
# Entry point: tpm runs this when tmux starts, and again when the config is reloaded.

dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

quote() { # for a shell
    printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"
}

option() { # <name> <default>
    local value
    value=$(tmux show-option -gqv "@claude-resurrect-$1")
    echo "${value:-$2}"
}

# Adds a command to a hook of tmux-resurrect, after what is already there. Appending leaves the
# existing hook untouched, and the check keeps a reload from adding the command again.
add_hook() { # <hook> <script> <command>
    case "$(tmux show-option -gqv "@resurrect-hook-$1")" in
        *"$2"*) ;;
        '') tmux set-option -g "@resurrect-hook-$1" "$3" ;;
        *) tmux set-option -ga "@resurrect-hook-$1" $'\n'"$3" ;;
    esac
}

save=$(quote "$dir/scripts/save.sh")
restore=$(quote "$dir/scripts/restore.sh")

# Both run in the background, so tmux-resurrect doesn't wait for them. It runs hooks in its own
# shell, where its function show_output tells a save on a key press from an automatic one by
# tmux-continuum. The automatic ones shouldn't show a message every few minutes.
add_hook post-save-all "$save" \
    "(show_output 2>/dev/null || export CLAUDE_RESURRECT_QUIET=1; $save >/dev/null 2>&1 &)"
add_hook post-restore-all "$restore" "($restore >/dev/null 2>&1 &)"

# This key runs the save of tmux-resurrect, which includes ours. Saving only the sessions wouldn't
# do: once windows were closed or moved, they no longer fit the layout that was saved before.
save_key=$(option save-key S)
if [ "$save_key" != none ]; then
    tmux bind-key -N 'Sessions: save layout and agent sessions' "$save_key" \
        run-shell '#{q:@resurrect-save-script-path}'
fi
pick_key=$(option pick-key none)
if [ "$pick_key" != none ]; then
    tmux bind-key -N 'Sessions: pick agent sessions to resume' "$pick_key" \
        display-popup -E -w 70% -h 50% "$restore --pick"
fi
