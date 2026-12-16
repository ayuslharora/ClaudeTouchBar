#!/bin/sh
# Passes a Claude Code hook event to ClaudeTouchBar. Silent, and never blocks Claude.
# If the app isn't running, starting (or resuming) a Claude session opens it.
SOCK="$HOME/.claudetouchbar/sock"
APP="$HOME/Applications/ClaudeTouchBar.app"
[ -S "$SOCK" ] && /usr/bin/nc -U -w1 "$SOCK" >/dev/null 2>&1 && exit 0

# nc could not connect, so the event is still unread on stdin.
EVENT=$(head -c 4000 | tr -d '\n ')
case "$EVENT" in
  *'"hook_event_name":"SessionStart"'*)
    case "$EVENT" in
      *'"source":"startup"'*|*'"source":"resume"'*)
        [ -d "$APP" ] && /usr/bin/open -g "$APP" >/dev/null 2>&1 ;;
    esac ;;
esac
exit 0
