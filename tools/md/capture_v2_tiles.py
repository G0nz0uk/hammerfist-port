"""v2 look for the Mega Drive: each screen's picture with its glows, and the v2 drawing of
every map tile that changes on it (animations), captured from the Godot v2 build.

    uv run tools/md/capture_v2_tiles.py 1 [--screens=0,1] [--frames=400]

For each screen, Godot plays FRAMES idle frames with --map-log (game.gd, md only), saving a
shot every frame. Frame START's shot (after the fade-in) is the screen's picture; the map
tiles on screen then are its "base". Every (place, tile) seen later that differs from the
base is cut out of the last frame of its longest step (Godot's in-betweens show over the
first half of a step) as a 32x32 square and turned into Mega Drive tiles in the picture's own
palette lines (no new colours).

Writes md/res/levelN/sS_v2.png (the picture, for rescomp) and md/src/gen/lN_v2tiles_S.c:
the base tiles, the variant tiles' pixels and, per variant, its place, tile and 16 map
entries (palette line << 13 | tile index from 0).
"""
import argparse
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).parent))
from capture_screens import park, GODOT  # noqa: E402
from to_md_image import convert, dist, md  # noqa: E402

START = 120


def shrink(big: Image.Image) -> Image.Image:
    big = big.convert("RGB")
    sx, sy = big.width // 320, big.height // 200
    small = Image.new("RGB", (320, 200))
    px, bp = small.load(), big.load()
    for y in range(200):
        for x in range(320):
            px[x, y] = bp[x * sx + sx // 2, y * sy + sy // 2]
    return small


def lines_of(pimg: Image.Image):
    pal = pimg.getpalette()[:64 * 3]
    return [[tuple(pal[(l * 16 + i) * 3:(l * 16 + i) * 3 + 3]) for i in range(16)] for l in range(4)]


def quantise_cell(cell: Image.Image, lines):
    """An 8x8 RGB cell in the best palette line: (line, 64 indexes)."""
    px = [md(c) for c in cell.getdata()]
    best = None
    for li in range(3):
        pal = lines[li]
        idx, err = [], 0
        for c in px:
            if c == (0, 0, 0):
                idx.append(0)
                continue
            k = min(range(1, 16), key=lambda i: dist(c, pal[i]))
            e = dist(c, pal[k])
            if dist(c, (0, 0, 0)) < e:
                k, e = 0, dist(c, (0, 0, 0))
            idx.append(k)
            err += e
        if best is None or err < best[0]:
            best = (err, li, idx)
    return best[1], best[2]


def capture(level: int, screen: int, frames: int, tmp: Path):
    inp = tmp / "in.json"
    inp.write_text(json.dumps([[frames, 255]]))
    log = tmp / "log.json"
    shots = tmp / "shots"
    subprocess.run([str(GODOT), "--path", str(ROOT / "game"), "res://game.tscn", "--",
                    f"--level={level}", f"--screen={screen}", park(level, screen), "--smooth=1", "--crt=0", "--no-actors", "--md-capture",
                    f"--input={inp}", f"--shots={shots}", "--shot-every=1", f"--map-log={log}"],
                   capture_output=True, check=False)
    return json.loads(log.read_text()), shots


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("level", type=int)
    ap.add_argument("--screens", default="")
    ap.add_argument("--frames", type=int, default=400)
    a = ap.parse_args()
    n = a.level
    lj = json.loads((ROOT / "game/levels" / f"level{n}" / "level.json").read_text())
    screens = [int(v) for v in a.screens.split(",")] if a.screens else list(range(len(lj["screens"])))
    res = ROOT / "md/res" / f"level{n}"
    gen = ROOT / "md/src/gen"
    for s in screens:
        tmp = Path(tempfile.mkdtemp())
        log, shots = capture(n, s, a.frames, tmp)
        by_frame = {e["f"]: e["tiles"] for e in log if e["screen"] == s}
        pic = shrink(Image.open(shots / f"f{START:04d}.png"))
        base = by_frame[START]
        pimg = convert(pic)
        pimg.save(res / f"s{s}_v2.png")
        lines = lines_of(pimg)
        # variants
        # each (place, tile) as it looks at the end of a step it holds (Godot's in-betweens
        # show over the first half of a step: its last frame is the tile's own look)
        seen, best = {}, {}
        frames = sorted(by_frame)
        for f in frames:
            if f <= START or f - 1 not in by_frame or f + 1 not in by_frame:
                continue
            t, tb, ta = by_frame[f], by_frame[f - 1], by_frame[f + 1]
            for ti in range(50):
                tile = t[ti]
                if tile == base[ti] or tb[ti] != tile or ta[ti] == tile:
                    continue                      # (not the last frame of a step)
                run = 1
                while f - run in by_frame and by_frame[f - run][ti] == tile:
                    run += 1
                if run > best.get((ti, tile), 0):
                    best[(ti, tile)] = run
                    seen[(ti, tile)] = f
        for key, f in list(seen.items()):
            ti = key[0]
            img = shrink(Image.open(shots / f"f{f:04d}.png"))
            x0, y0 = (ti % 10) * 32, 40 + (ti // 10) * 32
            seen[key] = img.crop((x0, y0, x0 + 32, y0 + 32))
        tiles, index, variants = [], {}, []
        for (ti, tile), sq in sorted(seen.items()):
            entries = []
            for cy in range(4):
                for cx in range(4):
                    li, idx = quantise_cell(sq.crop((cx * 8, cy * 8, cx * 8 + 8, cy * 8 + 8)), lines)
                    key = tuple(idx)
                    if key not in index:
                        index[key] = len(tiles)
                        tiles.append(idx)
                    entries.append((li << 13) | index[key])
            variants.append((ti, tile, entries))
        c = ["// made by tools/md/capture_v2_tiles.py: do not edit", "#include <genesis.h>", '#include "../screens.h"', ""]
        c.append(f"static const u16 base[50] = {{{', '.join(map(str, base))}}};")
        c.append(f"static const u32 tiles[] = {{")
        for idx in tiles:
            words = [sum(idx[y * 8 + x] << (28 - 4 * x) for x in range(8)) for y in range(8)]
            c.append("    " + ", ".join(f"0x{w:08X}" for w in words) + ",")
        if not tiles:
            c.append("    0")
        c.append("};")
        c.append("static const V2Variant variants[] = {")
        for ti, tile, entries in variants:
            c.append(f"    {{{ti}, {tile}, {{{', '.join(map(str, entries))}}}}},")
        if not variants:
            c.append("    {0}")
        c.append("};")
        c.append(f"const V2Tiles l{n}s{s}_v2tiles = {{base, tiles, {len(tiles)}, variants, {len(variants)}}};")
        (gen / f"l{n}_v2tiles_{s}.c").write_text("\n".join(c) + "\n")
        print(f"screen {s}: {len(variants)} variants, {len(tiles)} tiles")
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    main()
