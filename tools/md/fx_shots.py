"""Screenshots of the ROM's v2 effects: everything on a screen smashed (main.c test_wreck,
as Godot's --wreck-all), frames saved from just before.

    uv run tools/md/fx_shots.py OUT_DIR [--entrance=0] [--at=30] [--frames=80] [--sheet=29,32,36,42,50,64] [--look=c64|v2] [--level=1]

(--at=65000: nothing smashed, just play or idle.)
"""
import argparse
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(Path(__file__).parent))
from compare import Ram, symbols  # noqa: E402,F401
from mdrun import Runner  # noqa: E402


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("out", type=Path)
    ap.add_argument("--rom", type=Path, default=ROOT / "md/out/rom.bin")
    ap.add_argument("--entrance", type=int, default=0)
    ap.add_argument("--level", type=int, default=1)
    ap.add_argument("--at", type=int, default=30)
    ap.add_argument("--frames", type=int, default=80)
    ap.add_argument("--sheet", default="29,32,36,42,50,64")
    ap.add_argument("--smash", type=int, default=-1, help="only this breakable (handler arg), hit till it breaks")
    ap.add_argument("--mark", help="x,y[,butt]: game coordinates: a blow (or headbutt) there every 20 frames from --at")
    ap.add_argument("--look", choices=["c64", "v2"], help="force a look (default: the ROM's, v2)")
    ap.add_argument("--input", type=Path, help="Godot-style input to play instead of idling (then --at=0)")
    a = ap.parse_args()
    a.out.mkdir(parents=True, exist_ok=True)
    syms = symbols(a.rom)
    r = Runner(a.rom)
    ram = Ram(r)
    ram.swap = True
    joy = []
    if a.input:
        from compare import joys
        import json
        joy = joys(json.loads(a.input.read_text()))
    shots = {}
    guard = 0
    while guard < a.frames * 4 + 200:
        guard += 1
        ram.put_word(syms["test_magic"], 0x7E57)
        ram.put(syms["test_entrance"], a.entrance + 1)
        ram.put(syms["test_level"], a.level)
        ram.put_word(syms["test_wreck"], a.at)
        if a.look:
            ram.put(syms["test_look"], 1 if a.look == "c64" else 2)
        ram.put(syms["test_smash"], a.smash + 1)
        if a.mark:
            mv = a.mark.split(",")
            ram.put_word(syms["test_mark_x"], int(mv[0]))
            ram.put_word(syms["test_mark_y"], int(mv[1]))
            if len(mv) > 2:
                ram.put(syms["test_smash"], 255)
        n = ram.word(syms["test_frame"])
        ram.put(syms["test_joy"], joy[n] if n < len(joy) else 0xFF)
        r.run("")
        if n >= a.frames:
            break
        if r.frame and ram.word(syms["test_frame"]) != n:
            shots[n] = r.frame.copy()
            r.frame.save(a.out / f"f{n:04d}.png")
    want = [int(v) for v in a.sheet.split(",")]
    ims = [shots[f].convert("RGB").resize((480, 336)) for f in want if f in shots]
    sheet = Image.new("RGB", (960, 336 * ((len(ims) + 1) // 2)))
    for i, im in enumerate(ims):
        sheet.paste(im, ((i % 2) * 480, (i // 2) * 336))
    sheet.save(a.out / "sheet.png")
    print("saved", len(shots), "frames and sheet.png")


if __name__ == "__main__":
    main()
