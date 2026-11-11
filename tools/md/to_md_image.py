"""Turn a 320x200 picture into a Mega Drive-ready indexed PNG (for SGDK's rescomp IMAGE).

    uv run tools/md/to_md_image.py IN.png OUT.png [--palettes=3]

Mega Drive rules:
- colours are 9-bit (3 bits per channel: 0, 36, 73, ... 255);
- each 8x8 tile uses one palette line of 16 colours, index 0 being see-through
  (it shows the backdrop colour: black here, so black costs nothing);
- 4 palette lines in all; this keeps line 3 free for sprites (--palettes=3).

The tiles are grouped by the colours they use (k-means on colour histograms) and each
group gets its own 15 colours (median cut of its pixels); each tile then takes the
palette line that draws it best. Output: an indexed PNG whose palette is the 64-colour
layout rescomp expects (line L = indexes 16L .. 16L+15).
"""
import argparse
import random
from pathlib import Path

from PIL import Image

LEVELS = [0, 36, 73, 109, 146, 182, 219, 255]


def md(c):
    return tuple(LEVELS[min(7, (v + 18) // 36)] for v in c)


def dist(a, b):
    # perceptual-ish weights
    return 2 * (a[0] - b[0]) ** 2 + 4 * (a[1] - b[1]) ** 2 + 3 * (a[2] - b[2]) ** 2


def median_cut(pixels: list, n: int) -> list:
    """n colours for a list of (colour, count)."""
    boxes = [pixels]
    while len(boxes) < n:
        # split the box with the biggest weighted spread
        best, bi = -1, -1
        for i, b in enumerate(boxes):
            if len(b) < 2:
                continue
            spread = max(max(c[ch] for c, _ in b) - min(c[ch] for c, _ in b) for ch in range(3))
            w = spread * sum(k for _, k in b) ** 0.5
            if w > best:
                best, bi = w, i
        if bi < 0:
            break
        b = boxes.pop(bi)
        ch = max(range(3), key=lambda ch: max(c[ch] for c, _ in b) - min(c[ch] for c, _ in b))
        b.sort(key=lambda e: e[0][ch])
        total, run, cut = sum(k for _, k in b), 0, 1
        for i, (_, k) in enumerate(b):
            run += k
            if run >= total / 2:
                cut = max(1, min(len(b) - 1, i + 1))
                break
        boxes += [b[:cut], b[cut:]]
    out = []
    for b in boxes:
        t = sum(k for _, k in b)
        out.append(md(tuple(round(sum(c[ch] * k for c, k in b) / t) for ch in range(3))))
    return sorted(set(out))


def nearest(c, pal):
    return min(range(len(pal)), key=lambda i: dist(c, pal[i]))


def convert(img: Image.Image, lines: int = 3, height: int = 200) -> Image.Image:
    img = img.convert("RGB")
    w, h = img.size
    px = img.load()
    black = (0, 0, 0)
    tiles = []  # (x, y, {colour: count})
    for ty in range(0, h, 8):
        for tx in range(0, w, 8):
            hist = {}
            for y in range(ty, min(h, ty + 8)):
                for x in range(tx, tx + 8):
                    c = md(px[x, y])
                    if c != black:
                        hist[c] = hist.get(c, 0) + 1
            tiles.append((tx, ty, hist))

    all_colours = {c for _, _, hs in tiles for c in hs}
    if len(all_colours) <= 15:
        pals = [sorted(all_colours)]
        groups = [list(range(len(tiles)))]
    else:
        # k-means of tiles by colour sets
        rng = random.Random(1)
        cents = [dict(tiles[i][2]) for i in rng.sample(range(len(tiles)), lines)]

        def cost(hist, cent):
            return sum(k for c, k in hist.items() if c not in cent)

        for _ in range(12):
            groups = [[] for _ in range(lines)]
            for i, (_, _, hs) in enumerate(tiles):
                groups[min(range(lines), key=lambda g: cost(hs, cents[g]))].append(i)
            cents = []
            for g in groups:
                cent = {}
                for i in g:
                    for c, k in tiles[i][2].items():
                        cent[c] = cent.get(c, 0) + k
                cents.append(cent)
        pals = []
        for cent in cents:
            items = list(cent.items())
            pals.append(median_cut(items, 15) if len(items) > 15 else sorted(c for c, _ in items))

    pals = [p[:15] for p in pals] + [[] for _ in range(4 - len(pals))]
    out = Image.new("P", (w, height))
    flat = []
    for p in pals:
        line = [black] + p + [black] * (15 - len(p))
        for c in line:
            flat += list(c)
    out.putpalette(flat)
    op = out.load()
    for tx, ty, hist in tiles:
        # the palette line that draws this tile best
        def err(li):
            return sum(min(dist(c, q) for q in [black] + pals[li]) * k for c, k in hist.items()) if pals[li] or not hist else 1 << 60

        li = min(range(4), key=err)
        cache = {}
        for y in range(ty, min(h, ty + 8)):
            for x in range(tx, tx + 8):
                c = md(px[x, y])
                if c not in cache:
                    cache[c] = 0 if c == black else 1 + nearest(c, pals[li]) if pals[li] else 0
                    if cache[c] and dist(c, pals[li][cache[c] - 1]) > dist(c, black):
                        cache[c] = 0
                op[x, y] = li * 16 + cache[c]
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("src", type=Path)
    ap.add_argument("dst", type=Path)
    ap.add_argument("--palettes", type=int, default=3)
    a = ap.parse_args()
    out = convert(Image.open(a.src), a.palettes)
    a.dst.parent.mkdir(parents=True, exist_ok=True)
    out.save(a.dst)
    print(a.dst)


if __name__ == "__main__":
    main()
