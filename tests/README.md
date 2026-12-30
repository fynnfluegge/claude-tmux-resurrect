# agent-session tests

Unit + integration tests for the scripts in `../scripts`: `tmux-session-save`,
`tmux-session-restore`, `tmux-session-migrate`, for the `tmux-session-tag` plugin hook,
and for `claude-tmux-resurrect.tmux`.

## Run

```sh
brew install bats-core            # one-time
tests/run.sh                      # all tests
tests/run.sh test_session_save    # one file
```

## How it works

Each test runs in an isolated sandbox (`helpers.bash`):

- **Stubbed `tmux`** on `PATH` — records every call to a log and answers
  `list-panes` from a per-test fixture, so nothing touches your real tmux server.
- **Stubbed `ps`** — running agents come from a per-test process list.
- **Fake `$HOME`** with `~/.claude/projects/<enc>/<id>.jsonl` transcripts, so
  session-id lookups are sandboxed.

The scripts guard their entrypoints (`if [ "${BASH_SOURCE[0]}" = "$0" ]`), so the
suite sources them to call individual functions directly.

## Coverage

| Area | File |
| --- | --- |
| save: capture / skip-empty / backfill empty+stale / codex / no-dup / quit agents / unrestored snapshot | `test_session_save.bats` |
| restore: targeting by session+window+pane, shell check, re-run, stale-check, re-tag, codex, menu marks | `test_session_restore.bats` |
| migrate: dry-run plan, recorded session, recency guess, skip-tagged, no-op | `test_session_migrate.bats` |
| plugin hooks: tag on start, clear on end, ignore nested claude | `test_plugin_hook.bats` |
| tmux plugin: resurrect hooks, `prefix + S`, scripts are executable | `test_tmux_plugin.bats` |
