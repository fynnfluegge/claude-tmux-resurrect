#!/usr/bin/env bats
# Tests for claude-tmux-resurrect.tmux, which tpm runs: it points the two hooks of
# tmux-resurrect and prefix + S at the scripts of this plugin.

load helpers

setup() { setup_sandbox; }
teardown() { teardown_sandbox; }

@test "the plugin sets the save and the restore hook of tmux-resurrect" {
    "$REPO_ROOT/claude-tmux-resurrect.tmux"
    grep -qxF "set-option -g @resurrect-hook-post-save-all tmux run-shell -b \"'$SCRIPTS/tmux-session-save' >/dev/null 2>&1\"" "$TMUX_LOG"
    grep -qxF "set-option -g @resurrect-hook-post-restore-all tmux run-shell -b \"'$SCRIPTS/tmux-session-restore' --all >/dev/null 2>&1\"" "$TMUX_LOG"
}

@test "the plugin binds prefix + S to the save script" {
    "$REPO_ROOT/claude-tmux-resurrect.tmux"
    grep -q "^bind-key -N .* S display-popup .*exec '$SCRIPTS/tmux-session-save'" "$TMUX_LOG"
}

@test "tmux and claude can execute the scripts" {
    [ -x "$REPO_ROOT/claude-tmux-resurrect.tmux" ]
    [ -x "$SCRIPTS/tmux-session-save" ]
    [ -x "$SCRIPTS/tmux-session-restore" ]
    [ -x "$SCRIPTS/tmux-session-migrate" ]
    [ -x "$HOOK_SCRIPT" ]
}
