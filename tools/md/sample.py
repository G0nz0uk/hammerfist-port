"""Where the 68000 spends a frame: a sampling profiler. The ROM (main.c test_sample) notes
where the 68000 is every 8 lines; this totals them by source line and by function.

    uv run tools/md/sample.py [--entrance=N] [--frames=150] [--top=40] [--heavy=LINES] [--rom=ROM] [symbol,value ...] (value wN: a 16-bit word)

Build with line numbers first for the source lines: touch md/src/*.c, then
sh tools/md/build.sh EXTRA_FLAGS=-g (-g changes nothing in the code; make doesn't rebuild
files for new flags, hence the touch). Without them it shows functions only.
"""
import bisect
import collections
import re
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from compare import Ram, symbols  # noqa: E402
from mdrun import Runner  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
OBJDUMP = r"C:\Tools\sgdk211\bin\objdump.exe"
args = sys.argv[1:]
opt = {a[2:].split("=")[0]: a.split("=", 1)[1] for a in args if a.startswith("--")}
pokes = [a.split(",") for a in args if not a.startswith("--")]
rom = Path(opt["rom"]) if "rom" in opt else ROOT / "md/out/rom.bin"
syms = symbols(rom)
r = Runner(rom)
ram = Ram(r)
ram.swap = True
frames = int(opt.get("frames", 150))
pcs = []
heavy = int(opt.get("heavy", 0))    # --heavy=245: only frames whose work is over this (lines)
cur, last = [], None
for i in range(150 + frames):
    ram.put_word(syms["test_magic"], 0x7E57)
    ram.put(syms["test_joy"], 0xFF)
    ram.put(syms["test_sample"], 1)
    for k, v in pokes:
        (ram.put_word if v.startswith("w") else ram.put)(syms[k], int(v.lstrip("w")))
    if "entrance" in opt:
        ram.put(syms["test_entrance"], int(opt["entrance"]) + 1)
    if i == 150:
        f0 = ram.word(syms["test_frame"])
    if i >= 150:
        n = ram.word(syms["test_samp_n"])
        for k in range(min(n, 32)):
            a = syms["test_samp_pc"] + 4 * k
            cur.append(ram.word(a) << 16 | ram.word(a + 2))
    ram.put_word(syms["test_samp_n"], 0)
    r.run("")
    f = ram.word(syms["test_frame"])
    if f != last:                       # a game frame done: its samples (roughly)
        if not heavy or ram.word(syms["test_work_last"]) > heavy:
            pcs += cur
        cur = []
    last = f
done = ram.word(syms["test_frame"]) - f0
# functions
NM = OBJDUMP.replace("objdump", "nm")
fn = []
for l in subprocess.run([NM, "-n", str(rom.with_suffix(".out"))], capture_output=True, text=True).stdout.splitlines():
    p = l.split()
    if len(p) == 3 and p[1] in "tT" and int(p[0], 16) < 0x400000:
        fn.append((int(p[0], 16), p[2]))
starts = [a for a, _ in fn]
by_fn = collections.Counter(fn[bisect.bisect_right(starts, pc) - 1][1] for pc in pcs)
# source lines (objdump -l, needs -g)
lines = {}
cur = None
want = set(pcs)
out = subprocess.run([OBJDUMP, "-d", "-l", str(rom.with_suffix(".out"))], capture_output=True, text=True).stdout
for l in out.splitlines():
    m = re.match(r"^(\S+\.[chsS]):(\d+)", l)
    if m:
        cur = f"{Path(m.group(1)).name}:{m.group(2)}"
        continue
    m = re.match(r"^\s+([0-9a-f]+):", l)
    if m and cur and int(m.group(1), 16) in want:
        lines[int(m.group(1), 16)] = cur
by_line = collections.Counter(lines.get(pc, "?") for pc in pcs)
total = len(pcs)
if "raw" in opt:
    print([hex(p) for p in pcs[:30]])
per = total / max(done, 1)
print(f"{total} samples, {done} game frames ({per:.1f} a frame: 8 lines each)")
top = int(opt.get("top", 40))
print("-- functions (lines a game frame)")
for name, c in by_fn.most_common(top):
    print(f"  {c * 8 / done:6.1f}  {name}")
if lines:
    print("-- source lines")
    for name, c in by_line.most_common(top):
        print(f"  {c * 8 / done:6.1f}  {name}")
