"""v2 look: each screen's picture and its animation variants as Mega Drive tiles, sharing
tiles (capture_v2_tiles.py calls it; or repack what it made).

The picture (md/res/levelN/sS_v2.png) is written here as SGDK's Image (palette, tiles and
tile map, uncompressed: read from the cartridge), not by rescomp, so that the variants'
cells can use the picture's own tiles: a variant cell with the same pixels as any of the
picture's tiles, flipped or not, in any palette line, takes that tile; the others get tiles
of their own (also shared when one is another flipped). Nothing looks different: only
exact matches.

On a screen with boxes to be behind, a place never shows two looks with one map entry while
the C64's characters under them say different pixels are in front (the masks over the
sprites, display.c cell_mask, are kept by entry): such a cell gets a tile of its own.

A variant's map entries: palette line << 13 | flips << 11 | tile, tiles counted from the
picture's first (the picture's, then the variants' own): display.c adds the picture's place
in VRAM and the priority bit.

    uv run tools/md/pack_v2tiles.py LEVEL [SCREEN ...]   (repacks md/src/gen/lN_v2tiles_S.c
                                                          from its unpacked form in git)

Level 1 screen 2 (the plant): the variants' 605 tiles -> 459.
"""
import re
import subprocess
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]


def flips(t):
    """(flip bits, tile flipped that way): hflip = bit 11 (1), vflip = bit 12 (2)."""
    h = tuple(r[::-1] for r in t)
    v = t[::-1]
    return [(0, t), (1, h), (2, v), (3, h[::-1])]


class Tiles:
    """8x8 tiles of 4-bit pixels, each kept once (flips found)."""

    def __init__(self):
        self.tiles, self.find = [], {}

    def entry(self, t, line, first=0):
        if t in self.find:
            i, f = self.find[t]
        else:
            i, f = len(self.tiles), 0
            self.tiles.append(t)
            for fb, ft in flips(t):
                self.find.setdefault(ft, (i, fb))
        return line << 13 | f << 11 | (first + i)


def picture(pimg: Image.Image):
    """The picture as tiles (Tiles) and its 40x25 map (line << 13 | flips << 11 | tile)."""
    px = pimg.load()
    pic = Tiles()
    tmap = []
    for cell in range(40 * 25):
        cx, cy = cell % 40, cell // 40
        rows = [[px[cx * 8 + x, cy * 8 + y] for x in range(8)] for y in range(8)]
        lines = {p >> 4 for r in rows for p in r if p & 15}
        if len(lines) > 1:
            raise SystemExit(f"cell {cell}: more than one palette line")
        t = tuple(tuple(p & 15 for p in r) for r in rows)
        tmap.append(pic.entry(t, lines.pop() if lines else 0))
    return pic, tmap


def front_of(n: int, s: int):
    """screen s of level n: fg(map tile, k) -> what the C64 has in front in that cell of the
    tile (as display.c cell_mask: multicolour pairs 10 and 11, hires 1s), or None: no boxes"""
    import json
    lj = json.loads((ROOT / "game/levels" / f"level{n}" / "level.json").read_text())
    sc = lj["screens"][s]
    if not sc["boxes"]:
        return None
    cs = bytes.fromhex(lj["charsets"][sc["gfx_set"]])
    td = json.loads((ROOT / "game/levels" / f"level{n}" / "tiles.json").read_text())["tiles"]
    chars = [[c for r in t["chars"] for c in r] for t in td]
    cols = [[c for r in t["colours"] for c in r] for t in td]

    def fg(tile, k):
        ch, co = chars[tile][k], cols[tile][k]
        out = []
        for y in range(8):
            b = cs[ch * 8 + y]
            if co & 8:
                f = 0
                for q in range(4):
                    if (b >> (6 - 2 * q)) & 2:
                        f |= 0xC0 >> (2 * q)
                b = f
            out.append(b)
        return tuple(out)
    return fg


def pack(tiles, variants, pimg, base=None, fg=None):
    """tiles: list of 64 indexes; variants: [(ti, tile, [line << 13 | index] * 16)]; base: the
    picture's map tiles, fg: front_of's (None: no boxes). Returns (picture Tiles, its map,
    own tiles, variants with entries as above)."""
    pic, tmap = picture(pimg)
    own = Tiles()
    alone = {}                                  # (pixels flipped, front) -> (tile, flips): unshared
    as_t = [tuple(tuple(idx[y * 8:y * 8 + 8]) for y in range(8)) for idx in tiles]
    shown = {}                                  # cell -> {entry: front}
    out = []
    for ti, tile, entries in variants:
        es = []
        for k, e in enumerate(entries):
            li, t = e >> 13, as_t[e & 0x1FFF]
            cell = (5 + (ti // 10) * 4 + k // 4) * 40 + (ti % 10) * 4 + k % 4
            if fg is None:
                es.append(pic.entry(t, li) if t in pic.find else own.entry(t, li, len(pic.tiles)))
                continue
            front = fg(tile, k)
            seen = shown.setdefault(cell, {tmap[cell]: fg(base[ti], k)})
            if t in pic.find and seen.get(pic.entry(t, li), front) == front:
                en = pic.entry(t, li)
            elif t not in pic.find and (t not in own.find or seen.get(own.entry(t, li, len(pic.tiles)), front) == front):
                en = own.entry(t, li, len(pic.tiles))
            else:
                # (another look here has that entry over other pixels in front: one of its own)
                if (t, front) not in alone:
                    i = len(own.tiles)
                    own.tiles.append(t)
                    for fb, ft in flips(t):
                        alone.setdefault((ft, front), (i, fb))
                i, f = alone[(t, front)]
                en = li << 13 | f << 11 | (len(pic.tiles) + i)
                if seen.get(en, front) != front:
                    raise SystemExit(f"cell {cell}: no entry of its own")
            seen[en] = front
            es.append(en)
        out.append((ti, tile, es))
    # (an own tile found later in the picture: none can be, the picture's are all made first)
    return pic, tmap, own.tiles, out


def words(t):
    return [sum(t[y][x] << (28 - 4 * x) for x in range(8)) for y in range(8)]


def write_c(path: Path, n: int, s: int, base, pimg, packed):
    pic, tmap, own, variants = packed
    p = pimg.getpalette()[:64 * 3]
    p += [0] * (64 * 3 - len(p))
    pal = [((p[i * 3 + 2] >> 5) << 9) | ((p[i * 3 + 1] >> 5) << 5) | ((p[i * 3] >> 5) << 1) for i in range(64)]
    c = ["// made by tools/md/capture_v2_tiles.py (pack_v2tiles.py): do not edit",
         "#include <genesis.h>", '#include "../screens.h"', ""]
    # the picture (SGDK's Image, as rescomp makes it: uncompressed)
    c.append(f"static const u16 pic_pal[64] = {{{', '.join(f'0x{v:04X}' for v in pal)}}};")
    c.append("static const u32 pic_tiles[] = {")
    for t in pic.tiles:
        c.append("    " + ", ".join(f"0x{w:08X}" for w in words(t)) + ",")
    c.append("};")
    c.append("static const u16 pic_map[1000] = {")
    for r in range(25):
        c.append("    " + ", ".join(str(e) for e in tmap[r * 40:r * 40 + 40]) + ",")
    c.append("};")
    c.append("static const Palette pic_palette = {64, (u16 *)pic_pal};")
    c.append(f"static const TileSet pic_tileset = {{COMPRESSION_NONE, {len(pic.tiles)}, (u32 *)pic_tiles}};")
    c.append("static const TileMap pic_tilemap = {COMPRESSION_NONE, 40, 25, (u16 *)pic_map};")
    c.append(f"const Image l{n}s{s}_v2 = {{(Palette *)&pic_palette, (TileSet *)&pic_tileset, (TileMap *)&pic_tilemap}};")
    c.append("")
    # the variants
    c.append(f"static const u16 base[50] = {{{', '.join(map(str, base))}}};")
    c.append("static const u32 tiles[] = {")
    for t in own:
        c.append("    " + ", ".join(f"0x{w:08X}" for w in words(t)) + ",")
    if not own:
        c.append("    0")
    c.append("};")
    c.append("static const V2Variant variants[] = {")
    for ti, tile, entries in variants:
        c.append(f"    {{{ti}, {tile}, {{{', '.join(map(str, entries))}}}}},")
    if not variants:
        c.append("    {0}")
    c.append("};")
    c.append(f"const V2Tiles l{n}s{s}_v2tiles = {{base, tiles, {len(own)}, variants, {len(variants)}}};")
    path.write_text("\n".join(c) + "\n")


def unpacked(src: str):
    """base, tiles (64 indexes each), variants of capture_v2_tiles.py's unpacked output."""
    base = [int(v) for v in re.search(r"base\[50\][^{]*\{([\d, ]+)\}", src).group(1).split(",")]
    body = re.search(r"\btiles\[\][^{]*\{(.*?)\};", src, re.S).group(1)
    w = [int(x, 16) for x in re.findall(r"0x([0-9A-F]{8})", body)]
    tiles = [[(w[t * 8 + y] >> (28 - 4 * x)) & 15 for y in range(8) for x in range(8)]
             for t in range(len(w) // 8)]
    vs = [(int(a), int(b), [int(e) for e in c.split(",")])
          for a, b, c in re.findall(r"\{(\d+), (\d+), \{([\d, ]+)\}\}", src.split("variants[]")[1])]
    return base, tiles, vs


def repack(n: int, s: int, rev: str):
    """from the file as capture_v2_tiles.py first wrote it (git revision rev)"""
    rel = f"md/src/gen/l{n}_v2tiles_{s}.c"
    src = subprocess.run(["git", "show", f"{rev}:{rel}"], cwd=ROOT, capture_output=True, text=True, check=True).stdout
    if "pack_v2tiles" in src:
        raise SystemExit(f"{rel} in {rev} is packed already: give an older revision")
    base, tiles, vs = unpacked(src)
    pimg = Image.open(ROOT / "md/res" / f"level{n}" / f"s{s}_v2.png")
    packed = pack(tiles, vs, pimg, base, front_of(n, s))
    write_c(ROOT / rel, n, s, base, pimg, packed)
    print(f"level {n} screen {s}: picture {len(packed[0].tiles)} tiles, variants {len(tiles)} -> {len(packed[2])}")


if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    rev = next((a[6:] for a in sys.argv[1:] if a.startswith("--rev=")), "3aa8cc6")
    lvl = int(args[0])
    for s in [int(v) for v in args[1:]] or range(8):
        if (ROOT / "md/src/gen" / f"l{lvl}_v2tiles_{s}.c").exists():
            repack(lvl, s, rev)
