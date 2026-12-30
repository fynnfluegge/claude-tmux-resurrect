# shellcheck shell=bash
# Shared by save.sh and restore.sh. Works with the bash 3.2 that comes with macOS.

claude_dir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
data_dir="${XDG_DATA_HOME:-$HOME/.local/share}/tmux/claude-tmux-resurrect"

# One line per agent, separated by tabs:
#   session, window name, window index, folder, claude|codex, session id, pane index
# shellcheck disable=SC2034  # used by the scripts that source this file
snapshot="$data_dir/sessions.tsv"

# A resumed agent takes a moment to start, and until then there is no process to find. So
# restore.sh leaves a note on its pane, "<agent> <session id> <time>". It counts for an agent
# that starts within this many seconds.
note_ttl=30

notify() { # prints a message and shows it in tmux
    echo "$*"
    [ -z "$CLAUDE_RESURRECT_QUIET" ] || return 0
    local message="claude-tmux-resurrect: $*"
    message=${message//%/%%} # display-message would expand % and #
    tmux display-message -d 4000 "${message//\#/##}" 2>/dev/null
}

count() { # <number> <noun>: "1 session", "2 sessions"
    if [ "$1" -eq 1 ]; then echo "1 $2"; else echo "$1 $2s"; fi
}

# Every pane on one line, separated by tabs:
#   1 pane id      2 session  3 window index  4 pane index  5 folder
#   6 window name  7 tty      8 command       9 session id  10 note of restore.sh
# The window name is empty if tmux chose it, because then it only says what is running.
list_panes() {
    local format=$'#{pane_id}\t#{session_name}\t#{window_index}\t#{pane_index}\t#{pane_current_path}'
    format+=$'\t#{?automatic-rename,,#{window_name}}\t#{pane_tty}\t#{pane_current_command}\t#{session_id}\t#{@claude-resurrect-note}'
    # -u: without a UTF-8 locale tmux would turn the tabs into "_"
    tmux -u list-panes -a -F "$format" 2>/dev/null
}

# "record <pid> <session id>" for every running claude, from the file that claude keeps about
# itself while it runs. It names the current session, also after /clear and /resume. A one-off
# `claude -p` gets "-" as its id: there is nothing to come back to.
claude_records() {
    grep -HoE '"(sessionId|entrypoint)" *: *"[A-Za-z0-9_-]+"' "$claude_dir"/sessions/*.json 2>/dev/null |
        awk '
            {
                pid = $0; sub(/\.json:.*/, "", pid); sub(/.*\//, "", pid)
                value = $0; sub(/"$/, "", value); sub(/.*"/, "", value)
                if ($0 ~ /\.json:"sessionId"/) id[pid] = value
                else if (value ~ /^sdk-/) one_off[pid] = 1
            }
            END { for (pid in id) print "record\t" pid "\t" (pid in one_off ? "-" : id[pid]) }'
}

# "process <pid> <tty> <claude|codex> <age in seconds>" for every running agent. This uses the
# process list because #{pane_current_command} isn't reliable: it has shown claude as its
# version number.
agent_processes() {
    ps -A -ww -o pid= -o tty= -o etime= -o args= 2>/dev/null | awk '
        function base(path) { sub(/^.*\//, "", path); return path }
        function seconds(etime,   n, t, days) { # [[dd-]hh:]mm:ss
            if (split(etime, t, "-") == 2) { days = t[1]; etime = t[2] }
            n = split(etime, t, ":")
            return days * 86400 + (n == 3 ? t[1] * 3600 + t[2] * 60 + t[3] : t[1] * 60 + t[2])
        }
        {
            i = 4; name = base($i)
            if (name ~ /^(node|bun|deno|bash|sh)$/) name = base($(++i)) # installed as a script
            if (name == "codex" && $(i + 1) ~ /^(exec|e|exec-server|app-server|mcp-server)$/) next
            if (name == "claude" || name == "codex")
                print "process\t" $1 "\t" $2 "\t" name "\t" seconds($3)
        }'
}

# Reads list_panes output and prints the panes that have an agent: fields 1 to 6 as they are,
#   7 claude|codex  8 session id, "-" for codex, "?" for a claude without a record
agent_panes() {
    { claude_records; agent_processes; cat; } |
        awk -F'\t' -v OFS='\t' -v now="$(date +%s)" -v ttl="$note_ttl" '
            $1 == "record" { id[$2] = $3; next }
            $1 == "process" {
                recorded = ($2 in id)
                if (recorded) records = 1
                if (recorded && id[$2] == "-") next
                # several on one tty: one with a record wins, then the one that started first
                rank = $5 + (recorded ? 1e9 : 0)
                if ($3 in agent && rank <= best[$3]) next
                best[$3] = rank
                age[$3] = $5
                agent[$3] = $4
                session[$3] = recorded ? id[$2] : ($4 == "claude" ? "?" : "-")
                next
            }
            {
                tty = $7; sub(/^\/dev\//, "", tty)
                a = agent[tty]; s = session[tty]
                if (a == "" || s == "?") {
                    # not there yet, or without a record: is it the one that the note is about?
                    split($10, note, " ")
                    wait = now - (a == "" ? 0 : age[tty]) - note[3]
                    if (wait > -3 && wait < ttl) { a = note[1]; s = note[2] }
                    else if (records) a = "" # other claudes have a record, so this one is no session
                }
                if (a == "") next
                # `read` skips empty fields
                for (i = 2; i <= 6; i++) if ($i == "") $i = "-"
                row = $1 OFS $2 OFS $3 OFS $4 OFS $5 OFS $6 OFS a OFS s
                if (s == "?") unknown = unknown row "\n"; else print row
            }
            END { printf "%s", unknown } # last, so that a guess can avoid all known ids'
}

# claude writes a conversation to projects/<folder>/<id>.jsonl once it has a first message.
# <folder> is where it was started. That can be another one than it runs in now, because a
# conversation can be resumed from anywhere, so look for the id in all of them.
has_conversation() { # <session id>
    local file
    for file in "$claude_dir"/projects/*/"$1".jsonl; do
        [ -f "$file" ] && return 0
    done
    return 1
}
