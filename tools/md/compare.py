"""Play the same input in the Godot game and the Mega Drive ROM; compare the player frame by frame.

    uv run tools/md/compare.py INPUT.json [--level=1] [--show=N] [--rom=md/out/rom.bin] [--actors] [--poke=ADDR,VAL]

(--poke=1208,ff with --entrance=31: switch 8 on, so the level ends on screen 7.)

--actors: enemies on in both (without it, both play with none: Godot's --no-actors), and
the four actors compared too (x, y, state, hp, facing, animation, pose), and the energy.

INPUT.json is Godot's --input format: [[frames, joy], ...], joy an active-low $DC00 byte
(255 idle, 251 left, 247 right, 239 fire, 238 fire+up, 231 fire+right).
The ROM is run in test mode (main.c: test_magic): one joystick byte per game frame,
its state read back from RAM after each frame (test_rec).
Prints the first frames that differ (or "same").
"""
import argparse
import ctypes as C
import json
import re
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).parent))
from mdrun import Runner  # noqa: E402
from capture_screens import GODOT  # noqa: E402

FIELDS = ["x", "y", "pose", "act", "st", "face", "ph", "char", "morph", "dly", "screen"]
ACTOR_FIELDS = ["x", "y", "state", "hp", "face", "anim", "pose"]


def actor_rows(actors):
    return [None if a is None else {k: (int(a[k], 16) if isinstance(a[k], str) else a[k])
                                    for k in ACTOR_FIELDS} for a in actors]


def joys(script):
    out = []
    for frames, j in script:
        out += [int(j)] * int(frames)
    return out


def godot_trace(script_path: Path, level: int, entrance: int = -1, with_actors: bool = False, poke=None,
                energy=None):
    out = Path(tempfile.mkdtemp()) / "trace.json"
    args = [str(GODOT), "--headless", "--path", str(ROOT / "game"), "res://game.tscn", "--",
            f"--level={level}", f"--input={script_path}", f"--trace={out}", "--smooth=0"]
    if not with_actors:
        args.append("--no-actors")
    if entrance >= 0:
        args.append(f"--entrance={entrance}")
    if poke:
        args.append(f"--poke={poke}")
    if energy is not None:
        args.append(f"--energy={energy},{energy}")
    res = subprocess.run(args, capture_output=True, text=True, check=False)
    if not out.exists():                # (Godot failed: show the end of what it said)
        sys.exit("Godot wrote no trace:\n" + "\n".join((res.stdout + res.stderr).splitlines()[-25:]))
    rows = []
    for r in json.loads(out.read_text()):
        row = {k: r[k] for k in FIELDS}
        if with_actors:
            row["energy"] = list(r["energy"])
            row["actors"] = actor_rows(r["actors"])
        rows.append(row)
    return rows


def symbols(rom: Path):
    syms = {}
    for line in (rom.parent / "symbol.txt").read_text().splitlines():
        m = re.match(r"([0-9a-f]{8}) \w (\w+)", line)
        if m:
            syms[m.group(2)] = int(m.group(1), 16) & 0xFFFF
    return syms


class Ram:
    """The Mega Drive's 64 KB work RAM through the core (byte order found by test)."""

    def __init__(self, runner):
        core = runner.core
        core.retro_get_memory_data.restype = C.c_void_p
        core.retro_get_memory_size.restype = C.c_size_t
        self.ptr = core.retro_get_memory_data(2)
        self.size = core.retro_get_memory_size(2)
        self.swap = None

    def raw(self, a, n):
        return C.string_at(self.ptr + a, n)

    def byte(self, a):
        return C.string_at(self.ptr + (a ^ (1 if self.swap else 0)), 1)[0]

    def put(self, a, v):
        C.memset(self.ptr + (a ^ (1 if self.swap else 0)), v & 0xFF, 1)

    def word(self, a):
        return self.byte(a) << 8 | self.byte(a + 1)

    def put_word(self, a, v):
        self.put(a, v >> 8)
        self.put(a + 1, v)


def rom_trace(rom: Path, frames: list, entrance: int = -1, with_actors: bool = False, poke=None, energy=None,
              level: int = 1):
    syms = symbols(rom)
    r = Runner(rom)
    ram = Ram(r)
    ram.swap = True             # Genesis Plus GX keeps RAM as 16-bit words, byte-swapped on x86
    magic, rec_at = syms["test_magic"], syms["test_rec"]
    out = []
    last = -1
    guard = 0
    while len(out) < len(frames) and guard < len(frames) * 4 + 200:
        guard += 1
        ram.put_word(magic, 0x7E57)
        ram.put(syms["test_entrance"], entrance + 1)
        ram.put(syms["test_level"], level)
        ram.put(syms["test_no_actors"], 0 if with_actors else 1)
        if energy is not None:
            ram.put(syms["test_energy"], energy + 1)
        if poke:
            pa, pv = (int(v, 16) for v in poke.split(","))
            ram.put_word(syms["test_poke_addr"], pa)
            ram.put(syms["test_poke_val"], pv)
        n = ram.word(syms["test_frame"])
        ram.put(syms["test_joy"], frames[n] if n < len(frames) else 0xFF)
        r.run("")
        if ram.word(syms["test_frame"]) != n:
            b = bytes(ram.byte(rec_at + i) for i in range(20))
            frame, x, y = struct.unpack(">Hhh", b[:6])
            pose, act, st, face, ph, ch, morph, dly, scr, vis, e0, e1 = b[6:18]
            if frame != last + 1:
                print(f"warning: ROM frame {frame} after {last}")
            last = frame
            row = dict(x=x, y=y, pose=pose, act=act, st=st, face=face, ph=ph, char=ch,
                       morph=morph, dly=dly, screen=scr)
            if with_actors:
                row["energy"] = [e0, e1]
                acts = []
                for i in range(4):
                    a = bytes(ram.byte(syms["test_actors"] + i * 12 + k) for k in range(12))
                    if not a[0]:
                        acts.append(None)
                        continue
                    ax = struct.unpack(">h", a[1:3])[0]
                    acts.append(dict(x=ax, y=a[3], state=a[4], hp=a[5], face=a[6],
                                     anim=a[7] << 8 | a[8], pose=a[9] << 8 | a[10]))
                row["actors"] = acts
            out.append(row)
    if not out:
        sys.exit("ROM test mode not answering")
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("input", type=Path, nargs="?")
    ap.add_argument("--entrance", type=int, default=-1)
    ap.add_argument("--random", help="seed,frames: random input (held 2-40 frames each) instead of INPUT")
    ap.add_argument("--level", type=int, default=1)
    ap.add_argument("--rom", type=Path, default=ROOT / "md/out/rom.bin")
    ap.add_argument("--show", type=int, default=6)
    ap.add_argument("--actors", action="store_true", help="enemies on; compare them too")
    ap.add_argument("--energy", type=int, help="both characters' energy at the start (Godot's --energy)")
    ap.add_argument("--poke", help="ADDR,VAL (hex): a byte of the level's memory set at the start in both (Godot's --poke)")
    a = ap.parse_args()
    if a.random:
        import random
        seed, total = (int(v) for v in a.random.split(","))
        rng = random.Random(seed)
        choices = [255, 255, 251, 247, 254, 253, 239, 238, 237, 235, 231, 250, 246, 249, 245]
        script, n = [], 0
        while n < total:
            k = rng.randint(2, 40)
            script.append([k, rng.choice(choices)])
            n += k
        a.input = Path(tempfile.mkdtemp()) / "random.json"
        a.input.write_text(json.dumps(script))
    a.input = a.input.resolve()            # Godot reads it from its own folder
    script = json.loads(a.input.read_text())
    frames = joys(script)
    g = godot_trace(a.input, a.level, a.entrance, a.actors, a.poke, a.energy)
    m = rom_trace(a.rom, frames, a.entrance, a.actors, a.poke, a.energy, a.level)
    n = min(len(g), len(m))
    bad = [i for i in range(n) if g[i] != m[i]]
    print(f"Godot {len(g)} frames, ROM {len(m)} frames, compared {n}")
    if not bad:
        print("same")
        return
    print(f"{len(bad)} frames differ; first at {bad[0]}")
    for i in range(max(0, bad[0] - 2), min(n, bad[0] + a.show)):
        diff = {k: (g[i][k], m[i][k]) for k in g[i] if g[i][k] != m[i][k]}
        print(i, "joy", frames[i] if i < len(frames) else "-", "godot", g[i], "\n    diff", diff)


if __name__ == "__main__":
    main()
