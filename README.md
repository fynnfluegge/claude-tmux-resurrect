# claude-tmux-resurrect

Brings your running [Claude Code](https://claude.com/claude-code) conversations back after a
tmux restart, each in the pane it ran in.

[tmux-resurrect](https://github.com/tmux-plugins/tmux-resurrect) restores your sessions,
windows and panes, but not the Claude that ran in them. This plugin adds that. When
tmux-resurrect saves, it notes which conversation is open in which pane. When tmux-resurrect
restores, it resumes each one with `claude --resume <id>`.

<img width="800" alt="Two Claude sessions are saved, the tmux server is stopped, and both continue their conversation after the restore" src="https://github.com/user-attachments/assets/2619653d-89f0-4378-9052-b659b4abd9c3" />

- **The right conversation in each pane**, also with several sessions in the same folder.
  `claude --continue` only knows the last one.
- **Nothing to set up in Claude.** No hooks, no changes to your settings.
- **No dependencies** apart from tmux-resurrect.

## Install

Add this to your `tmux.conf` and press `prefix + I` ([tpm](https://github.com/tmux-plugins/tpm)):

```tmux
set -g @plugin 'tmux-plugins/tmux-resurrect'
set -g @plugin 'fynnfluegge/claude-tmux-resurrect'
```

Claude sessions that are already running are saved too, so there is no need to restart them.

It needs tmux 3.2 or newer. If you added `claude` to `@resurrect-processes`, take it out, or
tmux-resurrect will start a second one.

## Keys

| Key | Action |
| --- | ------ |
| `prefix + Ctrl-s` | Save the layout (tmux-resurrect) and all agent sessions |
| `prefix + Ctrl-r` | Restore the layout (tmux-resurrect) and resume each session in its pane |
| `prefix + S` | Another key to save, the same as `prefix + Ctrl-s` |

The layout and the sessions are always saved together, so each session finds its window again.

Nothing is saved by itself: press `prefix + Ctrl-s` before you quit tmux or restart your
computer. [tmux-continuum](https://github.com/tmux-plugins/tmux-continuum) can do that for you.
It saves every 15 minutes, and with `set -g @continuum-restore 'on'` it also restores when tmux
starts. Both include the agent sessions.

## What restore does

- It finds a pane by its session name, window number, pane number and folder.
- It only types into a pane that is idle at a shell. If the pane is gone, runs something else
  (an editor, for example) or is in another folder, the session gets a new window.
- It leaves sessions alone that are already open, in tmux or anywhere else on your computer, so
  you can run it again at any time.
- It skips sessions whose conversation or folder no longer exists, and tells you which.

Claude stores a conversation once it has a first message. A session without one can't be
resumed, so it isn't saved either.

## Options

| Option | Default | |
| ------ | ------- | --- |
| `@claude-resurrect-save-key` | `S` | The other key to save. `none` for no key |
| `@claude-resurrect-pick-key` | `none` | Key to choose which of the saved sessions to resume, in a popup. Needs [fzf](https://github.com/junegunn/fzf) |

Set them before the line that runs tpm:

```tmux
set -g @claude-resurrect-pick-key 'R'
```

## How it works

While Claude runs, it keeps a small file about itself, `~/.claude/sessions/<pid>.json`. It
contains the id of the current session, also after `/clear` or `/resume`. A save looks up which
Claude process belongs to which pane, reads the id from that file, and writes one line per
session to `~/.local/share/tmux/claude-tmux-resurrect/sessions.tsv` (or below
`$XDG_DATA_HOME`).

That file is not an official interface. If Claude ever stops writing it, the plugin falls back
to the newest conversation in the pane's folder and tells you how many it had to guess. Several
sessions in the same folder are then left out, because a guess could swap them.

The snapshot from before the last tmux restart is kept as `sessions.tsv.bak`, in case you save
before you restore. To use it, rename it to `sessions.tsv`, go back to the layout from that time
([how to](https://github.com/tmux-plugins/tmux-resurrect/blob/master/docs/restoring_previously_saved_environment.md))
and press `prefix + Ctrl-r`.

The plugin runs from tmux-resurrect's `post-save-all` and `post-restore-all` hooks. If you use
those yourself, your commands stay in place and run as well.

## Limitations

- Claude is resumed without the flags it was started with, such as `--model` or
  `--dangerously-skip-permissions`.
- [Codex](https://github.com/openai/codex) is resumed with `codex resume --last`, the last
  session of the folder. Several Codex panes in the same folder all get the same one.
- One-off runs (`claude -p`, `codex exec`) are not saved.
- Claude inside a container or on another machine (ssh) is not found.
- There is one snapshot. If you use several tmux servers, the last save wins.

## Tests

```sh
brew install bats-core # or: apt install bats
bats tests
```

`tmux` and `ps` are replaced by stand-ins, so the tests never touch your tmux server. CI runs
them on macOS and Linux.

## License

[MIT](LICENSE)
