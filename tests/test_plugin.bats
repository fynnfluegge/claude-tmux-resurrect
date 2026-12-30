#!/usr/bin/env bats

load helpers

setup() { setup_sandbox; }

load_plugin() { "${1:-$REPO}/claude-tmux-resurrect.tmux"; }

hook() { cat "$BOX/options/@resurrect-hook-$1"; }

run_hook() { eval "$(hook "$1") "; } # the way tmux-resurrect does it

has_snapshot() { [ -s "$SNAPSHOT" ]; }

@test "adds itself to the save and restore of tmux-resurrect" {
    load_plugin
    add_claude main 1 1 aaaa
    run_hook post-save-all
    wait_until has_snapshot
    snapshot_is "$(row main 1 1 claude aaaa)"

    : >"$BOX/processes" # tmux restarted
    set_command %1 zsh
    run_hook post-restore-all
    wait_until typed %1 "claude --resume aaaa"
}

@test "keeps the hooks that are there already, whatever they end with" {
    for ending in '' ';' ' &' ' # comment'; do
        printf '%s' "touch '$BOX/own'$ending" >"$BOX/options/@resurrect-hook-post-save-all"
        rm -f "$BOX/own" "$SNAPSHOT"
        load_plugin
        add_claude main 1 1 aaaa
        run_hook post-save-all
        wait_until has_snapshot
        wait_until test -e "$BOX/own"
    done
}

@test "loading it again doesn't add the hooks again" {
    load_plugin
    before=$(hook post-save-all; hook post-restore-all)
    load_plugin
    [ "$(hook post-save-all; hook post-restore-all)" = "$before" ]
}

@test "works from a folder with spaces and quotes" {
    mkdir "$BOX/it's a \"plugin\""
    cp -R "$REPO/claude-tmux-resurrect.tmux" "$REPO/scripts" "$BOX/it's a \"plugin\""
    printf R >"$BOX/options/@claude-resurrect-pick-key"
    load_plugin "$BOX/it's a \"plugin\""
    add_claude main 1 1 aaaa
    run_hook post-save-all
    wait_until has_snapshot

    rm "$SNAPSHOT"
    pick=$(sed -n 's/^bind-key .* R display-popup .* 50% //p' "$BOX/log")
    [ "$(sh -c "$pick")" = "no saved sessions" ]
}

@test "an automatic save of tmux-continuum shows no message" {
    load_plugin
    add_claude main 1 1 aaaa
    show_output() { false; } # defined by tmux-resurrect
    run_hook post-save-all
    wait_until has_snapshot
    sleep 0.2
    not grep "display-message -d" "$BOX/log"

    show_output() { true; }
    run_hook post-save-all
    wait_until grep -q "display-message -d" "$BOX/log"
}

@test "prefix + S saves the layout too, and no key is bound to pick" {
    load_plugin
    grep -qxF "bind-key -N Sessions: save layout and agent sessions S run-shell #{q:@resurrect-save-script-path}" "$BOX/log"
    [ "$(grep -c '^bind-key' "$BOX/log")" -eq 1 ]
}

@test "the keys can be changed and turned off" {
    printf none >"$BOX/options/@claude-resurrect-save-key"
    printf R >"$BOX/options/@claude-resurrect-pick-key"
    load_plugin
    grep -q "^bind-key -N Sessions: pick agent sessions to resume R display-popup .*--pick$" "$BOX/log"
    [ "$(grep -c '^bind-key' "$BOX/log")" -eq 1 ]
}
