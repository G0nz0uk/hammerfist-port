"""Godot's v2 foreground (v2/foreground.json: parts of tiles drawn again in front of the
sprites, the pillars) for the Mega Drive: md/src/gen/lN_foreground.c, in whole cells.

    uv run tools/md/export_foreground.py 1
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
n = int(sys.argv[1])
fg = json.loads((ROOT / "game/v2/foreground.json").read_text()).get(f"level{n}", {})
rows = []
for k, rects in fg.items():
    tile = int(k.split("@")[0])
    for x0, y0, x1, y1 in rects:
        rows.append(f"    {{{tile}, {x0 // 8}, {y0 // 8}, {(x1 + 7) // 8}, {(y1 + 7) // 8}}},")
out = ["// made by tools/md/export_foreground.py: do not edit", "#include <genesis.h>", '#include "../foreground.h"', "",
       f"const Foreground l{n}_foreground[] = {{", *(rows or ["    {0xFFFF}"]), "};",
       f"const u16 l{n}_foreground_count = {len(rows)};"]
(ROOT / "md/src/gen" / f"l{n}_foreground.c").write_text("\n".join(out) + "\n")
print(len(rows), "pieces")
