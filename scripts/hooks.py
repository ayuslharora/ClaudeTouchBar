#!/usr/bin/env python3
"""hooks.py install | uninstall: connect ClaudeTouchBar to Claude Code.
Backs up ~/.claude/settings.json first and leaves every other setting alone."""
import json, os, shutil, sys, time
HOME = os.path.expanduser("~")
SETTINGS = f"{HOME}/.claude/settings.json"
RELAY = f"{HOME}/.claudetouchbar/relay.sh"
LIMITS = f"{HOME}/.claudetouchbar/limits.sh"
READ = "input=$(cat);"                       # how a status line command usually starts
TAP = f""" printf '%s' "$input" | {LIMITS};"""   # our addition, right after it
EVENTS = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "Notification", "Stop", "SessionEnd"]

if len(sys.argv) != 2 or sys.argv[1] not in ("install", "uninstall"):
    sys.exit(__doc__)
data = json.load(open(SETTINGS)) if os.path.exists(SETTINGS) else {}
if os.path.exists(SETTINGS):
    backup = f"{SETTINGS}.ctb-backup-{int(time.time())}"
    shutil.copy2(SETTINGS, backup)
    print("Backup:", backup)
hooks = data.setdefault("hooks", {})
for ev in list(hooks):  # drop our own entries only
    for g in hooks[ev]:
        g["hooks"] = [h for h in g.get("hooks", []) if h.get("command") != RELAY]
    hooks[ev] = [g for g in hooks[ev] if g["hooks"]]
    if not hooks[ev]: del hooks[ev]
line = data.get("statusLine")
if isinstance(line, dict) and TAP in line.get("command", ""):
    line["command"] = line["command"].replace(TAP, "")
if sys.argv[1] == "install":
    os.makedirs(os.path.dirname(RELAY), mode=0o700, exist_ok=True)
    shutil.copy2(os.path.join(os.path.dirname(os.path.abspath(__file__)), "relay.sh"), RELAY)
    shutil.copy2(os.path.join(os.path.dirname(os.path.abspath(__file__)), "limits.sh"), LIMITS)
    if isinstance(line, dict) and line.get("command", "").startswith(READ):
        line["command"] = READ + TAP + line["command"][len(READ):]
        print("Plan limits: connected through your status line")
    else:
        print(f"Plan limits: not connected. Pipe your status line's JSON input to {LIMITS}")
    for ev in EVENTS:
        hooks.setdefault(ev, []).append({"hooks": [{"type": "command", "command": RELAY, "timeout": 5}]})
if not hooks: del data["hooks"]
tmp = SETTINGS + ".ctb-tmp"
with open(tmp, "w") as f:
    json.dump(data, f, indent=2, ensure_ascii=False); f.write("\n")
os.replace(tmp, SETTINGS)
print(sys.argv[1] + "ed")
