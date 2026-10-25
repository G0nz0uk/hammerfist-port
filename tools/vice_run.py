"""Start VICE, get level 1 into play and record a scripted run, all over one monitor
connection (VICE's text monitor serves a single client and stalls on a closed one).

Usage:  python tools/vice_run.py <input.json> <out.json> [--actors] [--keep]
            [--entrance=N] [--poke=addr:val,addr:val]   (hex; e.g. --poke=45:01)
            [--watch=addr,addr]                         (hex: logs those bytes too)
            [--screenshot=file.png]                     (the screen at the end)
            [--poke-at=frame:addr:val,...]              (frame decimal, addr/val hex)
--entrance moves the player to entrance N (another screen) with the game's own
screen change before recording; --poke writes memory first.
input:  [[frames, joy], ...], joy a $DC00 byte (255 idle, 251 left, 247 right, 239 fire,
        238 fire+up, ...).
out:    one record per frame: the player's zero-page state, plus the actor table with
        --actors. VICE is closed afterwards unless --keep.

How it gets into play: loads unpacked/level1.bin straight into RAM, jumps to the game
start ($02A7), patches the joystick reads to $02F2 (written by this script), then
presses fire until the player drops from the start position onto the floor.
"""
import json
import socket
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from vice_trace import FIELDS, Mon, mem  # noqa: E402

ROOT = Path(__file__).parent.parent
VICE = Path.home() / "Downloads/GTK3VICE-3.10-win64/GTK3VICE-3.10-win64/bin/x64sc.exe"
PORT = 6511
JOY_READS = (0x676D, 0x6635, 0xAD4A)     # LDA $DC00 operands in level 1
JOY = 0x02F2
FRAME_TICK = 0x6743                      # INC $3A in the raster IRQ


class Session(Mon):
    def pause(self):
        """Interrupt the running emulator (any input stops it in the monitor)."""
        self.s.sendall(b"\n")
        self.read_until_prompt(10)
        # entering the monitor can print a second prompt; drop it
        self.s.settimeout(0.3)
        try:
            while self.s.recv(65536):
                pass
        except (socket.timeout, TimeoutError):
            pass
        self.buf = b""

    def resume(self):
        self.s.sendall(b"x\n")
        time.sleep(0.05)


def connect():
    end = time.time() + 40
    while time.time() < end:
        try:
            return Session(PORT)
        except OSError:
            time.sleep(0.5)
    raise TimeoutError("VICE monitor did not open")


def into_play(mon):
    time.sleep(8)                       # let the intro start so the CPU runs from RAM
    mon.cmd("bank ram")
    mon.cmd(f'bl "{ROOT / "unpacked/level1.bin"}" 0 0000')
    for a in JOY_READS:
        mon.cmd(f"> {a:04x} {JOY & 0xFF:02x} {JOY >> 8:02x}")
    mon.cmd(f"> {JOY:04x} ff")
    mon.s.sendall(b"g 02a7\n")
    time.sleep(0.05)
    for _ in range(10):
        time.sleep(3)
        for joy, wait in ((0xEF, 1), (0xFF, 3)):
            mon.pause()
            mon.cmd(f"> {JOY:04x} {joy:02x}")
            mon.resume()
            time.sleep(wait)
        mon.pause()
        y = mem(mon, 0x5D, 1)[0]
        mon.resume()
        if y != 157:
            return
    raise SystemExit("could not start the game")


def player_state(mon):
    z = mem(mon, 0x40, 0x50)
    rec = {k: z[a - 0x40] for k, a in FIELDS.items()}
    rec["x"] = rec.pop("xlo") | rec.pop("xhi") << 8
    return rec


def actor_state(mon):
    t = mem(mon, 0x12DE, 0x90)

    def g(base, i):
        return t[base - 0x12DE + i]

    def signed(v):
        return v - 256 if v & 0x80 else v

    actors = []
    for i in range(4):
        if g(0x12DE, i) & 0x80:
            actors.append(None)
            continue
        actors.append({"x": g(0x130A, i) | g(0x130E, i) << 8, "y": g(0x1312, i),
                       "state": g(0x131A, i), "facing": g(0x1316, i),
                       "anim": g(0x1322, i) | g(0x1326, i) << 8, "i": g(0x132A, i),
                       "vx": signed(g(0x1362, i)), "vy": signed(g(0x1366, i)),
                       "hp": g(0x133A, i)})
    return actors


def record(mon, script, with_actors, watch=(), screenshot=None, poke_at=()):
    log = []
    mon.pause()
    mon.cmd("bank ram")
    mon.cmd("del")
    mon.cmd(f"break {FRAME_TICK:04x}")
    frame = 0
    for frames, joy in script:
        mon.cmd(f"> {JOY:04x} {joy:02x}")
        for _ in range(frames):
            for f, a, v in poke_at:
                if f == frame:
                    mon.cmd(f"> {a:04x} {v:02x}")
            mon.go()
            rec = player_state(mon)
            if with_actors:
                rec["actors"] = actor_state(mon)
            for a in watch:
                rec[f"{a:04x}"] = mem(mon, a, 1)[0]
            rec["f"] = frame
            rec["in"] = joy
            log.append(rec)
            frame += 1
    if screenshot:
        mon.cmd(f'screenshot "{screenshot}" 2')
    mon.cmd("del")
    mon.resume()
    return log


MAIN_LOOP = 0x65C0                       # top of the main loop (level 1; $665A jumps back)
CHANGE_SCREEN = 0xAFF1                   # A = entrance number
STUB = 0x02D0                            # free RAM for a little helper


def setup(mon, entrance, pokes):
    """Change screen with the game's own routine (stopped at the top of the main loop:
    LDA #entrance / JSR $AFF1 / JMP main loop), then poke memory at the next loop top."""
    mon.pause()
    mon.cmd("bank ram")
    mon.cmd("del")
    mon.cmd(f"break {MAIN_LOOP:04x}")
    if entrance is not None:
        mon.go()
        stub = [0xA9, entrance, 0x20, CHANGE_SCREEN & 0xFF, CHANGE_SCREEN >> 8,
                0x4C, MAIN_LOOP & 0xFF, MAIN_LOOP >> 8]
        mon.cmd(f"> {STUB:04x} " + " ".join(f"{b:02x}" for b in stub))
        mon.cmd("del")
        mon.cmd(f"r pc = {STUB:04x}")
        mon.resume()
        time.sleep(2)                    # let the new screen draw
        mon.pause()
        mon.cmd(f"break {MAIN_LOOP:04x}")
    mon.go()
    for a, v in pokes:
        mon.cmd(f"> {a:04x} {v:02x}")
    mon.cmd("del")
    mon.resume()


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    opts = dict(a[2:].split("=", 1) for a in sys.argv[1:] if a.startswith("--") and "=" in a)
    script, out = json.load(open(args[0])), args[1]
    entrance = int(opts["entrance"]) if "entrance" in opts else None
    pokes = [tuple(int(x, 16) for x in p.split(":")) for p in opts.get("poke", "").split(",") if p]
    vice = subprocess.Popen([str(VICE), "-remotemonitor", "-remotemonitoraddress",
                             f"ip4://127.0.0.1:{PORT}", "-autostart",
                             str(ROOT / "roms/HAMMFIST.D64")])
    try:
        mon = connect()
        mon.resume()
        into_play(mon)
        if entrance is not None or pokes:
            setup(mon, entrance, pokes)
        watch = [int(a, 16) for a in opts.get("watch", "").split(",") if a]
        poke_at = [tuple(int(x, 16) if i else int(x) for i, x in enumerate(p.split(":")))
                   for p in opts.get("poke-at", "").split(",") if p]
        json.dump(record(mon, script, "--actors" in sys.argv, watch, opts.get("screenshot"),
                         poke_at), open(out, "w"))
    finally:
        if "--keep" not in sys.argv:
            vice.kill()


if __name__ == "__main__":
    main()
