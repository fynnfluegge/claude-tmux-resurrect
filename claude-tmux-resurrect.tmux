#!/usr/bin/env bash
# Run by tpm when tmux starts and when the config is reloaded.

scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/scripts"

# Piggy-back agent save/restore on resurrect's own save/restore so claude/codex
# sessions survive a tmux-server restart with zero extra keystrokes:
#   post-save-all    fires after resurrect writes its snapshot  -> snapshot agent sessions
#   post-restore-all fires after every pane/window is restored  -> resume each agent by id
# Both run detached (run-shell -b) so they never block resurrect. Restore uses --all
# (no fzf) and skips agents that are already open, so it's safe to re-run.
# The manual prefix + S bind still snapshots new agents between resurrect saves.
tmux set-option -g @resurrect-hook-post-save-all "tmux run-shell -b \"'$scripts/tmux-session-save' >/dev/null 2>&1\""
tmux set-option -g @resurrect-hook-post-restore-all "tmux run-shell -b \"'$scripts/tmux-session-restore' --all >/dev/null 2>&1\""

# prefix + S: snapshot every claude/codex window's session now. Restore is automatic
# via the resurrect post-restore-all hook (tmux-session-restore --all), so there is no
# manual restore bind — add one back if you ever want fzf subset-restore.
tmux bind-key -N 'Sessions: save agent sessions now' S display-popup -E -b rounded -S fg="#94e2d5" -T "#[fg=#94e2d5] 󰆓 save agent sessions " -w 60% -h 20% "/bin/sh -c \"exec '$scripts/tmux-session-save'\""
