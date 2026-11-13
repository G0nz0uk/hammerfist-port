"""The title's two pages for the ROM (Godot's title.gd: game/title/credits.png, scores.png).

    uv run tools/md/make_title.py

Writes md/src/gen/title.c: each page below the status bar (rows 5-24) as 8x8 tiles whose
pixels are C64 colour numbers (display.c turns them into the palette slots it uses), each
kept once (flips found); the page's map (tile | flips << 11, 0xFFFF: black); and the text
rows typed in, as title.gd finds them (cells not black, from row 13; the scores page's
table, from row 15, is drawn live).
"""
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
PALETTE = [(0x00, 0x00, 0x00), (0xFF, 0xFF, 0xFF), (0x68, 0x37, 0x2B), (0x70, 0xA4, 0xB2),
           (0x6F, 0x3D, 0x86), (0x58, 0x8D, 0x43), (0x35, 0x28, 0x79), (0xB8, 0xC7, 0x6F),
           (0x6F, 0x4F, 0x25), (0x43, 0x39, 0x00), (0x9A, 0x67, 0x59), (0x44, 0x44, 0x44),
           (0x6C, 0x6C, 0x6C), (0x9A, 0xD2, 0x84), (0x6C, 0x5E, 0xB5), (0x95, 0x95, 0x95)]
PAGES = ["credits", "scores"]
FIRST_TEXT_ROW = 13              # title.gd
TABLE_ROW = 15


def colour(rgb):
    return min(range(16), key=lambda i: sum((a - b) ** 2 for a, b in zip(rgb, PALETTE[i])))


def flips(t):
    h = tuple(r[::-1] for r in t)
    v = t[::-1]
    return [(0, t), (1, h), (2, v), (3, h[::-1])]


def main():
    c = ["// made by tools/md/make_title.py: do not edit", "#include <genesis.h>", '#include "../title_data.h"', ""]
    pages = []
    for n, name in enumerate(PAGES):
        im = Image.open(ROOT / "game/title" / f"{name}.png").convert("RGB")
        px = im.load()
        tiles, find, tmap = [], {}, []
        used = [[False] * 40 for _ in range(25)]
        for cy in range(5, 25):
            for cx in range(40):
                t = tuple(tuple(colour(px[cx * 8 + x, cy * 8 + y]) for x in range(8)) for y in range(8))
                if not any(p for r in t for p in r):
                    tmap.append(0xFFFF)
                    continue
                used[cy][cx] = True
                if t not in find:
                    for f, ft in flips(t):
                        find.setdefault(ft, (len(tiles), f))
                    tiles.append(t)
                i, f = find[t]
                tmap.append(i | f << 11)
        rows = []
        for r in range(FIRST_TEXT_ROW, 25):
            cols = [x for x in range(40) if used[r][x]]
            if cols and not (n == 1 and r >= TABLE_ROW):
                rows.append((r, cols[0], cols[-1]))
        c.append(f"static const u32 p{n}_tiles[] = {{")
        for t in tiles:
            c.append("    " + ", ".join(f"0x{sum(t[y][x] << (28 - 4 * x) for x in range(8)):08X}" for y in range(8)) + ",")
        c.append("};")
        c.append(f"static const u16 p{n}_map[800] = {{")
        for r in range(20):
            c.append("    " + ", ".join(str(e) for e in tmap[r * 40:r * 40 + 40]) + ",")
        c.append("};")
        c.append(f"static const u8 p{n}_rows[][3] = {{{', '.join(f'{{{a}, {b}, {d}}}' for a, b, d in rows)}}};")
        pages.append((n, len(tiles), len(rows)))
        print(f"{name}: {len(tiles)} tiles, {len(rows)} text rows")
    c.append("const TitlePage title_pages[2] = {")
    for n, nt, nr in pages:
        c.append(f"    {{p{n}_tiles, {nt}, p{n}_map, p{n}_rows, {nr}}},")
    c.append("};")
    (ROOT / "md/src/gen/title.c").write_text("\n".join(c) + "\n")


if __name__ == "__main__":
    main()
