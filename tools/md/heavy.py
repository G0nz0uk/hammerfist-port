"""Which parts make some frames too long (over a TV frame) while most fit: each part's lines
in the heavy frames and in the light ones (main.c test_prof_last, the parts of prof.py).

    uv run tools/md/heavy.py [--entrance=N] [--limit=245] [symbol,value ...] (value wN: a 16-bit word)
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from compare import Ram, symbols  # noqa: E402
from mdrun import Runner  # noqa: E402

NAMES = ['player', 'level', 'status', 'test/rec', 'display', 'sound+dma', 'vblank wait', 'loop top', 'arcs',
         'displays', 'fx', 'dirty', 'sprites', 'actors draw', 'actors tick', '-', 'a pieces', 'a masks',
         'a tiles+spr', 'lights', 'water', 'marks', 'arcs draw', 'fx draw', 'l anims', 'l doors+lifts',
         'l on_update', 'l close+redraw', 'm cells', 'calib', 'm draw', 'm send']
args = sys.argv[1:]
opt = {a[2:].split("=")[0]: a.split("=", 1)[1] for a in args if a.startswith("--")}
pokes = [a.split(",") for a in args if not a.startswith("--")]
limit = int(opt.get("limit", 245))
rom = Path(opt["rom"]) if "rom" in opt else Path(__file__).resolve().parents[2] / "md/out/rom.bin"
s = symbols(rom)
r = Runner(rom)
ram = Ram(r)
ram.swap = True
frames, last = [], None
for i in range(450):
    ram.put_word(s["test_magic"], 0x7E57)
    ram.put(s["test_joy"], 0xFF)
    if "entrance" in opt:
        ram.put(s["test_entrance"], int(opt["entrance"]) + 1)
    for k, v in pokes:
        (ram.put_word if v.startswith("w") else ram.put)(s[k], int(v.lstrip("w")))
    if i == 150:
        ram.put_word(s["test_prof_on"], 1)
    r.run("")
    f = ram.word(s["test_frame"])
    if i > 152 and f != last:
        frames.append((ram.word(s["test_work_last"]), [ram.word(s["test_prof_last"] + 2 * k) for k in range(32)]))
    last = f
heavy = [p for w, p in frames if w > limit]
light = [p for w, p in frames if w <= limit]
print(f"{len(frames)} frames, {len(heavy)} over {limit} lines")
avg = lambda fs, k: sum(p[k] for p in fs) / max(len(fs), 1)
rows = sorted(((avg(heavy, k) - avg(light, k), k) for k in range(32) if NAMES[k] != "-" and k != 6), reverse=True)
print(f"  {'part':16} heavy  light")
for d, k in rows[:14]:
    print(f"  {NAMES[k]:16} {avg(heavy, k):5.1f}  {avg(light, k):5.1f}")
