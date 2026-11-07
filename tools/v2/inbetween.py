"""v2: in-between frames for the animated tiles of the screens in v2/screens.json "hires"
(level 1's plant monster). For each change the C64 makes (one step of an anim to the
next), the frames between are worked out from the two tiles: each colour's shape moves
part of the way from where it was to where it goes (its signed distances blended), so
they are drawn in the tiles' own colours, no fades. On the fat pixels (2 wide, 1 tall).
Also, for every other screen, the same for its animated tiles whose shapes move (not
those whose colours only change): game/v2/tweens/<level>.png/.json, for TileTweens.
Usage: python tools/v2/inbetween.py game
Writes game/v2/hires/<level>.png (the in-betweens, 32x32 each, 16 to a row) and
game/v2/hires/<level>.json: {"palette:from>to": [tile index for 1/4, 1/2, 3/4], ...}."""
import json, os, sys
from PIL import Image

G = sys.argv[1]
STEPS = (0.25, 0.5, 0.75)
FAR = 99.0
HX, HY, HD = 2.0, 1.0, 5 ** 0.5       # a fat pixel is twice as wide as it is tall
W, H = 16, 32


def distances(mask):
    """Each pixel's distance to the nearest pixel of `mask` (two-pass chamfer)."""
    d = [[0.0 if mask[y][x] else FAR for x in range(W)] for y in range(H)]
    for y in range(H):
        for x in range(W):
            v = d[y][x]
            if x > 0: v = min(v, d[y][x - 1] + HX)
            if y > 0:
                v = min(v, d[y - 1][x] + HY)
                if x > 0: v = min(v, d[y - 1][x - 1] + HD)
                if x < W - 1: v = min(v, d[y - 1][x + 1] + HD)
            d[y][x] = v
    for y in range(H - 1, -1, -1):
        for x in range(W - 1, -1, -1):
            v = d[y][x]
            if x < W - 1: v = min(v, d[y][x + 1] + HX)
            if y < H - 1:
                v = min(v, d[y + 1][x] + HY)
                if x < W - 1: v = min(v, d[y + 1][x + 1] + HD)
                if x > 0: v = min(v, d[y + 1][x - 1] + HD)
            d[y][x] = v
    return d


def signed(pix, c):
    inside = [[pix[y][x] == c for x in range(W)] for y in range(H)]
    if not any(any(r) for r in inside):
        return [[FAR] * W for _ in range(H)]
    out = distances(inside)
    ins = distances([[not v for v in r] for r in inside])
    return [[out[y][x] if not inside[y][x] else -ins[y][x] + 0.5 for x in range(W)] for y in range(H)]


def fat(atlas, cols, t):
    ox, oy = t % cols * 32, t // cols * 32
    return [[atlas.getpixel((ox + x * 2, oy + y)) for x in range(W)] for y in range(H)]


def tween(a, b, ts):
    colours = sorted({c for r in a + b for c in r})
    da = {c: signed(a, c) for c in colours}
    db = {c: signed(b, c) for c in colours}
    out = []
    for t in ts:
        img = [[None] * W for _ in range(H)]
        for y in range(H):
            for x in range(W):
                if a[y][x] == b[y][x]:
                    img[y][x] = a[y][x]            # what doesn't change stays put
                    continue
                img[y][x] = min(colours, key=lambda c: (1 - t) * da[c][y][x] + t * db[c][y][x])
        out.append(img)
    return out


def gappy(a, b, made):
    """Do the in-betweens lose a good part of what moves (a speck jumping, a part coming
    into the cell)? Counted as the pixels not of the commonest colour of the two tiles."""
    from collections import Counter
    ground = Counter(c for r in a + b for c in r).most_common(1)[0][0]
    count = lambda img: sum(1 for r in img for c in r if c != ground)
    least = min(count(a), count(b))
    return least == 0 or any(count(m) < least * 0.85 for m in made)


def shape(at, cols, t):
    ox, oy = t % cols * 32, t // cols * 32
    return [[at.getpixel((ox + x, oy + y))[:3] != (0, 0, 0) for x in range(32)] for y in range(32)]


# (every: all the other screens' animated tiles too, for TileTweens: v2/tweens/, only the
# changes where the shape moves, not those that only change colour)
for lv, every in [(lv, e) for e in (False, True) for lv in range(1, 5)]:
    name = f"level{lv}"
    settings = json.load(open(f"{G}/v2/screens.json")).get(name, {})
    hires = settings.get("hires", [])
    screens = [s for s in range(8) if s not in hires] if every else hires
    if not screens:
        continue
    d = json.load(open(f"{G}/levels/{name}/level.json"))
    cols = d["atlas_columns"]
    pairs = []
    for s in screens:
        pal = d["screens"][s]["palette"]
        for an in d["anims"]:
            if an["screen"] != s:
                continue
            steps = [st["tile"] for st in an["steps"]]
            for i in range(len(steps)):
                p = (pal, steps[i], steps[(i + 1) % len(steps)])
                if p[1] != p[2] and p not in pairs:
                    pairs.append(p)
    atlases = {}
    tiles, index = [], {}
    for pal, a, b in pairs:
        if pal not in atlases:
            atlases[pal] = Image.open(f"{G}/levels/{name}/tiles_{pal}.png").convert("RGBA")
        at = atlases[pal]
        if every and shape(at, cols, a) == shape(at, cols, b):
            continue                                   # only its colours change
        fa, fb = fat(at, cols, a), fat(at, cols, b)
        made = tween(fa, fb, STEPS)
        if every and gappy(fa, fb, made):
            continue                                   # a speck jumping: it would blink out
        index[f"{pal}:{a}>{b}"] = list(range(len(tiles), len(tiles) + len(STEPS)))
        tiles += made
    rows = (len(tiles) + 15) // 16
    out = Image.new("RGBA", (16 * 32, max(1, rows) * 32))
    for i, img in enumerate(tiles):
        ox, oy = i % 16 * 32, i // 16 * 32
        for y in range(H):
            for x in range(W):
                out.putpixel((ox + x * 2, oy + y), img[y][x])
                out.putpixel((ox + x * 2 + 1, oy + y), img[y][x])
    where = "tweens" if every else "hires"
    os.makedirs(f"{G}/v2/{where}", exist_ok=True)
    out.save(f"{G}/v2/{where}/{name}.png")
    json.dump(index, open(f"{G}/v2/{where}/{name}.json", "w"), indent="\t")
    print(name, len(pairs), "changes,", len(tiles), "in-betweens")
