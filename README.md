# Hammerfist: C64 → Godot port

A port of the Commodore 64 game *Hammerfist* to Godot 4. The gameplay is rebuilt
in GDScript from the original 6502 code (not translated instruction by instruction),
and checked against traces recorded in VICE.

> **Private repository.** It contains graphics, sound and memory images taken
> from the original game. Do not make it public or share it.

## Two versions

| | Version 1 | Version 2 |
| --- | --- | --- |
| What it is | A faithful port: the C64's own graphics, animation, music and sound | A 16-bit-style remake (Amiga AGA / SNES / Mega Drive look): smoother animation, more colours, lighting, effects, a CRT TV filter. The gameplay is exactly the C64's |
| Code | branch [`main`](https://github.com/G0nz0uk/hammerfist-port/tree/main) (worked on in `v1-dev`) | branch [`v2`](https://github.com/G0nz0uk/hammerfist-port/tree/v2) |
| Download | [v1.0](https://github.com/G0nz0uk/hammerfist-port/releases/tag/v1.0) | [the newest v2](https://github.com/G0nz0uk/hammerfist-port/releases/latest) |
| Windows file | `Hammerfist-v1.exe` | `Hammerfist-v2.exe` |
| Steam Deck / Linux file | `Hammerfist-v1.x86_64` | `Hammerfist-v2.x86_64` |

GitHub's front page shows the `main` branch, which is **version 1**. To see version 2's
files, pick `v2` from the branch button (**main ▾**) above the file list. This page
(the README) is the same on both branches.

All the downloads are on the [Releases page](https://github.com/G0nz0uk/hammerfist-port/releases)
(log in to GitHub first: the repository is private, so the page is hidden until you do).
Each download is one file with everything in it: nothing to unpack or install.
Both versions can be on the same machine side by side.

## Installing on Windows

1. Download `Hammerfist-v1.exe` or `Hammerfist-v2.exe` from the release's "Assets".
2. Put it wherever you like (e.g. the Desktop) and double-click it.
3. The first time, Windows may say "Windows protected your PC" (the file isn't
   signed by a known publisher). Click **More info → Run anyway**.

It opens in a window; it can be resized or maximised.

## Installing on the Steam Deck

1. **Switch to Desktop Mode:** press the Steam button → Power → Switch to Desktop.
   (A keyboard and mouse plugged in through a USB-C hub make the next steps easier;
   otherwise the right trackpad is the mouse, R2 clicks, and Steam + X brings up
   the on-screen keyboard.)
2. **Get the file onto the Deck**, either way:
   - On the Deck: open a web browser (if there isn't one, install Firefox from the
     Discover app), go to the Releases page, log in to GitHub and download
     `Hammerfist-v1.x86_64` or `Hammerfist-v2.x86_64` from the release's "Assets".
   - Or on the PC: download it there and copy it across on a USB stick or SD card.
3. **Put it somewhere it will stay**, e.g. make a folder `Games` in your home folder
   (`/home/deck/Games`) and move the file there from `Downloads`. Steam remembers
   where it is, so don't move it again afterwards.
4. **Let it run:** in the Dolphin file manager, right-click the file → Properties →
   Permissions → tick "Is executable" (on newer SteamOS: "Allow executing file as
   program") → OK.
5. **Add it to Steam:** open Steam on the desktop → Games menu → "Add a Non-Steam
   Game to My Library…" → Browse… The file picker only shows programs at first: set
   "File type" at the bottom to "All Files", go to `/home/deck/Games`, pick the
   file → Open → Add Selected Programs.
6. **Give it a proper name** (optional): in the Steam library, right-click it →
   Properties → change the name, e.g. to "Hammerfist v2".
7. **Go back to Gaming Mode** with the "Return to Gaming Mode" icon on the desktop.
   The game is in the Library under the "Non-Steam" tab. It starts full screen.
8. **Check the controls** the first time: start the game, press the Steam button →
   Controller settings, and pick the **Gamepad** layout if another one is set
   (the game reads the Deck's buttons as a joypad; see the controls below).

For both versions, do steps 2-6 once for each file.

### Updating to a new release

Download the new file and put it in place of the old one, with the same name in the
same folder (delete the old one first; if the download is called
`Hammerfist-v2(1).x86_64`, rename it). On the Deck, tick "Is executable" again
(step 4); the Steam shortcut keeps working, there is nothing to add again. v2's CRT
filter setting is kept. (High scores last only until the game is closed.)

### If it doesn't work on the Deck

- **Nothing happens when it's started:** "Is executable" isn't ticked (step 4), or
  the file was moved or renamed after it was added to Steam (add it again, step 5).
- **It opens in a small window:** it was started by double-clicking it in Desktop
  Mode. Start it from Steam in Gaming Mode instead.
- **The buttons do nothing or act as a mouse:** set the Gamepad layout (step 8).

## Controls

On the title screen any key or button starts the game.

### Keyboard (PC)

| Key | Action |
| --- | --- |
| Arrows / WASD | Move |
| Space / Ctrl / Z | Fire |
| Up (without fire) | Swap Hammerfist / Metalisis |
| F7 / F5 / F3 | Gun / power punch / fists |
| Fire ×3 (or Enter) | Face the screen; then fire + up = door, fire + down = panel |
| F1 | Sound: music / effects / off |
| F6 | v2 only: new graphics on / off |
| F4 | v2 only: CRT TV filter and border on / off (remembered) |
| Esc | Back to the title |

High score names: up / left and down / right choose the letter, fire goes to the next one.

### Joypad and Steam Deck

| Button | Version 1 | Version 2 |
| --- | --- | --- |
| Left stick / D-pad | Move | Move |
| A | Fire | Fire |
| X | Fire | CRT TV filter and border on / off (as F4, remembered) |
| Y | - | New graphics on / off (as F6) |
| B | Back to the title | Back to the title |
| L1 + R1 together | - | Unlimited energy and ammo (as F9) |
| View + D-pad / Menu | - | Skip screens / finish the level (see Cheats below) |

Up (without fire) swaps Hammerfist / Metalisis; fire ×3 faces the screen, then
fire + up = door, fire + down = panel; high score names as on the keyboard.

The weapon keys (F3 / F5 / F7) and the sound key (F1) have no button. On the Deck,
map spare buttons (the back grips L4 / R4 / L5 / R5 are free) to those keyboard
keys in Steam's controller settings for the game.

## Cheats: skipping screens and levels

**The C64's own cheat (both versions):** get a score good enough for the high score
table and enter the name **YCY**. From then on, until the game is closed, F3 also
jumps on to the level's next screen (round to the first again after the last one;
it doesn't end the level). F3 still selects the fists as well.

**Dev keys and buttons (added in the port, for testing):**

| | Keyboard | Joypad / Steam Deck (v2 only) | Versions |
| --- | --- | --- | --- |
| Next / previous screen | Page Down / Page Up | Hold View (⧉, left of the screen) + D-pad right / left | v1 and v2 |
| Finish the level (on to the next one) | End | View + Menu (☰) | v2 only |
| Complete this screen's goal (as if everything were smashed) | Home | - | v1 and v2 |
| Unlimited energy and ammo, on / off | F9 | L1 + R1 together | v1 and v2 (pad: v2 only) |
| Show collision lines | F2 | - | v1 and v2 |

In v1 on the Deck, the screen skips work only through keyboard keys mapped in
Steam's controller settings (Page Up / Page Down, Home, F9; F3 for the YCY cheat).

## Running from the source (Godot)

Working notes (how the original works, addresses, what is done and what is next)
are in [NOTES.md](NOTES.md); notes for AI coding agents are in [AGENTS.md](AGENTS.md).

1. Open Godot 4.7.2, import `game/project.godot` and press F5.
2. Title screen → any key → level 1. V on the title opens the level viewer.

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
