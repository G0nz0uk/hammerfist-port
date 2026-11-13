"""v2 effects' sprite tiles for the Mega Drive: fireballs, sparks, smoke, flames.

    uv run tools/md/make_fx.py [--sheet=out.png]

Drawn the way Godot's v2 draws them (blasts.gd: the fireball's ragged, dithered ball
cooling from white through yellow and orange to red and breaking up; debris.gd: tongues
of flame), but ahead of time: a fireball is 7 frames (the flash, then one per 4 game frames),
32x32 (big) or 16x16 (small). Colours are palette line 3's slots 7-13 (FIRE below).
Writes md/src/gen/fx_tiles.c. Mega Drive sprite tiles go down each column first.
"""
import argparse
import math
import random
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]

# palette line 3, slots 7-15 (1-6 are the player's)
FIRE = [
    (1.0, 1.0, 0.95),    # 7 white (the flash, white-hot)
    (1.0, 0.9, 0.42),    # 8 yellow
    (1.0, 0.6, 0.15),    # 9 orange
    (0.88, 0.28, 0.07),  # 10 red-orange
    (0.5, 0.14, 0.06),   # 11 dark red
    (0.22, 0.1, 0.07),   # 12 soot
    (0.34, 0.33, 0.31),  # 13 smoke
]
# (14 and 15 are shadow/highlight's: a sprite pixel in line 3 colour 15 darkens what is
# under it to half, 14 lightens it; white-hot is white, dark smoke is soot)
WHITE, YELLOW, ORANGE, RED, DARK, SOOT, SMOKE = range(7, 14)
HOT, DSMOKE = WHITE, SOOT
BALL_LIFE = 28
BALL_FRAMES = 7
TIMES = [0, 3, 7, 11, 15, 19, 23]   # the ages drawn: the flash 2 frames, then each 4 (fx.c)
M4 = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]


def bayer(x, y):
    return (M4[(y & 3) * 4 + (x & 3)] + 0.5) / 16.0


def noise(x, y):
    n = (x * 374761393 + y * 668265263) & 0x7fffffff
    n = ((n ^ (n >> 13)) * 1274126177) & 0x7fffffff
    return (n % 1000) / 1000.0


def ball(size, radius, t, seed):
    """blasts.gd's fireball at age t (plus its flash in the first frames): size x size indexes."""
    px = [[0] * size for _ in range(size)]
    c = size / 2 - 0.5
    r = radius * (0.4 + 0.6 * (1.0 - math.exp(-t / 3.5)))
    heat = max(0.0, min(1.0, 1.0 - t / BALL_LIFE))
    for y in range(size):
        for x in range(size):
            dx, dy = x - c, y - c
            n = noise(int(dx) + seed, int(dy) + (t >> 1))
            d = math.hypot(dx, dy * 1.1) / (r * (0.72 + 0.45 * n))
            if d > 1.0:
                continue
            hot = heat * (1.15 - d * 0.75) + 0.12 * n - 0.05 * dy / r
            if hot < 0.1 + bayer(x, y) * 0.25:
                continue
            k = SOOT
            if hot > 0.85:
                k = HOT
            elif hot > 0.68:
                k = YELLOW
            elif hot > 0.5:
                k = ORANGE
            elif hot > 0.34:
                k = RED
            elif hot > 0.22:
                k = DARK
            px[y][x] = k
    if t == 0:                                  # the flash: a white-hot core, ragged
        for y in range(size):
            for x in range(size):
                d = math.hypot(x - c, y - c) / (radius * 0.75)
                if d <= 1.0 and (1.0 - d) * 2.2 >= bayer(x, y):
                    px[y][x] = WHITE if d < 0.6 else HOT
    return px


def flame(rng):
    """debris.gd's small fire: tongues side by side, an 8x16 frame."""
    px = [[0] * 8 for _ in range(16)]
    width = 3
    for x in range(-width, width + 1):
        middle = 1.0 - abs(x) / (width + 1.0)
        tall = int(2 + 9 * middle * rng.uniform(0.35, 1.0) + rng.random() * 2)
        lift = int((1 - middle) ** 2 * 2 + rng.random() * 1.5)
        for row in range(lift, tall):
            t = row / max(tall, 1)
            k = RED
            if row > lift and t < 0.08 + 0.3 * middle and abs(x) < width * 0.6:
                k = YELLOW
            elif t < 0.6:
                k = ORANGE
            elif t > 0.85:
                k = DARK
            if row == lift and rng.random() < 0.5:
                k = DARK
            px[15 - row][x + 3] = k
    return px


SPLASH_LIFE = 16
SPLASH_TIMES = [1, 4, 8, 12]                # the ages drawn (fx.c: a frame each 4 game frames)


def splash(size, s, t, seed):
    """blasts.gd's splash (people's blood, gore()): a lumpy dithered blob swelling and tearing
    into holes as it thins, its edge darker, wet glints. Blood: DARK, its edge SOOT, glints
    RED (the nearest of the effects' colours to Godot's GORE)."""
    px = [[0] * size for _ in range(size)]
    c = size / 2 - 0.5
    r = s * (0.4 + 0.8 * (1.0 - math.exp(-t / 3.0)))
    life = t / SPLASH_LIFE
    for y in range(size):
        for x in range(size):
            dx, dy = round(x - c), round(y - c)
            n = noise(dx + seed, dy + (t >> 2))
            d = math.hypot(dx, dy) / (r * (0.6 + 0.6 * n))
            if d > 1.0:
                continue
            thick = (1.0 - life) * (1.1 - d * 0.5) + 0.15 * n
            if thick < 0.15 + bayer(x, y) * 0.3:
                continue
            k = DARK if d < 0.7 else SOOT
            if n > 0.94 and d < 0.5:
                k = RED
            px[y][x] = k
    return px


def puff(dense):
    px = [[0] * 8 for _ in range(8)]
    for y in range(8):
        for x in range(8):
            d = math.hypot(x - 3.5, y - 3.5) / 3.8
            if d <= 1.0 and (1 - d) * (1.5 if dense else 0.8) >= bayer(x, y):
                px[y][x] = SMOKE if y < 4 or not dense else DSMOKE
    return px


def star(big):
    px = [[0] * 8 for _ in range(8)]
    arms = 3 if big else 2
    for k in range(-arms, arms + 1):
        px[3][3 + k] = px[3 + k][3] = YELLOW if abs(k) > 1 else HOT
    px[3][3] = WHITE
    if big:
        for k in (-1, 1):
            px[3 + k][3 + k] = px[3 + k][3 - k] = YELLOW
    return px


def dot(colour, size):
    px = [[0] * 8 for _ in range(8)]
    for y in range(size):
        for x in range(size):
            px[y][x] = colour
    return px


def tiles_of(px, w, h):
    """A w x h cell sprite's tiles, column by column: lists of 8 u32 rows."""
    out = []
    for cx in range(w):
        for cy in range(h):
            out.append([sum(px[cy * 8 + y][cx * 8 + x] << (28 - 4 * x) for x in range(8)) for y in range(8)])
    return out


def nine_bit(c):
    v = [min(7, int(round(ch * 7))) for ch in c]
    return v[0] << 1 | v[1] << 5 | v[2] << 9


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--sheet", type=Path)
    a = ap.parse_args()
    rng = random.Random(7)
    groups = []                                  # (name, [pixel grids], w, h)
    groups.append(("big", [ball(32, 13.0, t, 211) for t in TIMES], 4, 4))
    groups.append(("small", [ball(16, 6.5, t, 97) for t in TIMES], 2, 2))
    groups.append(("dot2", [dot(k, 2) for k in range(1, 16)], 1, 1))
    groups.append(("dot1", [dot(k, 1) for k in range(7, 14)], 1, 1))
    groups.append(("puff", [puff(True), puff(False)], 1, 1))
    groups.append(("star", [star(True), star(False)], 1, 1))
    groups.append(("flame", [flame(rng) for _ in range(4)], 1, 2))
    groups.append(("splash", [splash(32, 11.0, t, 331) for t in SPLASH_TIMES], 4, 4))
    c = ["// made by tools/md/make_fx.py: do not edit", "#include <genesis.h>", ""]
    c.append(f"const u16 fx_palette[{len(FIRE)}] = {{" + ", ".join(f"0x{nine_bit(col):03X}" for col in FIRE) + "};")
    for name, frames, w, h in groups:
        rows = []
        for f in frames:
            big = [[0] * (w * 8) for _ in range(h * 8)]
            for y in range(len(f)):
                for x in range(len(f[0])):
                    big[y][x] = f[y][x]
            for t in tiles_of(big, w, h):
                rows.append("    " + ", ".join(f"0x{v:08X}" for v in t) + ",")
        c.append(f"const u32 fx_{name}[] = {{  // {len(frames)} frames of {w}x{h} tiles")
        c += rows
        c.append("};")
    (ROOT / "md/src/gen/fx_tiles.c").write_text("\n".join(c) + "\n")
    if a.sheet:
        pal = [(0, 0, 0)] * 7 + [tuple(int(v * 255) for v in col) for col in FIRE]
        sheet = Image.new("RGB", (8 * 34, len(groups) * 34), (40, 60, 90))
        for gi, (name, frames, w, h) in enumerate(groups):
            for fi, f in enumerate(frames[:8]):
                for y in range(len(f)):
                    for x in range(len(f[0])):
                        if f[y][x]:
                            sheet.putpixel((fi * 34 + x, gi * 34 + y), pal[f[y][x]] if f[y][x] >= 7 else (200, 200, 200))
        sheet.resize((sheet.width * 3, sheet.height * 3), Image.NEAREST).save(a.sheet)
    print("tiles:", {n: len(f) * w * h for n, f, w, h in groups})


if __name__ == "__main__":
    main()
