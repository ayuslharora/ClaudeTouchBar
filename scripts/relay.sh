#!/bin/sh
# Passes a Claude Code hook event to ClaudeTouchBar. Silent, and never blocks Claude.
# Each event is tagged with the terminal Claude runs in, so the bar can show the session
# in the terminal you are using; the tag is empty when there is none, as in VS Code's Claude
# panel. If the app isn't running, starting (or resuming) a Claude
# session opens it.
SOCK="$HOME/.claudetouchbar/sock"
EVENT=$(cat)
set -f          # ps shows "no terminal" as ??, which must not match file names

# Claude's terminal: the nearest parent process that has one.
TTY=; pid=$PPID; hops=0
while [ $hops -lt 6 ] && [ -n "$pid" ] && [ "$pid" -gt 1 ]; do
  set -- $(ps -o tty=,ppid= -p "$pid" 2>/dev/null)
  case "$1" in ''|'??') ;; *) TTY="/dev/$1"; break ;; esac
  pid=$2; hops=$((hops + 1))
done
case "$EVENT" in '{'*:*) EVENT="{\"ctb_tty\":\"$TTY\",${EVENT#\{}" ;; esac

[ -S "$SOCK" ] && printf '%s' "$EVENT" | /usr/bin/nc -U -w1 "$SOCK" >/dev/null 2>&1 && exit 0

COMPACT=$(printf '%s' "$EVENT" | head -c 4000 | tr -d '\n ')
case "$COMPACT" in
  *'"hook_event_name":"SessionStart"'*)
    case "$COMPACT" in
      *'"source":"startup"'*|*'"source":"resume"'*)
        for APP in "$HOME/Applications/Claude Touch Bar" "$HOME/Applications/ClaudeTouchBar" "/Applications/Claude Touch Bar" \
          /Applications/ClaudeTouchBar /opt/homebrew/opt/claude-touchbar/ClaudeTouchBar /usr/local/opt/claude-touchbar/ClaudeTouchBar; do
          [ -d "$APP.app" ] && /usr/bin/open -g "$APP.app" >/dev/null 2>&1 && break
        done ;;
    esac ;;
esac
exit 0
