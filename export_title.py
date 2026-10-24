"""Render the Hammerfist title screen pages into the Godot project.

Usage:  python export_title.py [title dump] [boot image] [game_dir]

A RAM dump has no colour RAM, so this runs the game's own title code under
py65 on the title dump, with colour RAM in plain memory at $D800:
  - colour RAM starts from the status bar colours the boot code copies to
    $D800 at startup (stored at $04C8 in the unpacked boot image)
  - $A1D4 redraws the status bar, $1EA5 draws the logo and "VIVID IMAGE",
    $A346 clears the text area, $1ECB prints the credits, $A354 prints the
    high score table; the frame waits $1E40 and $1F7A are patched to
    return at once
The screen is split by raster IRQs: the status bar (rows 0-4) and the rest
use different multicolour registers, both with the charset at $2000.

Writes game/title/credits.png, game/title/scores.png and game/title/hud.png
(320x200, 320x200 and 320x40).
"""
import sys
from pathlib import Path

from PIL import Image
from py65.devices.mpu6502 import MPU

from export_godot import PALETTE

ROOT = Path(__file__).parent
SCREEN, COLOUR, CHARSET = 0x0400, 0xD800, 0x2000
HUD_ROWS = 5
HUD_COLOURS = (0x00, 0x09, 0x08)       # $66F7 IRQ: $D021-$D023 above the split
PLAYFIELD_COLOURS = (0x40, 0x41, 0x42)  # zero page values used below the split
BOOT_COLOURS = 0x04C8                   # $289B copies 200 bytes from here to $D800
WAITS = (0x1E40, 0x1F7A)                # wait N frames / wait one frame or fire
SHOW_HUD, SHOW_LOGO, CLEAR_TEXT, CREDITS, SCORES = 0xA1D4, 0x1EA5, 0xA346, 0x1ECB, 0xA354
RETURN = 0x0200                         # sentinel return address
MAX_STEPS = 5_000_000


def call(mem, addr, a=0):
    cpu = MPU()
    cpu.memory = mem
    mem[0x1FF], mem[0x1FE] = (RETURN - 1) >> 8, (RETURN - 1) & 0xFF
    cpu.sp = 0xFD
    cpu.a = a
    cpu.pc = addr
    for _ in range(MAX_STEPS):
        if cpu.pc == RETURN:
            return
        cpu.step()
    raise RuntimeError(f"${addr:04X} did not return")


def render(mem, rows):
    img = Image.new("RGB", (320, rows * 8))
    px = img.load()
    for r in range(rows):
        bg, mc1, mc2 = (HUD_COLOURS if r < HUD_ROWS
                        else tuple(mem[z] for z in PLAYFIELD_COLOURS))
        for c in range(40):
            ch, col = mem[SCREEN + r * 40 + c], mem[COLOUR + r * 40 + c] & 15
            for y in range(8):
                bits = mem[CHARSET + ch * 8 + y]
                for x in range(8):
                    if col & 8:
                        v = bits >> (6 - (x & 6)) & 3
                        p = (bg, mc1, mc2, col & 7)[v]
                    else:
                        p = col if bits >> (7 - x) & 1 else bg
                    px[c * 8 + x, r * 8 + y] = PALETTE[p]
    return img


def main():
    dump = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "dumps" / "title.bin"
    boot = Path(sys.argv[2]) if len(sys.argv) > 2 else ROOT / "unpacked" / "level1.bin"
    game = Path(sys.argv[3]) if len(sys.argv) > 3 else ROOT / "game"
    mem = bytearray(dump.read_bytes()[-65536:])
    boot_mem = boot.read_bytes()
    mem[COLOUR:COLOUR + 1000] = bytes(1000)
    mem[COLOUR:COLOUR + HUD_ROWS * 40] = boot_mem[BOOT_COLOURS:BOOT_COLOURS + HUD_ROWS * 40]
    for addr in WAITS:
        mem[addr:addr + 3] = b"\xa9\x00\x60"   # LDA #0 / RTS: "key pressed", no wait

    out = game / "title"
    out.mkdir(parents=True, exist_ok=True)
    call(mem, SHOW_HUD)
    render(mem, HUD_ROWS).save(out / "hud.png")
    call(mem, SHOW_LOGO)
    call(mem, CLEAR_TEXT)
    call(mem, CREDITS, 4)
    render(mem, 25).save(out / "credits.png")
    call(mem, SCORES)
    render(mem, 25).save(out / "scores.png")
    print(f"wrote {out}")


if __name__ == "__main__":
    main()
