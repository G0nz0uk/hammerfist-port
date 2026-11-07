# Hammerfist: C64 → Godot port

A port of the Commodore 64 game *Hammerfist* to Godot 4. The gameplay is rebuilt
in GDScript from the original 6502 code (not translated instruction by instruction),
and checked against traces recorded in VICE.

- **Version 1** (`main`, worked on in `v1-dev`): a faithful port with the
  original graphics, animation, music and sound.
- **Version 2** (`v2`): a remake with 16-bit-style graphics (Amiga AGA / SNES /
  Mega Drive): smoother animation, extra colours, lighting and effects. Gameplay
  stays exactly as on the C64.

> **Private repository.** It contains graphics, sound and memory images taken
> from the original game. Do not make it public or share it.

Detailed working notes (how the original works, addresses, what is done and what
is next) are in [NOTES.md](NOTES.md).

## Playing

1. Open Godot 4.7.2, import `game/project.godot` and press F5.
2. Title screen → any key → level 1. V on the title opens the level viewer.

| Key | Action |
| --- | --- |
| Arrows / WASD | Move |
| Space / Ctrl / Z | Fire |
| Up (without fire) | Swap Hammerfist / Metalisis |
| F7 / F5 / F3 | Gun / power punch / fists |
| Fire ×3 (or Enter) | Face the screen; then fire+up = door, fire+down = panel |
| F1 | Sound: music / effects / off |
| F2 | Show collision lines |
| F6 | v2 only: new graphics on / off |
| F4 | v2 only: CRT TV filter and border on / off (remembered) |
| Esc | Back to the title |

Joypads work too (d-pad / stick, A to fire, B = back to the title).
v2 on a joypad or the Steam Deck: Y = new graphics on / off (as F6),
X = CRT filter on / off (as F4),
L1 + R1 together = unlimited energy and ammo (as F9).
Dev keys: F9 = unlimited energy and ammo, Page Up / Page Down = change screen,
Home = complete this screen's goal.

## Playing on the Steam Deck

Use the Linux build, `Hammerfist-v2.x86_64`, from the
[Releases page](https://github.com/G0nz0uk/hammerfist-port/releases).

1. Switch the Deck to Desktop Mode (Steam button → Power → Switch to Desktop).
2. Open the Releases page in the browser (log in to GitHub: the repository is
   private) and download `Hammerfist-v2.x86_64`.
3. In the Dolphin file manager, right-click the file → Properties → Permissions →
   tick "Is executable".
4. Open Steam → Games → "Add a Non-Steam Game to My Library…" → Browse → pick the
   file → Add Selected Programs.
5. Go back to Gaming Mode; Hammerfist is in the library under "Non-Steam".

To update, download the new file over the old one (same name, step 3 again).

| Button | Action |
| --- | --- |
| Left stick / D-pad | Move |
| A | Fire |
| Up (without fire) | Swap Hammerfist / Metalisis |
| A ×3 | Face the screen; then A + up = door, A + down = panel |
| B | Back to the title |
| Y | New graphics on / off (as F6) |
| X | CRT TV filter and border on / off (as F4, remembered) |
| L1 + R1 together | Unlimited energy and ammo (as F9) |
| Any button | On the title: start the game |

High score names: up / left and down / right choose the letter, A goes to the next one.

The weapon keys (F3 / F5 / F7) and the sound key (F1) have no button yet. To use
them, map spare buttons (the back grips L4 / R4 / L5 / R5 are free) to those
keyboard keys in Steam's controller settings for the game.

Dev buttons (for testing): hold View (the ⧉ button left of the screen) and press
D-pad right / left = next / previous screen (as Page Down / Page Up);
View + Menu (☰) = finish the level (as End).

## Setting up the repository

You need [Git](https://git-scm.com/) and [Godot 4.7.2](https://godotengine.org/).
To rebuild the data from the original disk you also need
[uv](https://docs.astral.sh/uv/) (it installs Python 3.12 for you) and your
own copy of `HAMMFIST.D64`. For live debugging you need VICE 3.10.

```
git clone https://github.com/G0nz0uk/hammerfist-port.git C:\c64-port
cd C:\c64-port
git switch v1-dev
```

The game data Godot needs is already in the repo, so at this point you can open
`game/project.godot` and play.

To work on v2 in a second folder (both versions stay open side by side, sharing
one repository):

```
git worktree add C:\c64-port-v2 v2
```

To rebuild the data, put `HAMMFIST.D64` in `roms\` (git ignores it), then:

```
uv sync
uv run unpack_levels.py
uv run extract_level.py unpacked/level1.bin extracted/level1
uv run export_godot.py unpacked/level1.bin extracted/level1 level1
uv run export_sprites.py unpacked/level1.bin level1
```

Repeat the last three lines for `level2` to `level4`. `export_title.py` and
`export_sound.py` need RAM dumps and VICE; see NOTES.md.

Not in git (each machine makes its own): `roms/`, `dumps/`, `unpacked/`, `.venv/`.

## Keeping it up to date

Step by step, how the repository was put on GitHub, plus fixes for common
problems: [docs/git-setup.md](docs/git-setup.md).

The branches:

- `main`: the latest working v1. Tagged `v1.0` once v1 is finished.
- `v1-dev`: where v1 work happens. It gets merged into `main` once it's tested.
- `v2`: the remake. It takes in v1's fixes by merging `v1-dev`.

Each day, before starting work, fetch the latest changes (in each folder you use,
`C:\c64-port` and `C:\c64-port-v2`):

```
git pull
```

At the end of every session, send your work up. GitHub is the backup.

```
git push
```

The first push of a new branch needs `git push -u origin <branch>`.

To bring v1's latest fixes into v2:

```
cd C:\c64-port-v2
git merge v1-dev
```

When the `v1-dev` branch has been tested and is good, move `main` up to it
and push:

```
git fetch . v1-dev:main
git push origin main
```
