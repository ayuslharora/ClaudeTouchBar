"""Draws mascot/7-typing: Claude from his right side, hammering a gray laptop with one hand after the other.
Run: python3 scripts/typing.py mascot/7-typing"""
import os, sys
from PIL import Image
W, H, N = 55, 30, 16                   # each cell is 2 device pixels of the 55 x 30 point space
BODY, BACK, FAR, EDGE, EYE = (218, 121, 88), (190, 100, 71), (158, 80, 56), (176, 90, 63), (24, 20, 20)
GRAY, LIGHT, DEEP, GLOW = (150, 155, 161), (196, 201, 206), (98, 103, 110), (190, 226, 255)

def frame(i):
    im = Image.new("RGBA", (W, H)); px = im.load()
    def box(x, y, w, h, c):
        for yy in range(y, y + h):
            for xx in range(x, x + w):
                if 0 <= xx + 4 < W and 0 <= yy < H: px[xx + 4, yy] = (*c, 255)
    beat = i % 4                       # 0: the near hand lands, 2: the far hand lands
    near, far = [(3, 0), (1, 1), (0, 3), (1, 1)][beat]        # how far down each hand is
    dip = 1 if beat in (0, 2) else 0   # his body follows each blow
    # the laptop: screen leaning back from the hinge, base, keys
    for k in range(15): box(40 + k // 4, 26 - k, 2, 1, GRAY); box(39 + k // 4, 26 - k, 1, 1, GLOW if 1 < k < 14 else GRAY)
    box(24, 27, 18, 2, GRAY); box(24, 27, 18, 1, LIGHT); box(26, 26, 12, 1, DEEP)
    def hand(x, down, c, shade):
        """A blocky hand like the rest of him, with no arm."""
        y = 15 + down * 2
        box(x, y, 7, 5, c); box(x, y + 4, 7, 1, shade)
    hand(32, far, FAR, (134, 66, 45))
    for x, c in ((6, BACK), (10, BODY), (17, BACK), (21, BODY)): box(x, 22, 2, 7, c)
    box(4, 5 + dip, 21, 18 - dip, BODY); box(4, 5 + dip, 2, 18 - dip, BACK)
    if i == 13: box(19, 11 + dip, 3, 1, EYE)                  # a blink
    else: box(20, 9 + dip, 2, 4, EYE)
    hand(26, near, BODY, EDGE)
    # keys fly where a hand lands
    if beat == 0: box(25, 18, 1, 1, LIGHT); box(33, 21, 1, 1, GLOW)
    if beat == 1: box(24, 24, 1, 1, LIGHT); box(39, 14, 1, 1, GLOW)
    if beat == 2: box(33, 17, 1, 1, GLOW); box(39, 18, 1, 1, LIGHT)
    if beat == 3: box(33, 12, 1, 1, GLOW); box(39, 13, 1, 1, LIGHT)
    return im.resize((W * 2, H * 2), Image.NEAREST)
os.makedirs(sys.argv[1], exist_ok=True)
for i in range(N): frame(i).save(f"{sys.argv[1]}/working-{i + 1}.png")
