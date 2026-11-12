"""The screens' objects (enemies, crates, ...) for the Mega Drive's actors (actors.c, from
Godot's actors.gd): per screen, each object's record address and parameter.

    uv run tools/md/export_actors.py 1
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
n = int(sys.argv[1])
lj = json.loads((ROOT / "game/levels" / f"level{n}" / "level.json").read_text())
rows, first = [], []
for s in lj["screens"]:
    first.append(len(rows))
    for o in s["objects"][:8]:
        rows.append(f"    {{0x{int(o['address'][1:], 16):04X}, {o['param']}}},")
first.append(len(rows))
out = ["// made by tools/md/export_actors.py: do not edit", "#include <genesis.h>", '#include "../actors.h"', "",
       f"const ActorObject l{n}_objects[] = {{", *rows, "};",
       f"const u8 l{n}_object_first[] = {{{', '.join(map(str, first))}}};",
       f"const u16 l{n}_entrances_table = 0x{int(lj['tables']['entrances']):04X};"]
(ROOT / "md/src/gen" / f"l{n}_actors.c").write_text("\n".join(out) + "\n")
print(len(rows), "objects")
