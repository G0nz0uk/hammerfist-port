"""Match each level's actor routines (init / AI) to level 1's by their code.

Usage:  python tools/match_routines.py [level] [--write]
--write saves game/levels/<level>/routines.json: "routines" (address -> level 1's) and
"addresses" (level 1 address -> this level's, for tables and routines the matched code
uses), so the Godot code can use level 1 addresses everywhere.
Code is compared with absolute operands masked (they move between levels); a routine
matches when its first N bytes agree with a level 1 routine's.
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).parent.parent
# 6502 instruction lengths by opcode (illegal ones as 1)
LEN = [1] * 256
for ops, n in (([0x09, 0x29, 0x49, 0x69, 0xA0, 0xA2, 0xA9, 0xC0, 0xC9, 0xE0, 0xE9,
                 0x05, 0x06, 0x24, 0x25, 0x26, 0x45, 0x46, 0x65, 0x66, 0x84, 0x85, 0x86,
                 0xA4, 0xA5, 0xA6, 0xC4, 0xC5, 0xC6, 0xE4, 0xE5, 0xE6, 0x15, 0x16, 0x35,
                 0x36, 0x55, 0x56, 0x75, 0x76, 0x94, 0x95, 0x96, 0xB4, 0xB5, 0xB6, 0xD5,
                 0xD6, 0xF5, 0xF6, 0x01, 0x11, 0x21, 0x31, 0x41, 0x51, 0x61, 0x71, 0x81,
                 0x91, 0xA1, 0xB1, 0xC1, 0xD1, 0xE1, 0xF1, 0x10, 0x30, 0x50, 0x70, 0x90,
                 0xB0, 0xD0, 0xF0], 2),
               ([0x0D, 0x0E, 0x2C, 0x2D, 0x2E, 0x4C, 0x4D, 0x4E, 0x6C, 0x6D, 0x6E, 0x8C,
                 0x8D, 0x8E, 0xAC, 0xAD, 0xAE, 0xCC, 0xCD, 0xCE, 0xEC, 0xED, 0xEE, 0x1D,
                 0x1E, 0x3D, 0x3E, 0x5D, 0x5E, 0x7D, 0x7E, 0x9D, 0xBC, 0xBD, 0xDD, 0xDE,
                 0xFD, 0xFE, 0x19, 0x39, 0x59, 0x79, 0x99, 0xB9, 0xBE, 0xD9, 0xF9, 0x20], 3)):
    for o in ops:
        LEN[o] = n


def shape(mem, a, n=40, through_jmp=False):
    """The routine's first n instructions with moving operands masked. The head ends at
    RTS, or JMP unless through_jmp (a routine that starts JSR / BCC / JMP is only told
    apart by what follows)."""
    out = []
    for _ in range(n):
        op = mem[a]
        ln = LEN[op]
        if ln == 3:
            w = mem[a + 1] | mem[a + 2] << 8
            # zero page-ish and the shared core ($0000-$33FF) stay; level code is masked
            out.append((op, w if w < 0x3400 or w >= 0xD000 else None))
        elif ln == 2:
            out.append((op, mem[a + 1]))
        else:
            out.append((op,))
        a += ln
        if op == 0x60 or (op == 0x4C and not through_jmp):
            break
    return out


def speed_init(mem, a):
    """[place, must_place, vx, vy] when the routine is one of the speed setups: an
    optional JSR place / BCS, then LDA #, PHA, LDA #, BNE ... into STA $1366,X."""
    place = must = False
    if mem[a] == 0x20:
        place, a = True, a + 3
        if mem[a] == 0xB0:
            must, a = True, a + 2
    acc, pushed = None, None
    for _ in range(12):
        op = mem[a]
        if op == 0xA9:
            acc, a = mem[a + 1], a + 2
        elif op == 0x48:
            pushed, a = acc, a + 1
        elif op == 0xD0:
            a = a + 2 + (mem[a + 1] - 256 if mem[a + 1] & 0x80 else mem[a + 1])
        elif mem[a:a + 3] == bytes([0x9D, 0x66, 0x13]) and pushed is not None:
            return [place, must, pushed, acc]
        else:
            return None
    return None


def routines(level):
    lv = json.load(open(ROOT / f"game/levels/{level}/level.json"))
    mem = (ROOT / f"game/sprites/{level}/memory.bin").read_bytes()
    found = {}
    for s, sc in enumerate(lv["screens"]):
        for o in sc["objects"]:
            r = int(o["address"].lstrip("$"), 16)
            for kind, off in (("init", 1), ("ai", 3)):
                a = mem[r + off] | mem[r + off + 1] << 8
                found.setdefault((kind, a), []).append(s)
    return mem, found


def pair_operands(m1, a1, m2, a2, out, seen, depth=0):
    """Walk two matching routines side by side, mapping level 1's moving operands to
    the other level's; follows JSR / JMP into routines that match as well."""
    if (a1, a2) in seen or depth > 40:
        return
    seen.add((a1, a2))
    for _ in range(3000):
        op1, op2 = m1[a1], m2[a2]
        if op1 != op2:
            return
        ln = LEN[op1]
        if ln == 3:
            w1 = m1[a1 + 1] | m1[a1 + 2] << 8
            w2 = m2[a2 + 1] | m2[a2 + 2] << 8
            if 0x3400 <= w1 < 0xD000:
                if out.get(w1, w2) != w2:
                    out.setdefault("_conflicts", set()).add(w1)
                out[w1] = w2
                if op1 in (0x20, 0x4C) and shape(m1, w1) == shape(m2, w2):
                    pair_operands(m1, w1, m2, w2, out, seen, depth + 1)
            elif w1 != w2:
                return
        elif ln == 2 and m1[a1 + 1] != m2[a2 + 1]:
            if op1 not in (0xA9, 0xA2, 0xA0, 0xC9, 0xE0, 0xC0, 0x29, 0x09, 0x69, 0xE9):
                return
            # LDA #lo / LDY #hi (or LDX #hi): a table address passed in registers
            if op1 in (0xA9, 0xA2) and m1[a1 + 2] in (0xA0, 0xA2) and m2[a2 + 2] == m1[a1 + 2]:
                w1 = m1[a1 + 1] | m1[a1 + 3] << 8
                w2 = m2[a2 + 1] | m2[a2 + 3] << 8
                if 0x3400 <= w1 < 0xD000 and 0x3400 <= w2 < 0xD000:
                    out[w1] = w2
        a1 += ln
        a2 += ln


def main():
    m1, r1 = routines("level1")
    shapes1 = {k: shape(m1, k[1], through_jmp=True) for k in r1}
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    levels = [f"level{args[0]}"] if args else ["level2", "level3", "level4"]
    for level in levels:
        mem, found = routines(level)
        print(level)
        rmap, amap, seen = {}, {}, set()
        for (kind, a), screens in sorted(found.items()):
            s = shape(mem, a, through_jmp=True)
            sp = speed_init(mem, a) if kind == "init" else None
            if sp:
                print(f"  {kind:4} ${a:04X} screens {sorted(set(screens))}  -> speed", sp)
                continue
            best = None
            for (k1, a1), s1 in shapes1.items():
                if k1 == kind and s1 == s:
                    best = a1
            print(f"  {kind:4} ${a:04X} screens {sorted(set(screens))}  ->",
                  f"level 1 ${best:04X}" if best else "NEW")
            if best:
                rmap[f"${a:04X}"] = f"${best:04X}"
                pair_operands(m1, best, mem, a, amap, seen)
        # every routine level 1 calls whose code appears exactly once in this level
        targets = set()
        for i in range(0x3400, 0xD000):
            if m1[i] in (0x20, 0x4C):
                w = m1[i + 1] | m1[i + 2] << 8
                if 0x3400 <= w < 0xD000:
                    targets.add(w)
        index = {}
        for i in range(0x3400, 0xD000):
            index.setdefault(tuple(shape(mem, i, 8)), []).append(i)
        for w in sorted(targets):
            sh = shape(m1, w, 8)
            if len(sh) < 6:
                continue
            hits = index.get(tuple(sh), [])
            if len(hits) == 1:
                pair_operands(m1, w, mem, hits[0], amap, seen)
        conflicts = amap.pop("_conflicts", set())
        if conflicts:
            print("  conflicting operands:", " ".join(f"${c:04X}" for c in sorted(conflicts)))
        print(f"  {len(amap)} level 1 addresses mapped")
        if "--write" in sys.argv:
            out = {"routines": rmap,
                   "addresses": {f"${k:04X}": f"${v:04X}" for k, v in sorted(amap.items())}}
            (ROOT / f"game/levels/{level}/routines.json").write_text(json.dumps(out, indent=1))


if __name__ == "__main__":
    main()
