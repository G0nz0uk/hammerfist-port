"""How fast the ROM runs: game frames done by TV frames 60, 150 and 300 (idle, then walking right).

    uv run tools/md/speed.py [ROM]

Full speed is one game frame per TV frame once the screen is drawn (150 -> 300: 150).
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from compare import Ram, Runner, symbols  # noqa: E402

args = [a for a in sys.argv[1:] if not a.startswith("--")]
poke = [a[7:] for a in sys.argv[1:] if a.startswith("--poke=")]   # --poke=symbol,value: set each frame
ent = [int(a[11:]) for a in sys.argv[1:] if a.startswith("--entrance=")]   # start at this entrance (idle only)
rom = Path(args[0]) if args else Path(__file__).resolve().parents[2] / "md/out/rom.bin"
s = symbols(rom)
r = Runner(rom)
ram = Ram(r)
ram.swap = True
marks = []
for i in range(300):
    ram.put_word(s["test_magic"], 0x7E57)
    ram.put(s["test_joy"], 0xFF if i < 150 or ent else 0xF7)
    if ent:
        ram.put(s["test_entrance"], ent[0] + 1)
    for pk in poke:
        name, v = pk.split(",")
        ram.put(s[name], int(v))
    r.run("")
    if i in (60, 150, 299):
        marks.append(ram.word(s["test_frame"]))
print("game frames at TV 60/150/300:", marks, f"(150->300: {marks[2] - marks[1]} of 150)")
