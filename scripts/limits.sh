#!/bin/sh
# Saves your plan limits (percentages and reset times only) for ClaudeTouchBar.
# Reads the status line JSON on stdin. Silent, and never fails the status line.
F="$HOME/.claudetouchbar/limits.json"
T="$F.$$"
L=$(jq -ce '.rate_limits // empty | {five_hour, seven_day} | with_entries(select(.value != null)) | select(length > 0)' 2>/dev/null) &&
  (umask 077; printf '%s' "$L" >"$T") 2>/dev/null && mv -f "$T" "$F" 2>/dev/null
exit 0
