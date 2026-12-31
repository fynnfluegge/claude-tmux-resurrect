# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

A tmux plugin in bash that adds running Claude Code and Codex sessions to what
[tmux-resurrect](https://github.com/tmux-plugins/tmux-resurrect) saves and restores. The scripts and the
hook were moved here from the [dotfiles](https://github.com/fynnfluegge/dotfiles) as they were. Don't
change how they behave unless you are asked to. The README describes that behavior in detail.

## Commands

There is nothing to build. The tests need `brew install bats-core` or `apt install bats`.

```sh
bats tests/                                             # all tests
bats tests/test_session_restore.bats                    # one file
bats tests/test_session_restore.bats -f 'new window'    # tests whose name matches a regex
claude plugin validate .                                # after a change in .claude-plugin/ or hooks/
```

**Never run the scripts or `claude-tmux-resurrect.tmux` directly.** You are probably inside tmux
yourself, and they act on that server: `tmux-session-save` replaces the real snapshot,
`tmux-session-restore` types `claude --resume` into live panes, `tmux-session-migrate` changes tags, and
the `.tmux` file changes hooks and keys. To try something for real, start a separate tmux server with
`TMUX` unset and its own `TMUX_TMPDIR` and `XDG_DATA_HOME`.

## How it works

Two pane options, the tags, connect everything: `@wt_agent` (`claude` or `codex`) and `@wt_session` (the
session id). A pane without them is not saved.

1. **Tag.** This repo is also a Claude Code plugin, `tmux-session-tag`: `hooks/hooks.json` runs
   `scripts/tag-pane.sh` at `SessionStart` and `SessionEnd`. It gets the id from `$CLAUDE_CODE_SESSION_ID`,
   so it is right for the picker of `claude --resume`, `--continue` and `/clear` too. `tmux-worktree` in the
   dotfiles sets the same tags for the windows it opens, so renaming a tag breaks it.
2. **Save.** `tmux-session-save` writes one row per tagged pane whose agent still runs, to
   `~/.local/share/tmux/tmux-worktree/sessions.tsv`. For claude it takes the id from
   `~/.claude/sessions/<pid>.json`. That is an internal file of Claude, so the tag is used if it is missing.
3. **Restore.** `tmux-session-restore --all` finds the pane by session name, window index, pane index and
   folder, and types `claude --resume <id>` into it if a shell is idle there. Otherwise it opens a window.

`claude-tmux-resurrect.tmux` runs save and restore from tmux-resurrect's `post-save-all` and
`post-restore-all` hooks. It must not turn on tmux-continuum: sessions are only saved on a key press.

## The Claude Code plugin

Claude loads the whole repo as the plugin, either from a link in `~/.claude/skills/` or from its own copy
(`claude plugin install`, which reads `.claude-plugin/marketplace.json`).

- The dotfiles link to the top of this repo. If `.claude-plugin/` or `hooks/` moves, the hook stops
  running without an error.
- Raise `version` in `.claude-plugin/plugin.json` when the hook changes. Claude only updates its own copy
  when that number is a new one.
- A `skills/`, `commands/` or `agents/` folder at the top would be loaded in every session of every user.

## Portability

The scripts run with the bash 3.2 and BSD tools of macOS and with GNU tools. Fields are separated by tabs,
and `read` swallows empty ones, so an empty field is written as `-`.

## Tests

`tests/helpers.bash` puts stand-ins for `tmux` and `ps` in `PATH` and uses a fake home folder. The stand-in
for tmux accepts any command, so passing tests don't prove that a new tmux call works. Use `lacks` instead
of `! grep`: bats ignores a negated command unless it is the last one of the test.
