"""Compare the level's 64 KB memory (the C64's RAM as the game keeps it) in Godot and the
Mega Drive ROM after a frame of the same input: finds what differs before it shows.

    uv run tools/md/memdiff.py INPUT.json FRAME [--entrance=N] [--no-actors] [--level=1]

Godot saves its memory with its md switch --dump-mem=FRAME,PATH (game.gd). The ROM's is
rebuilt from its RAM: the image in the cartridge (l1_mem) with the pages the game has
written to (level.c: mem_page_slot, mem_pages) laid over it.
"""
import argparse
import json
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).parent))
from compare import Ram, joys, symbols  # noqa: E402
from mdrun import Runner  # noqa: E402
from capture_screens import GODOT  # noqa: E402


def godot_memory(inp: Path, frame: int, level: int, entrance: int, actors: bool) -> bytes:
    out = Path(tempfile.mkdtemp()) / "mem.bin"
    args = [str(GODOT), "--headless", "--path", str(ROOT / "game"), "res://game.tscn", "--",
            f"--level={level}", f"--input={inp}", "--smooth=0", f"--dump-mem={frame},{out}"]
    if entrance >= 0:
        args.append(f"--entrance={entrance}")
    if not actors:
        args.append("--no-actors")
    subprocess.run(args, capture_output=True, check=False)
    return out.read_bytes()


def rom_memory(rom: Path, frames: list, frame: int, entrance: int, actors: bool, level: int) -> bytes:
    syms = symbols(rom)
    r = Runner(rom)
    ram = Ram(r)
    ram.swap = True
    while True:
        ram.put_word(syms["test_magic"], 0x7E57)
        ram.put(syms["test_entrance"], entrance + 1)
        ram.put(syms["test_no_actors"], 0 if actors else 1)
        n = ram.word(syms["test_frame"])
        if n == frame + 1:
            break
        ram.put(syms["test_joy"], frames[n] if n < len(frames) else 0xFF)
        r.run("")
    name = f"l{level}_mem"
    base = next(int(line.split()[0], 16) for line in (rom.parent / "symbol.txt").read_text().splitlines()
                if line.split()[1:3] == ["T", name])
    img = bytearray(rom.read_bytes()[base:base + 0x10000])
    slot = [ram.byte(syms["mem_page_slot"] + i) for i in range(256)]
    for p in range(256):
        if slot[p] != 0xFF:
            img[p * 256:(p + 1) * 256] = bytes(ram.byte(syms["mem_pages"] + slot[p] * 256 + i) for i in range(256))
    return bytes(img)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("input", type=Path)
    ap.add_argument("frame", type=int)
    ap.add_argument("--entrance", type=int, default=-1)
    ap.add_argument("--level", type=int, default=1)
    ap.add_argument("--no-actors", action="store_true")
    ap.add_argument("--rom", type=Path, default=ROOT / "md/out/rom.bin")
    a = ap.parse_args()
    inp = a.input.resolve()
    frames = joys(json.loads(inp.read_text()))
    g = godot_memory(inp, a.frame, a.level, a.entrance, not a.no_actors)
    m = rom_memory(a.rom, frames, a.frame, a.entrance, not a.no_actors, a.level)
    diff = [i for i in range(0x10000) if g[i] != m[i]]
    print(f"frame {a.frame}: {len(diff)} bytes differ")
    for i in diff[:60]:
        print(f"  ${i:04X} godot ${g[i]:02X} rom ${m[i]:02X}")


if __name__ == "__main__":
    main()
