#!/bin/sh
# Passes a Claude Code hook event to ClaudeTouchBar. Silent, and never blocks Claude.
# Each event is tagged with the terminal Claude runs in, so the bar can show the session
# in the terminal you are using. If the app isn't running, starting (or resuming) a Claude
# session opens it.
SOCK="$HOME/.claudetouchbar/sock"
APP="$HOME/Applications/ClaudeTouchBar.app"
EVENT=$(cat)

# Claude's terminal: the nearest parent process that has one.
pid=$PPID; hops=0
while [ $hops -lt 6 ] && [ -n "$pid" ] && [ "$pid" -gt 1 ]; do
  set -- $(ps -o tty=,ppid= -p "$pid" 2>/dev/null)
  case "$1" in ''|'??') ;; *) case "$EVENT" in '{'*:*) EVENT="{\"ctb_tty\":\"/dev/$1\",${EVENT#\{}" ;; esac; break ;; esac
  pid=$2; hops=$((hops + 1))
done

[ -S "$SOCK" ] && printf '%s' "$EVENT" | /usr/bin/nc -U -w1 "$SOCK" >/dev/null 2>&1 && exit 0

COMPACT=$(printf '%s' "$EVENT" | head -c 4000 | tr -d '\n ')
case "$COMPACT" in
  *'"hook_event_name":"SessionStart"'*)
    case "$COMPACT" in
      *'"source":"startup"'*|*'"source":"resume"'*)
        [ -d "$APP" ] && /usr/bin/open -g "$APP" >/dev/null 2>&1 ;;
    esac ;;
esac
exit 0
