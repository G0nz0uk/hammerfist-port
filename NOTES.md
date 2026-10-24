# Hammerfist C64 → Godot port: status

## Goal
1. **Version 1:** a faithful, fully playable port, with all sprites, animation
   and music working, using the original graphics.
2. **Version 2** (only once v1 works well): improved graphics. The owner wants
   to direct the style, so ask and propose; don't decide it.

Plan for v1: sprites and animation → player movement and combat → enemies
and objects (from level.json) → screen transitions and level loading →
energy, score and status bar → music and sound (rip the SID tunes from the
game and render them for Godot) → title-to-game flow, game over, high scores.

## Running it
- Open Godot 4.7.2, import `game/project.godot`, press F5.
- Title screen (credits / high scores alternate) → any key → level viewer.
- Viewer: Left/Right or left click = screen, Up/Down or right click = level,
  Tab = all 8 screens of the level, Esc = title.

## Rebuilding the data (from C:\c64-port, using the venv python)
```
.venv\Scripts\python unpack_levels.py            # roms/HAMMFIST.D64 -> unpacked/level1..4.bin
.venv\Scripts\python extract_level.py unpacked/level1.bin extracted/level1
.venv\Scripts\python export_godot.py unpacked/level1.bin extracted/level1 level1
   (repeat the last two for level2..level4)
.venv\Scripts\python export_title.py             # dumps/title.bin -> game/title/*.png
```
`unpacked/` is not in git (regenerate it); `dumps/` and the D64 are not in git either.

## What is known
- Level order: boot file (level 1) → 01 → 02 → 03. Each level's "NOW LOADING"
  code does `LDA #$32..$34 / JMP $339F` to load the next file; level 4 has none.
- Boot file layers: RLE ($0810) → crack intro (moves $1100-$FBFF to $0800,
  restores $2000-$24FF from $FB00) → trainer ($C200 sets $AE/$AF = $BC88,
  stub to $02A7) → decruncher $080E (done at $01AA) → game unpacker $0810
  (ends at $02A7). The result matches the RAM dumps.
- Gfx set swap: `LDA #dst / STA $1A ... LDA lo,Y / STA $1C`. Destination is $0800,
  except $0810 in level 4.
- Screen split: status bar rows 0-4 use $D021-$D023 = 0, 9, 8. Below the
  split, the colours come from zero page $40/$41/$42. Title and status bar use
  the charset at $2000 ($B9=$18); levels use $0800 ($B9=$12).
- Status bar colours: 200 bytes at $04C8 in the boot image, copied to $D800 at $289B.
- Text printing: `JSR $1CF0`, with the colour in A, then inline screen offset
  and text.

## Next: sprites (player / enemies)
- Pointers $07F8-$07FF point at a 40-slot buffer $2800-$31FF (pointer $A0+).
- The frames are NOT stored as plain 64-byte blocks anywhere, mirrored or
  column-major. They are built at runtime. $18A0 (core code) assembles a slot
  from the top 14 rows of one slot and the bottom 7 rows of another.
- To do: find where the slot contents come from (watch writes to $2800-$31FF
  while emulating, or trace callers of $18A0). Then export sprite sheets and
  start the player in Godot.
- Agreed approach: rebuild gameplay in GDScript (not a 6502 translation).
