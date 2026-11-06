# AGENTS.md: how this project is worked on (read this first)

Written 2026-11-06 for any AI coding agent (Codex CLI, Claude Code, ...) picking up
the work. It says how the project was done so far and how the owner likes to work.
The same file is in both folders (`C:\c64-port` and `C:\c64-port-v2`).

## 1. What the project is

A port of the Commodore 64 game *Hammerfist* to **Godot 4.7.2** (GDScript).

- **v1**: a faithful port: the original graphics, animation, music and sound. Done and
  released as `v1.0` (owner, 2026-11-01: "v1 is done").
- **v2**: a 16-bit-style remake (Amiga AGA / SNES / Mega Drive look): smoother
  animation, more colours, lighting, effects, CRT filter. **Gameplay stays exactly as
  on the C64**: every v2 change is display only, and F6 (pad Y) turns it all off.
  Released many times (`v2.0` ... `v2.16` so far).
- Maybe one day **v3**: one build that switches live between the v1 and v2 looks.

The gameplay is **rebuilt in GDScript from the original 6502 code, not translated
instruction by instruction**, and checked against traces recorded in the VICE emulator.
Comments and NOTES.md keep the original addresses (e.g. "$8879 player update") so
every piece of GDScript can be traced back to the 6502 routine it reproduces.

## 2. When the owner says "carry on"

It means: continue this project. Before asking anything:

1. Read `NOTES.md` in **both** folders. v2's NOTES.md (about 1000 lines) is the newest
   and fullest; v1's is the shorter one. Look for the latest
   "### Owner's fixes, <date> (owner to check)" and "Open issues" / "To do next"
   sections: they hold the current list of work.
2. Run `git log --oneline -15` and `git status` in the folder you'll work in.
3. Then carry on with the next item, or ask the owner which one if it isn't clear.

## 3. Folders, branches, GitHub

| Folder | Branch | What |
| --- | --- | --- |
| `C:\c64-port` | `v1-dev` | v1 work. The real repository (`.git` folder) lives here. |
| `C:\c64-port-v2` | `v2` | v2 work. A **git worktree** of the same repository (`.git` here is a small file pointing to `C:\c64-port\.git`). |
| (no folder) | `main` | The latest tested v1. Moved up with `git fetch . v1-dev:main`. |

- GitHub: https://github.com/G0nz0uk/hammerfist-port, remote `origin`, **PRIVATE**.
  It holds graphics, sound and memory images from the original game.
  **Never make it public, never share it.** LICENSE is "all rights reserved".
- Tags: `v1.0`, `v2.0`, `v2.1` ... Each new release goes up by `.1` (`v2.9` -> `v2.10`).
  Releases (Windows .exe + Linux/Steam Deck .x86_64) are on the GitHub Releases page.
- A beginner's guide to all the git/GitHub steps, written for the owner:
  `docs/git-setup.md`. Keep it up to date when the routine changes.

### Git rules (important)

- **Never `git push` yourself.** The owner pushes by hand (and is learning the routine).
  Commit locally, then end your reply with the exact commands to run, e.g.

  ```
  cd C:\c64-port-v2
  git push origin v2
  ```

  or, for everything: `cd C:\c64-port` / `git push origin main v1-dev v2`.
  Say which branches changed.
- For a release, give the owner the whole block (see section 7); don't run it.
- **Never merge `v2` into `main` or `v1-dev`, and never open a pull request** (the owner
  works alone; ignore GitHub's yellow "Compare & pull request" banner).
- v1 fixes into v2: v1-dev and v2 have now drifted (export presets, splash, title), so
  `git merge v1-dev` conflicts on `game/project.godot`. Copy single files instead:
  `git checkout v1-dev -- <file>` in `C:\c64-port-v2`, then commit.
- A branch can be checked out in only one folder: do v1 work in `C:\c64-port`, v2 work
  in `C:\c64-port-v2`.
- Not in git (see `.gitignore`): `roms/` (the `HAMMFIST.D64` disk image), `dumps/`
  (VICE RAM dumps), `unpacked/`, `build/`, `.venv/`, `*.prg`, `*.d64`, `*.vsf`.
- Commit messages: one line, plain words, what the player will see. v2 commits start
  with `v2: `. Examples from the log:
  - `v2: level 3's yellow ceiling snakes splat in green gunge instead of exploding`
  - `v2: CRT TV filter and border (F4, pad View), remembered; README/NOTES: pad buttons`
  - `docs/git-setup.md: all-in-one release steps (commit, build, push, tag, release)`

## 4. Tools and where they are

| Tool | Where / how |
| --- | --- |
| Godot 4.7.2 (console build, used for scripted/headless runs and exports) | `C:\Users\andre\AppData\Local\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe\Godot_v4.7.2-stable_win64_console.exe` |
| Godot project | `game/project.godot` (in each folder) |
| Python 3.12 via **uv** | `uv sync`, then `uv run <script>.py` (or `.venv\Scripts\python`) |
| VICE 3.10 (C64 emulator, x64sc) | `C:\Users\andre\Downloads\GTK3VICE-3.10-win64\GTK3VICE-3.10-win64\bin` |
| Git for Windows (Git Bash) and GitHub CLI `gh` | on PATH; `gh` is logged in (2026-11-04) |
| Shell | Windows 11. PowerShell and Git Bash both work; `tools/export.sh` needs Git Bash (`sh`). |

### The MCP servers (how the AI was "connected" to Godot and the C64 data)

Claude Code had two MCP servers. You can give Codex the same ones in
`C:\Users\andre\.codex\config.toml`:

```toml
[mcp_servers.c64]
command = "uv"
args = ["--directory", 'C:\c64-port', "run", "server.py"]

[mcp_servers.godot]
command = "cmd"
args = ["/c", "npx", "-y", "@coding-solo/godot-mcp"]
env = { GODOT_PATH = 'C:\Users\andre\AppData\Local\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe\Godot_v4.7.2-stable_win64_console.exe' }
```

- **c64** (`server.py` in `C:\c64-port`, FastMCP + py65): reads the 64 KB RAM dumps in
  `dumps/*.bin`. Tools: `list_dumps`, `read_memory(dump, address, length)`,
  `disassemble(dump, address, count)` (6502), `diff_dumps(a, b)`. Addresses are
  decimal integers.
- **godot** (`@coding-solo/godot-mcp`, needs Node/npx): launch the editor, run the
  project, read its debug output, create scenes/nodes, etc.
- Neither is essential. Most of the work was done straight from the shell: running
  Godot's console exe with test switches (section 6), Python scripts, and reading the
  per-level memory images `game/sprites/levelN/memory.bin` / `unpacked/levelN.bin`
  with small Python snippets (py65's disassembler is in the venv).

## 5. How it was built (the method)

1. **Get the data out of the disk** (Python, repo root):
   `unpack_levels.py` (D64 -> `unpacked/level1..4.bin`: each is the level's full 64 KB
   memory image after the game's own unpackers have run), `extract_level.py`
   (maps, tiles, charsets), `export_godot.py` (-> `game/levels/levelN/level.json` +
   PNGs), `export_sprites.py` (sprite frames, poses, and `game/sprites/levelN/memory.bin`),
   `export_title.py`, `export_sound.py` (renders the game's own SID player with VICE's
   vsid, real time, ~3 min). The game data Godot needs is already committed, so you
   only rerun these if an extractor changes.
2. **Read the 6502 code** for the behaviour wanted (disassemble the memory image),
   find the routine and its tables, and write down addresses in NOTES.md.
3. **Rebuild it in GDScript**, keeping the original's numbers: frame timings
   (50 Hz frames), tables (often read straight from `memory.bin` by address through
   `scripts/memory.gd`), positions in C64 coordinates. Comments name the routine,
   e.g. `# $B05A move/bounce`.
4. **Levels 2-4 have the same engine at other addresses.** The Godot code uses
   level 1 addresses everywhere; `tools/match_routines.py N --write` matches level N's
   routines to level 1's by their code and writes `game/levels/levelN/routines.json`;
   code goes through `level.at()` / `level.level1_routine()`.
5. **Check against the real game**: `tools/vice_run.py` starts VICE, loads the level,
   patches the joystick reads, plays a scripted input and records the player (and with
   `--actors` the actor table) every frame. The same input is played in Godot with
   `--input/--trace` (section 6) and the two traces are compared pose for pose.
   `tools/vice_mon.py` sends one-off commands to VICE's remote monitor (port 6510).
   VICE's monitor serves one client: use one connection per run.
6. **v2 is layered on top**, display only: new scripts in `game/scripts/`
   (smooth.gd, shade.gd, lights.gd, blasts.gd, debris.gd, water.gd, crt.gd,
   tile_tweens.gd, displays.gd, foreground.gd, ...), data in `game/v2/`, helpers in
   `tools/v2/`. A replay with v2 on and off must give the same trace.
7. **The owner play-tests** and reports what's wrong; fixes go in NOTES.md under
   "Owner's fixes, <date> (owner to check)" until they say it works.

Main GDScript files: `game.gd` (game loop, screens, test switches), `player.gd`
(from $8879), `actors.gd` (enemies, per-level AI), `level_state.gd` (doors, switches,
breakables, progress, level end), `lifts.gd`, `status_bar.gd`, `sound.gd`,
`high_scores.gd`, `title.gd`, `level_viewer.gd`, `pose_viewer.gd`.

## 6. Running and testing

- Interactive: open `game/project.godot` in Godot and press F5. Keys are in README.md
  (F9 = unlimited energy, Page Up/Down = change screen, Home = finish this screen's goal,
  F2 = collision lines, F6 = v2 graphics off, F4 = CRT).
- **Scripted runs** start `res://game.tscn` directly (through the title the switches
  are ignored). From the `game` folder:

  ```
  "<Godot console exe>" --path . res://game.tscn -- --level=2 --screen=3 --input=in.json --trace=out.json --shots=shots_dir
  ```

  `--input` is a JSON list `[[frames, joy], ...]`, joy an active-low $DC00 byte
  (255 idle, 251 left, 247 right, 239 fire, 238 fire+up, 231 fire+right). With
  `--input` the run is seeded the same every time and quits at the end.
  `--shots=<dir>` saves PNG frames: **look at the screenshots** to check graphics work.
  Other switches (see `_parse_test_args` in game.gd): `--start=x,y,facing,char,phase`,
  `--entrance=N`, `--debug`, `--smooth=0`, `--weapon=N`, `--no-actors`,
  `--open-door=N`, `--energy=a,b`, `--score=N`, `--kill-at=N`, `--hurt-at=N`,
  `--wreck-all`, `--goto=...`, `--profile` (per-frame timings), `--poke=addr,val` (hex),
  `--destroy=`, `--smash=`, `--fire=`, `--shot-every=N`, `--crt=1`.
  Example (death + high scores): `--energy=0,0 --entrance=0 --score=50000`.
- Godot's output may show errors that don't stop the run: read it all.

## 7. Building and releasing

`sh tools/export.sh` (Git Bash) builds `build/Hammerfist-v1|v2.exe` and `.x86_64`
(needs Godot's export templates, installed). Release steps, for the owner to run
(full version in `docs/git-setup.md`):

```
cd /c/c64-port-v2
git status                       # must be clean
sh tools/export.sh
git push origin v2
git tag v2.17
git push origin v2.17
gh release create v2.17 build/Hammerfist-v2.exe build/Hammerfist-v2.x86_64 --title "Hammerfist v2.17" --notes "What changed"
```

For v1: `/c/c64-port`, `v1-dev`, `v1.x`, `Hammerfist-v1`, then
`git fetch . v1-dev:main` and `git push origin main`.

## 8. How the owner likes to work

- **The owner directs v2's look.** Propose and ask; don't decide the style yourself.
  Their exact wishes are recorded in NOTES.md (e.g. "owner: not smaller").
- Keep the original's gameplay exact. If unsure how the C64 does something, read the
  6502 code or trace it in VICE rather than guess.
- After each change: test it (scripted run + screenshots where it's visual), update
  NOTES.md (what, where, addresses, "owner to check"), update README.md if keys change,
  commit, and give the push commands.
- Write plainly: short sentences, plain British English, no jargon without a word of
  explanation. The owner is not a git expert; explain git steps simply.
- Performance matters (it must run on a Steam Deck): use `--profile`; avoid per-frame
  GPU readbacks and thousands of draw calls (see NOTES.md for past slow-downs).
