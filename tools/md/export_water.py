"""Godot's v2 sea (water.gd) for the Mega Drive: what moves in it, as sprites.

    uv run tools/md/export_water.py 1

The sea itself (its shading, light shafts, weed) is in the captured picture. What swims
in it moves: fish (schools of small ones, medium, big; far ones dark and slow) and rising
bubbles, as water.gd _populate / _draw_life, from a list made here (seeded per screen).
Sprites can't be cut to the water pixel by pixel, so a fish or bubble shows only where
every cell under it is water: Godot's water mask (its md switch --water-mask) per cell.
Fish and bubble tiles are drawn ahead in each screen's picture colours.

Writes md/src/gen/lN_water.c.
"""
import json
import math
import random
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).parent))
from capture_screens import park, GODOT  # noqa: E402
from capture_v2_tiles import lines_of  # noqa: E402
from capture_wrecks import d2  # noqa: E402

TOP = 40
FISH = {
    "small": ["#..###.", ".####e#", "#..ooo."],
    "medium": ["......###.", "#...######", "##.#####e#", "#...oooooo", "......oo.."],
    "big": ["...........#####......", "#.......##########....", "###..##############e##",
            "#.......oooooooooooo..", "...........ooo........"],
}
KINDS = ["small", "medium", "big"]
FISH_COLOURS = [((0x1c, 0x1a, 0x4c), (0x2e, 0x30, 0x6c)), ((0x8a, 0x9c, 0xc8), (0xd8, 0xe4, 0xf0)),
                ((0xd8, 0x80, 0x30), (0xf0, 0xd0, 0x70)), ((0x40, 0x9c, 0x90), (0x9a, 0xd8, 0xc0))]
EYE = (13, 13, 26)
BUBBLE = (191, 224, 255)


def mask_cells(level, screen, tmp):
    inp = tmp / "in.json"
    inp.write_text(json.dumps([[40, 255]]))
    path = tmp / f"mask{screen}.png"
    subprocess.run([str(GODOT), "--path", str(ROOT / "game"), "res://game.tscn", "--",
                    f"--level={level}", f"--screen={screen}", park(level, screen), "--smooth=1", "--no-actors",
                    f"--input={inp}", f"--water-mask={path}"], capture_output=True, check=False)
    im = Image.open(path).convert("RGBA")
    px = im.load()
    rows = []
    for cy in range(20):
        bits = 0
        for cx in range(40):
            if all(px[cx * 8 + x, cy * 8 + y][:3] == (255, 0, 255) and px[cx * 8 + x, cy * 8 + y][3] > 0
                   for y in range(8) for x in range(8)):
                bits |= 1 << cx
        rows.append(bits)
    return rows


def tiles_of(grid, w):
    """a w-tile-wide, 1-tile-tall sprite's tiles (columns are consecutive)"""
    out = []
    for tx in range(w):
        out.append([sum(grid[y][tx * 8 + x] << (28 - 4 * x) for x in range(8)) for y in range(8)])
    return out


def main():
    n = int(sys.argv[1])
    name = f"level{n}"
    boxes = json.loads((ROOT / "game/v2/water.json").read_text()).get(name, {})
    tmp = Path(tempfile.mkdtemp())
    c = ["// made by tools/md/export_water.py: do not edit", "#include <genesis.h>", '#include "../water.h"', ""]
    rows = []
    for s, bl in sorted(((int(k), v) for k, v in boxes.items())):
        deep = []
        for b in bl:
            opt = b[4] if len(b) > 4 and isinstance(b[4], dict) else {}
            bed = b[4] if len(b) > 4 and isinstance(b[4], bool) else opt.get("bed", False)
            if opt.get("kind", "deep") == "deep":
                deep.append((b[0], b[1], b[2], b[3], bed))
        if not deep:
            continue
        cells = mask_cells(n, s, tmp)
        rng = random.Random(4242 + s)
        top = min(b[1] for b in deep)
        bottom = max(b[1] + b[3] for b in deep)
        fish = []
        for _ in range(rng.randint(5, 8)):
            kind = ["small", "small", "small", "medium", "medium", "big"][rng.randrange(6)]
            far = kind == "big" or rng.random() < 0.3
            speed = rng.uniform(0.12, 0.35) * (1 if rng.random() < 0.5 else -1) * (0.5 if far else 1.0)
            fish.append((round(rng.uniform(top + 3, bottom - 6)) + TOP, round(speed * 256), rng.randrange(1024),
                         KINDS.index(kind), 0 if far else rng.randint(1, 3), rng.randrange(600),
                         rng.randint(1, 5) if kind == "small" else 1))
        bubbles = []
        for x, y, w, h, _bed in deep:
            for _ in range(max(1, w // 50)):
                bubbles.append((round(rng.uniform(x + 2, x + w - 2)), y + h + TOP, y + TOP, rng.randrange(1024),
                                round(rng.uniform(0.25, 0.5) * 256)))
        # tiles in the picture's colours: the line with the fish best
        lines = lines_of(Image.open(ROOT / "md/res" / name / f"s{s}_v2.png"))
        best = None
        for li in range(3):
            pal = lines[li]
            near = lambda col: min(range(1, 16), key=lambda i: d2(pal[i], col))
            err = sum(d2(pal[near(col)], col) for pair in FISH_COLOURS for col in pair)
            if best is None or err < best[0]:
                best = (err, li, near)
        _, li, near = best
        tiles = []
        for ci, (body, belly) in enumerate(FISH_COLOURS):
            for kind in KINDS:
                shape = FISH[kind]
                sw = (len(shape[0]) + 7) // 8
                grid = [[0] * (sw * 8) for _ in range(8)]
                for y, line in enumerate(shape):
                    for x, ch in enumerate(line):
                        if ch != ".":
                            grid[y][x] = near(EYE if ch == "e" else belly if ch == "o" else body)
                tiles += tiles_of(grid, sw)
        # the bubbles: the line with their pale blue best (they may differ from the fish's)
        bl = min(range(3), key=lambda l: min(d2(lines[l][i], BUBBLE) for i in range(1, 16)))
        b = min(range(1, 16), key=lambda i: d2(lines[bl][i], BUBBLE))
        dot = [[0] * 8 for _ in range(8)]
        dot[1][1] = b
        ring = [[0] * 8 for _ in range(8)]
        for dx, dy in ((0, 1), (2, 1), (1, 0), (1, 2)):
            ring[dy][dx] = b
        tiles += tiles_of(dot, 1) + tiles_of(ring, 1)
        c.append(f"static const u32 w{s}_tiles[] = {{")
        c += ["    " + ", ".join(f"0x{v:08X}" for v in t) + "," for t in tiles]
        c.append("};")
        c.append(f"static const u32 w{s}_cells[20][2] = {{{', '.join(f'{{0x{r & 0xFFFFFFFF:08X}, 0x{r >> 32:02X}}}' for r in cells)}}};")
        c.append(f"static const WaterFish w{s}_fish[] = {{{', '.join('{' + ', '.join(map(str, f)) + '}' for f in fish)}}};")
        c.append(f"static const WaterBubble w{s}_bubbles[] = {{{', '.join('{' + ', '.join(map(str, b)) + '}' for b in bubbles)}}};")
        rows.append(f"    {{{s}, {li}, {bl}, w{s}_tiles, {len(tiles)}, w{s}_cells, w{s}_fish, {len(fish)}, w{s}_bubbles, {len(bubbles)}}},")
        print(f"screen {s}: {len(fish)} fish, {len(bubbles)} bubble columns, line {li}, "
              f"{sum(bin(r).count('1') for r in cells)} water cells")
    c.append(f"const Water l{n}_water[] = {{")
    c += rows or ["    {0xFFFF}"]
    c.append("};")
    c.append(f"const u16 l{n}_water_count = {len(rows)};")
    (ROOT / "md/src/gen" / f"l{n}_water.c").write_text("\n".join(c) + "\n")


if __name__ == "__main__":
    main()
