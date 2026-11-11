"""How much the v2 effects slow the game: TV frames lost after a smash (main.c test_wreck).

    uv run tools/md/fx_speed.py [--smash=32] [--look=1]
"""
import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from compare import Ram, symbols  # noqa: E402
from mdrun import Runner  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]

ap = argparse.ArgumentParser()
ap.add_argument("--smash", type=int, default=32, help="breakable (handler arg); -1: everything on the screen")
ap.add_argument("--look", type=int, default=1)
ap.add_argument("--no-fx", action="store_true", help="v2 without its effects")
ap.add_argument("--rom", type=Path, default=ROOT / "md/out/rom.bin")
a = ap.parse_args()
syms = symbols(a.rom)
r = Runner(a.rom)
ram = Ram(r)
ram.swap = True
seen = []
for i in range(400):
    ram.put_word(syms["test_magic"], 0x7E57)
    ram.put(syms["test_entrance"], 1)
    ram.put_word(syms["test_wreck"], 60)
    ram.put(syms["test_smash"], a.smash + 1)
    ram.put(syms["test_joy"], 0xFF)
    ram.put(syms["test_no_fx"], 1 if a.no_fx else 0)
    if seen and seen[-1] > 20:
        ram.put_word(syms["look"], a.look)
    r.run("")
    seen.append(ram.word(syms["test_frame"]))
start = seen.index(50)
lost = sum(1 for i in range(start + 1, len(seen)) if seen[i] == seen[i - 1])
worst = max(seen.count(f) for f in range(50, seen[-1]))
stalls = [seen[i] for i in range(start + 1, len(seen)) if seen[i] == seen[i - 1]]
print("game frames that ran over:", stalls)
print(f"look {a.look}{' (no effects)' if a.no_fx else ''}: {len(seen) - start - 1} TV frames, {lost} lost; the slowest game frame took {worst}")
