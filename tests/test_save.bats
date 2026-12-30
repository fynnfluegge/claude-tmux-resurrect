#!/usr/bin/env bats

load helpers

setup() { setup_sandbox; }

# --- which sessions are saved ---

@test "saves a running claude with its position, folder and session" {
    add_claude main 2 3 aaaa
    run save
    [ "$status" -eq 0 ]
    [ "$output" = "saved 1 agent session" ]
    snapshot_is "$(row main 2 3 claude aaaa)"
}

@test "two sessions in the same folder each keep their own conversation" {
    add_claude main 1 1 aaaa
    add_claude main 1 2 bbbb
    save
    snapshot_is "$(row main 1 1 claude aaaa; row main 1 2 claude bbbb)"
}

@test "saves a session that was started in another folder and resumed here" {
    add_pane main 1 1 "$WORK" claude
    add_process "claude --resume aaaa"
    add_record aaaa
    add_conversation aaaa /somewhere/else
    save
    snapshot_is "$(row main 1 1 claude aaaa)"
}

@test "uses claude's record, not the session id it was started with" {
    add_claude main 1 1 bbbb # after a /clear
    echo "1001 ttys1 10:00 claude --resume aaaa" >"$BOX/processes"
    save
    snapshot_is "$(row main 1 1 claude bbbb)"
}

@test "knows the session that was chosen in the picker of claude --resume" {
    add_pane main 1 1 "$WORK" claude
    add_process "claude --resume" # which one can't be seen here
    add_record chosen
    add_conversation chosen
    touch -t 202001010000 "$HOME"/.claude/projects/*/chosen.jsonl
    add_conversation newer
    save
    snapshot_is "$(row main 1 1 claude chosen)"
}

@test "leaves out a session without a conversation, and says so" {
    add_pane main 1 1 "$WORK" claude
    add_process claude
    add_record aaaa
    run save
    [ "$output" = "saved 0 agent sessions, left out 1 without a conversation yet" ]
    snapshot_is ""
}

@test "leaves out a claude that was quit or crashed" {
    add_pane main 1 1
    add_record aaaa # a crash leaves the record behind
    add_conversation aaaa
    save
    snapshot_is ""
}

@test "leaves out a one-off claude -p" {
    add_pane main 1 1 "$WORK" claude
    add_process "claude -p hello"
    add_record aaaa sdk-cli
    add_conversation aaaa
    save
    snapshot_is ""
}

@test "leaves out a claude without a record when other ones have one" {
    add_claude main 1 1 aaaa
    add_conversation bbbb # which it could be mistaken for
    add_pane main 1 2 "$WORK" claude
    add_process "claude mcp serve"
    save
    snapshot_is "$(row main 1 1 claude aaaa)"
}

@test "finds a claude that was installed as a script" {
    add_claude main 1 1 aaaa
    echo "1001 ttys1 10:00 node /opt/homebrew/bin/claude --model opus" >"$BOX/processes"
    save
    snapshot_is "$(row main 1 1 claude aaaa)"
}

@test "finds claude in the config folder that CLAUDE_CONFIG_DIR sets" {
    export CLAUDE_CONFIG_DIR="$BOX/config"
    add_claude main 1 1 aaaa
    mv "$HOME/.claude/sessions" "$CLAUDE_CONFIG_DIR/sessions"
    save
    snapshot_is "$(row main 1 1 claude aaaa)"
}

@test "saves codex without a session id, but not a one-off codex exec" {
    add_pane main 1 1 "$WORK" codex
    add_process codex
    add_pane main 1 2 "$WORK" codex
    add_process "codex exec hello"
    save
    snapshot_is "$(row main 1 1 codex -)"
}

@test "saves a pane once when two sessions share it" {
    add_claude main 1 1 aaaa
    sed -n '2s/main/copy/p' "$BOX/panes" >>"$BOX/panes"
    save
    snapshot_is "$(row main 1 1 claude aaaa)"
}

@test "saves a window name only if tmux didn't choose it" {
    add_claude main 1 1 aaaa
    sed '2s/code//' "$BOX/panes" >"$BOX/unnamed" && mv "$BOX/unnamed" "$BOX/panes"
    save
    snapshot_is "$(row main 1 1 claude aaaa | sed 's/code/-/')"
}

@test "handles spaces and special characters in folders and session names" {
    add_claude 'my "work" \n 100%' 1 1 aaaa "$BOX/a folder & more"
    save
    snapshot_is "$(row 'my "work" \n 100%' 1 1 claude aaaa "$BOX/a folder & more")"
}

# --- a claude that keeps no record ---

@test "without records it takes the newest conversation of the folder" {
    add_pane main 1 1 "$WORK" claude
    add_process claude
    tail -1 "$BOX/panes" | sed 's/main/shared/' >>"$BOX/panes" # a second session with the same pane
    add_conversation old
    touch -t 202001010000 "$HOME"/.claude/projects/*/old.jsonl
    add_conversation new
    run save
    [ "$output" = "saved 1 agent session, 1 of them guessed" ]
    snapshot_is "$(row main 1 1 claude new)"
}

@test "without records it leaves out sessions that it could swap" {
    for pane in 1 2; do
        add_pane main 1 $pane "$WORK" claude
        add_process claude
        add_conversation "talk$pane"
    done
    mkdir "$BOX/other"
    add_pane main 2 1 "$BOX/other" claude
    add_process claude
    add_conversation aaaa "$BOX/other"
    run save
    [ "$output" = "saved 1 agent session, 1 of them guessed, left out 2 that can't be told apart" ]
    snapshot_is "$(row main 2 1 claude aaaa "$BOX/other")"
}

@test "without records it doesn't guess about a session that restore resumed" {
    add_conversation aaaa
    touch -t 202001010000 "$HOME"/.claude/projects/*/aaaa.jsonl
    add_conversation newer
    add_pane main 1 1 "$WORK" claude
    add_process "claude --resume aaaa" 59:55
    tmux set-option -p -t %1 @claude-resurrect-note "claude aaaa $(($(date +%s) - 3600))"
    save
    snapshot_is "$(row main 1 1 claude aaaa)"

    echo "1001 ttys1 10:00 claude" >"$BOX/processes" # quit since, and a new one started
    save
    snapshot_is "$(row main 1 1 claude newer)"
}

# --- never lose the last good snapshot ---

@test "keeps the snapshot when tmux can't be reached" {
    saved main 1 1 claude aaaa
    rm "$BOX/server_start"
    run save
    [ "$status" -eq 1 ]
    [ "$output" = "can't reach tmux, nothing saved" ]
    snapshot_is "$(row main 1 1 claude aaaa)"
}

@test "keeps a snapshot from before a restart when no agent is running" {
    saved main 1 1 claude aaaa
    from_before_restart
    add_pane main 1 1
    run save
    [ "$output" = "no agents running, kept the snapshot from before the restart" ]
    snapshot_is "$(row main 1 1 claude aaaa)"
}

@test "keeps a snapshot from before a restart as .bak, also after saving twice" {
    saved main 1 1 claude aaaa
    from_before_restart
    add_claude main 1 1 bbbb
    save
    save
    [ "$(cat "$SNAPSHOT.bak")" = "$(row main 1 1 claude aaaa)" ]
    snapshot_is "$(row main 1 1 claude bbbb)"
}

@test "empties a snapshot of this server when all its agents were quit" {
    saved main 1 1 claude aaaa
    add_pane main 1 1
    save
    snapshot_is ""
}

@test "keeps a session that was resumed a moment ago and is still starting" {
    add_pane main 1 1
    add_conversation aaaa
    tmux set-option -p -t %1 @claude-resurrect-note "claude aaaa $(date +%s)"
    save
    snapshot_is "$(row main 1 1 claude aaaa)"

    tmux set-option -p -t %1 @claude-resurrect-note "claude aaaa $(($(date +%s) - 3600))"
    save
    snapshot_is ""
}

# --- messages ---

@test "shows the result in tmux, but not for automatic saves" {
    add_claude main 1 1 aaaa
    save
    grep -qx "display-message -d 4000 claude-tmux-resurrect: saved 1 agent session" "$BOX/log"

    : >"$BOX/log"
    CLAUDE_RESURRECT_QUIET=1 save
    run grep -c "display-message -d" "$BOX/log"
    [ "$output" -eq 0 ]
}
