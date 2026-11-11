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
