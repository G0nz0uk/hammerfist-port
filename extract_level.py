"""Find and extract Hammerfist level data from VICE RAM dumps.

Usage:  python extract_level.py [dumps_dir | image.bin] [out_dir]

Every table address is taken from the operand of the game code that reads it,
by searching the dump for that code's byte pattern ("??" = any byte), so the
script reports an error rather than reading the wrong place if a pattern fails.

What the game code shows (zero page $3C = current screen, 0-7):
  map      $C673  60 bytes per screen: 10 columns x (5 tile bytes + 1 mask).
                  Mask bit r set -> tile in row r is 256+byte. Tiles are 4x4 chars.
  tiles    $C300  16 char tables + 8 colour tables, one entry per tile.
  colours  $C051  three per-screen colour bytes, plus a per-screen gfx set ($C023).
  objects  $A100  per-screen slice of a list of (record pointer, param);
                  each record is 30 bytes (start pos, current pos, state ...).
  overlay  $A892  per-screen tile replacements, gated by flags in $0100.
  zones    $AF80  per-screen 6-byte rectangles (type, param).
  boxes    $99BD  per-screen 4-byte rectangles.
  handlers $804F  per-screen 7-byte (key, handler address, arg) lists.
  triggers $A8B6  global 7-byte table: screen, x range, y range, action, param.
  routines $7F10  per-screen enter / update routine addresses.
  anims    $C4BA  animated tile scripts, tagged with a screen number.
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).parent
SCREENS = 8          # code checks CPX #$08 on $3C
MAP_COLS, MAP_ROWS = 10, 5
RECORD_SIZE = 30
WALL_KINDS = ("left", "right", "floors", "ceilings")


def load(path):
    data = path.read_bytes()
    if len(data) == 65538:  # stray 2-byte load address
        data = data[2:]
    if len(data) != 65536:
        raise ValueError(f"{path.name}: expected 64KB, got {len(data)} bytes")
    return data


def find(mem, pattern, start=0x0800):
    """Return addresses where a hex pattern with ?? wildcards matches."""
    rx = b"".join(b"." if t == "??" else re.escape(bytes([int(t, 16)]))
                  for t in pattern.split())
    return [m.start() for m in re.finditer(rx, mem[start:], re.S)]


def find_one(mem, pattern, start=0x0800):
    hits = [h + start for h in find(mem, pattern, start)]
    if len(hits) != 1:
        raise LookupError(f"pattern {pattern!r}: {len(hits)} matches")
    return hits[0]


def find_next(mem, pattern, start):
    """First match at or after `start` (a nearby instruction in the same routine)."""
    hits = find(mem, pattern, start)
    if not hits or hits[0] > 0x40:
        raise LookupError(f"pattern {pattern!r} not found near {start:04X}")
    return hits[0] + start


def word(mem, a):
    return mem[a] | mem[a + 1] << 8


def h(v):
    return f"${v:04X}"


def locate(mem):
    """Resolve table addresses from the code that uses them."""
    t = {}
    a = find_one(mem, "A4 3C A9 ?? A2 ?? 88 30 09 18 69 ??")
    t["map"] = mem[a + 3] | mem[a + 5] << 8
    t["map_stride"] = mem[a + 11]

    # TYA / BEQ +3 / JMP high_tiles, then the low-tile (0-255) path
    a = find_one(mem, "98 F0 03 4C ?? ?? A0 00 BD ?? ?? 91 1C BD ?? ?? 4A 4A 4A 4A")
    t["tile_draw"] = a + 6

    a = find_one(mem, "A6 3C BD ?? ?? 85 40 BD ?? ?? 85 41 BD ?? ?? 85 42")
    t["colour0"], t["colour1"], t["colour2"] = (word(mem, a + o) for o in (3, 8, 13))
    a = find_one(mem, "A6 3C BD ?? ?? C5 43")
    t["gfx_set"] = word(mem, a + 3)

    a = find_one(mem, "A4 3C B9 ?? ?? 85 2D BE ?? ?? A0 00")
    t["obj_range"] = word(mem, a + 8)
    a = find_next(mem, "BD ?? ?? 99 A1 12 85 1A", a)
    t["obj_list"] = word(mem, a + 1)

    a = find_one(mem, "A4 3C B9 ?? ?? 85 32 98 0A A8 B9 ?? ??")
    t["ovl_flagbase"] = word(mem, a + 3)
    t["ovl_ptrs"] = word(mem, a + 11)

    a = find_one(mem, "A4 3C B9 ?? ?? 85 2D B9 ?? ?? A8 C4 2D B0 ?? 24 2E")
    t["zone_range"] = word(mem, a + 8)
    t["zones"] = word(mem, find_next(mem, "B9 ?? ?? 10 2C", a) + 1) - 4

    a = find_one(mem, "A4 3C B9 ?? ?? 85 2D B9 ?? ?? A8 C4 2D B0 ?? BD 08 03")
    t["box_range"] = word(mem, a + 8)
    t["boxes"] = word(mem, find_next(mem, "D9 ?? ?? 90 ??", a) + 1)

    # four lists of 4-byte entries, one run per screen ending in $FF:
    # walls hit moving left / right (x, y0, y1, flags) and floors / ceilings
    # (x0, y, x1, flags); x in half pixels from 256, flags & $3F = $1200 switch
    a = find_one(mem, "A2 ?? A0 ?? 20 00 14 86 85 84 86")
    t["walls"] = [mem[a + 1 + 11 * i] | mem[a + 3 + 11 * i] << 8 for i in range(4)]

    # LDA entrance+1,Y / ASL / STA $5C / STA $61 (screen change, entry = zone type)
    a = find_one(mem, "B9 ?? ?? 0A 85 5C 85 61")
    t["entrances"] = word(mem, a + 1) - 1

    a = find_one(mem, "A5 3C 0A AA BD ?? ?? 85 1A")
    t["handler_ptrs"] = word(mem, a + 5)

    a = find_one(mem, "E0 ?? B0 ?? BD ?? ?? C5 3C D0 ?? A5 68 DD")
    t["trigger_bytes"] = mem[a + 1]
    t["triggers"] = word(mem, a + 5)

    a = find_one(mem, "A6 3C E0 08 90 01 60 86 1A 06 1A 18 65 1A AA BD ?? ?? 85 1A")
    t["routines"] = word(mem, a + 16)

    a = find_one(mem, "A2 ?? A0 ?? 86 1A 84 1B A2 00 A0 00 A5 2D D1 1A")
    t["anims"] = mem[a + 1] | mem[a + 3] << 8
    return t


def parse_tile_draw(mem, start):
    """Walk the tile routine: list of (source table, row, col, kind)."""
    out, y, a = [], 0, start
    while mem[a] != 0x60 and mem[a] != 0x4C:          # RTS / JMP
        op = mem[a]
        if op == 0xA0:                                 # LDY #imm
            y, a = mem[a + 1], a + 2
        elif op == 0xC8:                               # INY
            y, a = y + 1, a + 1
        elif op == 0xBD:                               # LDA abs,X
            src = word(mem, a + 1)
            a += 3
            shift = mem[a:a + 4] == b"\x4a" * 4
            if shift:
                a += 4
            if mem[a] == 0x91:                         # STA (zp),Y
                kind = "char" if mem[a + 1] == 0x1C else (
                    "colour_hi" if shift else "colour_lo")
                out.append((src, y // 40, y % 40, kind))
                a += 2
        else:
            raise ValueError(f"unexpected opcode {op:02X} at {h(a)}")
    return out


def extract_tiles(mem, t):
    layout = parse_tile_draw(mem, t["tile_draw"])
    chars = sorted({s for s, *_ , k in layout if k == "char"})
    count = chars[1] - chars[0]
    if any(b - a != count for a, b in zip(chars, chars[1:])):
        raise ValueError("char tables are not evenly spaced")
    tiles = []
    for n in range(count):
        c = [[0] * 4 for _ in range(4)]
        col = [[0] * 4 for _ in range(4)]
        for src, r, cc, kind in layout:
            v = mem[src + n]
            if kind == "char":
                c[r][cc] = v
            elif kind == "colour_hi":
                col[r][cc] = v >> 4
            else:
                col[r][cc] = v & 0x0F
        tiles.append({"chars": c, "colours": col})
    info = {"count": count, "char_tables": [h(s) for s in chars],
            "colour_tables": sorted({h(s) for s, *_, k in layout if k != "char"})}
    return tiles, info


def decode_record(mem, a):
    r = mem[a:a + RECORD_SIZE]
    w = lambda o: r[o] | r[o + 1] << 8
    return {
        "address": h(a),
        "flags": r[0],
        "ptrs": [h(w(1)), h(w(3)), h(w(5))],
        "start_pos": [w(7), w(9)],
        "current_pos": [w(11), w(13)],
        "state": r[0x1C],
        "raw": r.hex(" "),
    }


def extract_screen(mem, t, s, tile_count):
    base = t["map"] + s * t["map_stride"]
    grid = [[0] * MAP_COLS for _ in range(MAP_ROWS)]
    for c in range(MAP_COLS):
        col = mem[base + c * 6: base + c * 6 + 6]
        for r in range(MAP_ROWS):
            grid[r][c] = col[r] + (256 if col[5] >> r & 1 else 0)
    bad = sorted({v for row in grid for v in row if v >= tile_count})
    if bad:
        raise ValueError(f"screen {s}: tile numbers {bad} >= {tile_count}")

    ovl = []
    p, end = word(mem, t["ovl_ptrs"] + 2 * s), word(mem, t["ovl_ptrs"] + 2 * s + 2)
    while p < end:
        flag, cell, lo, hi = mem[p:p + 4]
        ovl.append({"flag": mem[t["ovl_flagbase"] + s] + flag, "cell": cell,
                    "col": cell // MAP_ROWS, "row": cell % MAP_ROWS,
                    "tile": lo + 256 * (hi & 1)})
        p += 4

    objs = []
    for i in range(mem[t["obj_range"] + s], mem[t["obj_range"] + s + 1], 3):
        e = t["obj_list"] + i
        rec = decode_record(mem, word(mem, e))
        rec["param"] = mem[e + 2]
        objs.append(rec)

    zones = []
    for i in range(mem[t["zone_range"] + s], mem[t["zone_range"] + s + 1], 6):
        x0, y0, x1, y1, typ, prm = mem[t["zones"] + i: t["zones"] + i + 6]
        zones.append({"x": [x0, x1], "y": [y0, y1], "type": typ, "param": prm})

    boxes = []
    for i in range(mem[t["box_range"] + s], mem[t["box_range"] + s + 1], 4):
        x0, y0, x1, y1 = mem[t["boxes"] + i: t["boxes"] + i + 4]
        boxes.append({"x": [x0, x1], "y": [y0, y1]})

    handlers = []
    p, end = word(mem, t["handler_ptrs"] + 2 * s), word(mem, t["handler_ptrs"] + 2 * s + 2)
    while p < end:
        handlers.append({"key": [h(word(mem, p)), h(word(mem, p + 2))],
                         "handler": h(word(mem, p + 4)), "arg": mem[p + 6]})
        p += 7

    walls = {}
    for kind, start in zip(WALL_KINDS, t["walls"]):
        p = start
        for _ in range(s):
            while mem[p] != 0xFF:
                p += 4
            p += 1
        walls[kind] = []
        while mem[p] != 0xFF:
            walls[kind].append(list(mem[p:p + 4]))
            p += 4

    return {
        "screen": s,
        "map_address": h(base),
        "colours": [mem[t[k] + s] for k in ("colour0", "colour1", "colour2")],
        "gfx_set": mem[t["gfx_set"] + s],
        "on_enter": h(word(mem, t["routines"] + 2 * s)),
        "on_update": h(word(mem, t["routines"] + 0x10 + 2 * s)),
        "tiles": grid,
        "tile_overrides": ovl,
        "objects": objs,
        "zones": zones,
        "boxes": boxes,
        "handlers": handlers,
        "walls": walls,
    }


def extract_entrances(mem, t, screens):
    """Where exit zones lead: zone type (bit 7 clear) = entrance number; objects respawn
    through the entrance in their parameter's bits 0-5 (0: none).
    Entry: screen, x / 2 (x = 2 * v + 256), y, unknown."""
    used = [z["type"] for sc in screens for z in sc["zones"] if z["type"] < 0x80]
    used += [o["param"] & 0x3F for sc in screens for o in sc["objects"] if o["param"]]
    count = 1 + max(used)
    return [{"screen": mem[a], "x": mem[a + 1] * 2 + 256, "y": mem[a + 2], "extra": mem[a + 3]}
            for a in range(t["entrances"], t["entrances"] + 4 * count, 4)]


def extract_triggers(mem, t):
    out = []
    for i in range(0, t["trigger_bytes"], 7):
        s, x0, x1, y0, y1, act, prm = mem[t["triggers"] + i: t["triggers"] + i + 7]
        out.append({"screen": s, "x": [x0, x1], "y": [y0, y1],
                    "action": act, "param": prm})
    return out


def extract_anims(mem, t):
    out, p = [], t["anims"]
    while True:
        length = mem[p + 1]
        if length & 0x80 or length < 4:
            break
        steps = []
        for q in range(p + 4, p + length, 2):
            ctl = mem[q + 1]
            steps.append({"tile": mem[q] + 256 * (ctl & 1), "delay": ctl & 0x3E,
                          "flag40": bool(ctl & 0x40), "last": bool(ctl & 0x80)})
        out.append({"address": h(p), "screen": mem[p], "cell": mem[p + 2],
                    "link": mem[p + 3], "steps": steps})
        p += length
    return out


def search_patterns(dumps, t, records):
    """Report where the $77C9 values seen in the notes actually live."""
    lines = []
    for label, pat in (("screen 1", "6C 01 64 01"), ("screen 2", "0E 02 A0 00")):
        for name, mem in dumps.items():
            hits = [h(a) for a in find(mem, pat, 0)]
            lines.append(f"{label} bytes {pat}: {name}: {', '.join(hits) or '-'}")
    lines.append("")
    lines.append(f"Object records: {RECORD_SIZE} bytes each; lowest one a screen "
                 f"uses is {h(min(records))}.")
    for a in sorted(records):
        if a <= 0x77C9 < a + RECORD_SIZE:
            lines.append(f"$77C9 = record {h(a)} + {0x77C9 - a} "
                         "(current position; +7 holds the start position).")
            owners = [s for s, objs in records[a]]
            lines.append(f"That record belongs to screen index {owners} ($3C, 0-based), "
                         "so on later screens it keeps where that object was left; "
                         "it is object state, not a screen index.")
    return lines


def record_changes(dumps, records):
    """Fields of object records that differ between dumps."""
    names = list(dumps)
    out = []
    for a in sorted(records):
        diffs = [o for o in range(RECORD_SIZE)
                 if len({dumps[n][a + o] for n in names}) > 1]
        if diffs:
            vals = {n: dumps[n][a:a + RECORD_SIZE].hex(" ") for n in names}
            out.append({"record": h(a), "screens": [s for s, _ in records[a]],
                        "changed_offsets": diffs, "values": vals})
    return out


def text_report(level, tiles_info, patterns, changes):
    out = ["Hammerfist level data", "=" * 21, ""]
    out += ["Table addresses (from code operands):"]
    fmt = lambda v: " ".join(map(fmt, v)) if isinstance(v, list) else h(v) if v > 0xFF else str(v)
    out += [f"  {k:14} {fmt(v)}" for k, v in level["tables"].items()]
    out += ["", f"Tiles: {tiles_info['count']} (4x4 chars), "
            f"char tables {tiles_info['char_tables'][0]}..{tiles_info['char_tables'][-1]}", ""]
    out += ["Pattern search", "-" * 14] + patterns + [""]
    for sc in level["screens"]:
        out.append(f"Screen {sc['screen']}  map {sc['map_address']}  colours "
                   f"{sc['colours']}  gfx set {sc['gfx_set']}  enter {sc['on_enter']}"
                   f"  update {sc['on_update']}")
        for row in sc["tiles"]:
            out.append("  " + " ".join(f"{v:3d}" for v in row))
        for o in sc["objects"]:
            out.append(f"  object {o['address']} flags {o['flags']:02X} start "
                       f"{o['start_pos']} now {o['current_pos']} state {o['state']} "
                       f"param {o['param']:02X}")
        out.append(f"  {len(sc['tile_overrides'])} tile overrides, {len(sc['zones'])} "
                   f"zones, {len(sc['boxes'])} boxes, {len(sc['handlers'])} handlers")
        out.append("")
    out += ["Object records that differ between dumps", "-" * 40]
    for c in changes:
        out.append(f"  {c['record']} (screen {c['screens']}) offsets {c['changed_offsets']}")
        for n, v in c["values"].items():
            out.append(f"    {n:14} {v}")
    return "\n".join(out) + "\n"


def main():
    dump_dir = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "dumps"
    out_dir = Path(sys.argv[2]) if len(sys.argv) > 2 else ROOT / "extracted"
    paths = [dump_dir] if dump_dir.is_file() else sorted(dump_dir.glob("*.bin"))
    dumps = {p.name: load(p) for p in paths}
    if not dumps:
        sys.exit(f"no *.bin dumps in {dump_dir}")
    ref_name = next((n for n in ("screen1.bin",) if n in dumps), next(iter(dumps)))
    mem = dumps[ref_name]

    t = locate(mem)
    tiles, tiles_info = extract_tiles(mem, t)

    # Static level data must match in every dump, or the dumps are of different levels.
    static = (t["map"], t["anims"])
    for name, other in dumps.items():
        if other[static[0]:static[1]] != mem[static[0]:static[1]]:
            print(f"warning: map/tile data in {name} differs from {ref_name}")

    screens = [extract_screen(mem, t, s, tiles_info["count"]) for s in range(SCREENS)]
    records = {}
    for sc in screens:
        for o in sc["objects"]:
            records.setdefault(int(o["address"][1:], 16), []).append((sc["screen"], o))

    level = {
        "source": ref_name,
        "tables": t,
        "screens": screens,
        "entrances": extract_entrances(mem, t, screens),
        "triggers": extract_triggers(mem, t),
        "anims": extract_anims(mem, t),
    }
    patterns = search_patterns(dumps, t, records)
    changes = record_changes(dumps, records)

    out_dir.mkdir(exist_ok=True)
    (out_dir / "level.json").write_text(json.dumps(level, indent=1))
    (out_dir / "tiles.json").write_text(json.dumps({"info": tiles_info, "tiles": tiles}))
    (out_dir / "object_changes.json").write_text(json.dumps(changes, indent=1))
    (out_dir / "report.txt").write_text(text_report(level, tiles_info, patterns, changes))
    print(f"read {len(dumps)} dumps, wrote level.json, tiles.json, "
          f"object_changes.json, report.txt to {out_dir}")


if __name__ == "__main__":
    main()
