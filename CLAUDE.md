# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

A tmux plugin in bash and awk that adds running Claude Code and Codex sessions to what
[tmux-resurrect](https://github.com/tmux-plugins/tmux-resurrect) saves and restores. The README
describes what users can rely on, including when restore types into a pane and when it doesn't.

## Commands

There is nothing to build. The tools are `brew install bats-core shellcheck`, or `apt install bats shellcheck`.

```sh
bats tests                                            # all tests
bats tests/test_restore.bats                          # one file
bats tests/test_restore.bats -f 'opens a new window'  # tests whose name matches a regex

# the same check as in CI
shellcheck -x -S warning claude-tmux-resurrect.tmux scripts/*.sh tests/helpers.bash tests/bin/*
```

**Never run `save.sh`, `restore.sh` or `claude-tmux-resurrect.tmux` directly.** You are probably
inside tmux yourself, and they act on that server: `save.sh` replaces the real snapshot,
`restore.sh` types `claude --resume` into live panes, and the `.tmux` file changes hooks and keys.
To try something for real, start a separate tmux server with `TMUX` unset and its own
`TMUX_TMPDIR` and `XDG_DATA_HOME`.

## How it works

- `claude-tmux-resurrect.tmux` is run by tpm when tmux starts and on every config reload, so a second
  run must not add anything twice. It appends `save.sh` and `restore.sh` to tmux-resurrect's hooks,
  after what is set there already, and binds the keys.
- `scripts/save.sh` writes one line per session to the snapshot, `sessions.tsv`. The columns are
  described at the top of `scripts/lib.sh`.
- `scripts/restore.sh` goes through the snapshot and types `claude --resume <id>` into the pane at
  the saved position, or into a new window.

Both find running sessions with `agent_panes` in `scripts/lib.sh`, which joins three sources:

- **Panes** from tmux, with their tty.
- **Processes** from `ps`, matched to a pane by tty. `#{pane_current_command}` is no help, because
  it can show claude as its version number.
- **Records**, `~/.claude/sessions/<pid>.json`. Claude keeps this file about itself while it runs,
  with the current session id, also after `/clear` and `/resume`. It is not an official interface.
  Without it, `save.sh` guesses the newest conversation of the folder, unless several sessions run
  there, because it could swap them.

Two more things are easy to get wrong:

- A conversation stays in the project folder it was started in, but can be resumed from any other.
  So look for `~/.claude/projects/*/<id>.jsonl` in all folders, not only in the one of the pane.
- A resumed agent has no process yet for a moment. `restore.sh` leaves a note on the pane
  (`@claude-resurrect-note`), so that a save or a second restore right after it still counts it.

## What has to stay true

- Every session comes back in its own window. That only works if the layout is saved at the same
  time, so `save.sh` runs from the hook of tmux-resurrect and never on its own.
- The last good snapshot is never lost. An empty save doesn't replace one from before a tmux
  restart, and nothing is written if tmux can't be reached.
- Restore only types into a pane that is idle at a shell in the saved folder. It can be run again at
  any time, because it leaves sessions alone that are open already.
- Sessions are only saved on a key press by default. The plugin works with tmux-continuum, but
  must not turn it on or set its options.
- Nothing to set up in Claude, so no Claude hooks and no changes to its settings. No dependencies
  besides tmux-resurrect (fzf only for `--pick`).

## Portability

- It has to run with the bash 3.2 and BSD tools of macOS and with GNU tools: no associative arrays,
  no `mapfile`, no GNU extensions in awk or sed. The oldest supported tmux is 3.2.
- Session names and folders can contain spaces, quotes, backslashes, `:`, `.`, `%` and `#`. Pass
  them to awk through the environment (`-v` interprets backslashes), compare them as text
  (`$2 "" == ...`, otherwise `1` equals `01`), and target a session by its `$` id, not its name.
- Read tabs from tmux with `tmux -u`. Without a UTF-8 locale it turns them into `_`.
- If a command stops reading a pipe early, such as `grep -q`, the ones before it print "Broken pipe"
  on CI runners, because SIGPIPE is ignored there. Read to the end, or silence their errors.

## Tests

- `tests/bin/tmux` and `tests/bin/ps` replace the real commands. The stand-in for tmux accepts any
  command and doesn't check its syntax, so passing tests don't prove that a new tmux call works.
- A new field in `list_panes` also has to be added to `setup_sandbox` and `add_pane` in
  `tests/helpers.bash`.
- Write `not some_command` instead of `! some_command`. bats ignores a failing `!` unless it is the
  last line of the test.
