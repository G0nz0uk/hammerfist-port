"""v2: the brown walls redrawn as rusted industrial panels (owner, 2026-11-02: "rusted
industrial panels", laid out freely). For each screen in v2/screens.json "rust"
({screen: [[x0, y0, x1, y1], ...]}, map pixels), the wall inside those boxes is found
from the screen's own tiles: its browns, with the black gaps of a lattice or of slats
closed up, the green dots on brick walls taken in, and anything thinner than the wall
itself (trim, frames, machine edges) left out. Over it go plates in rows, staggered,
of several sizes: a seam, a bevel lit from the top left, rows of rivets; rust that
blooms low down and round the rivets, the paint flaking at its edge, streaks running
down from it; scratches; now and then a vent or a hatch. Where the wall meets something
else (a door, a window, a lamp) it gets a dark rim. The C64's two browns are kept as
light and shade: the plates are darker where its wall was the dark brown.
Square pixels, at the map's 320 x 160.

The owner then chose a subtler look (paint_worn, the default): the wall keeps its own
shapes, with mottling, rust streaks and flaked patches; RUST_STYLE=plates for the plates.

Usage: python tools/v2/rust_walls.py game
Writes game/v2/rust/<level>_<screen>.png and game/v2/rust/rust.json:
{"<level>": {"<screen>": [[tile, ...] x 10] x 5}} - the tiles it was made from, so the
game can show a tile's own pixels where they have changed since (a broken lamp, a door)."""
import json, math, os, sys
from PIL import Image

G = sys.argv[1]
W, H = 320, 160
BROWN = {(0x43, 0x39, 0x00): 0, (0x6f, 0x4f, 0x25): 1}     # dark, light
BLACK = (0, 0, 0)
GREEN = (0x58, 0x8D, 0x43)

#                deep          shadow        dark          base          light          highlight
PAINT = [(22, 16, 10), (42, 31, 19), (62, 46, 27), (84, 63, 37), (108, 83, 50), (138, 108, 68)]
#                deep          dark          mid           bright         hi
RUST = [(46, 19, 8), (80, 33, 12), (118, 52, 18), (156, 78, 28), (190, 110, 46)]
BAYER = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]


def h(*v):
    """A hash of integers to 0..1."""
    x = 0x9E3779B1
    for n in v:
        x = (x ^ (int(n) & 0xFFFFFFFF)) * 0x85EBCA6B & 0xFFFFFFFF
        x ^= x >> 13
        x = x * 0xC2B2AE35 & 0xFFFFFFFF
        x ^= x >> 16
    return x / 0xFFFFFFFF


def noise(x, y, seed):
    xi, yi = math.floor(x), math.floor(y)
    fx, fy = x - xi, y - yi
    ux, uy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
    a, b = h(xi, yi, seed), h(xi + 1, yi, seed)
    c, d = h(xi, yi + 1, seed), h(xi + 1, yi + 1, seed)
    return (a + (b - a) * ux) * (1 - uy) + (c + (d - c) * ux) * uy


def fbm(x, y, seed, octaves=4):
    v, a, t = 0.0, 0.5, 0.0
    for i in range(octaves):
        v += a * noise(x, y, seed + i * 31)
        t += a
        x, y, a = x * 2.03, y * 2.03, a * 0.5
    return v / t


def box_count(m, r):
    """For each pixel, how many of the (2r+1)^2 round it are set in `m` (integral image)."""
    s = [[0] * (W + 1) for _ in range(H + 1)]
    for y in range(H):
        row = 0
        for x in range(W):
            row += m[y][x]
            s[y + 1][x + 1] = s[y][x + 1] + row
    out = [[0] * W for _ in range(H)]
    for y in range(H):
        y0, y1 = max(0, y - r), min(H, y + r + 1)
        for x in range(W):
            x0, x1 = max(0, x - r), min(W, x + r + 1)
            out[y][x] = s[y1][x1] - s[y0][x1] - s[y1][x0] + s[y0][x0]
    return out


def dilate(m, r):
    c = box_count(m, r)
    return [[1 if c[y][x] else 0 for x in range(W)] for y in range(H)]


def erode(m, r):
    # outside the screen counts as set, so walls running off its edge are not eaten
    c = box_count(m, r)
    out = [[0] * W for _ in range(H)]
    for y in range(H):
        for x in range(W):
            area = (min(H, y + r + 1) - max(0, y - r)) * (min(W, x + r + 1) - max(0, x - r))
            out[y][x] = 1 if c[y][x] == area else 0
    return out


def screen_image(level, n, switched=False):
    """The screen from its tiles; `switched`: with its switched tiles in (tile_overrides:
    a machine turned to wall, a lamp out), the way the plain walls are painted, so the
    wall is there when they switch; the game shows any tile still different as it is."""
    d = json.load(open(f"{G}/levels/{level}/level.json"))
    s = d["screens"][n]
    atlas = Image.open(f"{G}/levels/{level}/tiles_{s['palette']}.png").convert("RGBA")
    img = Image.new("RGBA", (W, H))
    tiles = [list(row[:10]) for row in s["tiles"][:5]]
    if switched:
        for o in s.get("tile_overrides", []):
            tiles[o["row"]][o["col"]] = o["tile"]
    for cy, row in enumerate(tiles):
        for cx, t in enumerate(row[:10]):
            img.paste(atlas.crop(((t % 16) * 32, (t // 16) * 32, (t % 16) * 32 + 32, (t // 16) * 32 + 32)),
                      (cx * 32, cy * 32))
    return img, tiles


def wall_mask(img, boxes):
    px = img.load()
    inbox = [[0] * W for _ in range(H)]
    for x0, y0, x1, y1 in boxes:
        for y in range(max(0, y0), min(H, y1)):
            for x in range(max(0, x0), min(W, x1)):
                inbox[y][x] = 1
    col = [[px[x, y][:3] if px[x, y][3] else BLACK for x in range(W)] for y in range(H)]
    brown = [[1 if inbox[y][x] and col[y][x] in BROWN else 0 for x in range(W)] for y in range(H)]
    closed = erode(dilate(brown, 2), 2)                      # the lattice's gaps closed up
    opened = dilate(erode(closed, 4), 4)                     # thin trim and frames left out
    wall = [[1 if inbox[y][x] and opened[y][x] and (col[y][x] in BROWN or col[y][x] == BLACK) else 0
             for x in range(W)] for y in range(H)]
    # green dots in the wall (brick walls' specks): small green bits with wall all round
    seen = [[0] * W for _ in range(H)]
    for y in range(H):
        for x in range(W):
            if seen[y][x] or col[y][x] != GREEN or not inbox[y][x]:
                continue
            part, todo, seen[y][x], edge = [], [(x, y)], 1, False
            while todo:
                a, b = todo.pop()
                part.append((a, b))
                for c, e in ((a - 1, b), (a + 1, b), (a, b - 1), (a, b + 1)):
                    if not (0 <= c < W and 0 <= e < H):
                        continue
                    if col[e][c] == GREEN:
                        if not seen[e][c]:
                            seen[e][c] = 1
                            todo.append((c, e))
                    elif not wall[e][c]:
                        edge = True
            if not edge and len(part) <= 16:
                for a, b in part:
                    wall[b][a] = 1
    # the tone: how much of the wall round here is the C64's lighter brown
    light = [[1 if col[y][x] == (0x6f, 0x4f, 0x25) else 0 for x in range(W)] for y in range(H)]
    anyb = [[1 if col[y][x] in BROWN else 0 for x in range(W)] for y in range(H)]
    cl, cb = box_count(light, 5), box_count(anyb, 5)
    tone = [[cl[y][x] / cb[y][x] if cb[y][x] else 0.5 for x in range(W)] for y in range(H)]
    return wall, tone, col


def layout(seed):
    """Rows of plates over the whole screen: [(y0, y1, [(x0, x1), ...]), ...]."""
    rows, y = [], -int(h(seed, 1) * 12)
    r = 0
    while y < H:
        rh = (24, 28, 32, 36, 40)[int(h(seed, 2, r) * 5)]
        xs, x = [], -int(h(seed, 3, r) * 40)
        k = 0
        while x < W:
            pw = (28, 36, 44, 52, 64)[int(h(seed, 4, r, k) * 5)]
            xs.append((x, x + pw))
            x += pw
            k += 1
        rows.append((y, y + rh, xs))
        y += rh
        r += 1
    return rows


def paint(level, n, img, boxes):
    seed = int(level.replace("level", "")) * 100 + n
    wall, tone, col = wall_mask(img, boxes)
    out = Image.new("RGBA", (W, H))
    o = out.load()
    rows = layout(seed)

    def plate_at(x, y):
        for ri, (y0, y1, xs) in enumerate(rows):
            if y0 <= y < y1:
                for pi, (x0, x1) in enumerate(xs):
                    if x0 <= x < x1:
                        return ri, pi, x0, y0, x1 - x0, y1 - y0
        return None

    # what each plate has: rustiness, a feature
    def plate_info(ri, pi):
        rr = h(seed, 10, ri, pi)
        feat = h(seed, 11, ri, pi)
        return {
            "rust": 0.25 + 0.75 * rr * rr,
            "feature": "vent" if feat < 0.10 else "hatch" if feat < 0.19 else None,
            "tint": (h(seed, 12, ri, pi) - 0.5) * 0.5,
        }

    rust_at = {}

    def rust_value(x, y, e, size, info):
        key = (x, y)
        if key in rust_at:
            return rust_at[key]
        r = fbm(x * 0.09, y * 0.11, seed + 7)
        r += 0.18 * fbm(x * 0.35, y * 0.35, seed + 13, 2)
        low = e[1] / max(size[1] - 1, 1)
        r += 0.22 * low * low                               # rust gathers low down
        r += (info["rust"] - 0.5) * 0.35
        rust_at[key] = r
        return r

    T = float(os.environ.get("RUST_T", 0.72))              # rust above this

    def rivet_at(e, size):
        """0 none, else the rivet pixel (1 top left .. 4 bottom right)."""
        ex, ey = e
        for ry in (2, size[1] - 5):
            if ey in (ry, ry + 1):
                for rx in range(3, size[0] - 4, 7):
                    if ex in (rx, rx + 1):
                        return 1 + (ex - rx) + 2 * (ey - ry)
        return 0

    for y in range(H):
        for x in range(W):
            if not wall[y][x]:
                continue
            p = plate_at(x, y)
            if p is None:
                continue
            ri, pi, x0, y0, pw, ph = p
            e, size = (x - x0, y - y0), (pw, ph)
            info = plate_info(ri, pi)
            b = BAYER[y & 3][x & 3] / 16.0
            # the paint: its base, mottled, dithered
            v = 3.3 + info["tint"] + (fbm(x * 0.05, y * 0.05, seed + 3) - 0.5) * 1.2
            idx = 3 if v + (b - 0.5) * 0.6 < 3.5 else 4 if v > 3.5 else 3
            if v < 2.9 and b < 0.5:
                idx = 2
            c = PAINT[idx]
            r = rust_value(x, y, e, size, info)
            rusty = False
            if r > T:
                k = (r - T) / 0.25
                ri2 = max(0, min(4, int(math.floor(1 + k * 3 + b - 0.5))))
                c = RUST[ri2]
                rusty = True
            else:
                # the paint flaking just above a rust patch: a lit lip; below one, shade
                above = rust_value(x, y + 1, (e[0], e[1] + 1), size, info) if y + 1 < H else 0
                below = rust_value(x, y - 1, (e[0], e[1] - 1), size, info) if y > 0 else 0
                if above > T:
                    c = PAINT[5]
                elif below > T:
                    c = PAINT[1]
            # streaks down from rust and rivets
            if not rusty and h(seed, 20, x) < 0.35:
                for up in range(1, 18):
                    yy = y - up
                    if yy < y0 or yy < 0:
                        break
                    if rust_value(x, yy, (e[0], e[1] - up), size, info) > T + 0.05:
                        fade = up / 18.0
                        if b > fade * 1.1:
                            c = RUST[1] if up < 6 else RUST[0]
                        break
            # scratches: short light lines
            if not rusty and h(seed, 30, (x + y) // 3, y // 9, ri, pi) < 0.02 and (x + y) % 3 == 0:
                c = PAINT[5]
            # features
            f = info["feature"]
            if f == "vent":
                cx0, cx1 = pw // 2 - 10, pw // 2 + 10
                cy0, cy1 = ph // 2 - 6, ph // 2 + 6
                if cx0 <= e[0] < cx1 and cy0 <= e[1] < cy1:
                    k = (e[1] - cy0) % 3
                    c = PAINT[0] if k == 0 else PAINT[1] if k == 1 else PAINT[4]
                    if e[0] in (cx0, cx1 - 1):
                        c = PAINT[1]
            elif f == "hatch":
                hx0, hy0, hx1, hy1 = 5, 6, pw - 6, ph - 7
                if hx1 - hx0 > 10 and hy1 - hy0 > 8 and hx0 <= e[0] <= hx1 and hy0 <= e[1] <= hy1:
                    if e[1] == hy0 or e[0] == hx0:
                        c = PAINT[1]                        # sunk in: shaded top and left
                    elif e[1] == hy1 or e[0] == hx1:
                        c = PAINT[5]
                    if (e[0], e[1]) in ((hx0 + 2, hy0 + 2), (hx1 - 2, hy0 + 2), (hx0 + 2, hy1 - 2), (hx1 - 2, hy1 - 2)):
                        c = PAINT[5]
            # rivets
            rv = rivet_at(e, size)
            if rv:
                c = (PAINT[5], PAINT[4], PAINT[2], PAINT[0])[rv - 1]
                if rust_value(x, y, e, size, info) > T - 0.12:
                    c = (RUST[4], RUST[3], RUST[1], RUST[0])[rv - 1]
            # bevel and seam
            if e[0] == pw - 1 or e[1] == ph - 1:
                c = PAINT[0]                                # the seam
            elif e[0] == pw - 2 or e[1] == ph - 2:
                c = PAINT[1] if not rusty else RUST[0]
            elif e[1] == 0 or e[0] == 0:
                c = PAINT[5] if not rusty else RUST[3]
            # the rim against what is not wall (not where a box just ends)
            near = 9
            for dy in (-2, -1, 0, 1, 2):
                for dx in (-2, -1, 0, 1, 2):
                    xx, yy = x + dx, y + dy
                    if 0 <= xx < W and 0 <= yy < H and not wall[yy][xx] and col[yy][xx] not in BROWN:
                        near = min(near, max(abs(dx), abs(dy)))
            if near == 1:
                c = PAINT[0]
            elif near == 2:
                c = tuple(int(v * 0.7) for v in c)
            # light and shade from the C64's two browns
            t = tone[y][x]
            s = 0.62 + 0.38 * t
            s = math.floor(s * 6 + b) / 6
            c = tuple(min(255, int(v * s)) for v in c)
            o[x, y] = c + (255,)
    return out


def paint_worn(level, n, img, boxes):
    """The owner's second look (2026-11-02): the wall keeps its own shapes and v2 look,
    as the grey walls do, with a subtle see-through texture over them: mottled, faint rust streaks
    running down (photo: rusted sheet), and here and there a patch where the paint has
    flaked off to rust, a lit lip above it, shade below, a drip or two running down."""
    seed = int(level.replace("level", "")) * 100 + n
    px = img.load()
    out = Image.new("RGBA", (W, H))
    o = out.load()
    inbox = [[0] * W for _ in range(H)]
    for x0, y0, x1, y1 in boxes:
        for y in range(max(0, y0), min(H, y1)):
            for x in range(max(0, x0), min(W, x1)):
                inbox[y][x] = 1
    col = [[px[x, y][:3] if px[x, y][3] else BLACK for x in range(W)] for y in range(H)]
    brown = [[1 if inbox[y][x] and col[y][x] in BROWN else 0 for x in range(W)] for y in range(H)]
    T = float(os.environ.get("PEEL_T", 0.74))               # flaked off above this

    peel = {}

    def peel_at(x, y):
        if (x, y) not in peel:
            r = fbm(x * 0.07, y * 0.085, seed + 7)
            r += 0.22 * fbm(x * 0.3, y * 0.3, seed + 13, 2)
            peel[(x, y)] = r / 1.22 + 0.06
        return peel[(x, y)]

    for y in range(H):
        for x in range(W):
            if not brown[y][x]:
                continue
            base = col[y][x]
            b = BAYER[y & 3][x & 3] / 16.0
            # a see-through layer over the wall's own v2 look (its panels, its grime):
            # mottled stains, rust streaks running down, flaked patches
            m = (fbm(x * 0.05, y * 0.05, seed + 3) - 0.5) * 2.0 + (h(seed, 40, x, y) - 0.5) * 0.3
            streak = fbm(x * 0.45, y * 0.025, seed + 21, 3)
            s = max(0.0, streak - 0.5) * 2.5
            c = None
            r = peel_at(x, y)
            if r > T:
                k = (r - T) / 0.16
                c = RUST[max(0, min(4, int(math.floor(1 + k * 3 + b - 0.5))))] + (255,)
                if h(seed, 41, x, y) < 0.08:
                    c = RUST[0] + (255,)                       # pits
            elif y + 1 < H and brown[y + 1][x] and peel_at(x, y + 1) > T:
                c = (235, 205, 150, 110)                       # the paint's lip, lit
            elif y > 0 and brown[y - 1][x] and peel_at(x, y - 1) > T:
                c = (0, 0, 0, 150)                             # its shadow
            else:
                if h(seed, 20, x) < 0.4:                       # drips from a flaked patch
                    for up in range(2, 16):
                        yy = y - up
                        if yy < 0 or not brown[yy][x]:
                            break
                        if peel_at(x, yy) > T + 0.04:
                            if b > up / 16.0:
                                c = RUST[1] + (200 if up < 7 else 120,)
                            break
            if c is None and s > 0.12:
                a = math.floor(min(1.0, s) * 4 + b) / 4 * 0.34  # a streak of rust colour
                if a > 0:
                    c = RUST[2] + (int(a * 255),)
            if c is None:
                # owner: too dark - the stains are light as often as dark, and faint,
                # over a light wash that lifts the whole wall
                a = math.floor(abs(m) * 0.5 * 4 + b) / 4 * (0.16 if m < 0 else 0.3)
                c = ((12, 8, 2) if m < 0 else (205, 165, 110)) + (int(a * 255),) if a > 0                     else (205, 165, 110, 40)
            if c is not None:
                o[x, y] = c
    return out


def paint_plain(level, n, img, boxes):
    """Owner (2026-11-02), level 4 screens 3 and 4: the wall redrawn completely, plain
    brown, rusting and damp. The wall is found as for the plates (the lattice's gaps
    closed, trim left out) and painted over whole: a plain brown, mottled a little, damp
    rising from the floor (owner: only from the floor) with a darker tide line, rust streaks running down, a few spots of rust, and a dark rim
    where it meets something else."""
    # one seed for the level and x along the level (screen n's 320 pixels after n-1's), so
    # the wall runs on from one screen to the next; damp measured from the floors
    # (screens.json rust_floors: the map y each band of wall stands on), so it is level
    # along a floor whatever is in front of the wall
    seed = int(level.replace("level", "")) * 100
    floors = sorted(json.load(open(f"{G}/v2/screens.json"))[level].get("rust_floors", {}).get(str(n), [H]))
    wall, tone, col = wall_mask(img, boxes)
    out = Image.new("RGBA", (W, H))
    o = out.load()
    base = (94, 68, 41)                                # owner: a few tones darker again
    damp_c = (58, 46, 33)
    for y in range(H):
        floor = next((f for f in floors if f > y), H)
        above = floor - y                              # pixels up from the floor
        for x in range(W):
            if not wall[y][x]:
                continue
            X = x + n * W
            b = BAYER[y & 3][x & 3] / 16.0
            v = 1.0 + (fbm(X * 0.04, y * 0.05, seed + 3) - 0.5) * 0.22
            v += (h(seed, 40, X, y) - 0.5) * 0.05
            v += 0.05 * min(1.0, above / 50.0)              # a little lighter high up
            c = [ch * v for ch in base]
            # damp rising from the floor, ragged along it, with a darker tide line
            # (owner drew it: up to a third of the wall or so, in long slow waves)
            rise = 10 + 26 * fbm(X * 0.022, 3.0, seed + 31) + 5 * (fbm(X * 0.15, y * 0.1, seed + 41) - 0.5)
            d = rise - above
            k = min(1.0, d / 6.0) if d > 0 else 0.0
            # the damp of a band above (its floor is a rail in front of the wall) runs
            # on down behind it and fades out raggedly, so there is no straight edge at
            # the rail line or in the patches between the rails (owner, 2026-11-03)
            for f in floors:
                if f <= y:
                    run = 7 + 14 * fbm(X * 0.09, f * 0.1, seed + 53) + 4 * (fbm(X * 0.3, y * 0.2, seed + 59) - 0.5)
                    k = max(k, 1.0 - (y - f) / max(2.0, run))
            if k > 0:
                k = math.floor(k * 4 + b) / 4
                c = [a + (w - a) * k * 0.6 for a, w in zip(c, damp_c)]
            elif -1.5 < d <= 0:
                c = [a * 0.8 for a in c]                    # the tide line, darker
            # rust streaks running down
            s = max(0.0, fbm(X * 0.5, y * 0.02, seed + 21, 3) - 0.55) * 2.4
            if s > 0.1:
                k = math.floor(min(1.0, s) * 4 + b) / 4 * 0.45
                c = [a + (r - a) * k for a, r in zip(c, RUST[2])]
            # spots of rust here and there
            r = fbm(X * 0.12, y * 0.12, seed + 7) + 0.2 * fbm(X * 0.4, y * 0.4, seed + 13, 2)
            if r > 0.86:
                c = list(RUST[max(0, min(4, int(1 + (r - 0.86) * 20 + b - 0.5))) ])
            # the rim against what is not wall
            near = 9
            for dy in (-2, -1, 0, 1, 2):
                for dx in (-2, -1, 0, 1, 2):
                    xx, yy = x + dx, y + dy
                    if 0 <= xx < W and 0 <= yy < H and not wall[yy][xx] and col[yy][xx] not in BROWN:
                        near = min(near, max(abs(dx), abs(dy)))
            if near == 1:
                c = [a * 0.55 for a in c]
            elif near == 2:
                c = [a * 0.8 for a in c]
            o[x, y] = tuple(max(0, min(255, int(a))) for a in c) + (255,)
    return out


def main():
    screens = json.load(open(f"{G}/v2/screens.json"))
    os.makedirs(f"{G}/v2/rust", exist_ok=True)
    made = {}
    strict = {}
    for level, v in screens.items():
        if not isinstance(v, dict) or "rust" not in v:
            continue
        for k, boxes in v["rust"].items():
            n = int(k)
            style = os.environ.get("RUST_STYLE") or v.get("rust_style", {}).get(k, "worn")
            img, tiles = screen_image(level, n, style == "plain")
            if style == "plain":
                strict.setdefault(level, []).append(n)
            {"plates": paint, "plain": paint_plain}.get(style, paint_worn)(level, n, img, boxes).save(f"{G}/v2/rust/{level}_{n}.png")
            made.setdefault(level, {})[k] = tiles
            print(level, n)
    made["_strict"] = strict          # level -> screens: a changed tile shows all its own pixels
    json.dump(made, open(f"{G}/v2/rust/rust.json", "w"))


main()
