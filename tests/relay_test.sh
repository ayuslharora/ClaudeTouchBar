#!/bin/sh
# Tests scripts/relay.sh against a throwaway socket in a temporary HOME.
ROOT=$(cd "$(dirname "$0")/.." && pwd)
RELAY="$ROOT/scripts/relay.sh"
FAILED=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1: $2"; FAILED=1; }

# The terminal of the nearest ancestor that has one, or empty.
ancestor_tty() {
  pid=$$
  while [ -n "$pid" ] && [ "$pid" -gt 1 ]; do
    t=$(ps -o tty= -p "$pid" | tr -d ' ')
    case "$t" in ''|'??') ;; *) echo "/dev/$t"; return ;; esac
    pid=$(ps -o ppid= -p "$pid" | tr -d ' ')
  done
}

# Sends $1 through the relay to a listening socket; prints what arrived.
through_socket() {
  home=$(mktemp -d)
  mkdir -p "$home/.claudetouchbar"
  /usr/bin/nc -lU "$home/.claudetouchbar/sock" > "$home/out" &
  listener=$!
  i=0; while [ ! -S "$home/.claudetouchbar/sock" ] && [ $i -lt 50 ]; do sleep 0.05; i=$((i+1)); done
  printf '%s' "$1" | HOME="$home" "$RELAY"
  wait $listener
  cat "$home/out"
  rm -rf "$home"
}

EXPECT_TTY=$(ancestor_tty)
IN='{"hook_event_name":"Stop","session_id":"s1"}'
OUT=$(through_socket "$IN")

# tagsWithTerminal
if [ -n "$EXPECT_TTY" ]; then
  got=$(printf '%s' "$OUT" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("ctb_tty",""))' 2>/dev/null)
  [ "$got" = "$EXPECT_TTY" ] && pass tagsWithTerminal || fail tagsWithTerminal "want ctb_tty=$EXPECT_TTY, got '$got' in $OUT"
else
  [ "$OUT" = "$IN" ] && pass tagsWithTerminal || fail tagsWithTerminal "no terminal, so want input unchanged, got $OUT"
fi

# keepsEvent
sid=$(printf '%s' "$OUT" | python3 -c 'import json,sys; print(json.load(sys.stdin)["session_id"])' 2>/dev/null)
[ "$sid" = "s1" ] && pass keepsEvent || fail keepsEvent "session_id lost: $OUT"

# nonObjectPassesThrough
OUT=$(through_socket '[]')
[ "$OUT" = '[]' ] && pass nonObjectPassesThrough || fail nonObjectPassesThrough "got $OUT"

# relayIsQuickWithoutSocket
home=$(mktemp -d)
start=$(date +%s)
printf '%s' "$IN" | HOME="$home" "$RELAY"; code=$?
took=$(( $(date +%s) - start ))
rm -rf "$home"
[ $code -eq 0 ] && [ $took -lt 2 ] && pass relayIsQuickWithoutSocket || fail relayIsQuickWithoutSocket "exit $code after ${took}s"

exit $FAILED
