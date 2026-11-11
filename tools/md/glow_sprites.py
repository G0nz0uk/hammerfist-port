"""v2's lamp glows as Mega Drive highlight sprites (shadow/highlight mode).

    uv run tools/md/glow_sprites.py NOGLOW.png GLOW.png NAME OUT.c [--debug=preview.png]

The glow is where the v2 picture with glow is brighter than without. Specks (sparks,
the displays' dots, which differ between runs) are removed by an opening (3x3 min, then
max). The strong middle becomes solid highlight, the soft edge a checkerboard of it
(the dithered glow Mega Drive games used). In shadow/highlight mode a sprite pixel of
palette line 3, colour 14 isn't drawn: it brightens what is under it.

Writes OUT.c with:  const u32 NAME_tiles[]; const u16 NAME_tile_count;
                    const GlowSprite NAME_sprites[]; const u16 NAME_sprite_count;
(GlowSprite: x, y in C64 screen pixels (320x200), w, h in cells, first tile.)
"""
import argparse
from pathlib import Path

from PIL import Image, ImageChops, ImageFilter

CORE = 28   # brightness gain (0-255) for solid highlight
EDGE = 9    # ... for the dithered edge
HL = 14     # highlight operator colour


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("noglow", type=Path)
    ap.add_argument("glow", type=Path)
    ap.add_argument("name")
    ap.add_argument("out", type=Path)
    ap.add_argument("--debug", type=Path)
    a = ap.parse_args()

    base = Image.open(a.noglow).convert("RGB")
    lit = Image.open(a.glow).convert("RGB")
    gain = ImageChops.subtract(lit, base).convert("L")
    gain = gain.filter(ImageFilter.MinFilter(3)).filter(ImageFilter.MaxFilter(3))
    w, h = gain.size
    g = gain.load()

    def pix(x, y):
        v = g[x, y]
        if v >= CORE:
            return HL
        if v >= EDGE and (x + y) & 1 == 0:
            return HL
        return 0

    cells = {}
    for cy in range(h // 8):
        for cx in range(w // 8):
            t = [[pix(cx * 8 + x, cy * 8 + y) for x in range(8)] for y in range(8)]
            if any(any(r) for r in t):
                cells[(cx, cy)] = t

    # group cells into sprites of up to 4x4 cells
    left = set(cells)
    sprites = []
    tiles = []
    for cy in range(h // 8):
        for cx in range(w // 8):
            if (cx, cy) not in left:
                continue
            box = [(x, y) for x in range(cx, cx + 4) for y in range(cy, cy + 4) if (x, y) in left]
            x0 = min(x for x, _ in box); x1 = max(x for x, _ in box)
            y0 = min(y for _, y in box); y1 = max(y for _, y in box)
            sw, sh = x1 - x0 + 1, y1 - y0 + 1
            first = len(tiles)
            for x in range(x0, x0 + sw):          # sprite tiles go column by column
                for y in range(y0, y0 + sh):
                    if (x, y) in left:
                        tiles.append(cells[(x, y)])
                        left.discard((x, y))
                    else:
                        tiles.append([[0] * 8 for _ in range(8)])
            sprites.append((x0 * 8, y0 * 8, sw, sh, first))

    lines = ["// made by tools/md/glow_sprites.py: do not edit", "#include <genesis.h>",
             '#include "glow.h"', "", f"const u16 {a.name}_tile_count = {len(tiles)};",
             f"const u32 {a.name}_tiles[] = {{"]
    for t in tiles:
        words = [sum(r[i] << (28 - 4 * i) for i in range(8)) for r in t]
        lines.append("    " + ", ".join(f"0x{v:08X}" for v in words) + ",")
    lines += ["};", "", f"const u16 {a.name}_sprite_count = {len(sprites)};",
              f"const GlowSprite {a.name}_sprites[] = {{"]
    for s in sprites:
        lines.append("    {%d, %d, %d, %d, %d}," % s)
    lines.append("};")
    a.out.parent.mkdir(parents=True, exist_ok=True)
    a.out.write_text("\n".join(lines) + "\n")
    print(f"{a.out}: {len(sprites)} sprites, {len(tiles)} tiles")

    # most sprites on one line (the Mega Drive draws 20 per line)
    per_line = max(sum(1 for s in sprites if s[1] <= y < s[1] + s[3] * 8) for y in range(h))
    print("most sprites on one line:", per_line)

    if a.debug:
        # preview: highlight = halfway to white, as the VDP does
        prev = base.copy()
        p = prev.load()
        for (cx, cy), t in cells.items():
            for y in range(8):
                for x in range(8):
                    if t[y][x]:
                        r, gg, b = p[cx * 8 + x, cy * 8 + y]
                        p[cx * 8 + x, cy * 8 + y] = ((r + 255) // 2, (gg + 255) // 2, (b + 255) // 2)
        prev.resize((w * 2, h * 2), Image.NEAREST).save(a.debug)


if __name__ == "__main__":
    main()
