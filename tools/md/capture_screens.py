"""Capture screens from the Godot game (v2 build) in both looks, at C64 size (320x200).

    uv run tools/md/capture_screens.py --level=1 --screens=0,1 [--actors]

Writes md/capture/levelN/screenS_c64.png, screenS_v2.png (no glow), screenS_v2glow.png.
The Godot shots are 960x600 (3x); every 3rd pixel (the middle one) is kept.
"""
import argparse
import json
import shutil
import subprocess
import tempfile
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
GODOT = Path.home() / ("AppData/Local/Microsoft/WinGet/Packages/GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe/"
                       "Godot_v4.7.2-stable_win64_console.exe")
FRAMES = 120  # past the fade-in


def park(level: int, screen: int) -> str:
    """Godot's --md-park=X,Y for this screen: a place for the hidden player off every edge and
    exit zone (Godot's --screen alone leaves him where the level start put him: on some
    screens that is an exit, and the capture showed another screen)."""
    lj = json.loads((ROOT / "game/levels" / f"level{level}" / "level.json").read_text())
    zones = lj["screens"][screen]["zones"]
    for y in (100, 140, 70, 170, 60):
        for hx in range(80, 150, 6):
            for h in (hx, 160 - hx):
                if not any(z["x"][0] - 8 <= h <= z["x"][1] + 8 and z["y"][0] - 30 <= y <= z["y"][1] + 30
                           for z in zones):
                    return f"--md-park={256 + 2 * h},{y}"
    return f"--md-park=416,{100}"


def capture(level: int, screen: int, v2: bool, actors: bool, glow: bool = True) -> Image.Image:
    tmp = Path(tempfile.mkdtemp())
    inp = tmp / "in.json"
    inp.write_text(json.dumps([[FRAMES + 1, 255]]))
    args = [str(GODOT), "--path", str(ROOT / "game"), "res://game.tscn", "--",
            f"--level={level}", f"--screen={screen}", park(level, screen), f"--smooth={1 if v2 else 0}", "--crt=0",
            f"--input={inp}", f"--shots={tmp / 'shots'}", f"--shot-every={FRAMES}"]
    if not actors:
        args.append("--no-actors")
    if not glow:
        args.append("--no-glow")
    subprocess.run(args, capture_output=True, check=False)
    big = Image.open(tmp / "shots" / f"f{FRAMES:04d}.png").convert("RGB")
    sx, sy = big.width // 320, big.height // 200
    small = Image.new("RGB", (320, 200))
    px, bp = small.load(), big.load()
    for y in range(200):
        for x in range(320):
            px[x, y] = bp[x * sx + sx // 2, y * sy + sy // 2]
    shutil.rmtree(tmp, ignore_errors=True)
    return small


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--level", type=int, default=1)
    ap.add_argument("--screens", default="0")
    ap.add_argument("--actors", action="store_true")
    a = ap.parse_args()
    out = ROOT / "md" / "capture" / f"level{a.level}"
    out.mkdir(parents=True, exist_ok=True)
    for s in [int(v) for v in a.screens.split(",")]:
        # c64, v2 without glow (the scenery), v2 with glow (for the glow mask)
        for name, v2, glow in (("c64", False, True), ("v2", True, False), ("v2glow", True, True)):
            img = capture(a.level, s, v2, a.actors, glow)
            path = out / f"screen{s}_{name}.png"
            img.save(path)
            print(path)


if __name__ == "__main__":
    main()
