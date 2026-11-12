"""The v2 look's live computer screens (and status bar) for the Mega Drive, from Godot.

    uv run tools/md/capture_displays.py 1 [--screens=0,1]

Godot's v2 (displays.gd, v2/displays.json) draws the scenery's computer screens alive:
scrolling text, meters, radar sweeps, traces. Drawing them on the 68000 would cost too
much, so they are played back: Godot plays each screen (--md-capture) and every 2nd
frame from START on (SAMPLES of them: a loop) the cells under its displays are cut out
and turned into Mega Drive tiles in the picture's own palette line for that cell. Each
distinct tile is kept once; per sample, each cell's tile.

Writes md/src/gen/lN_displays.c: per screen, its cells (cell, palette line), the tiles,
and each sample's tiles side by side. The ROM gives the cells tiles of their own in VRAM,
side by side, and copies in each sample with one DMA.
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
from capture_v2_tiles import START, lines_of, shrink  # noqa: E402
from to_md_image import dist, md  # noqa: E402

SAMPLES = 48
STEP = 2
TOP = 40


def quantise_in(cell, pal):
    out = []
    for c in cell.getdata():
        c = md(c)
        if c == (0, 0, 0):
            out.append(0)
            continue
        k = min(range(1, 16), key=lambda i: dist(c, pal[i]))
        out.append(0 if dist(c, (0, 0, 0)) < dist(c, pal[k]) else k)
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("level", type=int)
    ap.add_argument("--screens", default="")
    a = ap.parse_args()
    n = a.level
    name = f"level{n}"
    lj = json.loads((ROOT / "game/levels" / name / "level.json").read_text())
    faces = json.loads((ROOT / "game/v2/displays.json").read_text()).get(name, {})
    res = ROOT / "md/res" / name
    screens = [int(v) for v in a.screens.split(",")] if a.screens else list(range(len(lj["screens"])))
    out = ["// made by tools/md/capture_displays.py: do not edit", "#include <genesis.h>", '#include "../displays.h"', ""]
    rows = []
    for s in screens:
        gfx = lj["screens"][s]["gfx_set"]
        tmp = Path(tempfile.mkdtemp())
        frames = START + SAMPLES * STEP + 2
        inp = tmp / "in.json"
        inp.write_text(json.dumps([[frames, 255]]))
        log = tmp / "log.json"
        shots = tmp / "shots"
        subprocess.run([str(GODOT), "--path", str(ROOT / "game"), "res://game.tscn", "--",
                        f"--level={n}", f"--screen={s}", park(n, s), "--smooth=1", "--crt=0", "--no-actors", "--md-capture",
                        f"--input={inp}", f"--shots={shots}", "--shot-every=1", f"--map-log={log}"],
                       capture_output=True, check=False)
        by_frame = {e["f"]: e["tiles"] for e in json.loads(log.read_text()) if e["screen"] == s}
        base = by_frame[START]
        # the cells under displays on the picture's map tiles
        cells = set()
        for ti, tile in enumerate(base):
            key = f"{tile}@{gfx}" if gfx else str(tile)
            for f in faces.get(key, []):
                x0, y0, x1, y1 = f[0], f[1], f[2], f[3]
                px, py = (ti % 10) * 32, TOP + (ti // 10) * 32
                for cy in range((py + y0) // 8, (py + y1 - 1) // 8 + 1):
                    for cx in range((px + x0) // 8, (px + x1 - 1) // 8 + 1):
                        cells.add(cy * 40 + cx)
        # and the status bar's cells that move in Godot's v2 (the flame, the hammer, the
        # faces' eyes, the monster's pupils, its colour cycles)
        imgs = [shrink(Image.open(shots / f"f{START + k * STEP:04d}.png")) for k in range(SAMPLES)]
        for cy in range(5):
            for cx in range(40):
                box = (cx * 8, cy * 8, cx * 8 + 8, cy * 8 + 8)
                first = imgs[0].crop(box).tobytes()
                if any(im.crop(box).tobytes() != first for im in imgs[1:]):
                    cells.add(cy * 40 + cx)
        if not cells:
            shutil.rmtree(tmp, ignore_errors=True)
            continue
        cells = sorted(cells)
        pic = Image.open(res / f"s{s}_v2.png")
        lines = lines_of(pic)
        ppx = pic.load()

        def line_of(cell):
            cx, cy = cell % 40 * 8, cell // 40 * 8
            for y in range(8):
                for x in range(8):
                    if ppx[cx + x, cy + y]:
                        return ppx[cx + x, cy + y] // 16
            return 0

        cline = {c: line_of(c) for c in cells}
        tiles, index, samples = [], {}, []
        for k in range(SAMPLES):
            img = imgs[k]
            row = []
            for c in cells:
                box = (c % 40 * 8, c // 40 * 8, c % 40 * 8 + 8, c // 40 * 8 + 8)
                idx = tuple(quantise_in(img.crop(box), lines[cline[c]]))
                if idx not in index:
                    index[idx] = len(tiles)
                    tiles.append(idx)
                row.append(index[idx])
            samples.append(row)
        out.append(f"static const u16 d{s}_cells[] = {{{', '.join(f'{c}, {cline[c]}' for c in cells)}}};")
        # each sample whole (all the cells' tiles side by side): one DMA a sample
        out.append(f"static const u32 d{s}_frames[] = {{")
        for row in samples:
            for t in row:
                idx = tiles[t]
                out.append("    " + ", ".join(f"0x{sum(idx[y * 8 + x] << (28 - 4 * x) for x in range(8)):08X}" for y in range(8)) + ",")
        out.append("};")
        rows.append(f"    {{{s}, {len(cells)}, d{s}_cells, d{s}_frames}},")
        print(f"screen {s}: {len(cells)} cells, {len(tiles)} tiles over {SAMPLES} samples")
        shutil.rmtree(tmp, ignore_errors=True)
    out.append(f"const Displays l{n}_displays[] = {{")
    out += rows or ["    {0xFFFF}"]
    out.append("};")
    out.append(f"const u16 l{n}_display_count = {len(rows)};")
    out.append(f"const u16 l{n}_display_samples = {SAMPLES}, l{n}_display_step = {STEP};")
    (ROOT / "md/src/gen" / f"l{n}_displays.c").write_text("\n".join(out) + "\n")


if __name__ == "__main__":
    main()
