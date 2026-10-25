"""Export the Hammerfist sprite frames and player poses for Godot.

Usage:  python export_sprites.py unpacked/level1.bin level1

Frames are packed. A decoder in each level (found by code signature, since
every level puts it at a different address) unpacks them into the 40-slot
sprite buffer at $2800:
  - With escape E ($C8 in levels 1-2, $48 in 3-4): E+1..E+7 = run of
    (b & 7) zero bytes, E = next byte is literal, any other byte is literal;
    63 bytes per frame.
  - Two pointer tables of words relative to the data base. Table B (126
    entries) is used for the player and the effect sprite; table A starts
    $FC bytes later and is used by enemy/object poses.
  - Bit 7 of the pointer's high byte marks a multicolour frame. Mirroring
    reverses each row and flips bits through $1000 (pairs, multicolour) or
    $1100 (single bits, hires).

Characters are drawn as a hires outline sprite (colour 0, in front) on top of
a multicolour fill sprite. Each hardware sprite gets three buffer slots and is
stacked two frames tall by switching the pointer mid-sprite ($18A0 builds the
seam slot), so a character is 24x42.

Player poses: word table at $1C48 (core code, shared by all levels). Record:
  dx, dy, top hires, top multi, top colour, legs hires, legs multi,
  legs colour | $80 (effect sprite follows: dx, dy, frame, attribute)
dx is subtracted instead of added when facing left. 84 poses for both
characters (Metalisis has top colour 5); 0-30 and 31-59 are the main sets,
60-83 idle stances, the electrocuted poses and extra kicks.

Enemies and objects ("actors"): a level object record's bytes $16-$17 point
at an animation list ($A993 in level 1 sets it). A list is a run of 3-byte
entries: pose pointer, frames to hold it (bit 7 = last entry, loop back to the
start). The AI switches sequences by pointing at another list; those pointers
are found as immediate operands passed to the setter, or in pointer tables
read just before calling it. Sequences are stored back to back, so scanning
on past an end flag finds the ones in between.
A pose ($AC42) is a width byte, then pieces until $FF: table A frame,
attribute (low nibble colour, bit 4 multicolour, bit 6 no dx/dy follows,
bit 7 a second frame is stacked below and follows), dx, dy. Mirrored, a
piece's dx becomes width - dx.

Writes game/sprites/<name>/sprites.json and memory.bin (the 64KB image, core
included), and preview PNGs to extracted/<name>/.
"""
import json
import re
import sys
from pathlib import Path

from PIL import Image, ImageDraw

from export_godot import PALETTE

ROOT = Path(__file__).parent
CORE = [(0x0400, 0x0590), (0x1000, 0x2A00), (0x2C00, 0x3400)]   # resident from the boot file
# ($0400-$058F: the status bar rows and their colours at $04C8)
PLAYER_TABLE = 0x1C48
PLAYER_POSES = 84
TABLE_B_COUNT = 126
MC0, MC1 = 8, 0    # $D025/$D026, set once at start-up ($1831)

SIG_TABLE_B = rb"\x84\x7b\x48\x8a\x0a\x08\x18\x69(.)\x85\x1e\xa9(.)"
SIG_TABLE_A = rb"\x06\x1e\x08\xa9(.)\x18\x65\x1e\x85\x1e\xa9\x00\x69(.)"
SIG_DATA = rb"\x18\x69(.)\xaa\xc8\xb1\x1e\xf0.\x48\x29\x7f\x69(.)"
SIG_ESCAPE = rb"\xe8\xc9.\xb0\x19\xc9(.)\x90\x15"   # CMP #E+8 / CMP #E
# STA $1322,X / TYA / STA $1326,X / LDA #0 / STA $132A,X: set an actor's animation
SIG_SET_ANIM = rb"\x9d\x22\x13\x98\x9d\x26\x13\xa9\x00\x9d\x2a\x13"
MAX_PIECES = 6


def load(path):
    mem = bytearray(Path(path).read_bytes()[-65536:])
    if not mem[PLAYER_TABLE]:
        boot = (Path(path).parent / "level1.bin").read_bytes()[-65536:]
        for start, end in CORE:
            mem[start:end] = boot[start:end]
    return bytes(mem)


def signature(mem, pattern):
    found = list(re.finditer(pattern, mem, re.S))
    if len(found) != 1:
        raise ValueError(f"signature {pattern!r}: {len(found)} matches")
    groups = found[0].groups()
    return groups[0][0] | (groups[1][0] << 8 if len(groups) > 1 else 0)


def decode(mem, data_base, escape, entry):
    lo, hi = mem[entry], mem[entry + 1]
    if hi == 0:
        return None
    p = data_base + (lo | (hi & 0x7F) << 8)
    out = bytearray()
    while len(out) < 63:
        b = mem[p]
        p += 1
        if escape < b < escape + 8:
            out += bytes(b & 7)
        elif b == escape:
            out.append(mem[p])
            p += 1
        else:
            out.append(b)
    return {"multi": bool(hi & 0x80), "data": out[:63].hex()}


def frames(mem):
    table_b = signature(mem, SIG_TABLE_B)
    table_a = signature(mem, SIG_TABLE_A)
    base = signature(mem, SIG_DATA)
    escape = signature(mem, SIG_ESCAPE)
    assert table_a == table_b + 2 * TABLE_B_COUNT
    first = min(base + (mem[a] | (mem[a + 1] & 0x7F) << 8)
                for a in range(table_b, table_a, 2) if mem[a + 1])
    count_a = (first - table_a) // 2
    b = [decode(mem, base, escape, table_b + 2 * i) for i in range(TABLE_B_COUNT)]
    a = [decode(mem, base, escape, table_a + 2 * i) for i in range(count_a)]
    return {"table_b": f"${table_b:04X}", "table_a": f"${table_a:04X}",
            "frames_b": b, "frames_a": a}


def signed(v):
    return v - 256 if v & 0x80 else v


def player_poses(mem):
    poses = []
    for i in range(PLAYER_POSES):
        p = mem[PLAYER_TABLE + 2 * i] | mem[PLAYER_TABLE + 2 * i + 1] << 8
        r = mem[p:p + 12]
        pose = {"dx": signed(r[0]), "dy": signed(r[1]),
                "top": [r[2], r[3]], "top_colour": r[4] & 15,
                "legs": None if r[5] == 0xFF else [r[5], r[6]],
                "legs_colour": r[7] & 15, "effect": None}
        if r[7] & 0x80:
            pose["effect"] = {"dx": signed(r[8]), "dy": signed(r[9]),
                              "frame": r[10], "colour": r[11] & 15,
                              "multi": bool(r[11] & 0x10)}
        poses.append(pose)
    return poses


def read_pose(mem, a, frames_a):
    """Pose at `a`, or None if the bytes there do not look like one."""
    pieces, p = [], a + 1
    while mem[p] != 0xFF:
        if len(pieces) == MAX_PIECES or mem[p] >= len(frames_a) or not frames_a[mem[p]]:
            return None
        frame, attr = mem[p], mem[p + 1]
        p += 2
        dx = dy = 0
        if not attr & 0x40:
            dx, dy = signed(mem[p]), mem[p + 1]
            p += 2
        below = None
        if attr & 0x80:
            below = mem[p]
            p += 1
            if below >= len(frames_a) or not frames_a[below]:
                return None
        pieces.append({"frame": frame, "colour": attr & 15, "dx": dx, "dy": dy,
                       "below": below})
    return {"width": mem[a], "pieces": pieces} if pieces else None


def anim_starts(mem, records):
    """Known sequence starts: record pointers and pointers handed to the setter."""
    starts = {r[0x16] | r[0x17] << 8 for r in records}
    found = list(re.finditer(SIG_SET_ANIM, mem, re.S))
    if len(found) == 1:
        setter = found[0].start()
        target = re.escape(bytes([setter & 0xFF, setter >> 8]))
        # LDA #lo / LDY #hi / JSR or JMP setter
        for m in re.finditer(rb"\xa9(.)\xa0(.)[\x20\x4c]" + target, mem, re.S):
            starts.add(m.group(1)[0] | m.group(2)[0] << 8)
        # LDA tbl,Y / PHA / LDA tbl+1,Y / TAY / PLA / JSR setter
        for m in re.finditer(rb"\xb9(..)\x48\xb9..\xa8\x68\x20" + target, mem, re.S):
            t = m.group(1)[0] | m.group(1)[1] << 8
            for i in range(16):
                starts.add(mem[t + 2 * i] | mem[t + 2 * i + 1] << 8)
    return starts


def actor_anims(mem, records, frames_a):
    """{sequence start: [[pose, frames], ...]} and {pose address: pose}."""
    anims, poses = {}, {}

    def entry_ok(e):
        pose = mem[e] | mem[e + 1] << 8
        if not 0x0800 <= pose < 0xFF00 or not 0 < mem[e + 2] & 0x7F <= 100:
            return False
        if pose not in poses:
            got = read_pose(mem, pose, frames_a)
            if got is None:
                return False
            poses[pose] = got
        return True

    for start in sorted(anim_starts(mem, records)):
        e = start
        while e not in anims and entry_ok(e):
            seq, first = [], e
            while entry_ok(e):
                seq.append([f"${mem[e] | mem[e + 1] << 8:04X}", mem[e + 2] & 0x7F])
                e += 3
                if mem[e - 1] & 0x80:
                    break
            anims[first] = seq
    return ({f"${k:04X}": v for k, v in sorted(anims.items())},
            {f"${k:04X}": v for k, v in sorted(poses.items())})


def blit(img, frame, x, y, colour):
    data = bytes.fromhex(frame["data"])
    for row in range(21):
        for col in range(3):
            b = data[row * 3 + col]
            if frame["multi"]:
                for k in range(4):
                    v = b >> (6 - 2 * k) & 3
                    if v:
                        c = PALETTE[(0, MC0, colour, MC1)[v]]
                        img.putpixel((x + col * 8 + k * 2, y + row), c)
                        img.putpixel((x + col * 8 + k * 2 + 1, y + row), c)
            else:
                for k in range(8):
                    if b & 0x80 >> k:
                        img.putpixel((x + col * 8 + k, y + row), PALETTE[colour])


def draw_pose(img, ox, oy, pose, fb):
    """Draw at anchor (ox, oy) facing right, back to front like the VIC."""
    x, y = ox + pose["dx"], oy + pose["dy"]
    if e := pose["effect"]:
        if f := fb[e["frame"]]:
            blit(img, f, x + e["dx"], y + e["dy"], e["colour"])
    for part, colour, yy in (("top", "top_colour", 0), ("legs", "legs_colour", 21)):
        if pose[part]:
            hires, multi = pose[part]
            if fb[multi]:
                blit(img, fb[multi], x, y + yy, pose[colour])
            if fb[hires]:
                blit(img, fb[hires], x, y + yy, 0)


def draw_actor_pose(img, ox, oy, pose, fa, mirror=False):
    for pc in pose["pieces"]:
        dx = pose["width"] - pc["dx"] if mirror else pc["dx"]
        for frame, yy in ((pc["frame"], 0), (pc["below"], 21)):
            if frame is None:
                continue
            tmp = Image.new("RGBA", (24, 21), (0, 0, 0, 0))
            blit(tmp, fa[frame], 0, 0, pc["colour"])
            if mirror:
                tmp = tmp.transpose(Image.FLIP_LEFT_RIGHT)
            img.paste(tmp, (ox + dx, oy + pc["dy"] + yy), tmp)


def actor_preview(fr, anims, poses, path):
    """One row per sequence, its poses left to right, labelled with its address."""
    cell, cols, row_h, left = 56, 12, 64, 60
    img = Image.new("RGB", (left + cols * cell, len(anims) * row_h), (96, 96, 112))
    draw = ImageDraw.Draw(img)
    for r, (start, seq) in enumerate(anims.items()):
        draw.text((2, r * row_h + 2), start, fill=(255, 255, 255))
        for c, (pose, _) in enumerate(seq[:cols]):
            draw_actor_pose(img, left + c * cell + 8, r * row_h + 2, poses[pose], fr["frames_a"])
    img.save(path)


def preview(fr, poses, path):
    cell_w, cell_h, cols = 64, 52, 10
    img = Image.new("RGB", (cols * cell_w, -(-len(poses) // cols) * cell_h), (96, 96, 112))
    for i, pose in enumerate(poses):
        draw_pose(img, (i % cols) * cell_w + 16, (i // cols) * cell_h + 6, pose, fr["frames_b"])
    img.resize((img.width * 2, img.height * 2), Image.NEAREST).save(path)


def main():
    src, name = sys.argv[1], sys.argv[2]
    mem = load(src)
    fr = frames(mem)
    poses = player_poses(mem)
    level = json.loads((ROOT / "extracted" / name / "level.json").read_text())
    records = [bytes.fromhex(o["raw"]) for sc in level["screens"] for o in sc["objects"]]
    anims, actor_poses = actor_anims(mem, records, fr["frames_a"])
    out = ROOT / "game" / "sprites" / name
    out.mkdir(parents=True, exist_ok=True)
    doc = {"source": Path(src).name, "mc0": MC0, "mc1": MC1, **fr, "player_poses": poses,
           "anims": anims, "poses": actor_poses}
    (out / "sprites.json").write_text(json.dumps(doc, separators=(",", ":")))
    # the whole memory image: actor code in Godot reads the game's own tables
    # (animation lists, poses, hitboxes, paths) by address
    (out / "memory.bin").write_bytes(mem)
    ext = ROOT / "extracted" / name
    ext.mkdir(parents=True, exist_ok=True)
    preview(fr, poses, ext / "player_poses.png")
    actor_preview(fr, anims, actor_poses, ext / "actor_anims.png")
    print(f"{name}: {sum(f is not None for f in fr['frames_b'])}/{len(fr['frames_b'])} B frames, "
          f"{sum(f is not None for f in fr['frames_a'])}/{len(fr['frames_a'])} A frames, "
          f"{len(poses)} player poses, {len(anims)} actor sequences, {len(actor_poses)} poses")


if __name__ == "__main__":
    main()
