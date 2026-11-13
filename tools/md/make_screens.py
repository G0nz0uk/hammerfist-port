"""Convert a level's captured screens for the ROM.

    uv run tools/md/make_screens.py 1

For each screen: the C64 look (capture_screens.py's screenS_c64.png) as a Mega Drive image
(to_md_image.py); the v2 look's picture and animated tiles come from capture_v2_tiles.py
(run it first: its C file holds the v2 picture too). Writes md/res/levelN/sS_c64.png, md/res/levelN.res (rescomp) and
md/src/gen/lN_screens.c (the table of both looks, by screen).
(The lamps' glows are drawn into the v2 picture: owner's choice, 2026-11-11. The
highlight-sprite version, glow_sprites.py, is no longer used.)
"""
import subprocess
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).parent))
from to_md_image import convert  # noqa: E402


def main():
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 1
    cap = ROOT / "md/capture" / f"level{n}"
    res = ROOT / "md/res" / f"level{n}"
    gen = ROOT / "md/src/gen"
    res.mkdir(parents=True, exist_ok=True)
    screens = sorted(int(p.stem[6:].split("_")[0]) for p in cap.glob("screen*_c64.png"))
    rc = [f"// level {n} screens, both looks (tools/md/make_screens.py)"]
    for s in screens:
        convert(Image.open(cap / f"screen{s}_c64.png")).save(res / f"s{s}_c64.png")
        rc.append(f'IMAGE l{n}s{s}_c64 "level{n}/s{s}_c64.png" NONE ALL')
        # (the v2 picture: in lN_v2tiles_S.c, made by pack_v2tiles.py, its tiles shared)
        if not (res / f"s{s}_v2.png").exists() or not (gen / f"l{n}_v2tiles_{s}.c").exists():
            raise SystemExit(f"screen {s}: run capture_v2_tiles.py {n} first")
        print("screen", s, "done")
    rc.append(f'BIN l{n}_mem "level{n}/mem.bin" 2 2 0 NONE')
    (ROOT / "md/res" / f"level{n}.res").write_text("\n".join(rc) + "\n")

    c = ["// made by tools/md/make_screens.py: do not edit", "#include <genesis.h>",
         f'#include "level{n}.h"', '#include "../screens.h"', ""]
    for s in screens:
        c.append(f"extern const Image l{n}s{s}_v2;")
        c.append(f"extern const V2Tiles l{n}s{s}_v2tiles;")
    c.append(f"const ScreenLooks level{n}_screens[] = {{")
    for s in screens:
        c.append(f"    {{&l{n}s{s}_c64, &l{n}s{s}_v2, &l{n}s{s}_v2tiles}},")
    c.append("};")
    (gen / f"l{n}_screens.c").write_text("\n".join(c) + "\n")


if __name__ == "__main__":
    main()
