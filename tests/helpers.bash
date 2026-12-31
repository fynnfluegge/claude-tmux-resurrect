#!/usr/bin/env bash
# Shared helpers for the agent-session test suite.
#
# Strategy:
#  - SCRIPTS points at the scripts under test (../scripts), resolved relative to the
#    test file so this works wherever the repo is checked out.
#  - Each test gets an isolated $TEST_TMP: a fake HOME for ~/.claude/projects, and a
#    stub bin dir prepended to PATH so `tmux`, `claude` and friends are captured
#    instead of touching your real environment.
#  - tmux is stubbed by a recording script that logs calls and answers a few
#    queries from fixture files, so save/restore/migrate logic can run headless.

# BATS_TEST_DIRNAME is the dir of the .bats file.
SCRIPTS="$(cd "${BATS_TEST_DIRNAME:-$(dirname "${BASH_SOURCE[0]}")}/../scripts" && pwd)"
REPO_ROOT="$(cd "$SCRIPTS/.." && pwd)"
# the tmux-session-tag plugin hook, resolved from the repo root (not $HOME).
HOOK_SCRIPT="$REPO_ROOT/tmux-session-tag/scripts/tag-pane.sh"

# --- isolation -------------------------------------------------------------

setup_sandbox() {
    TEST_TMP="$(mktemp -d "${BATS_TMPDIR:-/tmp}/wt-test.XXXXXX")"
    STUB_BIN="$TEST_TMP/bin"
    FAKE_HOME="$TEST_TMP/home"
    TMUX_LOG="$TEST_TMP/tmux-calls.log"
    PANES_FIXTURE="$TEST_TMP/panes.tsv"      # what the tmux stub returns for list-panes -a
    mkdir -p "$STUB_BIN" "$FAKE_HOME/.claude/projects"
    : >"$TMUX_LOG"
    : >"$PANES_FIXTURE"
    PATH="$STUB_BIN:$PATH"
    install_tmux_stub
    install_ps_stub
}

teardown_sandbox() {
    [ -n "$TEST_TMP" ] && rm -rf "$TEST_TMP"
}

# --- tmux stub -------------------------------------------------------------
# Records every call. Answers `list-panes -a -F <fmt>` from $PANES_FIXTURE, and
# `set-option -p` by appending to a per-pane options file so tests can read tags
# back. Everything else is logged and returns success.
install_tmux_stub() {
    cat >"$STUB_BIN/tmux" <<STUB
#!/usr/bin/env bash
echo "\$*" >>"$TMUX_LOG"
case "\$1" in
    list-panes)
        # emit the fixture verbatim (tests craft it to match the -F they expect)
        cat "$PANES_FIXTURE" 2>/dev/null ;;
    set-option)
        # record tag writes: set-option -p -t <pane> <opt> <val>
        shift
        printf '%s\n' "set-option \$*" >>"$TEST_TMP/setopts.log" ;;
    display-message)
        case "\$*" in *start_time*) cat "$TEST_TMP/server_start" 2>/dev/null ;; esac ;;
    show-options)
        cat "$TEST_TMP/pane_session" 2>/dev/null ;;
    new-window|new-session)
        echo %99 ;;   # -P -F '#{pane_id}'
    run-shell|has-session|select-window|switch-client|kill-window|list-windows)
        : ;;  # succeed quietly
esac
exit 0
STUB
    chmod +x "$STUB_BIN/tmux"
}

# --- ps stub ---------------------------------------------------------------
# With fixture rows (agent_proc) it answers the scripts' `ps -A -o pid=,tty=,etime=,args=`.
# Otherwise it passes through to the real ps, but cuts the process tree at the bats
# process, so the result doesn't depend on whether the suite itself runs under claude.
install_ps_stub() {
    PROCS_FIXTURE="$TEST_TMP/procs"
    cat >"$STUB_BIN/ps" <<STUB
#!/usr/bin/env bash
case "\$*" in
    *tty=*) cat "$PROCS_FIXTURE" 2>/dev/null ;;
    *) /bin/ps "\$@" | awk -v cut=$$ '\$1 == cut { \$2 = 1 } { print }' ;;
esac
STUB
    chmod +x "$STUB_BIN/ps"
}
agent_proc() { # <tty> <etime> <args>; the pid is 1000 + the number in the tty
    printf '%s %s %s %s\n' "$((1000 + ${1#ttys}))" "$1" "$2" "$3" >>"$PROCS_FIXTURE"
}
session_record() { # <pid> <id>: what claude writes for a running process
    mkdir -p "$FAKE_HOME/.claude/sessions"
    printf '{"pid":%s,"sessionId":"%s","cwd":"/x","startedAt":1}' "$1" "$2" \
        >"$FAKE_HOME/.claude/sessions/$1.json"
}

# --- fake claude transcripts ----------------------------------------------
# create ~/.claude/projects/<enc>/<id>.jsonl under FAKE_HOME for a given cwd.
# enc mirrors claude: everything but letters and digits -> '-'.
make_transcript() { # <cwd> <id> [mtime_touch]
    local cwd=$1 id=$2 enc dir
    enc=$(printf '%s' "$cwd" | sed 's/[^a-zA-Z0-9]/-/g')
    dir="$FAKE_HOME/.claude/projects/$enc"
    mkdir -p "$dir"
    printf '{"type":"test"}\n' >"$dir/$id.jsonl"
}

# run a script under the fake HOME so transcript lookups hit the sandbox
with_fake_home() { HOME="$FAKE_HOME" "$@"; }

# Assert that grep finds nothing. Use this, not `! grep`: bats ignores the result of a
# negated command unless it is the last one of the test.
lacks() { # <grep args>
    ! grep "$@" 2>/dev/null
}
