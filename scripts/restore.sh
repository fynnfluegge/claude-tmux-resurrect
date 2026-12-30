#!/usr/bin/env bash
# Resumes the saved claude and codex sessions, each in the pane it ran in.
# Runs after every restore of tmux-resurrect. Running it again is safe: sessions that are
# already open are left alone.
#
#   restore.sh          resume all of them
#   restore.sh --pick   choose with fzf

# shellcheck source=scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

patience=20 # half seconds to wait, in total, for shells that are still starting up
restored=0 open=0 skipped=()

# Session names and folders are passed to awk through the environment, because -v would
# interpret backslashes. Appending "" makes it compare text: "1" and "01" are two sessions.

# Is this session open already? claude is looked up by its id, in tmux and outside of it. codex
# has no id to go by, so there it counts if one runs in the saved pane.
is_open() { # <session> <window> <pane> <agent> <id>
    if [ "$4" = claude ]; then
        {
            { claude_records; agent_processes; } |
                awk -F'\t' '$1 == "record" { id[$2] = $3; next } $2 in id { print id[$2] }'
            list_panes | agent_panes | cut -f 8
        } | ID=$5 awk '$0 "" == ENVIRON["ID"] { found = 1 } END { exit !found }'
    else
        list_panes | agent_panes | SESSION=$1 WINDOW=$2 PANE=$3 awk -F'\t' '
            $2 "" == ENVIRON["SESSION"] && $3 == ENVIRON["WINDOW"] && $4 == ENVIRON["PANE"] && $7 == "codex" { found = 1 }
            END { exit !found }'
    fi
}

can_resume() { # <folder> <agent> <id>
    [ -d "$1" ] || return 1
    [ "$2" = claude ] || return 0
    case $3 in '' | *[!A-Za-z0-9_-]*) return 1 ;; esac # it gets typed into a shell
    has_conversation "$3"
}

# The pane at the saved position, if it's safe to type into: still in the same folder, and idle
# at a shell. Prints "wait" if only the shell is missing.
find_pane() { # <session> <window> <pane> <folder>
    list_panes | SESSION=$1 WINDOW=$2 PANE=$3 FOLDER=$4 awk -F'\t' '
        $2 "" == ENVIRON["SESSION"] && $3 == ENVIRON["WINDOW"] && $4 == ENVIRON["PANE"] && $5 "" == ENVIRON["FOLDER"] {
            print ($8 ~ /^-?(zsh|bash|fish|sh|dash|ksh|tcsh|csh|nu|xonsh|elvish|pwsh)$/ ? $1 : "wait")
            exit
        }'
}

new_pane() { # <session> <window name> <folder>: opens a window, prints its pane id
    local session_id options=(-d -P -F '#{pane_id}' -c "$3")
    [ "$2" = - ] || options+=(-n "$2")
    # by id, because tmux would read a ":" or "." in the name as part of the target
    session_id=$(list_panes | SESSION=$1 awk -F'\t' '$2 "" == ENVIRON["SESSION"] { print $9; exit }')
    if [ -n "$session_id" ]; then
        tmux new-window "${options[@]}" -t "$session_id:"
    else
        tmux new-session "${options[@]}" -s "$1"
    fi
}

resume() { # a row of the snapshot
    local session=$1 name=$2 window=$3 dir=$4 agent=$5 id=$6 pane=$7 command target
    case $agent in
        claude) command="claude --resume $id" ;;
        codex) command="codex resume --last" ;;
        *) return ;;
    esac
    if is_open "$session" "$window" "$pane" "$agent" "$id"; then
        open=$((open + 1))
        return
    fi
    if ! can_resume "$dir" "$agent" "$id"; then
        skipped+=("$session:$window")
        return
    fi

    # a shell that is still starting up can show another command for a moment
    target=$(find_pane "$session" "$window" "$pane" "$dir")
    while [ "$target" = wait ] && [ "$patience" -gt 0 ]; do
        sleep 0.5
        patience=$((patience - 1))
        target=$(find_pane "$session" "$window" "$pane" "$dir")
    done
    case $target in '' | wait) target=$(new_pane "$session" "$name" "$dir") ;; esac
    if [ -z "$target" ]; then # without one, send-keys would type into the active pane
        skipped+=("$session:$window")
        return
    fi

    tmux set-option -p -t "$target" @claude-resurrect-note "$agent $id $(date +%s)"
    tmux send-keys -t "$target" -l "$command"
    tmux send-keys -t "$target" Enter
    restored=$((restored + 1))
}

pick() { # prints the rows of the snapshot that you choose
    local session name window dir agent id pane label tilde='~'
    while IFS=$'\t' read -r session name window dir agent id pane; do
        label="$session:$window.$pane"
        [ "$name" = - ] || label="$label $name"
        label="$label  ${dir/#$HOME/$tilde}  ($agent)"
        can_resume "$dir" "$agent" "$id" || label="$label  can't be resumed"
        printf '%s\t' "$label" "$session" "$name" "$window" "$dir" "$agent" "$id"
        printf '%s\n' "$pane"
    done <"$snapshot" |
        fzf --multi --layout=reverse --delimiter='\t' --with-nth=1 --bind=load:select-all \
            --prompt='Resume: ' --header='tab: toggle, enter: resume the selected sessions' |
        cut -f 2-
}

if [ ! -s "$snapshot" ]; then
    if [ "$1" = --pick ]; then notify "no saved sessions"; fi
    exit 0
fi
if [ "$1" = --pick ]; then
    command -v fzf >/dev/null || { notify "needs fzf to pick sessions"; exit 1; }
    rows=$(pick)
    [ -n "$rows" ] || exit 0
else
    rows=$(cat "$snapshot")
fi

while IFS=$'\t' read -r -a row; do
    resume "${row[@]}" </dev/null
done < <(printf '%s\n' "$rows")

message="restored $(count "$restored" "agent session")"
[ "$open" -eq 0 ] || message="$message, $open already open"
if [ ${#skipped[@]} -gt 0 ]; then
    message="$message, skipped ${#skipped[@]} that can't be resumed:$(printf ' %s' "${skipped[@]}")"
fi
notify "$message"
