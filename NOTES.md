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
- Title screen (credits / high scores alternate) → any key → play level 1;
  V on the title opens the level viewer instead.
- Playing: arrows/WASD + Space/Ctrl/Z, or a joypad (d-pad/stick, A/X = fire).
  Up without fire swaps Hammerfist/Metalisis. F1 = collision lines, Esc = title.
- Viewer: Left/Right or left click = screen, Up/Down or right click = level,
  Enter = play from this screen, P = player pose viewer,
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
Sprites: `.venv\Scripts\python export_sprites.py unpacked/levelN.bin levelN`.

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

- Agreed approach: rebuild gameplay in GDScript (not a 6502 translation).

## Sprites (done: frames + player poses; details in export_sprites.py)
- Frames are packed; a decoder ($BEC1 in level 1) unpacks them into the
  40-slot buffer $2800-$31FF (sprite pointers $A0+). Two word tables (B: 126
  entries for player and effects; A: $FC bytes later, enemy/object poses),
  relative to the data base; bit 7 of the high byte = multicolour. The
  zero-run escape is $C8 in levels 1-2 and $48 in levels 3-4.
- A character is a black hires outline sprite in front of a multicolour fill
  sprite, two frames tall: each hardware sprite has 3 slots and switches
  pointer mid-sprite, and $18A0 builds the seam slot. MC0/MC1 = 8/0.
- Player poses: table $1C48 (core code), 84 records (Metalisis = top colour 5).
  The legs colour is applied at a raster split via $B7.
- Levels 2-4 only load $3400+ (and gfx at $0800); $1000-$33FF stays resident
  from the boot file, so export_sprites.py overlays it from level1.bin.
- Godot: scripts/c64_sprites.gd builds textures from the frame bytes;
  scripts/player_sprite.gd draws a pose (facing left = flip + negate dx);
  pose_viewer.tscn (P in the level viewer) shows every pose.

## Player (done: movement, attacks, swap; scripts/player.gd)
- Ported from the update routine $8879 (level 1 addresses). Zero page: $45
  character, $4F facing (0 = left), $50 walk phase, $51 standing, $52 swap
  countdown, $53 stepping backwards, $54 turning, $57 delay, $59 action,
  $5A action step, $5C/$5E x, $5D y, $7A pose, $4D latched press edges.
- Timing: each update shows a pose and sets a delay in 50 Hz frames ($3A is
  incremented by the raster IRQ); the next update waits for it, except that a
  standing player reacts to a direction at once.
- Actions ($59, jump table $8CE2): 1 crouch, 2 Metalisis kick, 3 Hammerfist
  punch, 4 uppercut (fire+up), 5 low punch (fire+down), 6 Metalisis
  handsprings (fire+up, or fire while walking), 7 hit/knock-back, 9-14
  interactions, falls and bounces (not ported yet). Pose/delay/move tables
  are copied into player.gd with their addresses.
- Collision: four per-screen lists ($6CE2... in level 1, now `walls` in
  level.json): left walls, right walls, floors, ceilings. Probe boxes per
  state at $7EBC/$7ED1/$7EE6/$7EFB. Falling: 12 lines per update.
- Exits: zones with type < $80 lead to `entrances[type]` (screen, x, y), but
  only once the player is near an edge (x < 264 or >= 594, y < 44 or >= 212).
  An entrance off the end of the screen list ends the level.
- Checked against VICE traces (tools/vice_trace.py): walking, back-steps,
  turning, attacks, the swap and the handsprings match pose for pose.
- Not yet: being hit (action 7), the bounce after a handspring hits a wall
  (shortened), interactions (9-14), triple fire tap ($55), energy loss.

## Next: enemy / object animation
- Actor table $130A-$1340, 4 actors (X=0..3): $130A/$130E x, $1312 y,
  $1322/$1326 animation list pointer, $132A index into it, $132E bit 7 mirror.
- The list pointer is bytes $16-$17 of the 30-byte level object record (set
  at $A993). Lists at $7Bxx are 3-byte entries: pose pointer, then a byte
  (duration?) whose bit 7 ends a sequence. Some objects (e.g. $761A) use a
  different format, still to decode.
- Pose ($AC42): one header byte, then pieces until $FF: frame (table A),
  attribute (low nibble colour, bit 4 multicolour, bit 6 = no dx/dy,
  bit 7 = second frame stacked below), [dx, dy], [frame 2].
- Hardware sprite table $0300-$0357 (8 sprites: x lo, x hi, y, attribute,
  frame, frame 2, ...), double-buffered into $0358+.

## Live debugging in VICE
- VICE 3.10 x64sc is in C:\Users\andre\Downloads\GTK3VICE-3.10-win64\GTK3VICE-3.10-win64\bin;
  start it with `-remotemonitor` (text monitor on 127.0.0.1:6510).
- The crack intro reads the keyboard directly, so skip it: in the monitor,
  `bank ram`, `bl "C:\c64-port\unpacked\level1.bin" 0 0000`, `g 02a7`.
- To drive the joystick from the monitor (level 1), patch the reads at
  $6635, $676D and $AD4A to `LDA $02F2`, then write $FF (idle) / $EF (fire).
- `screenshot "path" 2` saves a PNG. The fire press on the title is sometimes
  missed; press again.
- tools/vice_mon.py sends monitor commands; tools/vice_trace.py breaks on the
  frame tick and logs the player variables every frame for a scripted input.
- Godot side of the same test: `game.tscn -- --input=<json> --trace=<out>
  --start=x,y,facing,char,phase --screen=N [--shots=<dir>] [--debug]`.
