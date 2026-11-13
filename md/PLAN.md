# Hammerfist for the Mega Drive ("md")

Started 2026-11-11. Branch `md`, folder `C:\c64-port-md` (a git worktree, like v2).

## What it is

A Mega Drive / Genesis ROM (`.bin`) of Hammerfist that runs in any Mega Drive
emulator (Genesis Plus GX, BlastEm, PicoDrive; RetroArch on the Steam Deck).

- **Gameplay exactly as on the C64**, rebuilt in C from the GDScript in `game/scripts/`
  (which is itself rebuilt from the 6502 code; keep the `$xxxx` addresses in comments).
- **Two looks, switched live** (like v2's F6): the original C64 look and the
  16-bit v2 look. A pad button flips between them while playing.
  Both sets of graphics live in the ROM; the switch only changes which tiles,
  sprites and palettes are loaded into video memory.
- What v2 effects can and can't do on the Mega Drive: see "Limits" below.

## Tools

| Tool | Where |
| --- | --- |
| SGDK 2.11 (C compiler, libraries, `rescomp` resource converter) | `C:\Tools\sgdk211` |
| Java 21 (needed by `rescomp`) | `C:\Program Files\Eclipse Adoptium\jre-21.0.13.9-hotspot` |
| Test emulator | RetroArch cores in `%USERPROFILE%\EmuDeck\Emulators\RetroArch\cores` (`genesis_plus_gx_libretro.dll`) |

## Order of work

1. Toolchain check: build SGDK's hello-world sample, run it in the emulator.
2. `tools/md/convert_level.py`: level 1 tiles, map and palettes -> Mega Drive tiles
   (8x8, 4 bits per pixel, up to 4 palettes of 16 colours), both looks.
3. Level 1 screen 1 drawn on the Mega Drive.
4. The player: poses, walking, punching (from `player.gd`, $8879), compared with the
   VICE traces the same way as the Godot port.
5. Rest of level 1: actors, doors, switches, lifts, status bar.
6. Levels 2-4 (same engine, `routines.json` address maps).
7. Title, high scores, sound (SID music re-arranged for the YM2612 + PSG: owner decides).

## Limits (to agree with the owner)

- Mega Drive: 320x224 screen, 64 colours on screen (4 palettes x 16), 80 sprites
  (20 per line), 64 KB video memory, 64 KB work RAM, 7.6 MHz 68000.
- v2's lighting, glow, see-through blood mist and CRT filter use a modern GPU.
  On the Mega Drive they'd become palette tricks (flashes, colour cycling),
  shadow/highlight mode, or be left out. Owner to choose per effect.

## Progress

### 2026-11-11: first test ROM (owner to check)
- Toolchain checked: SGDK's hello-world builds and runs.
- `tools/md/mdrun.py`: runs a ROM headless in Genesis Plus GX (the RetroArch core) with
  scripted pad input, saves screenshots (like Godot's `--input/--shots`).
- `tools/md/capture_screens.py`: has the Godot v2 build draw a screen in both looks
  (`--smooth=0/1 --crt=0 --no-actors`) and shrinks the 960x600 shot to 320x200.
- `tools/md/to_md_image.py`: turns a picture into Mega Drive colours: 9-bit colour,
  tiles grouped into 3 palette lines of 15 colours (line 3 kept for sprites).
  Level 1 screen 0: C64 look 9 colours / 223 tiles; v2 look 1277 colours -> 45 / 511 tiles.
- `md/src/main.c`: shows level 1 screen 0, 12 lines down (320x200 in the 320x224 screen);
  **pad C flips the look** (C64 <-> v2). Build: `sh tools/md/build.sh` -> `md/out/rom.bin`.
- Known: v2's see-through glows (the capsule lights) come out as dark smudges: they
  need their own treatment (owner to choose: leave out, or palette-flash lights).
- These whole-screen pictures are a first step only: the real game needs the screen
  built from tiles, so doors and breakables can change it.

### 2026-11-11: lamp glows, the Mega Drive way (owner to check)
Owner: flip button C is fine; glows: "use the megadrive tricks that other games use".
- **Shadow/highlight mode** (as in Ranger-X, Vectorman): sprites of palette line 3,
  colour 14 aren't drawn but brighten what is under them. The scenery's tiles are set
  high priority so the mode doesn't draw them shadowed. On in the v2 look only.
- `tools/md/glow_sprites.py`: the glow is where v2 with glow is brighter than without
  (Godot's new md-only switch `--no-glow`, game.gd); specks removed (3x3 opening);
  the strong middle is solid highlight, the soft edge a checkerboard of it (dithered
  glow). Grouped into sprites of up to 4x4 cells; level 1 screen 0: 16 sprites,
  144 tiles, 8 on the busiest line (the limit is 20).
- `capture_screens.py` now also saves `screenS_v2glow.png`; the v2 scenery itself is
  captured without glow (no more dark smudges).
- To do: lamps the C64 flashes (or smashed ones) should switch their glow sprite
  on/off, once the game runs.

### 2026-11-11 (afternoon, owner out: "carry on ... get this running"): the game starts
- **Pad:** D-pad = joystick, A or B = fire, C = flip the look.
- **Player** (`md/src/player.c`): player.gd rebuilt in C function by function: walking,
  turning, stepping back, punches, kicks, uppercut, low punch, handsprings and somersault,
  crouching, weapons, shots, falling, character change, knock-backs, facing the screen,
  doors, terminals, panels, the energy machine. Not yet: enemies, sound.
- **Level** (`md/src/level.c`): level_state.gd's gameplay: the memory image (in ROM; pages
  the game writes to are copied to RAM on first write), switches, wall lists, doors
  (move, auto-close, redraw, walls resize), destroyed groups and map overrides, tile
  animations, lifts, breakables, strong doors, progress and triggers, panels, terminals,
  level 1's screen routines. Not yet: the level's end, levels 2-4's screen routines.
- **Display** (`md/src/display.c`): C64 look: the play area built from the level's own
  characters (as the C64 does), so doors, lifts, animations and broken things show
  exactly; v2 look: the captured picture, with changed cells drawn as characters in the
  picture's nearest colours. Status bar: still the captured picture (not live yet).
- **Checked against Godot** (`tools/md/compare.py`): the same input in both, the player
  compared frame by frame (x, y, pose, action, step, facing, phase, character, morph,
  delay, screen): `md/tests/l1_walk_punch.json` 447 frames the same.
- **Speed** (`tools/md/speed.py`): full speed (150 of 150). Lessons: SGDK's BEST
  compression took seconds to unpack (pictures now uncompressed); per-cell work in C is
  ~300 cycles on the 68000, so screen 0's 19 tile animations needed map-tile-level
  redraws with cached map entries written straight to the VDP.
- Next: enemies (actors.gd), status bar (status_bar.gd), sound, the level's end, levels 2-4.

### 2026-11-11 (evening): glows drawn in, v2 animations, the laser (owner to check)
- Owner: the highlight glows "look bad" (grey checker blobs). Shown A (highlight + checker),
  B (highlight middle only), C (glow drawn into the picture's colours): **owner chose C**.
  Shadow/highlight mode and the glow sprites are gone (glow_sprites.py kept, unused).
- v2 animations (`tools/md/capture_v2_tiles.py`): Godot (md switch `--map-log`) plays 400
  frames per screen saving every frame and the map tiles shown; frame 120 is the
  picture; every (place, map tile) seen later is cut out (32x32) and converted in the
  picture's own palette lines. The ROM shows those in the v2 look instead of C64
  characters (screen 0: 45 variants / 315 tiles; screen 2 the most: 550 tiles).
  VRAM: player and shot tiles moved over SGDK's unused font (1504-1532).
- The laser: shots and sparkles drawn (the C64's sprites). How to fire (as the C64):
  as Hammerfist (Metalisis kicks; the beam-in ends with a swap, so press up to change),
  crouch (down) and tap fire twice to take the gun, then fire + towards: the punch fires.
  The status bar doesn't show the weapon yet.
- Checked: walk/punch test and a random run the same as Godot; full speed.

### 2026-11-11 (late): explosions, pieces and fires in the v2 look (owner to check)
- Owner: "there are no particals or fire when things get destroyed". Now, as Godot's v2
  (blasts.gd, debris.gd), out of hardware sprites (`md/src/fx.c`), v2 look only:
  - a smash: a white flash and a fireball (7 frames drawn ahead by `tools/md/make_fx.py`
    with Godot's own fireball formula, 32x32 or 16x16); machinery (16x16 pixels or more)
    goes up in a big one with smaller blasts across it after (wreck);
  - embers and sparks flying (sparks skitter on the floors), smoke rising after;
  - pieces of what broke in its own colours (read from the picture, or from the charset
    for drawn characters), falling, bouncing once, lying on the floor a while;
  - 1-4 small fires or crackles of sparks left where it broke, per screen (as Godot,
    they burn while the player is there);
  - a blow that doesn't break it: a hot star and sparks (Godot hides the C64's white
    sparkle in v2; so does the ROM; a used panel's glint still uses the C64 sprite).
- Room: plane B and the window (unused) now point at plane A's map, which frees tiles
  1536-1711 for the effects (SGDK's font moves up, under them; it isn't used). Fire
  colours: palette line 3 slots 7-15.
- Limits (sprites and the 68000's time): 14 fireballs, 28 embers/sparks, 16 pieces at
  once (Godot throws hundreds of pixels). The last bits flicker rather than vanish when
  too many share lines. Cost (`tools/md/fx_speed.py`): a smash loses about 6 TV frames
  in all (3 of them the v2 look's own redraw, without effects).
- Tests: `tools/md/fx_shots.py OUT --smash=32` (one breakable hit, main.c test_smash /
  test_wreck) or without --smash everything on the screen (Godot's --wreck-all).
- Also: gameplay's random numbers apart from the v2 effects' in Godot (play_rng.gd, md
  branch only): every random test now matches (the knock-back pose mismatch is gone).

### 2026-11-11 (night): arcs as sprites, the engines, layering fixed (owner to check)
- Owner: the effects "don't look layered" and leave gaps (the capsule tops); no fire or
  debris; "the engine in the left corner doesn't blow up"; "lots missing from the v2".
- Cause of the gaps: Godot's arcs (arcs.gd: bolts, and the shadows flashing lighter all
  over the screen while they crackle) had been baked into the captured animation tiles.
  Now Godot has an md switch `--md-capture` (arcs only rub out the C64's zigzags: no bolts,
  pulse, flash or glow) and capture_v2_tiles.py uses it: clean picture and tiles.
- The ROM draws the arcs itself (`md/src/arcs.c`, data `tools/md/capture_wrecks.py` ->
  md/src/gen/l1_arcs.c): each bolt a 16x16 sprite, one of 8 shapes drawn ahead as arcs.gd
  _shape does (drawn while playing they cost the 68000 most of a frame), a new one every
  4 frames (Godot: 2); the shadows' flash done with the palette (all three channels up
  the same step: with 8 levels a channel, fractions turned greys blue or red); the pipe's
  energy pulse.
- The engines (arcs.json "engines": screen 0's top left, screen 6's cylinders): shot from
  below (screen 0) or hit (screen 6, "reach"), 3 dents wreck it: a flash, sparks, pieces,
  fires, then puffs going off bit by bit; stays wrecked (lamps out, scorched, holed, pipe
  snapped: captured from Godot with its md switch `--wreck-engine=S`), spitting sparks
  and smoking. Godot's v2 stops the shot at the engine's underside (a gameplay change);
  the ROM lets it play on as on the C64 (both looks must play the same) and hides it there.
- Memory: the work RAM was full (SGDK needs ~9 KB heap at start, before main): the map
  tiles' entry cache now uses 160 slots per screen (was one per level tile: 13 KB), the
  v2 tilemap is read from the cartridge, SGDK's DMA buffer is 5 KB (was 8, or 14 on PAL).
- Speed: screen 0 idle 142 of 150 (bolts' shape loads and sprites; 149 without them).
- Still missing from Godot's v2 (asked the owner which first): smooth.gd (smoother
  player animation), lights.gd (shadow under the player, light pools, glows on sprites),
  shade.gd (blended shading), displays.gd (computer screens scrolling), tile_tweens.gd
  (in-betweens for animated tiles), foreground.gd (pillars in front of the player),
  water.gd (the sea outside the windows), crt.gd (TV filter), the v2 status bar, wall
  dents/cracks and hanging wires, enemies (not ported at all yet), sound.

### 2026-11-11 (late night): lights, computer screens, pillars; behind the scenery fixed (owner to check)
Owner's order: 3 lights, 4 displays, 6 foreground, 7 water, 9 dents/cracks/wires, 10 sound,
then the rest (enemies, smooth animation, tile in-betweens, v2 status bar, CRT).
- Lights (`md/src/lights.c`): the lamps' glows and pools are in the picture (choice C);
  the player's shadow on the floor below him (lights.gd _shadow), drawn with shadow/
  highlight mode (palette line 3 colour 15 darkens to half; fire colours now 7-13).
  All the scenery must be high priority for that mode: the animation tiles weren't
  (also why the player could show in front of them when behind).
- Computer screens (`md/src/displays.c`, `tools/md/capture_displays.py`): Godot's
  displays.gd captured as a loop of 48 samples (every 2nd frame), each a block of tiles
  for the screen's display cells, copied in with one DMA.
- Pillars in front (Godot's foreground.gd; `tools/md/export_foreground.py`): the pieces'
  cells copied into sprite tiles when a screen is drawn, drawn first (on top).
- Behind the scenery ($9925, the screens' boxes): the player used to vanish completely
  (low priority under scenery with nothing see-through). Now he stays in front and the
  C64's foreground pixels (pairs 10, 11, hires 1s) of the cells round him are drawn over
  him as 8x8 sprites (32 kept masks): as the C64 and Godot. Both looks.
- Speed: screen 0 idle 136 of 150 (the displays' DMA and the bolts).
- The sea (Godot's water.gd; `md/src/water.c`, `tools/md/export_water.py`): its shading,
  light and weed are in the picture (captured without the sea life: --md-capture now
  leaves out water.gd's _draw_life too; screens 1-4, 7 recaptured, displays redone).
  Fish (schools of small ones, medium, big; far ones dark and slow) and rising bubbles
  are sprites moving as _draw_life moves them, from a list made with a seed per screen;
  each shows only where every cell under it is water (Godot's mask: its md switch
  --water-mask), so they slip out of sight at the window frames.
- Dents, cracks, wires (Godot's debris.gd; `md/src/marks.c`): a blow on a wall (or
  within 12 pixels of it: player.gd _dent_near_wall) dents it, a headbutt against plain
  wall cracks it, both growing with more; drawn into copies of the picture's cells (24 a
  screen) mixed as Godot's see-through inks, the nearest colour no more colourful than
  what is under it (else greys turn pink); kept per screen. Smashed things may leave 1-2
  wires swinging (a damped pendulum), redrawn only when their angle changes.
  Test: `fx_shots.py OUT --entrance=5 --at=30 --mark=400,215[,butt]`.
- Sound (`md/src/sound.c`, md/res/audio.res): the C64's own music and effects as Godot
  plays them (rendered from the SID player), as 8-bit samples at 13.3 kHz through SGDK's
  XGM2 driver (the Z80): three channels, as the SID's three voices. One mode at a time
  ($13B3): music (the game tune's intro once, then its loop), effects ($32DA: a free voice,
  else the last whose effect has no higher priority) or silence; pad Start cycles them
  (the C64's F1). Every JSR $32DA call is in (player.c, level.c), and Godot's v2 ones
  (headbutt thud, the engine's dents and wreck). ROM now 2.6 MB (the tune: 1.36 MB).
  `tools/md/mdrun.py --wav=out.wav` saves what the emulator plays. Speed: 130 of 150 on
  screen 0 (the Z80's bus).
- Smoother player (Godot's smooth.gd / player.gd _present; display.c): the sprite glides
  to the new position over the pose's delay (not over 40 pixels: jumps), carried along by
  lifts; for the first half of an upright pose's delay the in-between (the old top on the
  new legs, half-way) shows. Godot's per-pixel morph for the other poses is not done.
- Status bar live (`md/src/status.c`, Godot's status_bar.gd C64 routines): energy meters
  and flashing portraits ($C0FE), score ($1731), ammo and power counters ($B5B4), the
  danger meter ($C239, nothing raises it yet), the eyes' and lamps' colour cycles, and the
  messages (SECURITY ACTIVE / BREACHED). Cells as the captured picture shows them keep
  its tile; changed ones are the C64's character (v2: in the picture's colours). Godot's
  v2 bar extras (flame, hammer, faces' blinks and glances, the monster's pupils, colour
  cycles in brass) are captured with the computer screens (capture_displays.py takes the
  bar's moving cells too).
- Speed work (tools/md/prof.py: lines per part of the frame; speed.py --entrance=N):
  per-frame divisions and SGDK's sinFix16 were the big costs (own sine table, running
  counters), the masks needed a cell->slot table, look sharing and two looks a cell,
  bolts own their tiles per path (a flip of the C64's arc frame loads nothing). Idle:
  screens 1-4, 6, 7 149 of 150; screen 0 (19 animations, bolts, two screens) 128.
- Note: a build that fails leaves the old ROM: grep the build output for "error" (the
  compiler colours it: no space before the word).
- RAM: data ends at 0xFFC0C4; above about 0xFFC400 SGDK's start-up allocations fail
  (black screen).

### 2026-11-12: enemies (owner to check)
Owner: "carry on". The next item was enemies (actors.gd); a first draft was in the working
copy, never run (it overfilled the work RAM: black screen).
- **Enemies** (`md/src/actors.c`, data `tools/md/export_actors.py` -> md/src/gen/l1_actors.c):
  actors.gd's level 1 rebuilt in C function by function (spawning from the screen's object
  records and their respawn delays, doors and drops for respawns, the speed setups read from
  the 6502 code, the drones and tanks out of their sparkles, movers, the soldier with punch,
  kick, duck and jump, paths, falling crates from the shelves, thrown things, knock-backs,
  explosions, pickups and what they give); the player's side in player.c (touching an
  enemy, being hit $A485, collecting $A65C, blows and shots landing on enemies).
  They use the live wall lists (level.c's `walls`, as Godot's LevelState.refresh_walls),
  not the level's unchanged ones. Not yet: the level's end (closing explosions $8804),
  levels 2-4's own AIs.
- **Checked against Godot**: `compare.py --actors` plays Godot with its enemies on and
  compares the four actors every frame too (x, y, state, energy, facing, animation, pose)
  and both energies. Every screen of level 1, random input, 3 seeds x 1500 frames: the
  same. Without `--actors` both play without enemies, as before (ROM: test_no_actors).
- **Drawing** (display.c draw_actors): each piece a 24x21 sprite (3x3 tiles), drawn in
  front of the player as on the C64; tiles made when first needed and kept (up to 24
  (frame, colour, letter) sets: C64 look tiles 1256-1471, v2 from the screen's free room
  after the masks' 64).
  - C64 look colours exact: the enemy's own colours get palette line 3's slots 7-13 (the
    v2 fires', unused in this look), mc0/mc1 slots 2/3 as the player's. (Line 1, the C64's
    16 colours, has black as slot 0, see-through: black robots came out white.)
  - v2 look: the palette line with the nearest colours (not slot 0). Godot's v2 enemy
    extras (bubbles for pickups, the arrival portal, glows, the hit flare) are not done:
    the v2 look shows the C64's sprites in the picture's colours, with Godot's fireball
    (fx.c) for their explosions.
  - White for 3 frames after a hit (as Godot's C64 look; Godot's v2 flares instead).
  - A pickup's first frame has its item's letter (E, L, P, ...) drawn in ($A01D: the
    exporter makes the 8 lettered frames, `lettered` in level1.c).
  - Behind the scenery ($9925): as the player, the scenery's foreground pixels drawn over
    the pieces in one of the screen's boxes (masks), kept per enemy and looked up again
    only when it moves to other cells (each look-up costs the 68000 ~1400 cycles).
- **RAM**: the draft's copy of the walls (768 bytes) gone, cell_row/cell_col (2000 bytes)
  moved to the cartridge, the actors' tile buffer shares tile_buf. Data ends at 0xFFC1A8.
- **Speed** (speed.py, idle, v2 look; with enemies / without): screen 0 106/124, 1 108/150,
  2 123, 3 99/106, 4 102/150, 5 85/90, 6 124, 7 144. Screens 3 and 5 were already short
  without enemies. To do next: more speed (draw_dirty, the water's sprites, the enemies'
  logic ~15 lines).
- Speed lessons: the frame is just over one TV frame on most screens, so a small cost
  halves speed.py's number. prof.py's line counter was wrong across NTSC's jump ($EA back to
  $E5): fixed in main.c prof(); prof.py now also shows "actors draw" and "actors tick".
  A crate with an empty shelf was built from its record every frame (now checked first).
- Tests: `fx_shots.py --look=c64|v2` forces a look (main.c test_look); `--at=65000` to just
  play or idle.
- Also fixed (found by the enemy tests): a somersault off a lift didn't hold the lift
  ($9A31 state_lifts_flip_start was a TODO in player.c: the player then fell off the
  shelf on screen 5); doors don't shut on an enemy in the doorway; the boss's end removes
  the enemies ($A19A; the music stopping and the closing explosions are still to do);
  tests now start as Godot's: the level start (entrance 0) first, then --entrance.
- `tools/md/memdiff.py INPUT FRAME [--entrance=N]`: the level's 64 KB memory in Godot (its
  md switch `--dump-mem=FRAME,PATH`, game.gd) and the ROM after the same frame; shows
  what differs before the player does. All the random tests above: 0 bytes at frame 1400.

### 2026-11-12 (later): owner's fixes (owner to check)
Owner: "punching the wall freezes the game for a second and sometimes black square
appears. also if I punch upwards his arm disappears."
- **The arm**: 13 of the player's poses have an extra "effect" sprite (player_sprite.gd):
  the punches' fist (poses 6, 7, 9, 10), the uppercut's fist above his head (12, 17), and
  others (38, 41, 44, 80-83). The ROM never drew them. Now exported (level1.c pose_fx_*)
  and drawn behind him, through the enemies' tile cache (table B frames, exact colours in
  both looks). Checked against Godot's shots (both looks).
- **The freeze** (v2 dents, marks.c): each dented cell redrew every nearby mark in full,
  read its picture a pixel at a time and searched the palette for every pixel: a blow took
  up to 8 TV frames. Now the block of cells round the blow is drawn together (each mark
  once, into the display's scratch buffer), the picture read a row at a time, the colour
  mixes remembered: at most 2 TV frames (most blows much less). Could go further.
- **The black square**: the marked cell's tile was queued for the next blank while its
  map entry changed at once, so the cell showed an empty tile until then (for the whole
  freeze). Now sent at once. A scan of every frame of repeated wall punches: none.
- Test helpers: test_no_dents, test_dent_frames (marks.c), test_cache_full (display.c:
  cells drawn black for lack of VRAM).

### 2026-11-12 (evening): speed, and how to measure it (owner to check)
Owner: "carry on" / "don't stop". Speed was the main open item.
- **What a frame costs** (new tools):
  - `tools/md/sample.py [--entrance=N]`: a sampling profiler. The ROM (main.c test_sample)
    notes where the 68000 is every 8 lines (a line interrupt); the script totals it by
    function and source line (for source lines: `touch md/src/*.c`, then
    `sh tools/md/build.sh EXTRA_FLAGS=-g`).
  - `tools/md/heavy.py [--entrance=N]`: each part's lines in the frames that run over a TV
    frame and in the ones that fit (main.c test_prof_last).
  - `prof.py` now also prints `work` (all but the wait for the blank), and has more parts
    (the actors' pieces/masks/tiles, lights, water, marks, the arcs' and effects' drawing,
    the level's animations, doors and lifts...).
  - A loop of known length (test_calib) checked the profiler: right to a line.
- **Lessons**: the 68000 runs only about 13,000 instructions a TV frame, and the frames
  aren't all alike: on screen 0 the median frame is ~190 lines of work but 40% go over
  245 (the ones where several animations step together), and each of those takes two TV
  frames. So cutting the heavy frames matters most. The sound (Z80 reading samples) costs
  nothing measurable. LTO already inlines small functions across files.
- **Done**:
  - The water's fish and bubbles are worked out on alternate frames (fish on one, bubbles
    on the next, each moving two frames' worth) and their sprites kept in between; the
    water cells are bit rows (RAM: 800 bytes -> 100). And where each one is in the water is
    worked out when the screen is drawn (water.c water_masks: per fish the columns, per
    bubble the cell rows, at every height or place its wobble takes it: the wobble is only
    -3..2 / -2..1 pixels, so it may slip out of sight a pixel or two sooner at a window's
    frame), the wobbles from tables (no multiplying). Screen 4's water ~65 -> ~10 lines a
    frame. Compared with the last build's pictures: 20-30 pixels a frame differ.
  - An animated tile's v2 drawing: each place's variants chained, not all of a screen's
    (up to 48) searched each time.
  - Map entries (animated tiles, doors, lifts, the status bar, marks) go into the RAM copy
    of the map and their rows are sent whole by DMA in the next blank (display.c
    flush_rows): written to the VDP during the picture, each write waited for a free slot.
    Cells under a door's or lift's character are no longer drawn twice. Checked: main.c
    test_check_plane reads the plane back from VRAM after each blank and counts entries
    unlike RAM's copy (display_check_plane): none on screens 0-2, both looks, playing
    (with the rows not sent: thousands). Map changes now show with the sprites, in the
    same TV frame (before, they were drawn while the picture was going out).
  - Animations waiting out a step or paused by their group are passed over at once while
    their group byte is unchanged (level.c group_ver; the same result as the full checks).
  - Screen 6 (entrance 26, the slowest: 66 of 150): a door there moves every frame, and
    each move found the screen's wall lists by walking every earlier screen's lists
    (level.c list_start, now kept: forgotten only when a byte there becomes or stops being
    an end marker) and read all the screen's walls again (now the door's own entries are
    changed in place in the live list). And the player behind the scenery had his 4 x 7
    mask cells looked up every frame (now kept, as the enemies' are: display.c am[]).
  - Animations' early skip (above); the level memory's RAM pages 32 -> 24 (level 1 writes
    19 different pages in all, every entrance tested; 2 KB of RAM back: data ends 0xFFBBF0).
  - prof() costs nothing unless profiling (prof.py, heavy.py switch it on).
- Tried and dropped: inlining mem_byte (LTO had already); the enemies' masks kept as a
  grid of their whole area, reused cell by cell as they move (no faster: checking the grid
  cost what the lookups did). NB: prof.py/heavy.py's parts include the profiler's own calls
  (~1 line each), so parts with prof() inside a loop (the actors' pieces/masks/tiles) look
  dearer than they are; speed.py (no profiling) is the true measure.
- **Speed now** (speed.py, idle, v2; last commit -> now): entrance 0 106 -> 118, 5 105 ->
  126, 10 123 -> 149, 15 99 -> 137, 20 98 -> 145, 24 124 -> 125, 26 66 -> 108, 30 144 ->
  148; walking right on screen 0 104 -> 115. Still to do: the heavy frames when several
  animations step together (screen 0), screen 6 (its door moves every frame), the actors' pieces.
- Test switch: main.c test_open_door (door n - 1 opened at test_wreck's frame, as Godot's
  --open-door).
- **PAL**: `MD_REGION=pal uv run tools/md/prof.py` (mdrun.py sets the emulator's region).
  On a PAL Mega Drive (50 Hz, as the C64) a frame has 312 lines, not 262: 116-126 of 150
  TV frames get a game frame against 90-100 on NTSC. NB: on NTSC (60 Hz) the game runs a
  game frame per TV frame when it keeps up, 20% faster than the C64. Owner to decide.
  (prof.py's line counts are NTSC-only; frames are right on both.)

### 2026-11-12 (night): the black patch by the door; punching walls much faster (owner to check)
Owner: "black space and door not working" (screen 0, v2, standing at the right-hand door
punching) and "slow down again once I'd smash things up".
- **The black patch**: not found in the map or in VRAM (the plane check: 0 bad entries
  with dents, smashing, random play with enemies, both looks), and no transfer lost (below).
  It looks like dents: a blow beside the door lands on its white stripes, and the dents'
  dark pits there read as a black hole. Godot's v2 does the same (screenshot: a dark,
  cracked patch on the door at fist height). Owner to say: is that what it was (did it
  come while punching the door?), and should doors take dents at all? The door itself
  opens once the screen's goal is done ("SECURITY SYSTEM BREACHED"), as before.
- **Dents were slow**: each blow took 3-6 TV frames (marks.c mark_cells redrew every mark
  near it, pixel by pixel, at ~1000 cycles a pixel on the 68000). Now:
  - a blow that doesn't change a dent (already as big as it gets) redraws nothing;
  - a new dent is drawn only itself, over its cells as they are now (read back from VRAM:
    display_read_tile), the same picture as drawing them all again;
  - the colour mixes (each a search of 16 colours) are kept for the screen, not worked out
    again each blow; a pixel is a byte and a nibble, not a 32-bit row shifted three times;
    the marks' own random numbers by a multiply, not a division (so dents' shapes differ
    from the last build's: they are random anyway);
  - the dented cells' tiles go out in the blank with the map rows, not while the picture
    is drawn.
  Punching a wall (a blow every 20 game frames, 600 TV frames): 355 -> 434 game frames at
  the door, 352 -> 403 on the wall above the panel, 482 -> 563 on the left (idle: ~472).
- **Transfers never lost**: SGDK drops a queued transfer without a word when its queue
  (80) or copy buffer (5 KB) is full, and the cells then show an empty tile, a black
  square. All queued tile uploads now go through display.c display_tiles, which sends one
  at once instead if it doesn't fit (test_dma_drop counts them: none in any test; the
  queue's most was 48 entries, 3 KB, with everything smashed).
- Tools: sample.py / heavy.py take 16-bit values (`symbol,wN`); heavy.py has the dents'
  parts (m cells, m draw, m send); main.c's per-part lines are 16 bits; marks.c test_mt
  times a blow's parts (lines, from the frame counter and the line counter).
- NB for tests: main.c test_look is 1 for the C64 look, 2 for v2 (0: as the pad says, v2).

### 2026-11-12 (late night): no more dragging: the C64's speed, the picture sent from the blank (owner to check)
Owner: "still dragging".
- **Why**: on a 60 Hz (NTSC) Mega Drive the game ran a game frame per TV frame, 60 a second
  (20% faster than the C64), and the 68000 waited for the blank after each. In a fight a
  frame's work is ~260 lines against a TV frame's 262, so about half the frames missed and
  took two TV frames: the game lurched between full and half speed (~395 of 500 game frames
  in 10 seconds on screen 0).
- **Now** (main.c):
  - The game runs at the C64's 50 game frames a second on both 50 and 60 Hz (on 60 Hz: 6
    game frames to 5 TV frames' worth of credit; a frame over its time borrows from the
    next). This settles the speed question: the C64's own speed, not 20% faster. (60 a
    second would be `per = 6` always: owner to say if wanted.)
  - The finished picture (queued tiles, palettes, the sprite table, then the changed map
    rows) is sent by the blank's interrupt (vint_send, SGDK's SYS_doVBlankProcessEx
    IMMEDIATELY there), while the 68000 already runs the next frame's game logic; only the
    drawing waits for the last picture to be out. Every picture is shown. The two places the
    game logic touches what the blank sends (a dent's tiles and map entries, marks.c; queued
    uploads, display_tiles) do it with interrupts off.
  - Tests (test_magic) run as before, a frame a blank, unless test_pace is set.
- **Speed** (game frames in 600 TV frames, random play with enemies; ideal 500 on 60 Hz, 600
  on 50 Hz): 60 Hz: screen 0 395 -> 492, screen 2 441 -> 498, screen 6 457 -> 483, standing
  500, punching walls 490. 50 Hz: screen 0 594, screen 2 599, screen 6 570, punching 590.
- Checked: compare.py "same" (entrances 0, 10, 26 with enemies); the plane check 0 bad and
  no dropped transfers in paced fights, both looks, entrances 0, 10, 26; walking to screen 1
  in both looks draws it whole.

### 2026-11-12 (night, owner testing the speed): the level's end, the death, GAME OVER (owner to check)
Owner: "I'll test, carry on". The next item: the level's end (it did nothing but stop the
enemies).
- **The closing explosions** (actors.c blast, from Godot's actors.gd `_blast`, $8804):
  once the boss is beaten (switch 8 on screen 7, $A19A) the music stops, the sound
  switches to effects whatever the mode (sound.c `sound_forced_effects`, $13B3 = $80) and
  every 8 frames an explosion goes off at the next place in the level's table ($7CC1 x / 2,
  $7CCB y, record $7B06) with the siren. (The table's places are all near the screen's
  left edge: that is what the level's data says, Godot the same.) After the 11th, or on
  leaving by an exit while it ends, or by the level's last exit ($25, $AFF5), the level is
  over (level.c `level_finish`).
- **The end screen** (new `ending.c`, display.c `display_end_*`, Godot's game.gd
  `_level_done` / `_end_tick`): sprites off, the play area black, the level's closing lines
  found in its code (after JSR $1FDC) and typed a character every 2 frames ("EXITING COMPLEX
  7 / ENTERING DOCKING AREA / NOW LOADING..."), 1000 points, the end tune ($81: plays
  whatever the mode), the score caught up, held 250 frames. The status bar stays, in the
  look chosen (pad C does nothing meanwhile).
- **Then**: levels 2-4 aren't ported, so the game starts again from level 1 (a reset).
- **The death and GAME OVER** (main.c death_tick, Godot's game.gd `_death_tick`, $8167):
  once both characters are out of energy ($8A79, player.c `spent`) play stops; the player
  stands in his first walk pose ($8A57), then sinks a line a frame while his figure is
  wiped from the feet up (display.c: the rows from `player.cut` down cleared from his
  tiles), the outline flashing ($8356) and the siren each line. Once the score has caught
  up, GAME OVER ($A06F: its line found in the level's code as the closing lines) typed and
  held 100 frames. The high scores aren't ported: the game starts again from level 1.
- Checked: compare.py "same" with switch 8 set at the start on screen 7 (`--poke=1208,ff
  --entrance=31 --actors`: the explosions frame by frame, up to the level's end) and on
  entrances 0, 26, 30 with enemies; screenshots of the end screen, the death and GAME OVER
  in both looks. (Godot's scripted runs don't quit once its level end or GAME OVER is
  reached, so compare.py hangs there: its runs had to be stopped by hand. To fix in the
  Godot side's test switches.)
- Tests: `test_end` (main.c: the level ends at that frame), `test_energy` (both energies at
  the start, Godot's --energy; compare.py `--energy=N`), `test_poke_addr/val` (a byte of
  the level's memory at the start, Godot's --poke; compare.py `--poke=ADDR,VAL`).

### 2026-11-12 (late night): a bigger cartridge, for levels 2-4 (owner to check)
Owner, asked how to fit all four levels (about 6.5 MB, a plain cartridge holds 4 MB):
"1 and 3": a bigger cartridge with SEGA's bank switching, **and** the music redone for the
Mega Drive's own sound chips (FM + PSG) later (frees ~1.7 MB of samples).
- **The level window**: the 68000 sees 4 MB of cartridge as eight 512 KB regions; SEGA's
  mapper (as Super Street Fighter II's: registers 0xA130F3-FF, the ROM header says "SEGA
  SSF") picks which 512 KB bank each of regions 1-7 shows. Regions 5-7, 0x280000-0x3FFFFF
  (1.5 MB), show the current level's data (cart.c `cart_map_level`, at the start). Level 1
  is stored there itself (banks 5-7); levels 2-4 will go past the first 4 MB (banks 8-16):
  about 8.5 MB in all. Code, sound and shared data stay below 0x280000 (1.85 MB used of
  2.5). No slow-down: the game reads plain addresses (SGDK's own bank switching would go
  through a function for every resource).
- How: `tools/md/tag_levels.py` (run by build.sh) tags every array in md/src/gen/l1_*.c and
  level1.c with section `.lvl1`; `md/md.ld` (SGDK's md.ld plus the window) puts that section
  and res/level1.o's data at 0x280000; `md/makefile.md` is SGDK's makefile linking with it.
  Level 1's data: 1.04 MB of the window's 1.5.
- Checked: compare.py "same" (entrances 0 and 12 with enemies). A test build with level 1
  stored past 4 MB (`sh tools/md/build.sh "LDEXTRA=-Wl,--defsym=LVL1_AT=0x400000"`, a
  5.1 MB ROM, the window's own place left empty) plays the same as Godot and draws its
  screens: the mapper works in Genesis Plus GX (RetroArch's core). Other emulators and flash
  carts with the SEGA mapper (BlastEm, MiSTer, Everdrive) should too: not tried.

### 2026-11-12 (late night): level 2 (owner to check)
- **Level 2's data** exported and captured from Godot like level 1's (capture_screens,
  capture_v2_tiles, make_screens, capture_displays, capture_wrecks, export_actors,
  export_foreground, export_water, export_level 2): 1.0 MB, stored past 4 MB (banks 8-10).
- **One engine for every level**: level 1's addresses in the code go through `AT()` (level.c:
  routines.json's map, exported per level, as Godot's `level.at`), routines through
  `l1_routine()` (Godot's `level1_routine`); the closing explosions' table and the last exit
  are found per level by export_level.py. `levels.c`: each level's tables (pictures,
  objects, arcs, computer screens, pillars, sea), `lv` the current one's.
- **Level 2's own code** (actors.c, level.c, from Godot's actors.gd `_level2_init` /
  `_level2_ai` and level_state.gd): drips, things dropping from the top, the swimmers that
  drop in then chase, screen 3's tank (fills behind you when you swim up into it, its
  terminal drains it, its surface colours the rows), the cart on screens 0-1, the end
  monster done for with switch $22 ($9809).
- **On to the next level**: after the end screen the game starts again at the next level:
  its banks mapped, then a full restart (the work RAM is cleared, the cartridge's bank
  registers keep the level; each level's window starts with a tag saying which it is). As
  Godot, a level starts fresh: score and energies are not carried over (**owner: does the
  C64 carry the score on?**). After level 2 (3 and 4 not ported) and after GAME OVER:
  level 1. The console's Reset button: level 1.
- Checked: compare.py "same" on level 2 (no enemies; with enemies from the start and
  entrances 5, 11, 15, 20, 1200 frames each), level 1 still "same"; every level 2 screen in
  both looks (screenshots); level 1's end leads into level 2.
- Not yet on level 2: Godot's v2 extras for its enemies (sea life drawn its own way,
  divers, people), like level 1's.
- Tests: `test_level` (main.c; compare.py `--level=N`, fx_shots.py `--level=N`).

### 2026-11-12 (late night): levels 3 and 4: the whole game (owner to check)
- **Levels 3 and 4** exported and captured like levels 1-2 (about 0.9 MB each; the ROM is
  now 8 MB: levels 2-4 past the first 4 MB, banks 8-10, 11-13, 14-16).
- **Their own code**, from Godot: level 3's enemies (switch-gated ones, things appearing
  above the player, crates from its shelves, fallers), its jets (burn a player under them;
  screen 7's: crouch to duck, Metalisis made to change), lifts waiting at entrances, screen
  7's lifts held and raised by switches; level 4's dropper and what it drops, the beast on
  screen 0, the player rising from the ground at the start, screen 3's lift, the boss
  (switch $27) and the energy machine that takes the player away ($13DD).
- **The game's end** (level 4, Godot's game.gd `_parting_tick`): after the explosions,
  Hammerfist and Metalisis shown by turns, apart, until fire is pressed after 200 frames,
  then the closing text; then (no high scores yet) level 1. The title tune that should play
  there is not in the ROM (its samples would need 1.5 MB+): it comes with the FM music.
- **Capture fix**: Godot's `--screen` left the hidden player where level 1's start puts him,
  which on level 3's screen 1 is past the edge: Godot went back to screen 0 and the capture
  failed. New Godot switch `--md-park=X,Y` (game.gd) moves him to a place off every edge
  and exit (capture_screens.py `park`, used by all the capture tools) and hides him (level
  4 shows him rising at the start: he was baked into its pictures; level 4 recaptured).
- Checked: compare.py "same" on levels 3 and 4 (with and without enemies from the start;
  with enemies from entrances 6, 15, 22, 34 of level 3 and 5, 11, 16, 25 of level 4);
  screenshots of every screen.
- **Owner to look at**: in level 3's dark caves (screens 2 and 4) Godot's v2 shows very dim
  rock in the dark; turned into the Mega Drive's colours those near-blacks become black.
  A dark brown could be kept in the palette for them: owner's choice.
- **Owner's report for tomorrow** (screenshot, 2026-11-12 night): level 1 screen 3 (the
  plant monster) shows big black blocks in the scenery (under the plant, the floor on the
  left). To reproduce: likely cells drawn black for lack of VRAM (display.c
  test_cache_full) or the smashed plant's tiles.

### 2026-11-13: the plant screen's black blocks (owner to check)
Owner's report (above): level 1's plant screen (screen 2 by the game's count, 3 by the
owner's) showed big black blocks once the plant was smashed.
- **Why**: in the v2 look that screen's picture (770 tiles) and the plant's captured
  animation (605 tiles) filled video memory (1375 of the 1500 tiles there are), leaving 2.
  So the smashed cells had no tile (drawn black, display.c cell_entry), and the enemies'
  v2 frames, the masks and the status bar got no room either (the enemies were invisible
  in v2 there, the status bar didn't change). Every other screen of all four levels has
  room to spare (checked with everything smashed at once).
- **Fix 1: tiles shared** (new `tools/md/pack_v2tiles.py`, run by capture_v2_tiles.py; it
  repacked all 32 screens from what capture_v2_tiles.py had made). The v2 pictures are now
  written as C by it (SGDK's Image: palette, tiles, map; the same tiles rescomp made, 540 on
  level 1 screen 0, 770 on screen 2), no longer by rescomp, so an animation cell with the
  same pixels as a picture tile (flipped or not, any palette line) uses that tile. Exact
  matches only: nothing looks different (checked cell by cell, every screen). The
  animations' own tiles: 5185 -> 3393 in all; the plant screen 605 -> 459. Their map
  entries are now final (line, flips, tile from the picture's first), so drawing them is one
  add, as before (display.c VAR_ADD).
- **Fix 2: no masks without boxes**: a screen with no boxes to be behind (level 1 screens 0,
  2, 4, 5, 7 and others) no longer keeps 32-64 tiles for the masks (display.c).
  The plant screen now has 57 tiles for smashed cells (it needs ~38 with everything smashed
  at once): no black, its enemies and status bar shown.
- **Kept right**: the masks over sprites behind the scenery are kept by map entry; a shared
  tile could give one place two looks with one entry while the C64 characters under them
  (which say what is in front) differ, and then the player showed in front of level 1
  screen 3's capsules. On screens with boxes the packer gives such a cell a tile of its own
  (only where the front pixels differ: a few dozen tiles). The mask code is as it was.
- Checked: compare.py "same" (levels 1-4, with enemies); old and new ROMs' frames the same
  on every screen of every level (160 idle frames each), except the plant screen (now with
  its enemies and status bar), level 2 screen 7 (a one-frame brown block on the sea
  monster's eye every 16 frames is gone: an enemy frame drawn from a slot already reused;
  that screen now has room for 6 enemy frames, was 3) and level 4 screen 7 (an enemy behind
  the machine hidden as in the C64 look); one-line flickers on single frames. Speed (paced,
  random play with enemies, game frames in 600 TV frames, old -> new): level 1 screen 0
  492 -> 493, screen 3 413 -> 415, screen 6 450 -> 449, level 2 screen 7 469 -> 467,
  level 4 screen 7 451 -> 476; the plant screen 497 -> 483 (it now draws its enemies and
  status bar).
- Tools: capture_wrecks.py reads the tagged files again (its pattern missed the section
  attribute).

### 2026-11-13: the score goes on to the next level (owner to check)
Owner: "check the 6502 code" (does the C64 carry the score on?). It does:
- At the game's start (level 1 $2951) $08-$0A are cleared. At each level's end ($6676 on
  level 1, $60A7 level 2, $634D level 3) the 1000 points are added ($178F) and the score
  $0B-$0D copied to $08-$0A; the next level's start ($6388 level 2, $664F level 3, $6AFC
  level 4) copies them back into the score and the shown score ($11-$13), and sets both
  energies to $C0 (full). So: the score carries on, the energies start full.
- **ROM**: levels.c `levels_next`: the next level's banks mapped, then `restart_keep`
  (assembly): the work RAM cleared and SGDK's initialised data copied as SGDK's own start
  does (sys.c _start_entry, sys_a.s SYS_hardReset; intCB kept), the score held in a
  register meanwhile and left in `levels_carry_score`, then SGDK's reset entry. main.c
  reads it once (`levels_carried`: the console's Reset still starts level 1 afresh) and
  gives the player and the status bar's counter that score. After GAME OVER or the game's
  end: level 1 afresh (high scores not ported yet). (The clear takes ~2.6 TV frames:
  test scripts must not write RAM meanwhile.)
- **Godot** (game.gd): `carried_score` taken at `_next_level`, given to the next level's
  player and counter. Its test switches that set a run's start (`FIRST_ONLY`: --level,
  --entrance, --poke, --score ...) now apply to the first level only, and a scripted run's
  frame count and trace carry on, so a run goes from one level into the next (before,
  --level sent it back to that level).
- Checked: ROM, level 1 ended early (test_end) -> level 2 starts with 001000 shown and both
  energies 40; Godot the same (--poke=1208,ff --entrance=31, 1400 idle frames); compare.py
  "same" (level 1 entrances 0 and 10, level 3 entrance 15, with enemies).

### 2026-11-13: the title and the high scores (owner to check)
Owner: "title and high scores" next.
- **The title** (new `title.c`, from Godot's title.gd; `tools/md/make_title.py` turns
  game/title/credits.png and scores.png into md/src/gen/title.c): switched on, or the
  console's Reset, shows it on level 1's first screen, the status bar live, everything
  under it as on the level's end screen. The logo stays; each page's text is typed, a
  character every 2 frames; after the credits the energies trade places every 64 frames,
  four times; then "HIGHEST SCORES" and the table, 192 steps of 2 frames, its lines cycling
  colours ($32CA), and round again. Any button (pad or d-pad) starts the game. In both
  looks the pages are the C64's (as Godot's title); the status bar is the look's.
  **No title tune** (its samples would need ~1.5 MB): it comes with the FM music.
- **The high scores** (title.c, from game.gd `_high_scores`, $8204): after GAME OVER or the
  game's end, a score that beats an entry goes in: "O.K." / "MAKE YOUR MARK..." /
  "HIGHEST SCORES" typed, the table, the line being named flashing; three letters, up/left
  the one before, down/right the one after (A-Z and the dot, round), fire the next; then
  32 steps (fire cuts it short) and the title. A score that doesn't go in: the title at
  once. The table (JAT 35000 ... JAS 2000 at the start) lasts till the console is switched
  off, as on the C64 (in memory only). The name YCY (the C64's F3 skip) does nothing: the
  ROM has no F3.
- **How it carries on**: every restart (levels.c `levels_go`) keeps a 48-byte block
  (`Carry`: what to show next, the score, energies, ammo, power, the table) in 12 registers
  while the RAM is cleared (restart_keep). GAME OVER and the game's end go to level 1 with
  `GO_SCORES`; a new game from the title to level 1 with `GO_PLAY`; the next level with
  `GO_PLAY` and the score. Tests (test_magic) skip the title.
- Fix on the way: the status bar's ammo and power counters were taken as the captured
  picture's from the level's memory (00) while the picture shows the game's start (40): a
  00 showed as 40. main.c now sets them from the start values before taking the bar's
  "picture" cells (status_counters).
- Checked: the title through both pages and the table (screenshots, against Godot's
  title); title -> A -> level 1; GAME OVER with 2500 -> name entry (D D fire U fire fire:
  "CBB") -> the title with CBB fifth; level 1's end -> level 2 with the score; compare.py
  "same" (levels 1, 2, 4, with enemies).

### 2026-11-13: no more slowing down after the engine is wrecked (owner to check)
Owner: "still slows down in retroarch ... the first screen smash these 2" (screen 0's
engine, top left, and the monitor below it).
- **Why**: the wrecked engine leaves 4 fires and crackles burning (up to 30 seconds), smoke
  from its top and sparks now and then, and its burst throws up to 44 sparks, embers and
  pieces. On the 68000 each one's step costs about a raster line a frame, and drawing it
  half a line more; the frame had about 30 lines to spare. Measured (paced, game frames in
  150 TV frames, ideal 125; tools in the scratchpad, `test_engine_at` below): standing
  102-116 for 15 seconds, fighting 101-111.
- **Now** (the same look, the same paths):
  - fx.c, arcs.c: the 68000's own 16-bit divide and multiply (SGDK modu/divs/muls/mulu)
    where C called 32-bit library routines (hundreds of cycles each): the random numbers'
    range, a spark's skitter, the fires' timing, the drawing's starting bit;
  - fx.c: the bits' step loop on a pointer with the velocities in registers; the draw loop
    likewise; the floor check jumps straight to the next line with a floor (floor_from)
    instead of trying each line a spark crosses;
  - main.c / display.c `display_fx_tick`: the effects' step runs while the last picture
    waits to be sent (the 68000 sat idle 50-75 lines a frame there), not in the drawing.
    It touches only memory. (What the drawing starts first moves a frame later: the same
    path, shown 1/50 s later.)
- **Speed** with the engine wrecked: standing 120-123, fighting 116-123; engine and monitor
  both: 103-107 for the first 2-3 seconds of the burst, then 120-126. Random play (seed 7,
  game frames in 600 TV frames, last commit -> now): level 1 screen 0 491 -> 492, screen 3
  458 -> 464 (other seeds 444 -> 468, 416 -> 440, 414 -> 462), screen 6 459 -> 448 (other
  seeds +2, 0, -15: noise, nothing there got slower), levels 2-4 the same.
- Checked: compare.py "same" (entrances 0, 10, 26, with enemies); screenshots of the wreck
  (blast, fires, sparks, smoke) as before.
- Test: arcs.c `test_engine_at` (16 bits): the screen's engine wrecked at that arcs clock.
- Left: the burst's first 2-3 seconds still lose a few frames. Fewer sparks at once would
  cure it but changes the look: owner to say.

### 2026-11-13: v2: people die in blood, machines break up (owner to check)
Owner: "carry on with the list". The next item without a look decision of the owner's:
Godot's v2 extras for enemies (none were in the ROM on any level). First, how they die
(Godot's actors.gd `_v2_death`, blasts.gd).
- **Who dies how** (actors.c `actors_v2_death`, Godot's lists by this level's addresses):
  machines (the default) a fireball and pieces of them; FIREBALLS (levels 3-4) their fire
  only; people (the soldier's routine $9566, PEOPLE: level 2 $728D, level 3 $77BF) in blood;
  sea life (SEA_LIFE, SEA_ROUTINES), the diver, snakes and the gunge monster: their kinds
  are named, but until their bubbles and gunge are done they blow up as before.
- **People** (fx.c `fx_gore`, display.c `v2_death`): no fireball. A splash of blood (a
  lumpy blob swelling and tearing into holes over 16 frames, a second just after:
  make_fx.py `splash`, 4 frames of 32x32 at VRAM 1976-2039, free room past the sprite
  table), 12 drops thrown up and out that fall, stick to the walls and ooze (now and then
  letting go), or land and lie in pools, and 8 chunks of the body's own pixels (read back
  from its sprites' tiles in VRAM: display.c remembers each enemy's body as last drawn),
  half of them soaked red. Colours: the effects' dark red (DARK) with a soot edge and a
  few red glints; palette line 3 has no room for Godot's purer reds (owner: say if the
  blood should be redder; a picture palette's red could be borrowed).
- **Machines**: the fireball as before plus 4 pieces of their own pixels flying (Godot's
  debris.body throws many; 8 cost up to 3% of the speed in a fight with drones, 4 nothing
  measurable). Godot's stain on the wall is not done.
- Godot: ~80 globs and a body torn into hundreds of chunks; here 12 + 8 (sprites and the
  68000's time).
- Checked: compare.py "same" (entrances 0, 10, 26, with enemies); screenshots of a soldier
  dying on screen 3 (splash, drops, pools on the floor and the desk) and a drone on screen
  0; speed in random fights (seeds 7, 2, 3) as the last commit's or better.
- To do next on this item: sea creatures' bubbles and blood, the diver's air, green gunge
  (levels 2-3); then the hit flare, the arrival portal, pickups' bubbles, glows.

### 2026-11-13: screen 0's door; a new screen's black with no stray sprites (owner to check)
Owner: "level 1 screen 1 door not working" (the owner counts from 1: the game's screen 0)
and "odd movement in water screen 2" (screen 1's window).
- **The door** works as on the C64 (and Godot: compare.py "same" on a run that shoots the
  capsules): it opens when the player walks up to it once the screen's progress reaches 21
  ($BC30, "SECURITY SYSTEM BREACHED"). Progress: each capsule 10, the monitor (bottom left)
  10, the desk (right) 10, each kill 1; the v2 engine nothing. The capsules break only from
  below at their top: the gun (crouch, fire twice) and an uppercut under one shoots up into
  it. Punches don't reach it. Checked: three capsules shot -> the message -> walking right
  goes through the door to screen 1.
- **Fixed**: while a new screen is drawn (about 30 frames of black) the last screen's
  sprites stayed on (their palette line isn't blacked out): sparks, fires and the like
  showed on the black. Now the sprites are hidden then (display_draw_screen). It was so
  before today's changes too.
- **The water**: the dot circled is one of the window's bubbles. Not changed yet: the ROM's
  are bright white rings rising in a column and popping out of sight near the window's
  frame (a sprite can't be cut to the frame pixel by pixel); Godot's are faint pale blue,
  fading in as they rise. Owner to say which is the odd movement.

### To do next (owner, 2026-11-13: "for tomorrow")
The owner counts screens from 1, so their screen 3 is the game's screen 2, and so on.
1. **Extreme slowdown on level 1's screen 3** (the game's screen 2). Measure it with the
   profiler first, then find which part costs the time.
2. **Screen 1's door "never works"** (the game's screen 0), even after the explanation
   above. Play it the way the owner does (punching, no gun) in RetroArch as well as
   in the scripted runs. Find out why the progress doesn't reach 21 for them: the
   monitor, the desk or the kills may not count, or the capsules may not break the
   way the owner tries.
3. **The ocean water has a weird wobble.** Compare the ROM's water movement with
   Godot's water.gd, frame by frame.
4. **Check every screen of every level for slowdown in RetroArch** (owner, 2026-11-13),
   not only in the scripted runs. Note each screen's speed when idle and while fighting.
   Fix the slow ones, worst first.
