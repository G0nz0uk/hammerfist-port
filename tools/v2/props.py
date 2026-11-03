"""v2: props redrawn by hand over the C64's (owner, 2026-11-02: "these boxes look terrible").
Level 4 screen 3 (index 2), bottom right, in front of the purple shutter: the two flat light
blue crates with stripes become shaded crates (lit top and left edges, plank lines, corner
brackets, a little wear and grime low down) and the olive slotted pieces beside them and
the shutter's olive frame become solid bolted metal. Square pixels, the map's 320 x 160.

Usage: python tools/v2/props.py game
Writes game/v2/props/<level>_<screen>.png and game/v2/props/props.json: {"<level>":
{"<screen>": [[tile, ...] x 10] x 5}}, the tiles it was drawn over; in the game a cell whose
tile has changed since (the machine switched to wall) shows its own pixels wherever they
differ (Debris, as for the plain rust walls)."""
import json, os, sys
from PIL import Image

G = sys.argv[1]
W, H = 320, 160
BAYER = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]
#       deep           dark           shade          base            light           hi
BLUE = [(26, 44, 54), (52, 86, 100), (80, 122, 138), (108, 158, 172), (140, 186, 198), (182, 218, 226)]
OLIVE = [(24, 20, 4), (44, 38, 8), (64, 55, 12), (86, 75, 24), (114, 101, 44), (150, 136, 74)]
RUST = [(70, 34, 14), (112, 56, 22)]


def h(*v):
    x = 0x9E3779B1
    for n in v:
        x = (x ^ (int(n) & 0xFFFFFFFF)) * 0x85EBCA6B & 0xFFFFFFFF
        x ^= x >> 13
        x = x * 0xC2B2AE35 & 0xFFFFFFFF
        x ^= x >> 16
    return x / 0xFFFFFFFF


def ramp(r, v, x, y):
    """Colour v (0..5, fractional) of ramp r, dithered between its steps."""
    v = max(0.0, min(5.0, v))
    i = int(v)
    f = min(1.0, max(0.0, (v - i - 0.35) / 0.3))     # dithered only near halfway: bands, not grit
    if i < 5 and f > (BAYER[y & 3][x & 3] + 0.5) / 16:
        i += 1
    return r[i]


def crate(o, x0, y0, w, hh, seed):
    """A painted steel crate: planks across, a frame lit from the top left, corner brackets."""
    planks = [y0 + 6, y0 + 12, y0 + 17, y0 + 23]
    for y in range(y0, y0 + hh):
        for x in range(x0, x0 + w):
            dx, dy = x - x0, y - y0
            v = 3.0 - 0.6 * dy / hh + 0.25 * (1 - dx / w)       # lit from the upper left, dirtier low
            v += (h(seed, x, y) - 0.5) * 0.12
            if y in planks:
                v = 0.9                                         # the gap between planks
            elif y - 1 in planks:
                v += 1.3                                        # its lit lower lip
            elif y + 1 in planks:
                v -= 0.6
            # the frame: two pixels round, lit top and left, shaded right and bottom
            edge = min(dx, dy, w - 1 - dx, hh - 1 - dy)
            if edge == 0:
                v = 0.4 if dy == hh - 1 or dx == w - 1 else 1.0
            elif edge == 1:
                if dy == 1:
                    v = 5.0
                elif dx == 1:
                    v = 4.4
                elif dx == w - 2:
                    v = 1.6
                else:
                    v = 1.2
            # a batten down the middle
            mid = x0 + w // 2
            if edge > 1 and x in (mid - 1, mid):
                v = (3.9 if x == mid - 1 else 2.6) - 0.6 * dy / hh
                if y in planks:
                    v = 2.2
            c = ramp(BLUE, v, x, y)
            # corner brackets, olive steel, a rivet in each
            cx = dx if dx < 4 else (w - 1 - dx if dx >= w - 4 else 99)
            cy = dy if dy < 4 else (hh - 1 - dy if dy >= hh - 4 else 99)
            if cx < 4 and cy < 4 and cx + cy < 6:
                lit = (dx < 4) + (dy < 4)
                c = OLIVE[2 + lit] if cx and cy else OLIVE[1]
                if (cx, cy) == (1, 1):
                    c = OLIVE[5]                                # the rivet
            # wear: paint chipped to dark steel at the edges, a few rust spots low down
            elif edge <= 2 and h(seed + 5, x, y) < 0.04:
                c = OLIVE[1]
            elif dy > hh * 0.6 and h(seed + 9, x // 2, y // 2) < 0.05 and edge > 1:
                c = RUST[int(h(seed, y, x) * 2)]
            elif edge > 1 and y not in planks and h(seed + 13, x // 3, y) < 0.012:
                c = BLUE[2]                                     # a scratch
            o[x, y] = c + (255,)


def post(o, x0, y0, w, hh, joints, seed):
    """A solid block of olive steel: lit left face, shaded right, bolted joints."""
    for y in range(y0, y0 + hh):
        for x in range(x0, x0 + w):
            dx = x - x0
            v = [4.8, 4.0, 3.4, 3.1, 2.8, 2.4, 1.6, 0.8][min(7, dx * 8 // w)]
            v += (h(seed, x, y) - 0.5) * 0.1
            if y == y0:
                v = 5.0 if dx < w - 1 else 3.0                  # the lit top
            if y in joints:
                v = 0.3                                         # a seam
            elif y - 1 in joints:
                v = min(5.0, v + 1.0)
            c = ramp(OLIVE, v, x, y)
            # a bolt in the middle of each piece
            seg = [j for j in joints if j < y]
            top = seg[-1] if seg else y0
            nxt = next((j for j in joints if j > y), y0 + hh)
            if dx == w // 2 - 1 and y == (top + nxt) // 2:
                c = OLIVE[5]
            elif dx == w // 2 - 1 and y == (top + nxt) // 2 + 1 or dx == w // 2 and y == (top + nxt) // 2:
                c = OLIVE[0]
            elif h(seed + 3, x, y) < 0.015:
                c = OLIVE[1]                                    # pits
            o[x, y] = c + (255,)


def level4_2(o):
    # the shutter's frame left of it (C64 x 272-279, y 104-126, slots at 111, 119)
    post(o, 272, 104, 8, 23, [111, 119], 1)
    for x in range(272, 320):                                    # the gap under the shutter
        o[x, 127] = (12, 10, 4, 255)
    # the posts beside the crates (x 256-263 and 288-295, y 128-156)
    post(o, 256, 128, 8, 29, [135, 143, 148], 2)
    post(o, 288, 128, 8, 29, [135, 143, 148], 3)
    # the crates (x 264-287 and 296-319, y 128-156)
    crate(o, 264, 128, 24, 29, 10)
    crate(o, 296, 128, 24, 29, 20)
    for x in range(256, 320):                                    # a shadow where they stand
        if o[x, 156][3]:
            r, g, b, a = o[x, 156]
            o[x, 156] = (r * 2 // 3, g * 2 // 3, b * 2 // 3, 255)


PROPS = {"level4": {2: level4_2}}


def main():
    os.makedirs(f"{G}/v2/props", exist_ok=True)
    made = {}
    for level, screens in PROPS.items():
        d = json.load(open(f"{G}/levels/{level}/level.json"))
        for n, draw in screens.items():
            out = Image.new("RGBA", (W, H))
            draw(out.load())
            out.save(f"{G}/v2/props/{level}_{n}.png")
            made.setdefault(level, {})[str(n)] = [list(r[:10]) for r in d["screens"][n]["tiles"][:5]]
            print(level, n)
    json.dump(made, open(f"{G}/v2/props/props.json", "w"))


main()
