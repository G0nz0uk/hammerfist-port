"""Export a level's gameplay data and player poses for the Mega Drive build.

    uv run tools/md/export_level.py 1

Writes:
  md/res/levelN/mem.bin      the level's 64 KB memory image (gameplay reads its tables by address)
  md/src/gen/levelN.c        zones, boxes, entrances, player pose tiles, the C64 palette

Player poses (sprites.json player_poses): each is drawn the way PlayerSprite builds it:
a multicolour fill with a hires outline in front, top frame over legs frame (21 rows
each), into a 24x48 picture = two 3x3-cell sprites. Pixels use palette line 3 slots, so
colours can be changed per pose and for the flashes without new tiles:
  1 outline   2 mc0   3 mc1   4 top fill colour   5 legs fill colour
(the C64 multicolour bits: 01 mc0, 10 the sprite's colour, 11 mc1).
"""
import json
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

# VICE "pepto" palette (same as C64Sprites.PALETTE)
PEPTO = [(0x00, 0x00, 0x00), (0xFF, 0xFF, 0xFF), (0x68, 0x37, 0x2B), (0x70, 0xA4, 0xB2),
         (0x6F, 0x3D, 0x86), (0x58, 0x8D, 0x43), (0x35, 0x28, 0x79), (0xB8, 0xC7, 0x6F),
         (0x6F, 0x4F, 0x25), (0x43, 0x39, 0x00), (0x9A, 0x67, 0x59), (0x44, 0x44, 0x44),
         (0x6C, 0x6C, 0x6C), (0x9A, 0xD2, 0x84), (0x6C, 0x5E, 0xB5), (0x95, 0x95, 0x95)]


def md_colour(rgb):
    r, g, b = ((v + 18) // 36 for v in rgb)
    r, g, b = (min(7, v) for v in (r, g, b))
    return (b << 9) | (g << 5) | (r << 1)


def frame_pixels(frame, fill_slot):
    """24x21 grid of slots for one frame (None frame -> all 0)."""
    grid = [[0] * 24 for _ in range(21)]
    if frame is None:
        return grid
    data = bytes.fromhex(frame["data"])
    for row in range(21):
        for col in range(3):
            b = data[row * 3 + col]
            if frame["multi"]:
                for k in range(4):
                    v = (b >> (6 - 2 * k)) & 3
                    slot = [0, 2, fill_slot, 3][v]
                    grid[row][col * 8 + k * 2] = slot
                    grid[row][col * 8 + k * 2 + 1] = slot
            else:
                for k in range(8):
                    if b & (0x80 >> k):
                        grid[row][col * 8 + k] = 1
    return grid


def level_at(n: int, a: int) -> int:
    """LevelData.at(): where level 1's address `a` is in level n (routines.json)."""
    f = ROOT / "game/levels" / f"level{n}" / "routines.json"
    if n == 1 or not f.exists():
        return a
    addr = lambda k: int(str(k).lstrip("$"), 16)            # Memory.addr
    m = {addr(k): addr(v) for k, v in json.loads(f.read_text()).get("addresses", {}).items()}
    return m.get(a, a)


def frame_words(fr):
    """A table A/B frame as one 3x3-cell sprite: 72 words, columns first (the sprite's own
    colour is slot 6, set when shown; mc0 2, mc1 3)."""
    g = frame_pixels(fr, 6)
    pic = [[(1 if v == 1 and fr and not fr["multi"] else v) for v in row] for row in g]
    pic = [[(6 if v == 1 else v) for v in row] for row in pic] + [[0] * 24 for _ in range(3)]
    words = []
    for cx in range(3):
        for cy in range(3):
            for y in range(8):
                v = 0
                for x in range(8):
                    v = (v << 4) | pic[cy * 8 + y][cx * 8 + x]
                words.append(v)
    return words


def slots_of(words) -> int:
    seen = {(w >> (4 * k)) & 15 for w in words for k in range(8)}
    return (1 if 2 in seen else 0) | (2 if 3 in seen else 0) | (4 if 6 in seen else 0)


def lettered(mem: bytes, frame: dict, item: int) -> dict:
    """actors.gd _lettered ($A01D): a pickup's first frame with its item's letter drawn in:
    12 rows of the middle byte (and, for item 0, the left byte too) masked ($A2F2) and filled
    from the letter table ($A29E), starting at $A28C[item]."""
    at = mem.find(0xBE)
    while at >= 0:
        if mem[at + 3] == 0xA0 and mem[at + 4] == 0x10 and mem[at + 5] == 0xB1 and mem[at + 6] == 0x1E                 and mem[at + 7] == 0x3D and mem[at + 10] == 0x1D:
            break
        at = mem.find(0xBE, at + 1)
    word = lambda a: mem[a] | mem[a + 1] << 8
    start, masks, glyphs = word(at + 1), word(at + 8), word(at + 11)
    data = bytearray(bytes.fromhex(frame["data"]))
    x, y = mem[start + item], 0x10
    while True:
        while y < 0x32:
            if y < len(data):
                data[y] = (data[y] & mem[masks + x]) | mem[glyphs + x]
            x += 1
            y += 3
        if x == 0x0C:
            x, y = 0x48, 0x0F
            continue
        break
    return {"multi": frame["multi"], "data": data.hex()}


def overlay(under, over):
    return [[o if o else u for u, o in zip(ur, orow)] for ur, orow in zip(under, over)]


def pose_picture(pose, frames_b):
    pic = [[0] * 24 for _ in range(48)]
    for half, key, slot in ((0, "top", 4), (1, "legs", 5)):
        pair = pose.get(key)
        if not pair:
            continue
        outline = frames_b[pair[0]]
        fill = frames_b[pair[1]]
        g = overlay(frame_pixels(fill, slot), frame_pixels(outline, 1))
        for r in range(21):
            pic[half * 21 + r] = g[r]
    return pic


def sprite_tiles(pic):
    """Two 3x3-cell sprites (rows 0-23, 24-47), tiles column by column, as u32 rows."""
    out = []
    for part in range(2):
        for cx in range(3):
            for cy in range(3):
                for y in range(8):
                    row = pic[part * 24 + cy * 8 + y]
                    v = 0
                    for x in range(8):
                        v = (v << 4) | row[cx * 8 + x]
                    out.append(v)
    return out


def find(mem: bytes, pattern: list, start: int = 0) -> int:
    i = start
    while True:
        i = mem.find(bytes([pattern[0]]), i)
        if i < 0:
            raise SystemExit(f"signature not found: {pattern}")
        if all(p < 0 or mem[i + k] == p for k, p in enumerate(pattern)):
            return i
        i += 1


def find_tables(m: bytes) -> dict:
    """level_state.gd _find_tables: table addresses found by the code that uses them."""
    w = lambda a: m[a] | m[a + 1] << 8  # noqa: E731
    t = {}
    init = find(m, [0xA2, 0x6F, 0xA9, 0x00, 0x9D, 0x00, 0x01, 0xCA, 0x10, 0xFA, 0xA2, 0x1F, 0x9D, 0x40, 0x12])
    t["lifts"] = w(init + 0x19) - 4
    t["lifts_end"] = m[init + 0x15]
    t["breakables"] = w(init + 0x44)
    t["breakables_end"] = m[init + 0x40]
    t["object_count"] = w(init + 0x55)
    t["objects"] = w(init + 0x5A)
    t["triggers"] = w(init + 0xA2) - 2
    t["triggers_end"] = m[init + 0x9E]
    brk = find(m, [0xAA, 0xA5, 0xBA, 0x3D])
    t["handler_breakable"] = brk
    t["break_info"] = w(brk + 0x37) - 1
    d = find(m, [0xE0, -1, 0xB0, 0x35, 0x20])
    t["door_count"] = m[d + 1]
    t["doors"] = w(d + 8)
    t["door_frames"] = w(d + 0x1B)
    r = find(m, [0xA6, 0x99, 0xE4, 0x9A, 0xD0, 0x01, 0x60, 0xBD, 0x40, 0x12, 0x29, 0x20])
    t["door_widths"] = w(r + 0xA1)
    t["door_chars"] = w(r + 0xD2)
    ld = find(m, [0xBD, -1, -1, 0x4A, 0x08, 0xA8, 0xB9, -1, -1, 0x18, 0x7D])
    row = find(m, [0xA0, 0x00, 0xBD, -1, -1, 0x91, 0x1C, 0xBD, -1, -1, 0x91, 0x1A, 0xE8, 0xC8, 0xC0], ld)
    t["lift_width"] = m[row + 15]
    t["lift_colours"] = w(row + 3)
    t["lift_chars"] = w(row + 8)
    sh = find(m, [0xA0, t["lift_width"] - 1, 0xB9, -1, -1, 0x91, 0x1A, 0xB9, -1, -1, 0x91, 0x1C, 0x88, 0x10], ld - 0x80)
    t["shaft_chars"] = w(sh + 3)
    t["shaft_colours"] = w(sh + 8)
    on = find(m, [0xA9, 0x00, 0x85, 0x34, 0x86, 0x2D, 0xA6, 0x72, 0x20])
    t["lift_floor_skip"] = m[on + 0x23] | m[on + 0x29] << 8
    return t


HK_NONE, HK_BREAKABLE, HK_KICK_DOOR, HK_OPEN_DOOR, HK_STRONG_DOOR, HK_TANK = range(6)


def handler_kind(m: bytes, a: int, t: dict, level: int) -> int:
    """level_state.gd _handler_kind."""
    if a == t["handler_breakable"]:
        return HK_BREAKABLE
    if m[a] == 0xA6 and m[a + 1] == 0xBA and m[a + 2] == 0x10:
        return HK_KICK_DOOR
    if m[a] == 0x18 and m[a + 1] == 0x65 and m[a + 2] == 0x99:
        return HK_OPEN_DOOR
    if m[a] == 0xAE and m[a + 3] == 0xE0 and m[a + 5] == 0xB0 and m[a + 7] == 0xA5 and m[a + 8] == 0xBF:
        return HK_STRONG_DOOR
    if level == 2 and a == 0x8E5A:
        return HK_TANK
    return HK_NONE


def main():
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 1
    name = f"level{n}"
    level = json.loads((ROOT / "game/levels" / name / "level.json").read_text())
    sprites = json.loads((ROOT / "game/sprites" / name / "sprites.json").read_text())
    res = ROOT / "md/res" / name
    res.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(ROOT / "game/sprites" / name / "memory.bin", res / "mem.bin")

    p = f"l{n}"
    L = ["// made by tools/md/export_level.py: do not edit", "#include <genesis.h>", '#include "../level.h"', ""]

    # zones and boxes, per screen
    zones, zone_first, boxes, box_first = [], [], [], []
    for s in level["screens"]:
        zone_first.append(len(zones))
        for z in s["zones"]:
            zones.append((z["x"][0], z["x"][1], z["y"][0], z["y"][1], z["type"], z["param"]))
        box_first.append(len(boxes))
        for b in s["boxes"]:
            boxes.append((b["x"][0], b["x"][1], b["y"][0], b["y"][1]))
    zone_first.append(len(zones))
    box_first.append(len(boxes))
    L.append(f"static const Zone {p}_zones[] = {{")
    L += ["    {%d, %d, %d, %d, %d, %d}," % z for z in zones] or ["    {0}"]
    L.append("};")
    L.append(f"static const u16 {p}_zone_first[] = {{{', '.join(map(str, zone_first))}}};")
    L.append(f"static const ScreenBox {p}_boxes[] = {{")
    L += ["    {%d, %d, %d, %d}," % b for b in boxes] or ["    {0}"]
    L.append("};")
    L.append(f"static const u16 {p}_box_first[] = {{{', '.join(map(str, box_first))}}};")

    ents = level["entrances"]
    L.append(f"static const Entrance {p}_entrances[] = {{")
    L += ["    {%d, %d, %d}," % (e["screen"], e["x"], e["y"]) for e in ents]
    L.append("};")

    # player poses
    poses = sprites["player_poses"]
    L.append(f"static const s8 {p}_pose_dx[] = {{{', '.join(str(q['dx']) for q in poses)}}};")
    L.append(f"static const s8 {p}_pose_dy[] = {{{', '.join(str(q['dy']) for q in poses)}}};")
    L.append(f"static const u8 {p}_pose_top_colour[] = {{{', '.join(str(q['top_colour'] or 0) for q in poses)}}};")
    L.append(f"static const u8 {p}_pose_legs_colour[] = {{{', '.join(str(q['legs_colour'] or 0) for q in poses)}}};")
    # a pose's effect sprite (fist flash, the uppercut's fist, ...: player_sprite.gd), behind
    # the top and legs: a table B frame (255: none), its offset and colour
    fx = [q.get("effect") or {} for q in poses]
    L.append(f"static const u8 {p}_pose_fx_frame[] = {{{', '.join(str(e.get('frame', 255)) for e in fx)}}};")
    L.append(f"static const s8 {p}_pose_fx_dx[] = {{{', '.join(str(e.get('dx', 0)) for e in fx)}}};")
    L.append(f"static const s8 {p}_pose_fx_dy[] = {{{', '.join(str(e.get('dy', 0)) for e in fx)}}};")
    L.append(f"static const u8 {p}_pose_fx_colour[] = {{{', '.join(str(e.get('colour', 0)) for e in fx)}}};")
    L.append(f"static const u32 {p}_pose_tiles[] = {{")
    for q in poses:
        words = sprite_tiles(pose_picture(q, sprites["frames_b"]))
        for i in range(0, len(words), 8):
            L.append("    " + ", ".join(f"0x{w:08X}" for w in words[i:i + 8]) + ",")
    L.append("};")

    # single sprite frames (tables B and A: shots, sparkles, later the enemies), one 3x3-cell
    # sprite each; the sprite's own colour is slot 6 (set when shown), mc0 2, mc1 3
    for tab in ("b", "a"):
        frames = sprites["frames_" + tab]
        L.append(f"static const u32 {p}_frames_{tab}[] = {{")
        for fr in frames:
            words = frame_words(fr)
            L.append("    " + ", ".join(f"0x{w:08X}" for w in words) + ",")
        L.append("};")
        L.append(f"static const u8 {p}_frames_{tab}_used[] = {{{', '.join('1' if fr else '0' for fr in frames)}}};")
        # the slots each frame draws with: bit 0 mc0 (2), 1 mc1 (3), 2 its own (6)
        L.append(f"static const u8 {p}_frames_{tab}_slots[] = {{{', '.join(str(slots_of(frame_words(fr))) for fr in frames)}}};")

    # --- the level's tables, found in its code as level_state.gd's _find_tables does ---
    mem = (ROOT / "game/sprites" / name / "memory.bin").read_bytes()
    T = find_tables(mem)

    # a pickup's first frame with each item's letter (actors.gd _lettered): the pickup
    # animation ($AAF4 in level 1; LevelData.at for the others) -> its first pose's first piece
    pickup_anim = level_at(n, 0xAAF4)
    pose = mem[pickup_anim] | mem[pickup_anim + 1] << 8
    pickup_frame = mem[pose + 1]
    L.append(f"static const u32 {p}_lettered[] = {{")
    lslots = []
    for item in range(8):
        words = frame_words(lettered(mem, sprites["frames_a"][pickup_frame], item))
        lslots.append(slots_of(words))
        L.append("    " + ", ".join(f"0x{w:08X}" for w in words) + ",")
    L.append("};")
    L.append(f"static const u8 {p}_lettered_slots[] = {{{', '.join(map(str, lslots))}}};")

    # map tiles: chars and colours (tiles.json), and the playfield charsets
    tiles = json.loads((ROOT / "game/levels" / name / "tiles.json").read_text())["tiles"]
    L.append(f"static const u8 {p}_tile_chars[] = {{")
    for td in tiles:
        L.append("    " + ", ".join(str(c) for row in td["chars"] for c in row) + ",")
    L.append("};")
    L.append(f"static const u8 {p}_tile_colours[] = {{")
    for td in tiles:
        L.append("    " + ", ".join(str(c) for row in td["colours"] for c in row) + ",")
    L.append("};")
    L.append(f"static const u8 {p}_charsets[] = {{")
    for cs in level["charsets"]:
        b = bytes.fromhex(cs)
        for i in range(0, len(b), 16):
            L.append("    " + ", ".join(str(v) for v in b[i:i + 16]) + ",")
    L.append("};")

    # screens: map, colours, gfx set, handlers, overrides
    scr, ovl, hnd = [], [], []
    for s in level["screens"]:
        o0, h0 = len(ovl), len(hnd)
        for o in s["tile_overrides"]:
            ovl.append((o["flag"], o["col"], o["row"], o["tile"]))
        for h in s["handlers"]:
            ha = int(h["handler"][1:], 16)
            hnd.append((int(h["key"][0][1:], 16), int(h["key"][1][1:], 16),
                        handler_kind(mem, ha, T, n), h["arg"], ha))
        scr.append((s, o0, len(ovl) - o0, h0, len(hnd) - h0))
    L.append(f"static const ScreenInfo {p}_screen_info[] = {{")
    for s, o0, on, h0, hn in scr:
        tl = ", ".join(str(v) for row in s["tiles"] for v in row)
        c = s["colours"]
        L.append(f"    {{{{{tl}}}, {{{c[0]}, {c[1]}, {c[2]}}}, {s['gfx_set']}, "
                 f"0x{int(s['on_enter'][1:], 16):04X}, 0x{int(s['on_update'][1:], 16):04X}, "
                 f"{o0}, {on}, {h0}, {hn}}},")
    L.append("};")
    L.append(f"static const Override {p}_overrides[] = {{")
    L += ["    {%d, %d, %d, %d}," % o for o in ovl] or ["    {0}"]
    L.append("};")
    L.append(f"static const Handler {p}_handlers[] = {{")
    L += ["    {0x%04X, 0x%04X, %d, %d, 0x%04X}," % h for h in hnd] or ["    {0}"]
    L.append("};")

    # tile animations
    anims, steps = [], []
    for a in level["anims"]:
        anims.append((a["screen"], a["cell"], a["link"], len(steps), len(a["steps"])))
        for st in a["steps"]:
            steps.append((st["tile"], st["delay"], (1 if st["flag40"] else 0) | (2 if st["last"] else 0)))
    L.append(f"static const Anim {p}_anims[] = {{")
    L += ["    {%d, %d, %d, %d, %d}," % a for a in anims] or ["    {0}"]
    L.append("};")
    L.append(f"static const AnimStep {p}_anim_steps[] = {{")
    L += ["    {%d, %d, %d}," % s for s in steps] or ["    {0}"]
    L.append("};")

    # panels (level.json "triggers")
    pan = [(q["screen"], q["x"][0], q["x"][1], q["y"][0], q["y"][1], q["action"], q["param"])
           for q in level["triggers"]]
    L.append(f"static const Panel {p}_panels[] = {{")
    L += ["    {%d, %d, %d, %d, %d, %d, %d}," % q for q in pan] or ["    {0}"]
    L.append("};")

    # the sparkle's frames (player.gd _find_effect_frames): 17 bytes before its attributes
    attrs = bytes([0, 0x14, 0x1C, 0x14, 0x14, 0x1C, 0xFF, 0x14, 0x14, 0xFF, 0x14, 0x1C, 0x1C,
                   0xFF, 0x14, 0x14, 0x14, 0xFF])
    at = mem.find(attrs[1:])
    while at >= 0 and not (at > 17 and mem[at - 1:at - 1 + len(attrs)] == attrs):
        at = mem.find(attrs[1:], at + 1)
    ef = bytearray(mem[at - 18:at])
    ef[0] = 0
    L.append(f"static const u8 {p}_effect_frames[] = {{{', '.join(map(str, ef))}}};")

    # Other levels run level 1's routines from other addresses (tools/match_routines.py,
    # routines.json): level 1's address -> this level's (AT in level.c), and this level's
    # routines -> level 1's (l1_routine), both sorted for a binary search
    rj = ROOT / "game/levels" / name / "routines.json"
    addr = lambda v: int(v.lstrip("$"), 16)
    amap, rmap = {}, {}
    if rj.exists():
        r = json.loads(rj.read_text())
        amap = {addr(k): addr(v) for k, v in r["addresses"].items() if addr(k) != addr(v)}
        rmap = {addr(k): addr(v) for k, v in r["routines"].items()}
    for tag, m in (("at", amap), ("rt", rmap)):
        ks = sorted(m)
        L.append(f"static const u16 {p}_{tag}_from[] = {{{', '.join(str(k) for k in ks) or '0'}}};")
        L.append(f"static const u16 {p}_{tag}_to[] = {{{', '.join(str(m[k]) for k in ks) or '0'}}};")

    # $8801 (level 1): LDY $13DC / BEQ / CPY #count: the level's closing explosions
    # (actors.gd setup: the record, the x / 2 and y tables)
    i = 0
    while True:
        i = mem.index(0xAC, i + 1)
        if mem[i + 1] == 0xDC and mem[i + 2] == 0x13 and mem[i + 3] == 0xF0:
            break
    j = i + 0x22
    blast = dict(count=mem[i + 6], rec=mem[j - 1] | mem[j + 3] << 8,
                 x=mem[j + 7] | mem[j + 8] << 8, y=mem[j + 0x15] | mem[j + 0x16] << 8)

    t = level["tables"]
    L.append("")
    L.append(f"const LevelData {name}_data = {{")
    L.append(f"    .at_from = {p}_at_from, .at_to = {p}_at_to, .at_count = {len(amap)},")
    L.append(f"    .rt_from = {p}_rt_from, .rt_to = {p}_rt_to, .rt_count = {len(rmap)},")
    L.append(f"    .blast_count = {blast['count']}, .blast_rec = {blast['rec']}, .blast_x = {blast['x']}, .blast_y = {blast['y']},")
    L.append(f"    .last_exit = {mem[amap.get(0xAFF5, 0xAFF5) + 6]},")
    L.append(f"    .number = {n},")
    L.append(f"    .tile_chars = {p}_tile_chars, .tile_colours = {p}_tile_colours, .charsets = {p}_charsets,")
    L.append(f"    .screen_info = {p}_screen_info, .overrides = {p}_overrides, .handlers = {p}_handlers,")
    L.append(f"    .anims = {p}_anims, .anim_count = {len(anims)}, .anim_steps = {p}_anim_steps,")
    L.append(f"    .panels = {p}_panels, .panel_count = {len(pan)},")
    L.append(f"    .ovl_flagbase = {t['ovl_flagbase']}, .effect_frames = {p}_effect_frames,")
    L.append(f"    .frames_b = {p}_frames_b, .frames_b_used = {p}_frames_b_used,")
    L.append(f"    .frames_a = {p}_frames_a, .frames_a_used = {p}_frames_a_used,")
    L.append(f"    .frames_a_slots = {p}_frames_a_slots, .frames_b_slots = {p}_frames_b_slots,")
    L.append(f"    .pose_fx_frame = {p}_pose_fx_frame, .pose_fx_dx = {p}_pose_fx_dx, .pose_fx_dy = {p}_pose_fx_dy,")
    L.append(f"    .pose_fx_colour = {p}_pose_fx_colour,")
    L.append(f"    .lettered = {p}_lettered, .lettered_slots = {p}_lettered_slots, .pickup_frame = {pickup_frame},")
    L.append("    .t = {" + ", ".join(f".{k} = {v}" for k, v in T.items()) + "},")
    L.append(f"    .screens = {len(level['screens'])},")
    L.append(f"    .zones = {p}_zones, .zone_first = {p}_zone_first,")
    L.append(f"    .boxes = {p}_boxes, .box_first = {p}_box_first,")
    L.append(f"    .entrances = {p}_entrances, .entrance_count = {len(ents)},")
    L.append(f"    .walls = {{{', '.join(str(w) for w in t['walls'])}}},")
    L.append(f"    .pose_count = {len(poses)},")
    L.append(f"    .pose_dx = {p}_pose_dx, .pose_dy = {p}_pose_dy,")
    L.append(f"    .pose_top_colour = {p}_pose_top_colour, .pose_legs_colour = {p}_pose_legs_colour,")
    L.append(f"    .pose_tiles = {p}_pose_tiles,")
    L.append(f"    .mc0 = {sprites['mc0']}, .mc1 = {sprites['mc1']},")
    L.append("};")

    out = ROOT / "md/src/gen" / f"{name}.c"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text("\n".join(L) + "\n")

    pal = ROOT / "md/src/gen/c64_palette.c"
    pal.write_text("// made by tools/md/export_level.py: the C64 (pepto) palette in Mega Drive colours\n"
                   "#include <genesis.h>\nconst u16 c64_palette[16] = {"
                   + ", ".join(f"0x{md_colour(c):03X}" for c in PEPTO) + "};\n")
    print(out, f"{len(zones)} zones, {len(boxes)} boxes, {len(ents)} entrances, {len(poses)} poses")


if __name__ == "__main__":
    main()
