"""Convert a level's captured screens (capture_screens.py) for the ROM.

    uv run tools/md/make_screens.py 1

For each screen: the C64 look and the v2 look as Mega Drive images (to_md_image.py),
and v2's lamp glows as highlight sprites (glow_sprites.py). Writes
  md/res/levelN/sS_c64.png, sS_v2.png, md/res/levelN.res (rescomp)
  md/src/gen/lN_glow_S.c, md/src/gen/lN_screens.c (tables of both, by screen)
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
        for look in ("c64", "v2"):
            out = res / f"s{s}_{look}.png"
            convert(Image.open(cap / f"screen{s}_{look}.png")).save(out)
            rc.append(f'IMAGE l{n}s{s}_{look} "level{n}/s{s}_{look}.png" NONE ALL')
        subprocess.run([sys.executable, str(ROOT / "tools/md/glow_sprites.py"),
                        str(cap / f"screen{s}_v2.png"), str(cap / f"screen{s}_v2glow.png"),
                        f"l{n}s{s}_glow", str(gen / f"l{n}_glow_{s}.c")], check=True)
        print("screen", s, "done")
    rc.append(f'BIN l{n}_mem "level{n}/mem.bin" 2 2 0 NONE')
    (ROOT / "md/res" / f"level{n}.res").write_text("\n".join(rc) + "\n")

    c = ["// made by tools/md/make_screens.py: do not edit", "#include <genesis.h>",
         f'#include "level{n}.h"', '#include "../glow.h"', '#include "../screens.h"', ""]
    for s in screens:
        c.append(f"extern const u16 l{n}s{s}_glow_tile_count; extern const u32 l{n}s{s}_glow_tiles[];")
        c.append(f"extern const u16 l{n}s{s}_glow_sprite_count; extern const GlowSprite l{n}s{s}_glow_sprites[];")
    c.append(f"const ScreenLooks level{n}_screens[] = {{")
    for s in screens:
        c.append(f"    {{&l{n}s{s}_c64, &l{n}s{s}_v2, l{n}s{s}_glow_tiles, &l{n}s{s}_glow_tile_count,"
                 f" l{n}s{s}_glow_sprites, &l{n}s{s}_glow_sprite_count}},")
    c.append("};")
    (gen / f"l{n}_screens.c").write_text("\n".join(c) + "\n")


if __name__ == "__main__":
    main()
