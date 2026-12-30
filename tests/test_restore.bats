#!/usr/bin/env bats

load helpers

setup() { setup_sandbox; }

# --- the right pane ---

@test "resumes each session in the pane it ran in" {
    add_pane main 1 1
    add_pane main 1 2
    add_pane main 2 1
    add_conversation aaaa
    add_conversation bbbb
    saved main 1 2 claude aaaa
    saved main 2 1 claude bbbb
    run restore
    [ "$output" = "restored 2 agent sessions" ]
    typed %2 "claude --resume aaaa"
    typed %3 "claude --resume bbbb"
    not typed %1 "claude --resume aaaa"
    opened_nothing
}

@test "resumes a conversation that was started in another folder" {
    add_pane main 1 1
    add_conversation aaaa /somewhere/else
    saved main 1 1 claude aaaa
    restore
    typed %1 "claude --resume aaaa"
}

@test "resumes the last codex session of the folder" {
    add_pane main 1 1
    saved main 1 1 codex -
    restore
    typed %1 "codex resume --last"
}

@test "doesn't mix up session names that are the same number" {
    add_pane 01 1 1
    add_pane 1 1 1
    add_conversation aaaa
    saved 1 1 1 claude aaaa
    restore
    typed %2 "claude --resume aaaa"
}

@test "finds folders and sessions with special characters" {
    mkdir "$BOX/a \\n folder"
    add_pane 'my \t work' 1 1 "$BOX/a \\n folder"
    add_conversation aaaa
    saved 'my \t work' 1 1 claude aaaa "$BOX/a \\n folder"
    restore
    typed %1 "claude --resume aaaa"
    opened_nothing
}

# --- never type into the wrong pane ---

@test "opens a new window when the pane runs something else" {
    add_pane main 1 1 "$WORK" nvim
    add_conversation aaaa
    saved main 1 1 claude aaaa
    sleep() { :; } # don't wait for a shell that never comes
    export -f sleep
    restore
    grep -qxF "new-window -d -P -F #{pane_id} -c $WORK -n code -t \$main:" "$BOX/log"
    typed %99 "claude --resume aaaa"
    not typed %1 "claude --resume aaaa"
}

@test "opens a new window when the pane is in another folder" {
    add_pane main 1 1 /somewhere/else
    add_conversation aaaa
    saved main 1 1 claude aaaa
    restore
    typed %99 "claude --resume aaaa"
    not typed %1 "claude --resume aaaa"
}

@test "leaves the name of a new window to tmux if tmux had chosen it" {
    add_conversation aaaa
    saved main 1 1 claude aaaa
    sed 's/code/-/' "$SNAPSHOT" >"$BOX/unnamed" && mv "$BOX/unnamed" "$SNAPSHOT"
    restore
    grep -qxF "new-session -d -P -F #{pane_id} -c $WORK -s main" "$BOX/log"
}

@test "creates the session when it is gone" {
    add_pane other 1 1
    add_conversation aaaa
    saved main 1 1 claude aaaa
    restore
    grep -qxF "new-session -d -P -F #{pane_id} -c $WORK -n code -s main" "$BOX/log"
    typed %99 "claude --resume aaaa"
}

@test "waits for a shell that is still starting up" {
    add_pane main 1 1 "$WORK" pyenv
    add_conversation aaaa
    saved main 1 1 claude aaaa
    (sleep 0.7; set_command %1 zsh) &
    restore
    typed %1 "claude --resume aaaa"
    opened_nothing
}

@test "types nothing when no pane could be opened" {
    add_pane main 1 1 /somewhere/else
    add_conversation aaaa
    saved main 1 1 claude aaaa
    mkdir "$BOX/bin"
    printf '#!/usr/bin/env bash\n[ "$1" = new-window ] || exec "%s/tests/bin/tmux" "$@"\n' "$REPO" >"$BOX/bin/tmux"
    chmod +x "$BOX/bin/tmux"
    PATH="$BOX/bin:$PATH" run restore
    [[ "$output" == "restored 0 agent sessions, skipped 1 "* ]]
    typed_nothing
}

# --- what can't or needn't be resumed ---

@test "leaves sessions alone that are open already, wherever that is" {
    add_claude main 5 1 aaaa                    # moved to another window
    add_pane main 1 1
    echo "2000 ?? 10:00 claude" >>"$BOX/processes" # not in tmux
    printf '{"pid":2000,"sessionId":"bbbb","entrypoint":"cli"}' >"$HOME/.claude/sessions/2000.json"
    add_conversation bbbb
    add_pane main 3 1 "$WORK" codex
    add_process codex
    saved main 1 1 claude aaaa
    saved main 2 1 claude bbbb
    saved main 3 1 codex -
    run restore
    [ "$output" = "restored 0 agent sessions, 3 already open" ]
    typed_nothing
    opened_nothing
}

@test "running it twice in a row resumes everything once" {
    add_pane main 1 1
    add_pane main 1 2
    add_conversation aaaa
    saved main 1 1 claude aaaa
    saved main 1 2 codex -
    restore
    : >"$BOX/log"
    run restore
    [ "$output" = "restored 0 agent sessions, 2 already open" ]
    typed_nothing
}

@test "later on it still knows the sessions it resumed, even if claude keeps no record" {
    add_pane main 1 1 "$WORK" claude
    add_process "claude --resume aaaa" 59:55 # started 5 seconds after the note
    add_conversation aaaa
    saved main 1 1 claude aaaa
    tmux set-option -p -t %1 @claude-resurrect-note "claude aaaa $(($(date +%s) - 3600))"
    run restore
    [ "$output" = "restored 0 agent sessions, 1 already open" ]
    typed_nothing
}

@test "resumes a session again after it was quit" {
    add_pane main 1 1
    add_conversation aaaa
    saved main 1 1 claude aaaa
    tmux set-option -p -t %1 @claude-resurrect-note "claude aaaa $(($(date +%s) - 3600))"
    restore
    typed %1 "claude --resume aaaa"
}

@test "skips sessions whose conversation or folder is gone, and names them" {
    add_pane main 1 1
    add_pane main 2 1 /gone
    add_pane main 3 1 /gone
    add_conversation bbbb
    saved main 1 1 claude aaaa
    saved main 2 1 claude bbbb /gone
    saved main 3 1 codex - /gone
    run restore
    [ "$output" = "restored 0 agent sessions, skipped 3 that can't be resumed: main:1 main:2 main:3" ]
    typed_nothing
    opened_nothing
}

@test "never types a session id that isn't one" {
    add_pane main 1 1
    mkdir -p "$HOME/.claude/projects/x"
    touch "$HOME/.claude/projects/x/a; date.jsonl"
    saved main 1 1 claude 'a; date'
    restore
    typed_nothing
}

@test "does nothing without a snapshot" {
    add_pane main 1 1
    run restore
    [ "$status" -eq 0 ]
    [ -z "$output" ]
    typed_nothing
}

# --- pick ---

@test "--pick resumes only the sessions that were chosen" {
    add_pane main 1 1
    add_pane main 2 1
    add_conversation aaaa
    add_conversation bbbb "$HOME"
    saved main 1 1 claude aaaa
    saved main 2 1 claude bbbb
    saved main 3 1 claude gone
    mkdir "$BOX/bin"
    printf '#!/usr/bin/env bash\ntee "%s/menu" | sed -n 2p\n' "$BOX" >"$BOX/bin/fzf"
    chmod +x "$BOX/bin/fzf"
    PATH="$BOX/bin:$PATH" run restore --pick
    [ "$output" = "restored 1 agent session" ]
    typed %2 "claude --resume bbbb"
    not typed %1 "claude --resume aaaa"
    [ "$(cut -f 1 "$BOX/menu" | sed -n 3p)" = "main:3.1 code  $WORK  (claude)  can't be resumed" ]
}
