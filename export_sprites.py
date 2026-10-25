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

Writes game/sprites/<name>/sprites.json and a preview PNG to extracted/<name>/.
"""
import json
import re
import sys
from pathlib import Path

from PIL import Image

from export_godot import PALETTE

ROOT = Path(__file__).parent
CORE = [(0x1000, 0x2A00), (0x2C00, 0x3400)]   # resident from the boot file
PLAYER_TABLE = 0x1C48
PLAYER_POSES = 84
TABLE_B_COUNT = 126
MC0, MC1 = 8, 0    # $D025/$D026, set once at start-up ($1831)

SIG_TABLE_B = rb"\x84\x7b\x48\x8a\x0a\x08\x18\x69(.)\x85\x1e\xa9(.)"
SIG_TABLE_A = rb"\x06\x1e\x08\xa9(.)\x18\x65\x1e\x85\x1e\xa9\x00\x69(.)"
SIG_DATA = rb"\x18\x69(.)\xaa\xc8\xb1\x1e\xf0.\x48\x29\x7f\x69(.)"
SIG_ESCAPE = rb"\xe8\xc9.\xb0\x19\xc9(.)\x90\x15"   # CMP #E+8 / CMP #E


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
    out = ROOT / "game" / "sprites" / name
    out.mkdir(parents=True, exist_ok=True)
    doc = {"source": Path(src).name, "mc0": MC0, "mc1": MC1, **fr, "player_poses": poses}
    (out / "sprites.json").write_text(json.dumps(doc, separators=(",", ":")))
    ext = ROOT / "extracted" / name
    ext.mkdir(parents=True, exist_ok=True)
    preview(fr, poses, ext / "player_poses.png")
    print(f"{name}: {sum(f is not None for f in fr['frames_b'])}/{len(fr['frames_b'])} B frames, "
          f"{sum(f is not None for f in fr['frames_a'])}/{len(fr['frames_a'])} A frames, "
          f"{len(poses)} player poses")


if __name__ == "__main__":
    main()
