"""v2 sketch: ways to take a C64 screen to square, finer pixel art at 640x400.

The backgrounds are multicolour (double-wide pixels) but the sprites are hires, so
the two are upscaled separately: a shot of the screen with the player and one
without; the pixels that differ are the sprite.

    upscale_sketch.py with_player.png without_player.png out_prefix   (320x200 shots)
"""
import sys
from PIL import Image


def epx(img):
    """Scale2x/EPX: each pixel to 2x2, rounding corners where neighbours agree."""
    w, h = img.size
    p = img.load()
    out = Image.new("RGB", (w * 2, h * 2))
    q = out.load()
    g = lambda x, y: p[min(max(x, 0), w - 1), min(max(y, 0), h - 1)]
    for y in range(h):
        for x in range(w):
            e = p[x, y]
            b, d, f, hh = g(x, y - 1), g(x - 1, y), g(x + 1, y), g(x, y + 1)
            e0 = d if d == b and b != f and d != hh else e
            e1 = f if b == f and b != d and f != hh else e
            e2 = d if d == hh and d != b and hh != f else e
            e3 = f if hh == f and d != hh and b != f else e
            q[2 * x, 2 * y], q[2 * x + 1, 2 * y] = e0, e1
            q[2 * x, 2 * y + 1], q[2 * x + 1, 2 * y + 1] = e2, e3
    return out


def shade(img, amount=0.22):
    """A crude bevel: lighten pixels with a different colour above/left of them,
    darken those with one below/right - a hint of shading, not real art."""
    w, h = img.size
    p = img.load()
    out = img.copy()
    q = out.load()
    for y in range(1, h - 1):
        for x in range(1, w - 1):
            c = p[x, y]
            k = (p[x, y - 1] != c) + (p[x - 1, y] != c) - (p[x, y + 1] != c) - (p[x + 1, y] != c)
            if k > 0:
                q[x, y] = tuple(min(255, int(v + (255 - v) * amount)) for v in c)
            elif k < 0:
                q[x, y] = tuple(int(v * (1 - amount)) for v in c)
    return out


STATUS = 40   # rows of the status bar (hires detail; never treated as wide pixels)


def background(src, fn):
    """fn on the play area's true 160-wide multicolour pixels, scaled to 640 wide;
    the status bar is squared and EPX'd so its fine lettering survives."""
    out = Image.new("RGB", (640, 400))
    out.paste(epx(src.crop((0, 0, 320, STATUS))), (0, 0))
    lo = src.crop((0, STATUS, 320, 200)).resize((160, 200 - STATUS), Image.NEAREST)
    out.paste(fn(lo).resize((640, 400 - 2 * STATUS), Image.NEAREST), (0, 2 * STATUS))
    return out


def with_sprite(bg, shot, plain):
    """Paste the sprite pixels (shot != plain), squared and EPX'd, over bg."""
    big = epx(shot)
    mask = Image.new("L", shot.size)
    a, b, m = shot.load(), plain.load(), mask.load()
    for y in range(shot.height):
        for x in range(shot.width):
            m[x, y] = 255 if a[x, y] != b[x, y] else 0
    out = bg.copy()
    out.paste(big, (0, 0), mask.resize((640, 400), Image.NEAREST))
    return out


def variants(shot, plain):
    v = {"original": shot.resize((640, 400), Image.NEAREST),
         "square_epx": epx(shot)}                        # square the pixels, then EPX
    fine = background(plain, lambda lo: epx(epx(lo)))    # EPX twice on the true pixels
    v["fine"] = with_sprite(fine, shot, plain)
    v["shaded"] = with_sprite(shade(fine), shot, plain)
    return v


if __name__ == "__main__":
    shot = Image.open(sys.argv[1]).convert("RGB")
    plain = Image.open(sys.argv[2]).convert("RGB")
    for name, im in variants(shot, plain).items():
        im.save(sys.argv[3] + "_" + name + ".png")
