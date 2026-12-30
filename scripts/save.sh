#!/usr/bin/env bash
# Takes a snapshot of all running claude and codex sessions, for restore.sh.
# Runs after every save of tmux-resurrect, never on its own: the position of a session only means
# something together with the layout that was saved at the same time.

# shellcheck source=scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

fail() {
    notify "$1, nothing saved"
    exit 1
}

mtime() { # GNU stat first: BSD stat rejects -c without printing anything
    stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null
}

# In how many panes of this folder does a claude run that keeps no record of its session?
unknown_in() { # <folder>
    printf '%s\n' "$agents" | FOLDER=$1 awk -F'\t' '
        $5 "" == ENVIRON["FOLDER"] && $8 == "?" && !seen[$1]++ { n++ }
        END { print n + 0 }'
}

# For the only one of them in a folder: the newest conversation there that no other pane has.
guess_session() { # <folder>
    local file id folder
    folder=$(printf '%s' "$1" | sed 's/[^a-zA-Z0-9]/-/g')
    while IFS= read -r file; do
        id=${file##*/}
        id=${id%.jsonl}
        case $used in *" $id "*) continue ;; esac
        echo "$id"
        return
    done < <(ls -t "$claude_dir/projects/$folder"/*.jsonl 2>/dev/null)
}

# Stop if tmux doesn't answer. "No agents" would replace the last good snapshot.
server_start=$(tmux display-message -p '#{start_time}' 2>/dev/null)
panes=$(list_panes)
[ -n "$server_start" ] && [ -n "$panes" ] || fail "can't reach tmux"

mkdir -p "$data_dir" && new=$(mktemp "$data_dir/.sessions.XXXXXX") || fail "can't write to $data_dir"
trap 'rm -f "$new"' EXIT

agents=$(printf '%s\n' "$panes" | agent_panes)
saved=0 guessed=0 empty=0 unclear=0
used=" " seen=" "
while IFS=$'\t' read -r pane_id session window pane dir name agent id; do
    case $seen in *" $pane_id "*) continue ;; esac # grouped sessions share their panes
    seen="$seen$pane_id "
    if [ "$agent" = claude ]; then
        if [ "$id" = '?' ]; then
            if [ "$(unknown_in "$dir")" -gt 1 ]; then # guessing could swap them
                unclear=$((unclear + 1))
                continue
            fi
            id=$(guess_session "$dir")
            [ -z "$id" ] || guessed=$((guessed + 1))
        fi
        if [ -z "$id" ] || ! has_conversation "$id"; then
            empty=$((empty + 1))
            continue
        fi
        used="$used$id "
    fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$session" "$name" "$window" "$dir" "$agent" "$id" "$pane" >>"$new" || fail "can't write to $data_dir"
    saved=$((saved + 1))
done < <([ -z "$agents" ] || printf '%s\n' "$agents")

details=""
[ "$guessed" -eq 0 ] || details="$details, $guessed of them guessed"
[ "$empty" -eq 0 ] || details="$details, left out $empty without a conversation yet"
[ "$unclear" -eq 0 ] || details="$details, left out $unclear that can't be told apart"

# A snapshot from before this tmux server started may not have been restored yet. Never replace
# it with an empty one, and otherwise keep it as .bak. That happens once per server, so saving
# again doesn't overwrite the .bak.
if [ -s "$snapshot" ] && [ "$(mtime "$snapshot")" -lt "$server_start" ]; then
    if [ "$saved" -eq 0 ]; then
        notify "no agents running$details, kept the snapshot from before the restart"
        exit 0
    fi
    cp -p "$snapshot" "$snapshot.bak" || fail "can't write to $data_dir"
fi
mv -f "$new" "$snapshot" || fail "can't write to $data_dir"

notify "saved $(count "$saved" "agent session")$details"
