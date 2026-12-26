#!/usr/bin/env python3
"""Builds ~/.claudetouchbar/mascots.html: every mascot version, animated.
Run it again after adding art (needs Pillow). The page is one local file."""
import base64, io, json, os
from PIL import Image
HOME = os.path.expanduser("~/.claudetouchbar")
W, H = 110, 60
STATES = [
    ("idle", "Ready", "Claude is waiting for you", "Ready"),
    ("thinking", "Thinking", "You sent a prompt and Claude is working it out", "Mulling it over…"),
    ("reading", "Reading", "Claude is opening files or searching", "Reading README.md"),
    ("working", "Working", "Claude is editing files or running commands", "Editing AppDelegate.swift"),
    ("alert", "Needs you", "Claude is asking for permission", "Edit · AppDelegate.swift"),
    ("done", "Done", "Claude has finished", "Done · 12 steps"),
    ("sleepy", "Resting", "Nothing has happened for three minutes", "Resting"),
]
NAMES = {
    "1-claude-fm": dict(idle="Headphone dancer", reading="Bookworm", working="Flame chef",
                        alert="Wide-eyed hop", done="Confetti dancer", sleepy="Nightcap nap"),
    "2-classic": dict(idle="Classic tricks", thinking="Classic puffs", reading="Classic file run", working="Classic file run",
                      alert="Classic arms up", done="Classic confetti", sleepy="Classic snooze"),
    "3-claude-fm-extra": dict(thinking="Bright idea"),
    "4-wizard": dict(working="Code wizard"),
    "5-scientist": dict(thinking="Mad scientist"),
    "6-detective": dict(reading="Bug detective"),
    "7-typing": dict(working="Laptop hammerer"),
}
def strip(folder, mood):
    frames = []
    while os.path.exists(p := f"{folder}/{mood}-{len(frames)+1}.png"): frames.append(Image.open(p).convert("RGBA"))
    if not frames and os.path.exists(p := f"{folder}/{mood}.png"): frames = [Image.open(p).convert("RGBA")]
    if not frames: return None
    sheet = Image.new("RGBA", (W*len(frames), H))
    for i, f in enumerate(frames):
        k = min(W/f.width, H/f.height); s = f.resize((round(f.width*k), round(f.height*k)), 0 if f.width <= 64 else Image.LANCZOS) if k != 1 else f
        sheet.paste(s, (i*W + (W - s.width)//2, H - s.height))
    b = io.BytesIO(); sheet.save(b, "PNG", optimize=True)
    return dict(n=len(frames), src="data:image/png;base64," + base64.b64encode(b.getvalue()).decode())
root = f"{HOME}/mascot"
folders = [(d, f"{root}/{d}") for d in sorted(os.listdir(root)) if os.path.isdir(f"{root}/{d}")] + [("your own", root)]
items = []
for mood, *_ in STATES:
    for key, path in folders:
        s = strip(path, mood)
        if s: items.append(dict(s, mood=mood, name=NAMES.get(key, {}).get(mood, f"{key} {mood}")))
data = json.dumps(dict(states=[dict(id=a, title=b, when=c, text=d) for a, b, c, d in STATES], items=items), ensure_ascii=False).replace("</", "<\\/")
html = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "gallery.html"), encoding="utf-8").read().replace("/*DATA*/null", data)
open(f"{HOME}/mascots.html", "w", encoding="utf-8").write(html)
print(f"{HOME}/mascots.html  {len(items)} animations, {len(html)//1024} KB")
