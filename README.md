# claude-tmux-resurrect

How coding-agent (claude / codex) conversations are persisted across a
tmux-server restart, on top of [tmux-resurrect](https://github.com/tmux-plugins/tmux-resurrect).

tmux-resurrect restores window *layout* (sessions, windows, cwd, split panes)
after a restart, but it does **not** bring back the running agent process or its
conversation. This plugin fills that gap: it snapshots each agent window's exact
session id and resumes it into the restored window.

<img width="1200" alt="claude-tmux-resurrect-demo" src="https://github.com/user-attachments/assets/f6545554-95d8-4285-9057-3f1e39b60d4b" />

## Install

Needs tmux 3.3 or newer and [tpm](https://github.com/tmux-plugins/tpm).

1. Add both plugins to your `tmux.conf` and press `prefix + I`:

   ```tmux
   set -g @plugin 'tmux-plugins/tmux-resurrect'
   set -g @plugin 'fynnfluegge/claude-tmux-resurrect'
   ```

2. Install the Claude Code hook that comes with the plugin. It notes which session runs in
   which pane. Without it, a `claude` you start yourself isn't saved.

   ```sh
   claude plugin install tmux-session-tag --marketplace fynnfluegge/claude-tmux-resurrect
   ```

   This needs Claude Code 2.1.292 or newer, and Claude keeps its own copy of the hook.
   Update that copy with `claude plugin update tmux-session-tag@claude-tmux-resurrect`.
   To use the copy that tpm has downloaded, so that both are updated together, link it instead:

   ```sh
   mkdir -p ~/.claude/skills
   ln -s ~/.tmux/plugins/claude-tmux-resurrect ~/.claude/skills/tmux-session-tag
   ```

   If your config is `~/.config/tmux/tmux.conf`, tpm installs to `~/.config/tmux/plugins`
   instead, so use that folder in the link.

Claude loads the hook when it starts. For sessions that are running already, see
[Migrating already-running sessions](#migrating-already-running-sessions).

## Keymaps

| Key | Action |
| --- | ------ |
| `prefix + C-s` | Save the layout (tmux-resurrect); the save hook also snapshots every running agent session |
| `prefix + C-r` | Restore the layout (tmux-resurrect); the restore hook then resumes each saved agent session in its window |
| `prefix + S` | Snapshot only the agent sessions, right now (the layout is not saved) |

## The pieces

| Component | Role |
| --------- | ---- |
| `claude-tmux-resurrect.tmux` | Run by tpm: sets the two resurrect hooks and `prefix + S` |
| `scripts/tmux-session-save` | Snapshot every tagged pane whose agent is running → `sessions.tsv` |
| `scripts/tmux-session-restore` | Resume each saved session into its window (fzf, or `--all`) |
| `scripts/tmux-session-migrate` | Retro-tag sessions that were already running |
| `scripts/tmux-agent-lib` | Helpers shared by the three scripts above |
| `scripts/tag-pane.sh` | Claude Code hook: tags ad-hoc `claude` panes at launch |
| `.claude-plugin/`, `hooks/hooks.json` | Make this repo the Claude Code plugin `tmux-session-tag`, which brings that hook |

Snapshot file: `${XDG_DATA_HOME:-~/.local/share}/tmux/tmux-worktree/sessions.tsv`
(`sessions.tsv.bak` is the last snapshot of the *previous* tmux server; saving again never
overwrites it). If no agents are running, a snapshot from before a restart is kept, so
saving before restoring doesn't lose it.

## How a pane gets tagged

Restore only works for panes carrying a `@wt_session` (the agent's session id)
and `@wt_agent` (`claude` / `codex`) tag. A pane is tagged in one of three ways:

1. **Worktree launcher** — [`tmux-worktree`](https://github.com/fynnfluegge/dotfiles/blob/main/.config/tmux/tmux-worktree)
   from the dotfiles (not part of this plugin): its `open_window` generates a uuid,
   launches `claude --session-id <uuid>`, and tags the pane. It also tags the codex panes
   it opens. There is no hook for codex, so a `codex` you start yourself isn't saved.
2. **Ad-hoc `claude`** — the `tmux-session-tag` plugin's `SessionStart` hook tags
   the current pane with `$CLAUDE_CODE_SESSION_ID` whenever claude starts, resumes,
   clears, or forks. Once it's installed or linked (see [Install](#install)),
   it loads in every session, without you editing `settings.json`. A `SessionEnd` hook removes
   the tag again, and a claude started *by* another claude (e.g. `claude -p` in a script)
   never takes over the pane.
3. **Migration** — `tmux-session-migrate` retro-tags panes that were already
   running before any of this existed (see below).

claude writes its session file (`~/.claude/projects/<cwd-as-dashes>/<id>.jsonl`)
only after a conversation has real content, so a window that was opened but never
used has no transcript and can't be resumed — restore reports those as *skipped*.

## Manual save

Without [tmux-continuum](https://github.com/tmux-plugins/tmux-continuum), a resurrect
save only happens on `prefix + C-s` (which fires the save hook below). `prefix + S` is the manual "snapshot now" for capturing
agents spawned since the last save — without it, a crash before the next
`prefix + C-s` loses them. The migration workflow also ends with `prefix + S`.

There is **no manual restore keybind**: restore is automatic via the
`post-restore-all` hook (below). The interactive `tmux-session-restore` (fzf
multi-select) still exists as a script if you ever want subset-restore — bind it
to a key to bring it back.

Restore matches saved rows to restored windows by `session_name + window_index +
pane_index` and directory
(not the window *name*, which the agent process rewrites to "claude"). That means
multiple agents in the **same directory** resume their *own* distinct
conversations — the case `claude --continue` alone can't handle. It also:

- re-tags each resumed pane so the next save round-trips,
- only types into a pane that sits at a shell; if the saved pane is gone or runs
  something else (e.g. nvim), the agent gets a new window instead,
- skips agents that are already open, and
- skips stale rows (no transcript on disk) and reports `restored N · skipped M`.

## Automatic save / restore (resurrect hooks)

`claude-tmux-resurrect.tmux` wires the two scripts into resurrect's own hooks, so agent
sessions persist with **no extra keypress**:

```tmux
set -g @resurrect-hook-post-save-all 'tmux run-shell -b "<plugin>/scripts/tmux-session-save >/dev/null 2>&1"'
set -g @resurrect-hook-post-restore-all 'tmux run-shell -b "<plugin>/scripts/tmux-session-restore --all >/dev/null 2>&1"'
```

It sets both options, so commands of your own in them are replaced.

- `post-save-all` fires at the end of a resurrect save (`prefix + C-s`, or
  continuum-timed), refreshing `sessions.tsv` in the same action.
- `post-restore-all` fires **after** every pane/window is restored
  (`prefix + C-r`, or continuum on server start), so `tmux-session-restore --all`
  resumes each agent into the right, already-existing window. No `sleep`/poll
  heuristic is needed — the hook is the completion event.

Both run detached (`run-shell -b`) so they never block resurrect or glitch its
spinner. `--all` is the non-interactive form of `tmux-session-restore`: it
restores every saved row with no fzf.

**Idempotency:** a session whose id is already tagged on any pane is skipped, so
re-running it (e.g. a second resurrect restore) resumes nothing. codex panes have no id
and are recognised by their tag at the saved position. No sentinel file required.

If you enable `@continuum-restore 'on'`, resurrect auto-restores on tmux server
start, so agents come back on their own after a crash or reboot. Pair with
`@continuum-save 'on'` to keep the snapshot continuously fresh. (The plugin turns on
neither.)

## Migrating already-running sessions

To tag claude sessions that were running before this landed — without reloading
your shell or respawning claude:

```
~/.tmux/plugins/claude-tmux-resurrect/scripts/tmux-session-migrate --dry-run   # show the plan
~/.tmux/plugins/claude-tmux-resurrect/scripts/tmux-session-migrate             # apply tags
```

Then `prefix + S` to persist them. The session of each pane is looked up in claude's own
record of running processes (`~/.claude/sessions/<pid>.json`). That is an internal file,
so if it is missing the script falls back to the most recent unused session of the pane's
directory and marks the line with `(guess)`: check those, they can be swapped when
several panes share a directory. Running it again is safe and corrects wrong tags.

## Limitations

- **claude**: exact per-window resume by id. **codex**: best-effort
  (`codex resume --last`), since codex can't choose its session id at launch.
- Only panes tagged with `@wt_session` are captured; an untagged session must be
  relaunched or retro-tagged via `tmux-session-migrate`.
- Terminal scrollback is only recovered if resurrect's
  `@resurrect-capture-pane-contents 'on'` is enabled (an orthogonal add-on).

## Tests

`tests/` (bats) covers save backfill, restore targeting/stale handling, the `--all`
path and its reporting counts, migration, and the plugin hook. `ps` and `tmux` are
stubbed. Run with `bats tests/`; CI runs them on push/PR.

## License

[MIT](LICENSE)
