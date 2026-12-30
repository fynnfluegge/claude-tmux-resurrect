# shellcheck shell=bash
# Every test gets its own home folder, and stand-ins for tmux and ps (tests/bin), so nothing here
# can reach your own tmux server or sessions. bats removes the files of a test by itself.

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

setup_sandbox() {
    export BOX="$BATS_TEST_TMPDIR"
    export HOME="$BOX/home" XDG_DATA_HOME="$BOX/data" PATH="$REPO/tests/bin:$PATH"
    export TMUX_TMPDIR="$BOX" # if the stand-in were missing, the real tmux would find no server
    unset TMUX TMUX_PANE CLAUDE_CONFIG_DIR CLAUDE_RESURRECT_QUIET
    WORK="$BOX/work"
    SNAPSHOT="$BOX/data/tmux/claude-tmux-resurrect/sessions.tsv"
    mkdir -p "$HOME" "$WORK" "$BOX/options"

    echo $(($(date +%s) - 60)) >"$BOX/server_start"
    printf '%s\t' pane_id session_name window_index pane_index pane_current_path '?automatic-rename,,#{window_name}' \
        pane_tty pane_current_command session_id >"$BOX/panes"
    echo @claude-resurrect-note >>"$BOX/panes"
    N=0
}

save() { "$REPO/scripts/save.sh"; }
restore() { "$REPO/scripts/restore.sh" "$@"; }

# --- what is running ---

add_pane() { # <session> <window> <pane> [folder] [command]: its id is %1 for the first one, then %2 ...
    N=$((N + 1))
    printf '%s\t' "%$N" "$1" "$2" "$3" "${4:-$WORK}" code "/dev/ttys$N" "${5:-zsh}" "\$$1" >>"$BOX/panes"
    echo >>"$BOX/panes"
}

set_command() { # <pane id> <command>: what the pane shows as its current command
    awk -F'\t' -v OFS='\t' -v pane="$1" -v command="$2" \
        '$1 == pane { $8 = command } { print }' "$BOX/panes" >"$BOX/panes.new"
    mv "$BOX/panes.new" "$BOX/panes"
}

add_process() { # <command line> [age]: in the last pane, with the pid 1001 for the first one, then 1002 ...
    echo "$((1000 + N)) ttys$N ${2:-10:00} $1" >>"$BOX/processes"
}

add_record() { # <session id> [entrypoint]: the file that claude keeps about itself, for the last pane
    mkdir -p "$HOME/.claude/sessions"
    # the name is free text, so it can contain what the scripts search for
    printf '{"pid":%s,"sessionId":"%s","entrypoint":"%s","name":"\\"sessionId\\":\\"wrong\\""}' \
        $((1000 + N)) "$1" "${2:-cli}" >"$HOME/.claude/sessions/$((1000 + N)).json"
}

add_conversation() { # <session id> [folder it was started in]
    local dir
    dir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects/$(printf '%s' "${2:-$WORK}" | sed 's/[^a-zA-Z0-9]/-/g')"
    mkdir -p "$dir"
    echo '{"type":"user"}' >"$dir/$1.jsonl"
}

add_claude() { # <session> <window> <pane> <session id> [folder]: a running claude with a conversation
    add_pane "$1" "$2" "$3" "$5" claude
    add_process claude
    add_record "$4"
    add_conversation "$4" "$5"
}

# --- the snapshot ---

row() { # <session> <window> <pane> <agent> <session id> [folder]
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$1" code "$2" "${6:-$WORK}" "$4" "$5" "$3"
}

saved() { # the same: puts it in the snapshot
    mkdir -p "$(dirname "$SNAPSHOT")"
    row "$@" >>"$SNAPSHOT"
}

snapshot_is() { # <rows>
    [ "$(cat "$SNAPSHOT")" = "$1" ] || { echo "snapshot:"; cat "$SNAPSHOT"; return 1; }
}

from_before_restart() { touch -t 202001010000 "$SNAPSHOT"; }

# --- what restore did ---

typed() { # <pane id> <text>
    grep -qxF -- "send-keys -t $1 -l $2" "$BOX/log" && grep -qxF -- "send-keys -t $1 Enter" "$BOX/log"
}

typed_nothing() { ! grep '^send-keys' "$BOX/log"; }

opened_nothing() { ! grep -E '^new-(window|session)' "$BOX/log"; }

not() { ! "$@"; } # bats ignores a plain `! command`, unless it is the last one of the test

wait_until() { # <command>: tries for 5 seconds
    local i
    for ((i = 0; i < 50; i++)); do
        "$@" && return 0
        sleep 0.1
    done
    echo "gave up waiting for: $*"
    return 1
}
