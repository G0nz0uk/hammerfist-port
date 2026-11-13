"""The v2 look's wrecked engines for the Mega Drive, captured from Godot.

    uv run tools/md/capture_wrecks.py 1

Godot's v2 lets the player wreck a screen's engine (arcs.gd, arcs.json "engines"): its
lamps go out, it is scorched and holed, a pipe snaps. For each such screen Godot is run
twice with --md-capture (no moving parts), once with --wreck-engine; every cell in or
near the engine's box that differs is cut out of the wrecked shot and turned into Mega
Drive tiles in the picture's own palette lines (md/res/levelN/sS_v2.png). The ROM puts
them in place when the engine is wrecked.

Also writes the engines' data (box, hits, reach, lamps) and the arcs' bolts and pipes'
pulses (arcs.json, and each arc tile's bolts from Godot's --arc-log) to
md/src/gen/lN_arcs.c.
"""
import argparse
import json
import math
import random
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).parent))
from capture_screens import park, GODOT  # noqa: E402
from capture_v2_tiles import lines_of, quantise_cell, shrink  # noqa: E402

FRAME = 120
SHAPES = 8          # bolt shapes drawn ahead per bolt (the ROM picks one at random)
COLOURS = [(0.75, 0.85, 1.0), (0.55, 0.9, 1.0), (0.75, 0.6, 1.0), (1.0, 0.6, 0.9), (1.0, 0.95, 0.55), (0.65, 1.0, 0.7)]


def nine(c):
    """an 0-1 colour as the Mega Drive shows it (0-255 a channel)"""
    return tuple(round(round(v * 7) * 255 / 7) for v in c)


def d2(a, b):
    return 2 * (a[0] - b[0]) ** 2 + 4 * (a[1] - b[1]) ** 2 + 3 * (a[2] - b[2]) ** 2


def bolt_colours(lines):
    """the palette line that has the bolts' colours best: (line, light[6], colour[6], shadow)"""
    best = None
    for li in range(3):
        pal = lines[li]
        near = lambda c: min(range(1, 16), key=lambda i: d2(pal[i], c))
        light = [near(nine(tuple(v + (1 - v) / 2 for v in c))) for c in COLOURS]
        col = [near(nine(c)) for c in COLOURS]
        err = sum(d2(pal[light[k]], nine(tuple(v + (1 - v) / 2 for v in COLOURS[k]))) + d2(pal[col[k]], nine(COLOURS[k])) for k in range(6))
        shadow = min(range(1, 16), key=lambda i: sum(pal[i]))
        if best is None or err < best[0]:
            best = (err, li, light, col, shadow)
    return best[1:]


def bolt_shape(path, rng):
    """arcs.gd _shape: [points], fork or None, colour number"""
    n = len(path)
    keep = max(min(3, n), min(n, round(n * rng.uniform(0.5, 1.0))))
    pts = []
    for i in range(keep):
        x, y = path[i]
        if 0 < i < keep - 1 and rng.random() < 0.3:
            x += rng.randint(-1, 1)
            y += rng.randint(-1, 1)
        pts.append((x, y))
    if keep == n and n > 1 and rng.random() < 0.5:
        dx, dy = path[-1][0] - path[0][0], path[-1][1] - path[0][1]
        ln = math.hypot(dx, dy) or 1
        ux, uy = dx / ln, dy / ln
        for _ in range(rng.randint(1, max(1, n // 2))):
            side = rng.randint(-1, 1)
            px, py = pts[-1]
            pts.append((math.floor(px + ux * 2 - uy * side), math.floor(py + uy * 2 + ux * side)))
    fork = None
    if rng.random() < 0.35 and len(pts) > 4:
        fx, fy = pts[rng.randint(1, len(pts) - 2)]
        dx, dy = pts[-1][0] - pts[0][0], pts[-1][1] - pts[0][1]
        a = math.atan2(dy, dx) + rng.uniform(-1.6, 1.6)
        r = rng.uniform(3, 5)
        fork = [(fx, fy), (round(fx + math.cos(a) * r), round(fy + math.sin(a) * r))]
    return pts, fork, rng.randrange(6)


def draw_line(px, a, b, c):
    (x0, y0), (x1, y1) = a, b
    dx, dy = abs(x1 - x0), abs(y1 - y0)
    sx, sy = (1 if x0 < x1 else -1), (1 if y0 < y1 else -1)
    err = dx - dy
    while True:
        if 0 <= x0 < 16 and 0 <= y0 < 16:
            px[y0][x0] = c
        if (x0, y0) == (x1, y1):
            return
        e2 = 2 * err
        if e2 > -dy:
            err -= dy
            x0 += sx
        if e2 < dx:
            err += dx
            y0 += sy


def bolt_tiles(path, colours, rng):
    """SHAPES shapes of one bolt, each a 16x16 sprite (2x2 tiles, down each column first),
    its top left 4 pixels up and left of the bolt's points"""
    _li, light, col, shadow = colours
    ox, oy = min(p[0] for p in path) - 4, min(p[1] for p in path) - 4
    out = []
    for _ in range(SHAPES):
        pts, fork, k = bolt_shape(path, rng)
        px = [[0] * 16 for _ in range(16)]
        q = [(x - ox, y - oy) for x, y in pts]
        for i in range(1, len(q)):                     # its shadow, 2 down and right
            draw_line(px, (q[i - 1][0] + 2, q[i - 1][1] + 2), (q[i][0] + 2, q[i][1] + 2), shadow)
        for i in range(1, len(q)):
            draw_line(px, q[i - 1], q[i], light[k])
        if fork:
            draw_line(px, (fork[0][0] - ox, fork[0][1] - oy), (fork[1][0] - ox, fork[1][1] - oy), col[k])
        for tx in range(2):
            for ty in range(2):
                out.append([sum(px[ty * 8 + y][tx * 8 + x] << (28 - 4 * x) for x in range(8)) for y in range(8)])
    return out


def screen_tiles(n, s):
    """the map tiles screen s shows: its picture's and its captured animations'"""
    t = (ROOT / "md/src/gen" / f"l{n}_v2tiles_{s}.c").read_text()
    base = [int(v) for v in re.search(r"base\[50\][^{]*\{([^}]*)\}", t).group(1).split(",")]
    var = [int(m) for m in re.findall(r"^\s*\{\d+, (\d+), \{", t, re.M)]
    return set(base) | set(var)
TOP = 40            # the playfield's top on screen (arcs.gd's coordinates are below it)


def shot(level, screen, extra, tmp: Path, frames=FRAME + 2):
    inp = tmp / "in.json"
    inp.write_text(json.dumps([[frames, 255]]))
    out = tmp / ("shots" + "_".join(extra).replace("=", "").replace("-", ""))
    subprocess.run([str(GODOT), "--path", str(ROOT / "game"), "res://game.tscn", "--",
                    f"--level={level}", f"--screen={screen}", park(level, screen), "--smooth=1", "--crt=0", "--no-actors",
                    "--md-capture", f"--input={inp}", f"--shots={out}", "--shot-every=1", *extra],
                   capture_output=True, check=False)
    return shrink(Image.open(out / f"f{FRAME:04d}.png"))


def arc_log(level, tmp: Path):
    """Each arc tile's bolts, from Godot playing every screen with arcs a while."""
    inp = tmp / "in.json"
    inp.write_text(json.dumps([[400, 255]]))
    log = tmp / "arcs.json"
    subprocess.run([str(GODOT), "--headless", "--path", str(ROOT / "game"), "res://game.tscn", "--",
                    f"--level={level}", "--screen=0", "--smooth=1", "--no-actors", "--md-capture",
                    f"--input={inp}", f"--arc-log={log}"], capture_output=True, check=False)
    return json.loads(log.read_text()) if log.exists() else {}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("level", type=int)
    a = ap.parse_args()
    n = a.level
    name = f"level{n}"
    arcs = json.loads((ROOT / "game/v2/arcs.json").read_text())
    engines = {int(k): v for k, v in arcs.get("engines", {}).get(name, {}).items()}
    pipes = {int(k): v for k, v in arcs.get("pulses", {}).get(name, {}).items()}
    res = ROOT / "md/res" / name
    c = ["// made by tools/md/capture_wrecks.py: do not edit", "#include <genesis.h>", '#include "../arcs.h"', ""]
    tmp = Path(tempfile.mkdtemp())
    eng_rows = []
    for s, e in sorted(engines.items()):
        plain = shot(n, s, [], tmp)
        wrecked = shot(n, s, [f"--wreck-engine={s}"], tmp)
        lines = lines_of(Image.open(res / f"s{s}_v2.png"))
        x0, y0, x1, y1 = e["box"]
        # cells near the box (the pipe's break may be just outside it)
        cx0, cy0 = max(0, (x0 - 8) // 8), max(5, (y0 + TOP - 8) // 8)
        cx1, cy1 = min(39, (x1 + 8) // 8), min(24, (y1 + TOP + 8) // 8)
        tiles, index, cells = [], {}, []
        for cy in range(cy0, cy1 + 1):
            for cx in range(cx0, cx1 + 1):
                box = (cx * 8, cy * 8, cx * 8 + 8, cy * 8 + 8)
                p, w = plain.crop(box), wrecked.crop(box)
                if list(p.getdata()) == list(w.getdata()):
                    continue
                li, idx = quantise_cell(w, lines)
                key = tuple(idx)
                if key not in index:
                    index[key] = len(tiles)
                    tiles.append(idx)
                cells.append((cy * 40 + cx, (li << 13) | index[key]))
        c.append(f"static const u32 wreck{s}_tiles[] = {{")
        for idx in tiles:
            words = [sum(idx[y * 8 + x] << (28 - 4 * x) for x in range(8)) for y in range(8)]
            c.append("    " + ", ".join(f"0x{v:08X}" for v in words) + ",")
        c.append("};")
        c.append(f"static const u16 wreck{s}_cells[] = {{{', '.join(str(v) for cell in cells for v in cell)}}};")
        lamps = ", ".join(f"{{{l[0]}, {l[1] + TOP}}}" for l in e.get("lamps", []))
        c.append(f"static const ArcPoint engine{s}_lamps[] = {{{lamps}}};")
        eng_rows.append(f"    {{{s}, {{{x0}, {y0 + TOP}, {x1}, {y1 + TOP}}}, {e.get('underside', y1) + TOP}, {e.get('hits', 3)}, {e.get('reach', 0)}, "
                        f"{e.get('pipe_break', -1) + TOP if 'pipe_break' in e else -1}, "
                        f"engine{s}_lamps, {len(e.get('lamps', []))}, wreck{s}_tiles, {len(tiles)}, wreck{s}_cells, {len(cells)}}},")
        print(f"screen {s}: engine wreck {len(cells)} cells, {len(tiles)} tiles")
    c.append(f"const Engine l{n}_engines[] = {{")
    c += eng_rows or ["    {0}"]
    c.append("};")
    c.append(f"const u16 l{n}_engine_count = {len(eng_rows)};")
    # pipes' pulses
    rows = [f"    {{{s}, {p[0]}, {p[1] + TOP}, {p[2] + TOP}}}," for s, ps in sorted(pipes.items()) for p in ps]
    c.append(f"const ArcPipe l{n}_pipes[] = {{")
    c += rows or ["    {0}"]
    c.append("};")
    c.append(f"const u16 l{n}_pipe_count = {len(rows)};")
    # arcs: tile -> bolts (points in the tile, one per C64 pixel)
    log = arc_log(n, tmp)
    pts, bolts, tiles_rows = [], [], []
    for tile in sorted(log, key=int):
        first = len(bolts)
        for path, _colour in log[tile]:
            q = [(int(path[i]), int(path[i + 1])) for i in range(0, len(path), 2)]
            bolts.append(f"    {{{len(pts)}, {len(q)}}},")
            pts += q
        tiles_rows.append(f"    {{{tile}, {first}, {len(bolts) - first}}},")
    c.append(f"static const ArcPoint arc_points[] = {{{', '.join(f'{{{x}, {y}}}' for x, y in pts) or '{0}'}}};")
    c.append(f"static const ArcBolt arc_bolts[] = {{")
    c += bolts or ["    {0}"]
    c.append("};")
    c.append(f"static const ArcTile arc_tiles[] = {{")
    c += tiles_rows or ["    {0}"]
    c.append("};")
    # each screen with arcs: every bolt's shapes, drawn ahead in that screen's colours
    lj = json.loads((ROOT / "game/levels" / name / "level.json").read_text())
    rng = random.Random(1)
    paths = []
    for tile in sorted(log, key=int):
        for path, _colour in log[tile]:
            paths.append([(int(path[i]), int(path[i + 1])) for i in range(0, len(path), 2)])
    sets = []
    for s in range(len(lj["screens"])):
        if not any(int(t) in screen_tiles(n, s) for t in log):
            continue
        colours = bolt_colours(lines_of(Image.open(res / f"s{s}_v2.png")))
        tiles = [t for p in paths for t in bolt_tiles(p, colours, rng)]
        c.append(f"static const u32 arc_shapes{s}[] = {{")
        for t in tiles:
            c.append("    " + ", ".join(f"0x{v:08X}" for v in t) + ",")
        c.append("};")
        sets.append(f"    {{{s}, {colours[0]}, arc_shapes{s}}},")
        print(f"screen {s}: bolts drawn ahead in palette line {colours[0]}")
    c.append(f"static const ArcShapes arc_sets[] = {{")
    c += sets or ["    {0}"]
    c.append("};")
    c.append(f"const ArcData l{n}_arcs = {{arc_points, arc_bolts, arc_tiles, {len(tiles_rows)}, arc_sets, {len(sets)}, {SHAPES}}};")
    (ROOT / "md/src/gen" / f"l{n}_arcs.c").write_text("\n".join(c) + "\n")
    print(f"arcs: {len(tiles_rows)} tiles, {len(bolts)} bolts; pipes {len(rows)}")
    shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    main()
