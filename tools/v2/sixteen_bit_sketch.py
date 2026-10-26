"""v2 sketch: a C64 screen pushed towards a 16-bit look (Amiga 1200 AGA, SNES,
Mega Drive): 320-wide square pixels, the checker dithering turned into real
in-between colours, every flat area shaded with a hue-shifted ramp, then limited
to what each machine could put on screen. A mood piece for choosing a direction,
not finished art.

    sixteen_bit_sketch.py with_player.png without_player.png out_prefix   (320x200 shots)
"""
import sys
from PIL import Image

from upscale_sketch import epx

STATUS = 40                    # status bar rows: hires already, kept as they are
WARM = (255, 236, 196)         # highlights lean warm...
COOL = (24, 18, 64)            # ...shadows lean cool, as 16-bit ramps do


def mix(a, b, t):
    return tuple(int(x + (y - x) * t) for x, y in zip(a, b))


def lum(c):
    return (c[0] * 299 + c[1] * 587 + c[2] * 114) // 1000


def undither(img):
    """A pixel whose four neighbours all share one other colour is a checker
    dither: give it the blend of the two, as a 256-colour machine would."""
    w, h = img.size
    p = img.load()
    out = img.copy()
    q = out.load()
    for y in range(1, h - 1):
        for x in range(1, w - 1):
            c, n = p[x, y], p[x - 1, y]
            if n != c and n == p[x + 1, y] == p[x, y - 1] == p[x, y + 1]:
                q[x, y] = mix(c, n, 0.5)
    return out


def runs(img, horizontal):
    """For each pixel: its position (0..1) along its run of one colour, and the run's length."""
    w, h = img.size
    p = img.load()
    pos, length = {}, {}
    outer, inner = (h, w) if horizontal else (w, h)
    for o in range(outer):
        at = lambda i: p[i, o] if horizontal else p[o, i]
        start = 0
        for i in range(1, inner + 1):
            if i == inner or at(i) != at(start):
                n = i - start
                for k in range(start, i):
                    xy = (k, o) if horizontal else (o, k)
                    pos[xy] = (k - start) / (n - 1) if n > 1 else 0.5
                    length[xy] = n
                start = i
    return pos, length


def shade(img, mask=None):
    """Light every run of one colour from the top left: lighter and warmer at its
    top and left, darker and cooler at its bottom and right; a 1-pixel highlight
    on edges facing up and a shadow under them. Black stays black."""
    w, h = img.size
    p = img.load()
    vpos, vlen = runs(img, False)
    hpos, hlen = runs(img, True)
    out = img.copy()
    q = out.load()
    for y in range(h):
        for x in range(w):
            if mask and not mask[x, y]:
                continue
            c = p[x, y]
            l = lum(c)
            if l < 16:
                continue
            light = 0.42 * (0.5 - vpos[x, y]) * min(1.0, vlen[x, y] / 10)
            light += 0.18 * (0.5 - hpos[x, y]) * min(1.0, hlen[x, y] / 10)
            if y > 0 and p[x, y - 1] != c:
                light += 0.12                      # edge catching the light
            if y + 1 < h and p[x, y + 1] != c and lum(p[x, y + 1]) < l:
                light -= 0.10                      # contact shadow
            k = 0.6 + 0.4 * (l / 255)              # dark colours shade more gently
            q[x, y] = mix(c, WARM, light * k) if light > 0 else mix(c, COOL, -light * k)
    return out


def saturate(img, amount=1.25):
    """The C64's colours are muted; 16-bit palettes were brighter."""
    out = img.copy()
    q = out.load()
    for y in range(img.height):
        for x in range(img.width):
            c = q[x, y]
            g = sum(c) / 3
            q[x, y] = tuple(max(0, min(255, int(g + (v - g) * amount))) for v in c)
    return out


def background(plain):
    """The play area's 160 true pixels to 320: EPX to 320x(2h), then every other row."""
    lo = plain.crop((0, STATUS, 320, 200)).resize((160, 200 - STATUS), Image.NEAREST)
    lo = undither(lo)
    big = epx(lo)
    fine = big.resize((320, 200 - STATUS), Image.NEAREST)
    out = plain.copy()
    out.paste(fine, (0, STATUS))
    return out


def sixteen_bit(shot, plain):
    bg = background(plain)
    mask = Image.new("L", shot.size)
    a, b, m = shot.load(), plain.load(), mask.load()
    for y in range(shot.height):
        for x in range(shot.width):
            m[x, y] = 255 if a[x, y] != b[x, y] else 0
    bg.paste(shot, (0, 0), mask)               # the hires sprite over the finer background
    play = saturate(shade(bg))
    play.paste(saturate(bg.crop((0, 0, 320, STATUS))), (0, 0))   # status bar: brighter only
    return play


def limit(img, colours, bits=8):
    """What one machine could show: `colours` on screen from a `bits`-per-channel palette."""
    if bits < 8:
        step = 255 / ((1 << bits) - 1)
        q = img.copy().load()
        img = img.point(lambda v: int(round(round(v / step) * step)))
    return img.quantize(colours, method=Image.Quantize.MEDIANCUT, dither=Image.Dither.NONE).convert("RGB")


def variants(shot, plain):
    full = sixteen_bit(shot, plain)
    return {
        "c64": shot,
        "aga": limit(full, 256),               # Amiga 1200: 256 of 16.8 million
        "snes": limit(full, 256, 5),           # SNES: 256 of 32,768
        "md": limit(full, 61, 3),              # Mega Drive: 61 of 512
    }


if __name__ == "__main__":
    shot = Image.open(sys.argv[1]).convert("RGB")
    plain = Image.open(sys.argv[2]).convert("RGB")
    for name, im in variants(shot, plain).items():
        im.save(sys.argv[3] + "_" + name + ".png")
        print(name, len(im.getcolors(1 << 16)))
