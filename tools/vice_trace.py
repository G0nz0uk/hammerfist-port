"""Drive Hammerfist in VICE frame by frame and log the player state (zero page).

Usage:  python tools/vice_trace.py <port> <input.json> <out.json>
input: [[frames, joy], ...] with joy a $DC00 byte (255 idle, 251 left, 247 right,
238 fire+up ...). Stops on the frame tick at $6743 (INC $3A) every frame.
Assumes the game is already in play with joystick reads patched to $02F2.
"""
import json, re, socket, sys, time

class Mon:
    def __init__(self, port):
        self.s = socket.create_connection(("127.0.0.1", port), timeout=10)
        self.buf = b""
    def read_until_prompt(self, timeout=10):
        self.s.settimeout(timeout)
        end = time.time() + timeout
        while True:
            m = re.search(rb"\(C:\$[0-9a-f]{4}\) $", self.buf)
            if m:
                out, self.buf = self.buf[:m.end()], b""
                return out.decode("ascii", "replace")
            if time.time() > end:
                raise TimeoutError(self.buf[-200:])
            self.buf += self.s.recv(65536)
    def cmd(self, c):
        self.s.sendall((c + "\n").encode())
        return self.read_until_prompt()
    def go(self):
        """Continue; returns when the next breakpoint stops the CPU."""
        self.s.sendall(b"x\n")
        return self.read_until_prompt(30)

def mem(mon, a, n):
    out = mon.cmd(f"m {a:04x} {a + n - 1:04x}")
    vals = []
    for line in out.splitlines():
        m = re.match(r">C:([0-9a-f]{4})\s+((?:[0-9a-f]{2}\s+)+)", line)
        if m:
            vals += [int(x, 16) for x in m.group(2).split()]
    if len(vals) < n:
        raise RuntimeError("bad memory read: " + repr(out[-600:]))
    return vals[:n]

FIELDS = {"char": 0x45, "joy": 0x4B, "edge": 0x4D, "facing": 0x4F, "phase": 0x50, "walk": 0x51,
          "back": 0x53, "delay": 0x57, "act": 0x59, "step": 0x5A, "xlo": 0x5C, "y": 0x5D, "xhi": 0x5E,
          "pose": 0x7A, "morph": 0x52}

def main():
    port, script, out = int(sys.argv[1]), json.load(open(sys.argv[2])), sys.argv[3]
    mon = Mon(port)
    mon.s.sendall(b"\n")
    mon.read_until_prompt()
    mon.cmd("bank ram")
    mon.cmd("del")
    mon.cmd("break 6743")
    log = []
    frame = 0
    for frames, joy in script:
        mon.cmd(f"> 02f2 {joy:02x}")
        for _ in range(frames):
            mon.go()
            z = mem(mon, 0x40, 0x50)
            rec = {k: z[a - 0x40] for k, a in FIELDS.items()}
            rec["x"] = rec.pop("xlo") | rec.pop("xhi") << 8
            rec["f"] = frame
            rec["in"] = joy
            log.append(rec)
            frame += 1
    mon.cmd("del")
    mon.s.sendall(b"x\n")
    json.dump(log, open(out, "w"))

if __name__ == "__main__":
    main()
