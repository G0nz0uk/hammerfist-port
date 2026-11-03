"""v2: props redrawn by hand over the C64's (owner, 2026-11-02: "these boxes look terrible").
Level 4 screen 3 (index 2), bottom right, in front of the purple shutter: the two flat light
blue crates with stripes become shaded crates (lit top and left edges, plank lines, corner
brackets, a little wear and grime low down) and the olive slotted pieces beside them and
the shutter's olive frame become solid bolted metal. Square pixels, the map's 320 x 160.

Usage: python tools/v2/props.py game
Writes game/v2/props/<level>_<screen>.png and game/v2/props/props.json: {"<level>":
{"<screen>": [[tile, ...] x 10] x 5}}, the tiles it was drawn over; in the game a cell whose
tile has changed since (the machine switched to wall) shows its own pixels wherever they
differ (Debris, as for the plain rust walls)."""
import json, os, sys
from PIL import Image

G = sys.argv[1]
W, H = 320, 160
BAYER = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]
#       deep           dark           shade          base            light           hi
BLUE = [(26, 44, 54), (52, 86, 100), (80, 122, 138), (108, 158, 172), (140, 186, 198), (182, 218, 226)]
OLIVE = [(24, 20, 4), (44, 38, 8), (64, 55, 12), (86, 75, 24), (114, 101, 44), (150, 136, 74)]
RUST = [(70, 34, 14), (112, 56, 22)]


def h(*v):
    x = 0x9E3779B1
    for n in v:
        x = (x ^ (int(n) & 0xFFFFFFFF)) * 0x85EBCA6B & 0xFFFFFFFF
        x ^= x >> 13
        x = x * 0xC2B2AE35 & 0xFFFFFFFF
        x ^= x >> 16
    return x / 0xFFFFFFFF


def ramp(r, v, x, y):
    """Colour v (0..5, fractional) of ramp r, dithered between its steps."""
    v = max(0.0, min(5.0, v))
    i = int(v)
    f = min(1.0, max(0.0, (v - i - 0.35) / 0.3))     # dithered only near halfway: bands, not grit
    if i < 5 and f > (BAYER[y & 3][x & 3] + 0.5) / 16:
        i += 1
    return r[i]


def crate(o, x0, y0, w, hh, seed):
    """A painted steel crate: planks across, a frame lit from the top left, corner brackets."""
    planks = [y0 + 6, y0 + 12, y0 + 17, y0 + 23]
    for y in range(y0, y0 + hh):
        for x in range(x0, x0 + w):
            dx, dy = x - x0, y - y0
            v = 3.0 - 0.6 * dy / hh + 0.25 * (1 - dx / w)       # lit from the upper left, dirtier low
            v += (h(seed, x, y) - 0.5) * 0.12
            if y in planks:
                v = 0.9                                         # the gap between planks
            elif y - 1 in planks:
                v += 1.3                                        # its lit lower lip
            elif y + 1 in planks:
                v -= 0.6
            # the frame: two pixels round, lit top and left, shaded right and bottom
            edge = min(dx, dy, w - 1 - dx, hh - 1 - dy)
            if edge == 0:
                v = 0.4 if dy == hh - 1 or dx == w - 1 else 1.0
            elif edge == 1:
                if dy == 1:
                    v = 5.0
                elif dx == 1:
                    v = 4.4
                elif dx == w - 2:
                    v = 1.6
                else:
                    v = 1.2
            # a batten down the middle
            mid = x0 + w // 2
            if edge > 1 and x in (mid - 1, mid):
                v = (3.9 if x == mid - 1 else 2.6) - 0.6 * dy / hh
                if y in planks:
                    v = 2.2
            c = ramp(BLUE, v, x, y)
            # corner brackets, olive steel, a rivet in each
            cx = dx if dx < 4 else (w - 1 - dx if dx >= w - 4 else 99)
            cy = dy if dy < 4 else (hh - 1 - dy if dy >= hh - 4 else 99)
            if cx < 4 and cy < 4 and cx + cy < 6:
                lit = (dx < 4) + (dy < 4)
                c = OLIVE[2 + lit] if cx and cy else OLIVE[1]
                if (cx, cy) == (1, 1):
                    c = OLIVE[5]                                # the rivet
            # wear: paint chipped to dark steel at the edges, a few rust spots low down
            elif edge <= 2 and h(seed + 5, x, y) < 0.04:
                c = OLIVE[1]
            elif dy > hh * 0.6 and h(seed + 9, x // 2, y // 2) < 0.05 and edge > 1:
                c = RUST[int(h(seed, y, x) * 2)]
            elif edge > 1 and y not in planks and h(seed + 13, x // 3, y) < 0.012:
                c = BLUE[2]                                     # a scratch
            o[x, y] = c + (255,)


def post(o, x0, y0, w, hh, joints, seed):
    """A solid block of olive steel: lit left face, shaded right, bolted joints."""
    for y in range(y0, y0 + hh):
        for x in range(x0, x0 + w):
            dx = x - x0
            v = [4.8, 4.0, 3.4, 3.1, 2.8, 2.4, 1.6, 0.8][min(7, dx * 8 // w)]
            v += (h(seed, x, y) - 0.5) * 0.1
            if y == y0:
                v = 5.0 if dx < w - 1 else 3.0                  # the lit top
            if y in joints:
                v = 0.3                                         # a seam
            elif y - 1 in joints:
                v = min(5.0, v + 1.0)
            c = ramp(OLIVE, v, x, y)
            # a bolt in the middle of each piece
            seg = [j for j in joints if j < y]
            top = seg[-1] if seg else y0
            nxt = next((j for j in joints if j > y), y0 + hh)
            if dx == w // 2 - 1 and y == (top + nxt) // 2:
                c = OLIVE[5]
            elif dx == w // 2 - 1 and y == (top + nxt) // 2 + 1 or dx == w // 2 and y == (top + nxt) // 2:
                c = OLIVE[0]
            elif h(seed + 3, x, y) < 0.015:
                c = OLIVE[1]                                    # pits
            o[x, y] = c + (255,)


def level4_2(o):
    # the shutter's frame left of it (C64 x 272-279, y 104-126, slots at 111, 119)
    post(o, 272, 104, 8, 23, [111, 119], 1)
    for x in range(272, 320):                                    # the gap under the shutter
        o[x, 127] = (12, 10, 4, 255)
    # the posts beside the crates (x 256-263 and 288-295, y 128-156)
    post(o, 256, 128, 8, 29, [135, 143, 148], 2)
    post(o, 288, 128, 8, 29, [135, 143, 148], 3)
    # the crates (x 264-287 and 296-319, y 128-156)
    crate(o, 264, 128, 24, 29, 10)
    crate(o, 296, 128, 24, 29, 20)
    for x in range(256, 320):                                    # a shadow where they stand
        if o[x, 156][3]:
            r, g, b, a = o[x, 156]
            o[x, 156] = (r * 2 // 3, g * 2 // 3, b * 2 // 3, 255)


#           deep          ...                                                          hi
PURPLE = [(16, 12, 34), (32, 24, 70), (50, 38, 110), (68, 54, 138), (92, 78, 168), (124, 110, 198),
          (160, 148, 222)]
DARK, LIGHT, CYAN = (53, 40, 121), (108, 94, 181), (112, 164, 178)


def fbm(x, y, seed):
    """Smooth value noise, 0..1 (two octaves)."""
    def n(x, y, s):
        xi, yi = int(x // 1), int(y // 1)
        fx, fy = x - xi, y - yi
        ux, uy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
        a, b, c, d = h(xi, yi, s), h(xi + 1, yi, s), h(xi, yi + 1, s), h(xi + 1, yi + 1, s)
        return (a + (b - a) * ux) * (1 - uy) + (c + (d - c) * ux) * uy
    return 0.65 * n(x, y, seed) + 0.35 * n(x * 2.1, y * 2.1, seed + 7)


def bricks(o, img, seed):
    """Level 3's purple dungeon walls (owner, 2026-11-03: they still looked like the C64).
    The C64 draws each brick in its dark purple, lit along the top and the right (light
    from the upper right; some edges pale blue), in black mortar, in front of a far wall of
    dashes. Each brick (a patch of the purples at least 4 x 4 between black) is shaded from
    its own shape: lit top and right, shaded left and bottom, its own tone, mottled, pitted,
    corners chipped, now and then a crack; the pale blue edges kept as a cool rim. Mortar
    between bricks becomes dark grout with a shadow under each brick; the far wall's dashes
    become dim bricks going back into the dark."""
    px = img.load()
    col = [[px[x, y][:3] if px[x, y][3] else (0, 0, 0) for x in range(W)] for y in range(H)]
    stone = [[col[y][x] in (DARK, LIGHT, CYAN) for x in range(W)] for y in range(H)]
    part = [[-1] * W for _ in range(H)]
    parts = []
    for y in range(H):
        for x in range(W):
            if not stone[y][x] or part[y][x] >= 0:
                continue
            todo, pix, part[y][x] = [(x, y)], [], len(parts)
            while todo:
                a, b = todo.pop()
                pix.append((a, b))
                for c, e in ((a - 1, b), (a + 1, b), (a, b - 1), (a, b + 1)):
                    if 0 <= c < W and 0 <= e < H and stone[e][c] and part[e][c] < 0:
                        part[e][c] = len(parts)
                        todo.append((c, e))
            parts.append(pix)
    brick = [[False] * W for _ in range(H)]
    far = [[False] * W for _ in range(H)]
    for i, pix in enumerate(parts):
        xs = [p[0] for p in pix]
        ys = [p[1] for p in pix]
        big = max(xs) - min(xs) >= 3 and max(ys) - min(ys) >= 3 and len(pix) >= 16
        for x, y in pix:
            if big:
                # a thin bit sticking out (a dash joined on) is far wall, not brick
                run = sum(1 for dy in (-2, -1, 1, 2) if 0 <= y + dy < H and part[y + dy][x] == i)
                (brick if run >= 2 else far)[y][x] = True
            else:
                far[y][x] = True

    def inb(x, y):
        return 0 <= x < W and 0 <= y < H and brick[y][x]

    def run(x, y, dx, dy):
        n = 0
        while n < 3 and inb(x + dx * (n + 1), y + dy * (n + 1)) and part[y + dy * (n + 1)][x + dx * (n + 1)] == part[y][x]:
            n += 1
        return n

    # cracks: a few bricks get a jagged line down from their top
    crack = set()
    for i, pix in enumerate(parts):
        if h(seed, i, 3) > 0.22 or not brick[pix[0][1]][pix[0][0]]:
            continue
        xs = sorted(p[0] for p in pix)
        x = xs[len(xs) // 3 + int(h(seed, i, 5) * len(xs) / 3)]
        y = min(p[1] for p in pix if p[0] == x)
        while inb(x, y) and part[y][x] == i:
            crack.add((x, y))
            y += 1
            x += (-1 if h(seed, i, y) < 0.3 else (1 if h(seed, i, y) > 0.7 else 0))
    for y in range(H):
        for x in range(W):
            if brick[y][x]:
                i = part[y][x]
                up, dn, lf, rt = run(x, y, 0, -1), run(x, y, 0, 1), run(x, y, -1, 0), run(x, y, 1, 0)
                v = 3.0 + (h(seed, i) - 0.5) * 0.9 + (fbm(x * 0.35, y * 0.35, seed + i % 7) - 0.5) * 0.9
                if up == 0:
                    v = 5.2
                elif up == 1:
                    v += 0.6
                if rt == 0:
                    v = max(v, 4.6) if up else v
                elif lf == 0:
                    v -= 1.0
                if dn == 0:
                    v = 1.3 if rt else 2.4
                elif dn == 1:
                    v -= 0.5
                if (x, y) in crack:
                    v = 0.8
                elif h(seed + 1, x, y) < 0.05:
                    v -= 1.3                                     # a pit
                corner = (up == 0 or dn == 0) and (lf == 0 or rt == 0)
                if corner and h(seed + 2, x, y) < 0.45:
                    o[x, y] = (14, 11, 26, 255)                  # a chipped corner
                    continue
                c = PURPLE[max(0, min(6, int(v + (BAYER[y & 3][x & 3] - 7.5) / 32)))]
                if col[y][x] == CYAN:                            # the cool rim the C64 gives some
                    c = tuple((a + b) // 2 for a, b in zip(c, CYAN))
                o[x, y] = c + (255,)
            elif col[y][x] == (0, 0, 0):
                # mortar: black with brick close on both sides
                near = lambda dx, dy: any(inb(x + dx * k, y + dy * k) for k in (1, 2))
                if (near(-1, 0) and near(1, 0)) or (near(0, -1) and near(0, 1)):
                    shadow = inb(x, y - 1) or inb(x - 1, y - 1)
                    g = 8 if shadow else 14 + int(h(seed + 4, x, y) * 5)
                    o[x, y] = (g, g * 3 // 4, g * 2 - 2, 255)
                    continue
                # the far wall: dim bricks below each dash, fading downwards
                k = next((k for k in (1, 2, 3) if y - k >= 0 and far[y - k][x]), 0)
                if k or any(far[yy][xx] for yy in range(max(0, y - 4), min(H, y + 5))
                            for xx in range(max(0, x - 4), min(W, x + 5))):
                    f = [(12, 9, 26), (28, 21, 60), (22, 17, 48), (17, 13, 38)][k]
                    m = 0.85 + 0.3 * fbm(x * 0.15, y * 0.15, seed + 9)
                    o[x, y] = tuple(int(a * m) for a in f) + (255,)
            elif far[y][x]:
                lit = col[y][x] != DARK
                m = 0.85 + 0.3 * fbm(x * 0.15, y * 0.15, seed + 9)
                o[x, y] = tuple(int(a * m) for a in ((56, 44, 112) if lit else (42, 32, 88))) + (255,)


CYANS = [(40, 66, 78), (66, 104, 118), (96, 144, 160), (132, 184, 198), (176, 220, 230)]


def metal(o, img, seed):
    """Level 1 screen 6's purple girders (owner, 2026-11-03: still the C64's look). The C64
    draws upright girders and slabs in its light purple, a pale blue right edge, a dark
    notch every 8 lines, in front of a far wall of dashes. Here: each run across a girder
    (in a column of metal at least 6 deep) shaded round, dark on the left, lit on the right,
    the pale blue edge a cool rim; brushed streaks down it, scratches, grime at its ends;
    the notches bolts (a dark recess, lit lip above); slabs wider than 12 a flat face with
    bevelled edges. The far wall's dashes dim panels in the dark, as on level 3."""
    px = img.load()
    col = [[px[x, y][:3] if px[x, y][3] else (0, 0, 0) for x in range(W)] for y in range(H)]
    lit = [[col[y][x] in (LIGHT, CYAN) for x in range(W)] for y in range(H)]
    # metal: the light purple / pale blue, plus dark or black notches with metal both sides
    met = [[False] * W for _ in range(H)]
    for y in range(H):
        for x in range(W):
            if lit[y][x]:
                met[y][x] = True
            elif col[y][x] in (DARK, (0, 0, 0)):
                l = any(lit[y][x - k] for k in (1, 2, 3, 4) if x - k >= 0)
                r = any(lit[y][x + k] for k in (1, 2, 3, 4) if x + k < W)
                met[y][x] = l and r
    deep = [[0] * W for _ in range(H)]
    for x in range(W):
        y = 0
        while y < H:
            if not met[y][x]:
                y += 1
                continue
            e = y
            while e < H and met[e][x]:
                e += 1
            for j in range(y, e):
                deep[j][x] = (j - y, e - 1 - j)
            y = e
    painted = [[False] * W for _ in range(H)]
    for y in range(H):
        x = 0
        while x < W:
            if not (met[y][x] and deep[y][x] and sum(deep[y][x]) >= 5):
                x += 1
                continue
            e = x
            while e < W and met[y][e] and deep[y][e] and sum(deep[y][e]) >= 5:
                e += 1
            w = e - x
            for i in range(x, e):
                t = (i - x) / max(1, w - 1)
                up, dn = deep[y][i]
                if w > 12:                                        # a slab: flat, bevelled
                    v = 4.3 + (0.9 if i >= e - 2 else (-1.4 if i < x + 2 else 0.0))
                else:                                             # a girder: round
                    v = [2.6, 3.4, 4.0, 4.4, 4.8, 5.2, 5.7, 5.4][min(7, int(t * 7.99))]
                v += (fbm(i * 0.9, y * 0.06, seed + 3) - 0.5) * 0.6      # brushed streaks
                v += (h(seed, i, y) - 0.5) * 0.1
                if up == 0:
                    v += 1.0                                      # the lit top end
                elif dn == 0:
                    v -= 1.5
                elif dn < 6:
                    v -= (6 - dn) * 0.18                          # grime at the foot
                notch = col[y][i] in (DARK, (0, 0, 0))
                if notch:
                    v = 0.6 if col[y][i] == (0, 0, 0) else 1.1    # the bolt's recess
                elif y + 1 < H and col[y + 1][i] in (DARK, (0, 0, 0)) and met[y + 1][i]:
                    v += 1.2                                      # its lit lip
                elif y - 1 >= 0 and col[y - 1][i] in (DARK, (0, 0, 0)) and met[y - 1][i]:
                    v -= 0.8                                      # shade under it
                if h(seed + 6, i // 1, y // 5) < 0.02 and not notch:
                    v -= 0.9                                      # a scratch
                k = max(0, min(6, int(v + (BAYER[y & 3][i & 3] - 7.5) / 48)))
                c = PURPLE[k]
                if col[y][i] == CYAN and not notch:
                    c = CYANS[max(0, min(4, k - 2))]              # the cool rim
                o[i, y] = c + (255,)
                painted[y][i] = True
            x = e
    # the far wall: the dashes between the girders, dim panels going back
    for y in range(H):
        for x in range(W):
            if painted[y][x] or col[y][x] not in (DARK, (0, 0, 0)):
                continue
            near = any(col[yy][xx] == DARK and not met[yy][xx]
                       for yy in range(max(0, y - 4), min(H, y + 5)) for xx in range(max(0, x - 4), min(W, x + 5)))
            if not near:
                continue
            m = 0.85 + 0.3 * fbm(x * 0.15, y * 0.15, seed + 9)
            if col[y][x] == DARK:
                if sum(1 for xx in range(max(0, x - 3), min(W, x + 4)) if col[y][xx] == DARK) > 5:
                    continue                                      # a band, not a dash: left
                c = (46, 36, 96)
            else:
                k = next((k for k in (1, 2, 3) if y - k >= 0 and col[y - k][x] == DARK), 0)
                c = [(12, 9, 26), (26, 20, 56), (20, 15, 44), (16, 12, 34)][k]
            o[x, y] = tuple(int(a * m) for a in c) + (255,)


def corrugated(o, img, box, colour, ramp_, seed):
    """Level 4 screen 7's striped wall (owner, 2026-11-03: still the C64's look): stripes of
    `colour` four wide on black, which read as corrugated sheet. Each stripe (upright, 10+
    deep) becomes a ridge shaded round, lit from the left, and each black gap between two
    (5 or less across) a trough in shade, so the wall is one sheet of metal; sheets lapped
    every so often (a dark seam, a lit lip under it), mottled, a little darker low down."""
    px = img.load()
    x0, y0, x1, y1 = box
    col = [[px[x, y][:3] if px[x, y][3] else (0, 0, 0) for x in range(W)] for y in range(H)]

    def vrun(x, y, c):
        a = y
        while a > 0 and col[a - 1][x] == c:
            a -= 1
        b = y
        while b < H - 1 and col[b + 1][x] == c:
            b += 1
        return a, b

    ridge = [[False] * W for _ in range(H)]
    for y in range(y0, y1):
        for x in range(x0, x1):
            if col[y][x] == colour:
                a, b = vrun(x, y, colour)
                ridge[y][x] = b - a >= 6
    laps = [y0 + 10 + int(h(seed, k) * 6) + k * 22 for k in range(4)]
    for y in range(y0, y1):
        x = x0
        while x < x1:
            c = col[y][x]
            e = x
            while e < x1 and col[y][e] == c and (c != colour or ridge[y][e] == ridge[y][x]):
                e += 1
            n = e - x
            if c == colour and ridge[y][x]:
                prof = [3.4, 4.6, 4.2, 3.0, 2.4]
            elif c == (0, 0, 0) and n <= 5 and x > x0 and e < x1 and ridge[y][x - 1] and ridge[y][e]:
                prof = [1.6, 1.0, 0.8, 1.2, 1.8]
            else:
                x = e
                continue
            for i in range(x, e):
                v = prof[min(4, (i - x) * 5 // n)]
                v += (fbm(i * 0.08, y * 0.08, seed + 1) - 0.5) * 0.8
                v -= 0.6 * max(0.0, (y - (y0 + y1) / 2) / (y1 - y0))
                if y in laps:
                    v = 0.5
                elif y - 1 in laps:
                    v += 1.1
                k = max(0, min(len(ramp_) - 1, int(v + (BAYER[y & 3][i & 3] - 7.5) / 40)))
                o[i, y] = ramp_[k] + (255,)
            x = e


def screen_image(level, n):
    d = json.load(open(f"{G}/levels/{level}/level.json"))
    s = d["screens"][n]
    atlas = Image.open(f"{G}/levels/{level}/tiles_{s['palette']}.png").convert("RGBA")
    img = Image.new("RGBA", (W, H))
    for cy, row in enumerate(s["tiles"][:5]):
        for cx, t in enumerate(row[:10]):
            img.paste(atlas.crop(((t % 16) * 32, (t // 16) * 32, (t % 16) * 32 + 32, (t // 16) * 32 + 32)),
                      (cx * 32, cy * 32))
    return img


def level4_4(o, img, seed=404):
    """Level 4 screen 5's roof (owner, 2026-11-03: the purple building still flat). The
    building's wall (its flat light purple, away from the gun's thin lines): weathered
    panels - seams every 32 across and one along, lit lips, rain streaks down from the
    top, mottling, grime low down; the roof slab on the left the same, darker towards its
    far edge; the window grid's black panes dark glass (a gradient, a sheen across, the
    night's stars faintly in it) and its mullions lit along the top."""
    px = img.load()
    col = [[px[x, y][:3] if px[x, y][3] else (0, 0, 0) for x in range(W)] for y in range(H)]
    flat = [[False] * W for _ in range(H)]
    for y in range(H):
        for x in range(W):
            flat[y][x] = col[y][x] == LIGHT and all(
                0 <= x + dx < W and 0 <= y + dy < H and col[y + dy][x + dx] == LIGHT
                for dx in (-2, 0, 2) for dy in (-2, 0, 2))
    wall = [[False] * W for _ in range(H)]
    for y in range(H):
        for x in range(W):
            if col[y][x] == LIGHT and any(flat[yy][xx] for yy in range(max(0, y - 2), min(H, y + 3))
                                          for xx in range(max(0, x - 2), min(W, x + 3))):
                wall[y][x] = True
    for y in range(H):
        for x in range(W):
            if not wall[y][x]:
                continue
            slab = x < 120 and y > 60
            v = 4.5 + (fbm(x * 0.1, y * 0.1, seed) - 0.5) * 0.7
            v -= 0.9 * max(0.0, fbm(x * 0.7, y * 0.03, seed + 2) - 0.55) * 3      # rain streaks
            if slab:
                v -= 0.6 * (79 - y) / 15                     # the far edge of the roof darker
            else:
                v -= 0.8 * max(0, y - 66) / 14               # grime towards the roof
                if (x - 128) % 32 == 0 or y == 52:
                    v = 2.4                                  # a seam
                elif (x - 128) % 32 == 1 or y == 53:
                    v += 0.8                                 # its lit lip
            if h(seed, x, y) < 0.03:
                v -= 0.8
            k = max(0, min(6, int(v + (BAYER[y & 3][x & 3] - 7.5) / 40)))
            o[x, y] = PURPLE[k] + (255,)
    # the window grid: x 130-310, y 8-31 (black panes between purple bars)
    for y in range(8, 32):
        for x in range(130, 310):
            c = col[y][x]
            if c == (0, 0, 0):
                g = (y - 8) / 24
                base = (14 + 10 * g, 12 + 8 * g, 36 + 22 * g)
                sheen = max(0.0, 1 - abs((x - 2 * y) % 90 - 30) / 6)       # a sheen across
                base = tuple(a + 26 * sheen for a in base)
                if h(seed, x, y, 7) < 0.012:
                    base = (150, 150, 190)                   # a star in the glass
                o[x, y] = tuple(int(a) for a in base) + (255,)
            elif c == LIGHT:
                up = y > 0 and col[y - 1][x] == LIGHT
                o[x, y] = (PURPLE[5] if not up else PURPLE[4]) + (255,)


def slats(o, img, boxes, colour, seed):
    """Level 1 screen 4's dark louvred wall (owner, 2026-11-03): one-pixel lines of `colour`
    every other line on black. Each line becomes a slat lit along its top edge, mottled and
    worn along its length (a dashed line: perforated, its holes dark), each black line
    between two slats the shadowed gap under the one above, so it reads as a louvre panel
    rather than stripes; darker towards the panel's foot."""
    px = img.load()
    col = [[px[x, y][:3] if px[x, y][3] else (0, 0, 0) for x in range(W)] for y in range(H)]
    for x0, y0, x1, y1 in boxes:
        for y in range(max(1, y0), min(H - 1, y1)):
            for x in range(x0, x1):
                c = col[y][x]
                above, below = col[y - 1][x], col[y + 1][x]
                v = None
                if c == colour and above == (0, 0, 0) and below == (0, 0, 0):
                    v = 3.6 + (fbm(x * 0.05, y * 0.3, seed) - 0.5) * 1.2
                    if h(seed, x // 3, y) < 0.08:
                        v -= 1.0                                 # worn
                elif c == (0, 0, 0) and (above == colour or below == colour):
                    if above == colour and below == colour:
                        v = 1.2                                  # the gap, in the slat's shade
                    elif above == colour:
                        v = 0.9
                    else:
                        v = 1.6
                    if c == (0, 0, 0) and h(seed, x, y, 3) < 0.03:
                        v = 2.0
                elif c == (0, 0, 0) and 0 < x < W - 1 and col[y][x - 1] == colour and col[y][x + 1] == colour:
                    v = 0.4                                      # a perforation
                if v is None:
                    continue
                v -= 0.7 * (y - y0) / max(1, y1 - y0)
                k = max(0, min(5, int(v + (BAYER[y & 3][x & 3] - 7.5) / 40)))
                o[x, y] = OLIVE[k] + (255,)


MAGENTA = [(26, 12, 34), (58, 26, 76), (92, 46, 116), (122, 66, 148), (160, 100, 184), (200, 150, 220)]
# a drum's lid, 6 x 6, ramp steps (-1: the rack round it)
LID = [[-1, 2, 3, 3, 2, -1],
       [2, 5, 4, 3, 3, 1],
       [3, 4, 2, 2, 3, 1],
       [3, 3, 2, 1, 2, 1],
       [2, 3, 3, 2, 1, 0],
       [-1, 1, 1, 1, 0, -1]]


def drums(o, img, seed):
    """The racks of drums seen end on (level 1 screen 7, level 2 screens 1-3; owner,
    2026-11-03: the dotted barrels): every 6 x 6 square of the C64's purple or dark blue
    with black round it is a drum's lid: a rim lit from the upper left, a dished middle,
    a glint; the black of the rack round them dark steel, lit along the top of each bay."""
    px = img.load()
    col = [[px[x, y][:3] if px[x, y][3] else (0, 0, 0) for x in range(W)] for y in range(H)]
    for c, ramp_ in (((111, 61, 134), MAGENTA), (DARK, PURPLE[:6])):
        for y in range(1, H - 6):
            for x in range(1, W - 6):
                if col[y][x] != c or col[y - 1][x] == c or col[y][x - 1] == c:
                    continue
                if not all(col[y + j][x + i] == c for j in range(6) for i in range(6)):
                    continue
                if any(col[y + j][x + 6] == c for j in range(6)) or any(col[y + 6][x + i] == c for i in range(6)):
                    continue
                if col[y - 1][x] != (0, 0, 0) or col[y][x - 1] != (0, 0, 0):
                    continue
                for j in range(6):
                    for i in range(6):
                        k = LID[j][i]
                        if k >= 0 and h(seed, x, y) < 0.3 and (i, j) == (1, 1):
                            k = 3                                # a dull one, no glint
                        o[x + i, y + j] = (ramp_[k] if k >= 0 else (10, 10, 14)) + (255,)
                # the rack under the drum: a shadow
                for i in range(6):
                    if col[y + 6][x + i] == (0, 0, 0):
                        o[x + i, y + 6] = (6, 6, 8, 255)


PROPS = {"level4": {2: lambda o, img: level4_2(o),
                    4: level4_4,
                    6: lambda o, img: corrugated(o, img, (8, 28, 312, 99), (67, 57, 0), OLIVE, 406)},
         "level3": {n: (lambda o, img, n=n: bricks(o, img, 300 + n)) for n in (5, 6, 7)},
         "level1": {3: lambda o, img: slats(o, img, [(8, 16, 232, 59), (8, 128, 216, 160)], (67, 57, 0), 103),
                    5: lambda o, img: metal(o, img, 105),
                    6: lambda o, img: drums(o, img, 106)},
         "level2": {2: lambda o, img: drums(o, img, 202)}}


def main():
    os.makedirs(f"{G}/v2/props", exist_ok=True)
    made = {}
    for level, screens in PROPS.items():
        d = json.load(open(f"{G}/levels/{level}/level.json"))
        for n, draw in screens.items():
            out = Image.new("RGBA", (W, H))
            draw(out.load(), screen_image(level, n))
            out.save(f"{G}/v2/props/{level}_{n}.png")
            made.setdefault(level, {})[str(n)] = [list(r[:10]) for r in d["screens"][n]["tiles"][:5]]
            print(level, n)
    json.dump(made, open(f"{G}/v2/props/props.json", "w"))


main()
