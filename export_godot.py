"""Export extracted level data and tile graphics into the Godot project.

Usage:  python export_godot.py <memory image> <extracted_dir> <level name> [game_dir]
Needs Pillow (in the project venv) and the output of extract_level.py.

Writes to game/levels/<level name>/, and lists the level in game/levels/index.json:
  level.json          screens (tile grids, palette index, overrides, objects ...)
  tiles_<n>.png       one 32x32-per-tile atlas per distinct screen palette and gfx set,
                      16 tiles per row, tile number = row * 16 + column
  (level.json also gets "charsets": the 2KB playfield charset of each gfx set, hex)
"""
import json
import re
import shutil
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).parent
ATLAS_COLS = 16
TILE_PX = 32

# VICE "pepto" palette
PALETTE = [
    (0x00, 0x00, 0x00), (0xFF, 0xFF, 0xFF), (0x68, 0x37, 0x2B), (0x70, 0xA4, 0xB2),
    (0x6F, 0x3D, 0x86), (0x58, 0x8D, 0x43), (0x35, 0x28, 0x79), (0xB8, 0xC7, 0x6F),
    (0x6F, 0x4F, 0x25), (0x43, 0x39, 0x00), (0x9A, 0x67, 0x59), (0x44, 0x44, 0x44),
    (0x6C, 0x6C, 0x6C), (0x9A, 0xD2, 0x84), (0x6C, 0x5E, 0xB5), (0x95, 0x95, 0x95),
]


DEFAULT_CHARSET = 0x0800  # $B9 = $12 in every in-game dump


def charset_address(mem):
    """Playfield charset base (VIC bank 0, set by $DD00).

    The raster IRQ splits the screen: it loads $D018 for the playfield from a
    zero-page variable (LDX zp ... STX $D018), so read that variable's value.
    In an unpacked level file the game has not run yet and the variable is
    still 0; the core game code sets it to the same $0800 charset at startup.
    """
    hits = [m for m in re.finditer(rb"\xa6(.)\xa4.\x8c\x1b\xd0\x8e\x18\xd0", mem, re.S)]
    if len(hits) > 1:
        raise LookupError(f"expected one playfield $D018 write, found {len(hits)}")
    value = mem[hits[0].group(1)[0]] if hits else 0
    return (value & 0x0E) << 10 if value else DEFAULT_CHARSET


def gfx_sets(mem):
    """Destination and block start addresses of the charset swap.

    On entering a screen whose gfx set differs from the current one, the game
    (LDA #dst / STA $1A / STA $1B, LDA lo,Y / STA $1C / LDA hi,Y / STA $1D ...)
    swaps the charset from dst on with block Y, which runs up to the start of
    block Y+1. dst is $0800 in most levels, $0810 in level 03.
    """
    hits = list(re.finditer(rb"\xa9(.)\x85\x1a\xa9(.)\x85\x1b"
                            rb"\xb9(..)\x85\x1c\xb9(..)\x85\x1d\xb9..\x38\xf9", mem, re.S))
    if len(hits) != 1:
        raise LookupError(f"expected one gfx set swap, found {len(hits)}")
    dst_lo, dst_hi, lo, hi = (int.from_bytes(g, "little") for g in hits[0].groups())
    return dst_hi << 8 | dst_lo, [mem[lo + i] | mem[hi + i] << 8 for i in range(hi - lo)]


def screen_charset(mem, cs, swap, gfx_set):
    dst, sets = swap
    charset = bytearray(mem[cs:cs + 2048])
    if gfx_set:
        block = mem[sets[gfx_set]:sets[gfx_set + 1]]
        charset[dst - cs:dst - cs + len(block)] = block
    return bytes(charset)


def draw_tile(img, ox, oy, tile, charset, colours):
    bg, mc1, mc2 = colours
    px = img.load()
    for ty in range(4):
        for tx in range(4):
            ch, col = tile["chars"][ty][tx], tile["colours"][ty][tx]
            for y in range(8):
                bits = charset[ch * 8 + y]
                for x in range(8):
                    if col & 8:     # multicolour: 2 bits per double-wide pixel
                        v = bits >> (6 - (x & 6)) & 3
                        c = (bg, mc1, mc2, col & 7)[v]
                    else:
                        c = col if bits >> (7 - x) & 1 else bg
                    px[ox + tx * 8 + x, oy + ty * 8 + y] = PALETTE[c]


def main():
    if len(sys.argv) < 4:
        sys.exit(__doc__)
    dump, src, name = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
    game = Path(sys.argv[4]) if len(sys.argv) > 4 else ROOT / "game"
    mem = dump.read_bytes()[-65536:]
    level = json.loads((src / "level.json").read_text())
    tiles = json.loads((src / "tiles.json").read_text())["tiles"]

    cs = charset_address(mem)
    swap = gfx_sets(mem)
    out = game / "levels" / name
    out.mkdir(parents=True, exist_ok=True)
    for old in out.glob("tiles_*.png"):
        old.unlink()

    # one atlas per distinct (colours, gfx set) combination
    palettes = []
    for sc in level["screens"]:
        key = [sc["colours"], sc["gfx_set"]]
        if key not in palettes:
            palettes.append(key)
        sc["palette"] = palettes.index(key)

    rows = -(-len(tiles) // ATLAS_COLS)
    for n, (colours, gfx_set) in enumerate(palettes):
        charset = screen_charset(mem, cs, swap, gfx_set)
        img = Image.new("RGB", (ATLAS_COLS * TILE_PX, rows * TILE_PX))
        for i, tile in enumerate(tiles):
            draw_tile(img, i % ATLAS_COLS * TILE_PX, i // ATLAS_COLS * TILE_PX,
                      tile, charset, colours)
        img.save(out / f"tiles_{n}.png")

    # the playfield charsets, for things drawn as characters (doors)
    sets = max(sc["gfx_set"] for sc in level["screens"]) + 1
    level["charsets"] = [screen_charset(mem, cs, swap, g).hex() for g in range(sets)]
    level["charset"] = f"${cs:04X}"
    level["tile_count"] = len(tiles)
    level["atlas_columns"] = ATLAS_COLS
    level["palettes"] = palettes
    (out / "level.json").write_text(json.dumps(level, indent=1))
    shutil.copy(src / "tiles.json", out / "tiles.json")
    index_path = game / "levels" / "index.json"
    index = json.loads(index_path.read_text()) if index_path.exists() else []
    if name not in index:
        index.append(name)
    index_path.write_text(json.dumps(sorted(index)))
    print(f"charset ${cs:04X}, {len(palettes)} palettes, wrote {out}")


if __name__ == "__main__":
    main()
