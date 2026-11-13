# Hammerfist C64 → Godot port: status

## Goal
1. **Version 1:** a faithful, fully playable port, with all sprites, animation
   and music working, using the original graphics.
2. **Version 2** (only once v1 works well): improved graphics, in two stages:
   first a higher-resolution version of the original graphics (no chunky
   double-wide C64 pixels, but still a pixel-art game), then more detail and
   colours, smoother animation and shading. The owner wants to direct the style,
   so ask and propose; don't decide it. Groundwork: export every sprite, tile,
   status bar and title graphic to editable PNGs that the game uses when present,
   and render at a higher resolution while gameplay stays in C64 coordinates.
3. **Later, maybe v3 (owner, 2026-10-27):** one build where a button during play
   switches live between the v1 and v2 looks. Until then v1 and v2 stay separate
   branches: never merge v2 into main / v1-dev, and no pull request from v2.
   v2's changes are display only and F6 already turns them off, so v3 is mostly v2
   with F6 showing exactly v1's picture (check a replay matches v1 frame for frame).
4. **One day: releases** on GitHub (Releases page) for Windows, Linux and Steam Deck
   (the Linux build, checked on the Deck), from Godot's export templates. The repo is
   private, so the releases are too.

Git: the owner pushes to GitHub by hand. Commit locally, merge v1-dev into v2
when it changed, move main when v1 is tested, then give the owner the push commands.

Plan for v1: sprites and animation → player movement and combat → enemies
and objects (from level.json) → screen transitions and level loading →
energy, score and status bar → music and sound (rip the SID tunes from the
game and render them for Godot) → title-to-game flow, game over, high scores.

When v1 is done: tag it in git (v1.0), make a backup zip, and branch v2 and any
other experiments from that tag, so the faithful port stays the template.

## v2 (branch `v2`, worktree C:\c64-port-v2)
Started before v1 was tagged, at the owner's request (2026-10-26), while v1 is play-tested
on `v1-dev`; merge v1's fixes into `v2` as they come. Target look: a 16-bit game
(Amiga 1200 AGA / SNES / Mega Drive). First job: smoother animation.

**Smoother animation (scripts/smooth.gd; F6 toggles, `--smooth=0` in tests).** Display only:
the C64's poses, delays, positions and collisions are untouched (a replay with it on and
off gives the same trace frame for frame).
- Player: the sprite glides from where it was drawn to the new position over the pose's
  delay (moves over 40 px are jumps and snap). For the first half of a new pose's delay an
  in-between is shown: the old pose's top on the new pose's legs, at half the offsets.
  Only between upright poses (Smooth.UPRIGHT: walk, punch, kick); crouches, the low punch,
  the handsprings, doors and knock-backs glide only, until they get drawn in-betweens.
- Enemies: glide only. Each move starts a slide from where the view is now, lasting as
  long as the gap since the actor's previous move (1-8 frames).
- Enemies turning round squash through a line and open out the other way over 6 frames
  (Actor.TURN), about the middle of their hit box: a stand-in for drawn turn frames.
- Next: hand-drawn in-betweens (PNG overrides per pose pair) for what can't be mixed.

**Effects in place of the C64's white sprites (scripts/blasts.gd, Blasts; added 2026-11-04,
all off with F6 / Y).** Display only: the C64's own sequences still run (timing, pickups).
Drawn over the sprites (z 1, after Debris); its glow on an additive child.
- Enemies exploding: the explosion sprites (Actors states $F4-$F7) are hidden; a white
  flash, a shock ring, a ragged dithered fireball (1-5 lobes by size) white -> yellow ->
  orange -> red, embers, sparks (Debris.sparks), smoke rising (Blasts.start).
- Machinery smashed (Debris.burst, broken area >= WRECK_SIZE 16 px each way, not mostly
  glass): a big blast and 1-4 smaller ones across it over ~0.5 s (Blasts.wreck).
- The shot's sparkle sequences (Player.show_effect): 1 (a burst) -> Blasts.pop, a small
  fireball; 7 (a panel used) -> Blasts.glint, blue-white; 0x0A / 0x0E (hit, not broken
  yet) -> Blasts.impact. The effect sprite is hidden (shot_view.visible false).
- Hit flash: no white sprite (colour 1); the actor's view is modulated bright in its own
  colours for its 3 hit frames, and a hot star (and sparks) where the blow lands.
- Robots arriving (state $81, the C64's sparkle): Blasts.portal, blue-white energy
  spiralling in, then a pop; the robot fades in from bright (Actor.v2_arrive, 8 frames).
- People and creatures don't explode (Actors._soft: the soldier's routine, PEOPLE and
  SEA_LIFE by animation, and SEA_ROUTINES: level 2's 753C/7560/7BAD on the seabed screens
  4-7, level 3's 7B21 but its machine 780D): Blasts.dissolve, people flickering, blurring
  and fading at full size (owner: not smaller) with specks of their colours rising; a sea
  creature always (owner) comes apart into ~80 small bubbles from its own pixels, drawn
  in whole pixels (a dot, a hollow plus, a pixel ring with a glint), after a burst (a pale pop and ring, bubbles shot out of
  its middle that slow and float up). SEA_LIFE level2 72EA 730E 731A 7323 732F 72AE,
  level3 7834 784C 7864 787C 7888 7894; PEOPLE level2 728D 7296, level3 77BF.
- Fireballs (Actors.FIREBALLS by animation: level 4 $7BB9 screen 3, $7BBF screen 2; a scan
  of all 32 screens found no others): the sprite hidden, Blasts.flame draws a dithered
  pixel fireball trailing flames, in the explosions' colours.
- Monsters (Debris.monsters: screens.json hires screens) don't burn: smashed, their flesh
  splatters in goo (Blasts.goo: a lumpy dithered splash, globs that fly, stick to the wall
  and drip, or splat into puddles that lie ~5-10 s), in Debris.GOO's colours (owner):
  level 1's plant and level 2's sea monster green slime, level 3's beetle green and brown,
  level 4's last monster blood with electricity crackling and sparks. Their small bright
  kit (lamps) and glass break as anywhere; nothing on those screens goes up in a fireball.
- Test helpers: `--kill-at=N`, `--hurt-at=N` (every enemy takes a blow every N frames),
  `--wreck-all` (every group on the screen smashed at frame 30: fires, a blaze);
  the trace's actors carry "ai" and "anim".

**Fire smoke** (Debris._draw_smoke, 2026-11-04): soft round puffs at fractional positions
(smooth), each one quad with a soft radial texture (_puff_texture: two triangles, batched;
as two draw_circle()s each a big blaze drew ~95k primitives and ran at 5 fps, v2.4-v2.5),
on their own layer whose shader (SMOKE_SHADER) fades them out over the sea seen
through windows and its frames (Water.mask, 3 px round each sea pixel): smoke stays in the room.

**Animated tiles' in-betweens** (TileTweens, fixed 2026-11-04): only the pixels that
differ between the two tiles are drawn, so Shade's blending shows through the rest (level 3
screen 1: the raw C64 stripes flashed up over cells 11-13, a block glitching).

**CRT TV (scripts/crt.gd, autoload Crt; F4 / pad X toggles, `--crt=1` in tests).**
Added 2026-11-04. A CanvasLayer (layer 100) over everything, title included: a ColorRect
with a screen-texture shader. The game's 320x200 bulges like a tube's glass (BULGE)
inside a black set with rounded corners (INSET, CORNER) and a faint rim; one scanline per
C64 line, an RGB shadow mask on the window's pixels, horizontal blur and colour bleed, a
little bloom, darker corners. The tube follows the game's rect, so on a window wider than
16:10 (stretch expand) it sits left with the game. Off by default; the choice is kept in
user://settings.cfg ([video] crt). Checked at 1280x800 and 1920x1080.

**Scenery (also display only, also off with F6).**
- Pillars in front (scripts/foreground.gd, v2/foreground.json): listed tiles have strips
  drawn again above the sprites. Level 1 tiles 318/263, level 2 79/169/224/194 (the white
  pillars, x 8-16 of the tile, down to the floor line).
- Computer screens (scripts/displays.gd, v2/displays.json): each monitor tile's screen face
  shows scrolling text, a level meter or a trace, in shades of its colour. Every tile of a
  monitor's C64 colour cycle (level.json anims) is listed with the same faces, so the
  content carries on while the C64 flashes the colour. Found with a solid-colour-block
  search of the tiles; levels 1 and 2 so far. A face may run past its tile into the next
  ones (level 1 screen 0's wall screen, 2x2 tiles, listed on its top-left tile 74). Kind
  `vitals` reads the level: one heartbeat per capsule (override flags 1-3), flat and red
  once that capsule is smashed.
- Debris (scripts/debris.gd): when destroy_group swaps tiles (LevelState.tiles_broken),
  the pixels that vanish fall out as 2x2 shards, bounce on the floor lines and fade;
  shards from a screen face come out as glass.
- Test helpers: `--destroy=group@frame`, `--smash=handler arg@frame`, `--fire=x,y,size@frame`.

**Also done (2026-10-26):** screen light pools, crackling arcs with shadows (v2/arcs.json,
incl. tile 63 to the engine), the engine's pipe pulse and a wreckable engine (shoot it;
v2-only, no gameplay change), smashed screens crack/spark/smoke, broken equipment burns
in random sizes (fires only on glass, lamps, bright fittings; never walls), the plant
monster (level 1 screen 3) bleeds green instead (v2/screens.json "organic"), shadows,
lamp/shot/explosion glows, robot beacons, robots break up, robots face the player as they
turn, status bar: weapon highlight, flame and hammer (heat, glint, sparks, steam), faces
with depth, eyes, blinks and a flinch, the monster's eyes follow the player, tape reels.

**Order (owner, 2026-10-26): v1 first.** The owner play-tests v1 (C:\c64-port, branch
v1-dev); fix what they find there (GitHub is done, 2026-10-27). Only then come
back to this v2 list.

**v2 list, asked for on 2026-10-26:**
- Shooting the engine: done 2026-10-27 (arcs.json "underside": map line 32, where the drawn shot and its sparks meet the bar).
- Water (v2/screens.json "water": 6, not used yet): the blue windows on level 1 (screen 2
  and 3 by the owner's count) are ocean: dark at the bottom blending to light at the top,
  fish, swaying weed, bubbles; make it feel alive. Level 2's purple is night sky: leave it.
  First pass 2026-10-28, owner to check (scripts/water.gd, v2/water.json boxes per
  screen in map pixels; inside them only the water-colour pixels change): level 1 screens
  1, 2, 3, 4, 7 (screen 0's blue panel is the wall monitor, screen 5's purple the lift
  shaft walls). Dithered bands light to dark by height, light shafts and ripples from the
  surface (shader), fish and schools, specks, bubbles, weed on boxes marked bed. Fish etc.
  are clipped to the water pixels, so they pass behind the window frames.
- The plant monster: finer resolution (Scale3x on the true pixels, widened 2x, drawn at
  1/3: one texel per window pixel at 960x600) and smoother animation (blend between its
  C64 tile frames). v2/screens.json "hires" is reserved for it.
  First pass 2026-10-28, owner to check (scripts/hires.gd): the whole screen (not
  only the monster) redrawn with Scale3x on the fat pixels at window resolution (6x3
  window pixels each; true hires pairs left as they are; water pixels left to Water), and
  each cell the C64 swaps blends from its old tile to the new one over as long as the old
  one was held (at most 8 frames). If still too blocky: a smoother scaler (xBR) or
  redrawn monster tiles, owner to choose.
  Owner 2026-10-28: too smooth, no fades; the players' pixel size; real in-betweens made
  from the frames before and after. Now: each fat pixel split in two halves that follow
  the shapes (Scale3x, then the majority of each half; no new colours), and 3 in-betweens
  per change (tools/v2/inbetween.py -> v2/hires/level1.png/.json: each colour's signed
  distance blended), shown for the first half of the new frame's C64 time (max 6 frames).
  Rerun the tool if level.json's anims or tiles change.
  Owner 2026-10-29: level 2 screen 8's monster should run as smoothly as level 1's. Its
  in-betweens were there and shown, but only for half of each hold, and its holds are
  long (4-26 frames, level 1's are short), so it moved, then stood still. Now
  screens.json "hires_tween": "full" (level 2 only) spreads them over the whole hold
  (the anim delay, up to 16 frames). Still 3 in-betweens per change: if it looks
  steppy on the long holds, inbetween.py could make more for level 2. Owner to check.
- Enemies (owner 2026-10-28: too blocky, animate better): their multicolour frames are
  drawn at the game's pixel size the same way (C64Sprites.fine_pixels), and when a piece
  changes frame, in-betweens made the same way (C64Sprites.tweens, worked out in the
  game and cached) are shown for half as long as the old frame was (1-4 frames).
- Colour looks, the O key (game.gd LOOKS: ocean colours, shading colours): C64 shading
  (6/6), the default (6/32: pixelated ocean, blended shading - the owner's pick,
  2026-10-28), 32/32, 64/64. Shade (scripts/shade.gd) blends the scenery's two-colour
  line and checker patterns on every screen. Test options --water-shades, --shade-shades.
- Owner 2026-10-28, level 4 screen 0 as the example, "all screens need these sort of
  touches": water animated (water.json kind "surface" for water seen from above ground),
  electricity like level 1's (arcs.json, per level), skies in 32 colours with stars and
  the Milky Way (NightSky, v2/sky.json), vehicles animated (Actors.VEHICLES: rolling
  tracks, rocking, exhaust, dust). Done for level 4 screen 0; the other screens to go
  through one by one.
- Electricity lights the shadows (owner 2026-10-28): each arc bolt throws a banded light
  (Arcs._flash, 72 px) that is strongest on dark pixels and flickers with the bolt.
- The three pods on level 1's first screen: their dark shadows stay black. Let the arcs
  light them: when a bolt crackles above a pod, its shadowed parts flicker with the
  bolt's colour (an added glow over the pod, strongest near the bolt, gone with it).
- Bug: the yellow tape reels (displays.json tile 283) also appear on the green monster's
  screen. Partly done 2026-10-28: the real gap was the gfx set (palette = colours + gfx
  set; level 1 screen 2 is gfx set 1, where tile numbers are other pictures). displays,
  foreground and arcs now match "id" in gfx set 0 only, "id@set" for another set
  (LevelData.tile_key / gfx_set_of). But with today's data no gfx set 1 screen shows a
  listed tile, and screen 2 with actors looked the same before and after: ask the owner
  which screen (and when) they saw the reels on.
- Colours: the remake can go past the C64's 16. The owner likes the extra colours already
  in the shadows, electricity and flames; next is the backgrounds: shade the tiles with
  lighter and darker steps of their colours (light from above, shadow under ledges and
  in corners, as the 16-bit sketch did). Try a 32-colour palette first, then 64, as
  versions the owner can switch between and compare, before going further.
- Test helpers: `--shot-every=N` saves every Nth frame; scripted runs seed the RNG.

**v2 list, owner, 2026-10-27 (after v1's handspring animation and the game's end):**
- Start of next session: the owner tests v2, then go through this list in order.
- Lights: every light in the game (lamps, indicator lights, screens, beacons, on every
  level) gets a glow around it that scales with its size and brightness, falling off
  like a real light (bigger and brighter = wider halo, lighting the nearby wall and
  floor). lights.gd already finds some lamps by colour and halos them: check it finds
  them all, and size the glow from each light's area.
  Done 2026-10-28, owner to check: an automatic search can't tell lamps from highlights
  (it found the seabed and brick edges, missed lamps in grey housings), so the lamps are
  listed by hand in v2/lights.json (screen -> boxes in map pixels, kind "down" for
  ceiling lamps), for every screen of the four levels that has one; the old search of
  little white/yellow spots still adds those it finds outside the boxes. In the game
  each box's brightest colour is the light: its pixel count and brightness set the glow's
  reach (8-40 px) and strength; nothing over luminance 0.35 = out (smashed, flashed off).
  Glow: 1/(1+(d/r0)^2), r0 = 0.3 reach, cut in 8 bands, whole pixels (Lights._halo_texture);
  a pool on a floor up to 3 reaches below; ceiling lamps a banded cone down and a wider
  pool. Shots, explosions and robot beacons use the same glow. Screens keep their own
  light (displays.gd). Not listed (not sure they are lights): level 1 screen 0's pod door
  slits (the old search still halos them), level 4 screen 7's boss panel, screen 5.
  To list more: tools/v2/screen_grid.py draws a screen zoomed with a grid (run it with
  C:\c64-port's venv python, which has Pillow) to read boxes off.
- Screens with sprite-priority boxes (LevelState._fg, a copy of the C64 foreground
  pixels over the scenery) used to cover v2's screens and arcs with the C64 picture;
  game.gd now moves displays and arcs above it (fixed 2026-10-27).
- Wall damage: done 2026-10-27. Blows that hit a wall or ceiling (Player.wall_struck)
  leave a dent (Debris.dent): a pit that grows with each blow near it, cracks with a lit
  edge, dust and chips. Per screen, they stay. Random each time (spot, pit, cracks); a
  blow ending up to 12 px short of the wall it faces marks it too (Player._dent_near_wall:
  it looks like it lands; the C64 counts a miss).
  Headbutts (owner 2026-10-29): done, owner to check. The terminal move, fire + down
  facing the screen ($906A, the one that opens doors), away from any terminal, panel or
  the energy machine butts the wall behind (Player.wall_butted, on step 0, when a
  terminal thuds too; at just above her head, so even the first one shows) with a thud;
  the crack (Debris.crack) gets worse with each butt on the same spot, up to 8: more,
  longer, branching lines, then the middle breaks out in a ragged hole. On a computer
  screen's glass it is a pale star with rings, a web. (A first go used fire + up, the
  door walk-in; the owner meant the terminal move, so fire + up is as the C64 again.)
  Tested with real keys (Enter, hold Space, Down) on level 1 screen 2.
  Owner: the crumbs stopped early. They landed on the floor line, at the back of the
  walkway where it meets the wall; now crack crumbs land 1-5 px further forward, on it.
  Owner: each butt made a new crack. Fixed: each arm has its own fixed randomness, so
  another butt lengthens the arms there and adds new ones (the same crack growing), and
  a butt within 16 px of a crack adds to it. Cracks skip the plant's (green) pixels.
- Pickups (owner 2026-10-29: the energy bubble with the E "looks terrible ... may all
  need to be drawn better"): done, owner to check. In v2 every pickup is drawn as an
  energy bubble (Actors._v2_bubble, _bubble_image) instead of the C64 disc and star
  frames: a glossy see-through sphere in the item's colour, lit from the upper left
  (dark rim, highlight, brighter core), a crisp 5x7 letter (white, dark edge), a soap
  bubble wobble and two sparks swirling inside (8 frames); on its last flicker it pops
  (a ring thrown out, droplets). Letters by item: 0 skull, 1-4 E, 5 L, 6 P, 7 ! (read
  off the C64's lettered frames on level 1; assumed the same on all levels). Where it
  falls, how long it stays and when it goes are the C64's.
- Slow-down on coming in to level 1 screen 2 (owner 2026-10-29): fixed. Water rebuilt
  its mask (24 ms) whenever any tile on the screen changed, and an animation in that
  screen's window runs for about 20 frames on coming in: a rebuild every 2 frames, the
  game falling behind. Now it looks only at the cells its boxes touch, and on the same
  screen rebuilds once they have settled for 8 frames (Water.SETTLE); a new screen still
  builds at once. The first frame on any screen still takes ~100 ms (water + lights).
- Pillar shadows half drawn (owner 2026-10-29, level 1 screen 2): the upper half of the
  shadow beside each pillar is a column of short black dashes every other row, and
  plain_patterns took them out as rivets. Shade's DESPOT now keeps dashes with the same
  colour 2 rows above or below (rivets are 4 apart, staggered), so they are blended
  into a shadow like the lower half. Same on screen 1's (raw stripes before, now a
  blended shadow) and a few striped edges on screen 5.
- Behind the tubes (owner 2026-10-29, level 1 screen 4): the player stood in front of
  the tube bars. plain_patterns screens hid LevelState's foreground (the C64's sprite
  priority) so the wall spots it holds don't come back; now it is drawn there, clipped
  to the screen's boxes (plus a sprite's size), so screen 4's tubes and screen 7's
  poles cover the player again.
- Glass cracks (owner 2026-10-29): headbutting a window on the ocean cracks it like a
  computer screen (Water.is_window is glass too). A butt just under the frame moves onto
  the glass; glass cracks stop at the frame. Debris.back (cracks, stains, soot) now goes
  over the water and screens in Game's deferred reorder, or the water hid them.
- Fish in a door (owner 2026-10-29, level 2 screens 2 and 3): the door's blue bars, 6 px
  wide strips of the water colour, passed as windows. Water skips anything under 10 px
  across (MIN_WIDE).
- Level 1 screen 7's engine (owner 2026-10-29: "make it explode like screen 1"): the
  cylinder bank under the walkway is an arcs.json engine, box [6, 62, 96, 100], its 11
  lamps, 3 hits. It sits just over the player's head, so engines take "reach": blows up
  to 8 px below the box count.
- Wires too long (owner 2026-10-29): wires from a smashed screen or lamp are 5-11 px (were
  9-18) and never hang past the bottom of the hole.
- Owner 2026-10-29: level 1 screen 3's graphics and ideas "need to be the template for
  all levels".
- Stains (owner 2026-10-29): done, owner to check. Where a monster dies (not people) and
  where the plant monster's screen bleeds, an old-looking stain is left on the wall
  (Debris.stain): ragged dull olive patches, a darker edge, dried runs and flecks; soaks
  in over 120 frames and stays. Not drawn on the plant itself (green pixels), only
  behind it.
- Grime (owner 2026-10-29: "behind the green monster the wall needs to be really
  grimy", then "keep the original grimy, i just mean behind the monster only"): done,
  owner to check. Only the box behind the monster (v2/screens.json "grime", map cells;
  level 1 screen 3: cells 5-8 across, 2-4 down, the big mass with the eyes) gets filthy
  bare wall, fading out over 20 px past it (Debris._grime_texture, once per screen from
  its tiles; pixels where red is the biggest part, so not the plant or the blue vent):
  blotches at two sizes, runs down, thicker low down (no green: the owner saw green
  marks everywhere, so the slime went and the grime is dark brown, at 0.6 not 0.8). The
  rest of the screen keeps its own look.
- Tape reels (displays.gd _reels): redrawn 2026-10-27, now in whole C64 pixels (owner
  asked for more pixelated twice: 1/3 -> 1/2 -> 1; REEL_SUB): shaded
  yellow flanges with windows, brown tape packs that trade size, grey hubs, tape and
  head between them. Owner to check; the palette bug below still shows them elsewhere.
- Shading: today shaded areas jump straight from black to the colour. Add in-between
  steps: test palettes of 64, 128 and 256 colours as switchable versions the owner
  can compare, keeping the pixel-art look (no smooth gradients).
  Done 2026-10-29, owner to compare (O key): 64 / 128 / 256 COLOURS. Patterns blend in
  eighths / sixteenths / sixteenths (the 7-pixel window can't tell finer), and a broad
  surface steps down into deep black beside it (black 3+ deep, so outlines stay sharp)
  in 2 / 3 / 4 whole steps (Shade.RAMP, to_black). The ocean stays at 64 for 128/256.
  The default look (6/32) is unchanged.
- Computer screens: every screen on every level (all four levels, not just level 1)
  shows something animated; see Monitors below.
- More to destroy: lots more areas the player can wreck (the owner finds it fun), like
  the engine: v2-only, no gameplay change.
- Fires: done 2026-10-27. 1-4 at random spots of what broke, only where it is electrical
  (Debris.electric: screen glass, near a lamp, an arc's ends or the engine); sizes 0.5-1.3
  mostly, sometimes 1.5-2.8, and only those big ones smoke while burning.
  Each fire burns 200-1500 frames, then leaves a dark ragged scorch mark its size.
  Flames are rows of tongues, each leaping on its own: lots of peaks and troughs.
  Done 2026-10-29, owner to check: 8% of fires are blazes (size 3.5-6, Debris.HUGE),
  with darker, thicker smoke; a fire past 120 frames tries every 20 frames to catch
  equipment in its reach (8 + 6 x size px; 12 random spots, the first that is
  electrical and not alight yet; lamps only spark); caught fires are 0.5-1.1 x its size,
  at most 30 burn per screen. Test: --fire=x,y,size@frame (window pixels: y from the
  top of the window, not the playfield; one --fire per run).
  Owner 2026-10-29: fires must die down, not vanish, and leave soot. Now: the last 30%
  of a fire's life (80+ frames, Debris._flare) the flames shrink and lower, yellow core
  first, then orange; then embers for 100 frames (_embers), then thin smoke for 300
  more, then nothing. Soot (_soot, a texture per fire) builds up while it burns: a dark
  ragged patch at the base and streaks up as high as the flames reach, fading upwards;
  it stays (it replaced the old small scorch mark).
  Owner 2026-10-29: the flames had a straight light along the bottom. Now the base is
  rounded (outer tongues start higher, a pixel of flicker each), its bottom pixel a dim
  deep red, and the yellow core a rounded blob just above the base, not a band.
  Owner: much better; more random at the bottom, and lots of flames, lots more smoke
  (and loves the black soot). Now each column's foot jumps about every frame (more on
  big fires) and now and then licks a pixel lower; with 4+ fires alight every fire
  smokes, and Debris._burning scales it (crowd 1-3: more and wider puffs, rising up to
  115 px, darker and thicker).
- Loose wires: done 2026-10-27. 1-3 hang from the top of each electrical break, swing
  from the blast as damped pendulums (far half trailing) and slow to a stop; coloured
  insulation, a copper tip that sparks now and then while swinging.
- Monitors: every screen shows something running, and they all differ. Keep level 1
  screen 0's big wall screen, but split it into quarters: four different monitoring
  sections, one of them keeping the red lines (the capsules' life signs).
  Done 2026-10-28, owner to check: new kinds radar, wave, digits (3x5 font), status,
  terrain, and frame (split screens: faces inside an earlier face share its light and
  glass). The wall screen (tile 74) is frame + vitals / radar / wave / digits. A face's
  kind may be a list, picked per cell, so one monitor tile (the text monitors 23/25/26/27,
  level 4's 42/43) shows different things on different screens. Monitors added: level 1
  screen 2 (gfx set 1), level 2 screen 1's green one, level 3 screen 7, level 4 screens
  3, 4, 5 (two) and 7 (two), each with its colour-cycle tiles. Not done: level 2 screen 2's
  small console screens and level 1 screen 3's blue four-pane panel (window or screen?).
- Enemies and robots: the player characters are more detailed and less blocky; give
  the enemies more pixels too (finer than the C64's double-wide pixels) so they match.
- Colours: more colours for shading, 64 or more in places, but keep the pixel-art look
  (see the 32/64-colour test above).
- Water: the outside water areas (level 1's ocean windows) come alive: fish, plants,
  darker blue at the bottom of the ocean (see Water above).
- Shadows on level 1 screen 0's walls (the dark shadows the three pods cast on the
  wall behind them): when the electricity flashes they should react, lit by each
  flash and gone with it (see the pods item above). Shade them with a few steps up
  from black instead of flat black, so they read as shadow, not holes.

### Owner's fixes, 2026-11-05 (owner to check)
- Sea creatures dying: a much bigger burst (a stronger flash, two shock rings, 45+ bubbles
  thrown out hard, a few big wobbling ones, 120 from its pixels pushed outwards; Blasts.dissolve).
- Level 1's little white floor robots (routine $7DBD, anim 7BC3) blow up in fire and
  shards. (v2.8 wrongly took $9566 on level 1 out of the people: that is the man in
  white, who exploded; v2.9 puts it back, he fades again.)
- The same robot on level 2 (anims 7296 / 734D, same sprites as level 1's 7BC3) was on
  the people list (named "the man in white") and in the sea-life routines on screens 4-7:
  v2.10 takes it off both, it blows up there too. (Checked by sprite data: levels 3 and 4
  have no copy of it.)
- People (not sea life) no longer fade: they burst into pixel blood and flesh
  (Blasts.gore: a red splash, the body torn into 3 px chunks of its own pixels soaked red
  via Debris.body, and blood thrown out by goo() with drops half a monster's size that
  stick to walls, drip and pool). Sea life still goes in bubbles.
- Sea life only goes in bubbles where it is in the water (Water.in_sea at its middle or
  just above it); out of the water (level 3's dry caves) the insects and creatures splat
  in small spats of green gunge (Actors.INSECT_GOO, drops at half size).
- Level 3's yellow snakes dropping from the cave ceiling ($9E4B, anim 7870; screens 2
  and 5) splat in small green gunge like the insects instead of exploding (Actors.SNAKES).
  Their fall is smooth already (the actor glide spreads each 4-frame step).
- The status bar's portraits: the blue backdrop behind the right face is shaded as the
  green glass is (a light top edge, darker to its foot), the green inside the face too.
- Dev skips on the pad (Steam Deck): hold Select (View) + D-pad right / left for the
  next / previous screen (as Page Down / Page Up); Select + Start (or End) ends the level.
- Level 3 screens 6-7's balls dropping from the ceiling ($9E5F, anims 7819 7825 783D) are
  fireballs (Actors.FIREBALLS); a fireball landing bursts in its explosion only, no shards.
- Lifts (all of them): the player's feet locked to the drawn deck. LevelState moves the
  player after Player.tick placed its node (a frame late) and the player's glide trailed,
  so on each lift step the player was drawn up to 4 px off the deck. Lifts.tick now sets
  the height from the game's y now plus the deck's glide (Player.ride_drawn).
- Slow-down (level 4 screen 1, and everywhere): texture get_image() reads back from the
  GPU. The tank did it per piece every frame (14 ms; Actors._used_rect keeps them), Lights,
  NightSky, Water, Arcs, Displays and Lair read the whole atlas on every tile change
  (LevelData.atlas_image keeps one copy; never change it), the status bar per changed
  character (6-8 ms a frame; _char_images). NightSky rebuilds only the cells that changed
  (75 ms -> 1-4 ms; same mask, checked). Level 4 screen 1's tiles (missile, lightning,
  skyline) change every few frames, so all of this ran constantly there: physics work per
  frame ~30 ms -> ~1.5 ms there; level 1 screen 1 ~20 ms -> ~1 ms.
- Lag on level 2 screens 4-8 (owner's count; index 3-7), v2.14. Found with the new
  `--profile` test switch (ms per frame per tick, mean / worst / frames over 8 ms, printed
  at the end of a scripted run). Water rebuilt its mask (60-75 ms, GDScript per pixel) each
  time an animated tile anywhere on the screen settled: level 2's boxes are the whole screen
  and its tiles animate all over, up to 125 rebuilds in 30 s (screens 0, 2, 7 too). Now: a
  state of the cells built before on the screen is reused (Water._built), and on the same
  screen the build runs on a WorkerThreadPool thread (_compute touches no nodes; _job_input
  reads the cells first) and is swapped in when done; a new screen still builds at once.
  Worst water.tick 60-75 ms -> under 3 ms. Also: an enemy dying spent 8-10 ms in Debris.stain
  (get_image() of a texture it had just made: _stain_image now) and ~15 ms on in-betweens
  for the C64 explosion frames v2 hides (no tweens while the view is hidden); actor
  textures keep their image (C64Sprites.texture_of / image_of: picture() reads no GPU).
  Level 2 screen 4's self-destructing thing ($9882) did this ~23 times in 30 s.
- Seabed weed outside the windows (level 2 screens 1-3; owner: "animate a little better"):
  the C64 swaps tiles 52/53/54 every 6-14 frames (50 is the same weed, still). Their cells are
  open water in the mask (Water.WEED_TILES, OPEN) and _draw_life draws the weed from the tile
  shown on coming in, each pixel bent with the current by how high up the plant it is (tips
  the most, ~3 px), a clump every 5 px on its own beat, green on the tips; whole pixels.
- The yellow diver (level 2, $753C anim 730E, seabed screen index 3; on SEA_LIFE before):
  Actors.DIVERS, found by his picture (728D in PEOPLE is someone else; no copies of his
  frames on other levels). In the sea he goes in bubbles as sea life does, plus air gushing
  from his tank in pulses (34 big bubbles) and a heavy blood cloud.
- Sea life dying in the water: the bubbles now come with blood (Blasts._bleed): dark threads
  first, then dithered pixel puffs (Blasts._puff, ordered 4x4) that spread, drift up and
  thin, going brown-red; 30% of the bubbles off its pixels tinged red. All by size (k =
  sqrt(its pixels) / 14, 0.35-1.6; a diver at least 1.6): the number of puffs, their size
  and how long the cloud hangs (~2-4 s).
- The player vanished on level 4 screen 3 (owner's count; index 2) by the left entrance
  (v2.15): there the C64 puts him behind the cage (a sprite box, $9925: z 0), and v2's walls
  redrawn (rust, panels; on Debris.back, which Game puts over everything for cracks on glass)
  covered him whole, not just the cage's bars. Now the walls (panels, grime, rust, and the
  tread on those screens) are on Debris.walls, just under the sprites (Game._place_walls),
  with on those screens (Debris.has_walls) Ground.grass (the C64's metal drawn in front)
  under them too, a full copy of LevelState's foreground (fg_under) under them, and the
  foreground over the sprites clipped to the sprites' own pixels (LevelState._draw_fg_clip:
  their textures, mirrored with a transform; a negative-size rect landed beside them, a
  ghost of the wall next to robots). Other screens are drawn as before. Checked: all 32
  screens against v2.14 differ only by run-to-run noise and the player's own pixels.
  Not from this: state.tick costs 2-3 ms a frame on level 4 index 2 and level 1 index 3
  (17 frames over 8 ms in 400 there), the same in v2.14; worth a look.
- Level 4 screens 3-4 (owner's count; index 2-3), v2.16. The owner loved screen 3's walls as
  v2.15 drew them after coming in from another screen: the panels' slots (the C64's orange
  right edge of each olive square, as Ground's shaded metal with its shine) over the rust.
  That was a bug: Game._place_walls moved each layer to the player's index without taking it
  out first, so on the second screen change walls and grass slid over the player (the cage
  hid him again) and grass over the walls. Now placed the same every time (each moved to the
  end first). screens.json "slots" (level 4: [2, 3]) keeps the look on purpose: there grass
  goes over the walls, under the sprites, and draws all of its metal (shader all_metal, not
  only the C64's foreground colours). The squares without the orange edge (screen 2 left of
  the grille and beside the cage, screen 3 beside its cage; tiles 268 270 266 160, 52 233
  231 157) get one (Ground._slot_edges: a run of olive 5-8 px ending in black gets an orange
  last fat pixel, carried through the slot's rows; the black rows between squares stay gaps,
  as in the C64's own edges, or the strips read as planks). Other wall screens keep grass
  under the walls (v2.14's look).
  Over a sprite behind the scenery on wall screens, the C64's foreground showed as a
  C64-coloured silhouette (an enemy in a doorway): LevelState now draws v2's walls again
  (Debris.draw_walls_on) and on slots screens the grass, clipped to the foreground's pixels
  inside the sprites' shape (_fg_cover, fg_grass under _fg, CLIP_CHILDREN_AND_DRAW).
  Test switch: `--goto=entrance@frame` (a screen change mid-run, as walking through an exit).
- v2.17 (owner, 2026-11-06: "players disappear still" by the lifts on level 4 screens 3-4,
  "the graphics texture looks very different, it seems like an overlay issue"). It was an
  overlay: v2.16's cover (v2's walls and grass redrawn as children of LevelState's _fg,
  CLIP_CHILDREN_AND_DRAW, inside _fg_clip's sprite-shaped canvas group) was clipped only to
  the sprites' shape, not to the foreground's pixels (nested clipping doesn't), so wherever
  the C64 puts the player behind the scenery ($9925 boxes: the cages and the wall beside
  them) a whole player-shaped piece of wall was painted over him; only his feet showed on
  the floor. Now on wall screens (Debris.has_walls) LevelState.fg_copy (a BackBufferCopy,
  placed by Game._place_walls just under the player, over walls and grass) copies the screen
  before the sprites, and _fg is drawn with Shade.foreground_cover(): the C64 foreground's
  shape filled with that copy, so a hidden sprite pixel shows exactly the wall drawn round
  it; _fg_clip no longer clips there. _fg_cover / fg_grass / Ground.mask_texture() gone.
  Checked against the C64 look frame by frame walking out of both cages (entrances 5, 6, and
  screen 3 from x 560), after a --goto screen change, and all 32 screens against v2.16.
- Level 4 screen 4 (index 3): the lift table's entry $6CB5 points at $0800, past screen
  memory: the C64 never shows it, but v2's Lifts drew its housing, a purple stub poking up
  through the floor in front of the black doorway. LevelState.v2_lifts skips such entries.

### Owner's fixes, 2026-11-01 (owner to check)
- Owner's screen numbers here are 1-based: "level 4 screen 6" = index 5 (white machines),
  "screen 7" = the boss (index 7, the dome; asked, 2026-11-01).
- Level 4 screen index 5's machines take damage although the C64 breaks nothing there
  (screens.json "machinery": boxes; Debris.machine_struck / _damage): every blow, and
  half the shots through one, throws a shower of sparks (Debris.sparks, drawn adding
  light) and dents it; from the 2nd hit on the same machine it crackles, from the 3rd
  pieces fly out and a small fire may start, from the 6th every third hit a bigger
  fire (and wires). Owner: too wild at first, so on a machinery screen only fires stay
  small, spread a third as often, at most TAME_FIRES (6) burn, smoke is half as thick.
- Boss eyes: a small iris centred in each dark socket, as on the status bar's face (the
  owner: the boss and the face are the same monster); lids, brightness and gaze eased
  each frame (Lair._lit, _gaze). Wires (screens.json lair "wires"): the C64's blips
  along the top zigzags and the dome's coils are rubbed out and v2 runs its own pulse
  along each wire (path = where the C64's blips are, in their order), crackling at the end.
- Brown walls grimed all over like level 1 screen 3 (screens.json brown_grime): level 1
  screens 4, 5, level 4 screens 3, 4, 7 (1-based). Never level 1 screen 1 (owner).
  Level 4 screen 2's grey and white buildings weathered the same way in grey
  (screens.json weathered).
  On the brown_grime screens the little green rivet dots are painted out with the wall
  under the grime (Debris._rivets_out), and the grime is a little darker (owner).
- Level 4 screens 3 and 4 (1-based): the owner disliked the grime there, so no grime;
  their walls of small panels are redrawn crisp instead (screens.json panels,
  Debris._panel_texture): lit top and right edges, shaded bottom and left, slots sunk
  in with a lit lip, a slight shade difference per panel. Upper walls: olive panels on
  black; lower: brown panels bounded by olive (filled one colour at a time).
- Level 4 screen 7: the floor was the wall's colour; drawn as a deck now (screens.json
  floors, Debris.decks): lighter towards the front, seams, shadow at the wall's foot,
  a lit front edge, no grime.
- Boss screen (index 7, Lair, screens.json "lair"): the big black areas are a dark hall
  going back (panels, girders, braces, pipes lit from the dome, far lights blinking),
  only where black is 2+ px from anything else so outlines stay; Hires leaves black
  clear there. Green glowing eyes with slit pupils that follow the player, while the
  eye cells show 329/330 or the first two damage stages (361/362, 365/366), flaring on
  the C64's flashing frames (299-302); gone once the face is smashed (369/370). The
  dome has glass: tinted more towards its edges, a rim lit from the upper left,
  highlight streaks and a glint sliding down now and then.

### Owner's fixes, 2026-10-30 (all owner to check)
- Wires: only 45% of breaks leave any, 1-2, each 15-60% of the hole's depth (2-7 px).
- Level 2's grey walls like level 1 screen 2 (screens.json plain_walls: 8x8 cells of only
  the wall grey 6c6c6c and its dashes 444444 / 588d43 / 70a4b2 become plain grey).
- Level 2 screen 4's door/tank: Ground leaves out characters LevelState recolours
  (LevelState.recoloured), so its grass no longer paints the tank's blue rows green.
- Water rebuilds per cell once that cell is settled (a tile animating every 2 frames on
  level 2 screens 6 and 7 held back broken rocks' holes, left flat C64 blue); keeps
  one-pixel lines (screen 5's wire to the charging point).
- No dents or cracks on open sea outdoors or on black (screen 5's wreck behind the
  boulder); nothing broken outdoors leaves wires or fires (level 3's rocks).
- Level 2 screen 5's pillar: the C64 leaves black where it was (tile 0), which reads as
  the wreck behind it. The owner asked for ocean there: not done, to ask.
- Level 2 screen 8's monster: green into light blue over 4 fat pixels, in eighths,
  through a sea green.
- Level 3: screens.json "caves" (0-4): their black is a faint cave going back (Ground
  code 1); water.json "pool" (screen 3): gentle white ripples on top, spray gone.
- Shots can set crates alight (screens.json "flammable", level 2 screen 3 only so
  far: crates and drums, 20% per box a shot crosses; Player.shot_at). More screens:
  owner to name them.
- Test runs: start `res://game.tscn` directly (`--path . res://game.tscn -- --level=..`);
  through the title the options are ignored. Joystick in --input is active low (255
  idle, 239 fire, 231 fire + right).

### Owner's fixes, 2026-10-30, second batch (owner to check)
- Level 2 grey walls: a second try (dashes beside the pillars, the dark wall's dashes;
  the map, Ground, Foreground and LevelState drawn from a cleaned atlas) was REVERTED:
  the owner said it ruined the grey. Back to the first batch's 8x8 blocks. Don't redo
  it without asking; the leftover dashes and the dark wall's bars are the owner's call.
- Then, asked for: only the light green dots taken out (plain_walls "dots": a green run one
  pixel high, <= 4 across, with wall or marks above or below, becomes wall). The cleaned
  atlas (Shade._plained) also feeds the map (a shader, COLOR = the plain texture: last
  time it multiplied by the C64's, which darkened it: that was the ruin), Foreground and
  LevelState's foreground (plained_at). Only while Shade shows.
- Dents, cracks, stains and soot only on what is there now: Debris._mark_px leaves out
  the backdrop (sea, black) per pixel at draw time, so a boulder/rock broken after it
  was marked leaves no marks floating on the sea or the wreck; stains and soot masked
  off the sea when made.
- Water.frame leaves rock browns (8, 9) on screens Ground draws rock on (ground.json box
  with no kind): those edges were flat C64 brown over Ground's texture (level 2 screen
  7's rock tops).
- Level 2 screen 8 monster: its light blue lit along its own tops and darker towards
  its edges (Hires); in still cells Ground shades it (codes 10/11, hires screens with
  hires_shade green).
- Caves (level 3): big black caverns, faint layered far rock lit along its ledges, light
  near the walls. Hires's black is clear on cave screens and Ground draws the cave under
  its cells (were flat black rectangles).

### v2 state, 2026-10-28 (end of day)
- Owner's template: level 1 screen 3 (index 2) is "perfect" (water, walls). Loves the
  cracks and dents of the wall texture (Shade wall_texture, same as the rocks').
- Every screen in the game's own pixels (Shade splits fat pixels, LevelState's foreground
  too); screens.json: plain_patterns (spots out first, Shade DESPOT), finest (window-pixel
  smoothing: level 1's capsule tops), soften (level 4's gun barrels), hires / hires_cells /
  hires_shade (monsters: in-betweens; shading green / rock / yellow, none on level 4's face).
- Ground (ground.json): grass, earth, rock, metal / city boxes; Water kinds deep, surface,
  night, puddle; NightSky boxes (own-colour boxes are all sky); Lifts drawn anew.
- Levels 2 and 3 are under the sea (deep water); level 4 has night skies.
- Reverted at the owner's request: painted portraits, enemies' window-pixel smoothing.
  Kept: the status bar's gold frames and glass meters.
- Open: new portraits (owner to choose: I draw them, or they supply art - not the
  example image's art); level 3's brick screens to judge again against level 1; the big
  gun's base; how the rest of level 4 reads.

## Running it
- Open Godot 4.7.2, import `game/project.godot`, press F5.
- Title screen (credits / high scores alternate) → any key → play level 1;
  V on the title opens the level viewer instead.
- Playing: arrows/WASD + Space/Ctrl/Z, or a joypad (d-pad/stick, A = fire).
  Up without fire swaps Hammerfist/Metalisis. Weapons: F7 gun (left counter is
  ammo), F5 power punch (right counter), F3 fists; or crouch and tap fire twice.
  Three taps of fire (or Enter) face the screen: then fire + up goes through a
  door, fire + down uses a panel/terminal, left/right turns away.
  F1 = sound (music / effects / off, like the C64), F2 = collision lines,
  Esc = title. Dev keys: F9 = unlimited energy and ammo, Page Up / Page Down =
  previous / next screen, Home = complete this screen's goal (as if all smashed).
- v2 only: F6 = new graphics on / off, F4 = CRT filter on / off. On a joypad / the
  Steam Deck: A = fire (only), Y = F6, X = F4, L1 + R1 together = F9, B = Esc.
- Level 1's first goal: with the gun, shoot upwards (fire + up) under each of
  the three capsules on screen 0; the right-hand door then opens.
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
Sound: `.venv\Scripts\python export_sound.py` (renders the game's own players with
VICE's vsid, in real time, about 3 minutes; game/sound/level1/).
Sprites: `.venv\Scripts\python export_sprites.py unpacked/levelN.bin levelN`
(also writes game/sprites/levelN/memory.bin: the level's 64KB image, which the
Godot actor and level code reads tables from by address).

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

## Enemies and objects (level 1 done: scripts/actors.gd)
- 4 actors at once ($12DE-$1340 tables), spawned from the screen's object
  records (30 bytes, in memory): +1 init routine, +3 AI routine (every frame),
  +5 hitbox (top, bottom, left, right, width), +7 start x/y/facing, +$0B
  current position, +$0F sprites|explosion size, +$10/$12 x limits, +$14/$15 y
  limits, +$16 animation list, +$18 hit points ($FF unhurtable), +$19 item
  left behind, +$1A knock-back time, +$1B max deaths, +$1C deaths, +$1D
  respawn delay (x8 frames). Respawns come in through the entrance in the
  object list's parameter (door modes 0-2, dropping from the top mode 3).
- Shared routines ported: $AD9D animate, $B05A move/bounce, $ABA6 hitbox,
  $AB0F/$AC42 draw, $A4F1 knock-back, $9E55 explode then pickup, $A5F0 hits.
  Level 1 AIs: spark spawners ($7D42/$7D49), mover ($7DBD), soldier ($9566),
  path follower ($84AD), falling crates ($A20E), thrown shots (init $97C2).
- Levels 2-4 use other AI routines (listed by running the game: unknown ones
  fall back to "mover" and print a warning for their init).

## Level progress (scripts/level_state.gd)
- $69C1 level start: clears $0100 (destroyed groups), $1200 (switches),
  $1240-$129F (doors), $BC30-33 (flags), resets breakables and records, writes
  each trigger's start value.
- Attacks and shots that hit a wall/floor/ceiling entry look it up in the
  screen's handler list (level.json "handlers"): $B1C2 breakable (tables
  $75A2 / $752A: hit points, required switch, score, progress), $AD1D kick a
  door open, $97BB hit opens door, $9771 strong door ($BC32 to 128).
- Progress: $0194 per screen; triggers ($7C7C, 7 bytes) write a value to an
  address when it passes their threshold (e.g. screen 0 at 21: wall flag off,
  switch 31 on, $BC30 = $FF so the door can open).
- Doors: table $6AAF (8 bytes: screen, type, char, colour, screen address,
  right/left wall entry offsets); drawn as characters, one row per 5 frames,
  their wall lines shrink as they open; auto-close after 150 frames; reopen if
  someone is in the doorway. Level 1's screen routines ($7F40..$7FD5) ported.
- Lifts: table $6BAA (17 bytes: screen, top, bottom, colour, start position and
  direction, position in half rows, direction (bit 7 held), screen address, floor
  and two wall entries that move with it, somersault flag). $B24B draws them and
  their shafts on screen entry, $B349 moves them a half row every 4 frames.
  Standing on one: down with Hammerfist, up with Metalisis, held while morphing,
  stopped by a ceiling over the player; the player rides along (y = top - $2A).
- Strong door ($9771): blows add their damage to $BC32 (4 a punch, 12 a power
  punch); the blow after it reaches 128 bursts the door. On level 1 screen 4 it
  is electrified until the screen's progress reaches $14 (computers + kills).
- Shots ($7D-$84) and the sparkle where something is struck ($80, $9923).
- Not yet: the energy machine ($13D4), messages ($13C0/$13C7), the soldier
  ducking shots ($961E), enemies opening doors ($C0 states use a timer).
- Level end (every level): the boss routine ($A19A) removes the actors, plays the end
  music and sets $13DC = 1. The spawner ($8801) then sets off an explosion every 8
  frames at the next place in a table (record and tables found by the LDY $13DC
  signature; counts 11/26/1/46 for levels 1-4); when $13DC reaches the count, or the
  player leaves by an exit meanwhile ($AFF5), $13DB/$3E end the level.
  (Actors._blast, LevelState.start_ending / finish_level.) The boss switches the sound
  to effects only ($13B3 = $80, whatever F1 says) so the siren is heard.
- End screen ($6660, game.gd `_level_done`): play area cleared, tune 3 ($8740; the
  game's last screen tune 2), score +1000, the level's closing lines typed a character
  every 2 frames (read from the code after JSR $1FDC: LDA #colour / JSR $1CF0 /
  offset / text / 0, title charset $2000), then 250 frames, then the next level.
  The score goes on to the next level (2026-11-13, md branch's game.gd: `carried_score`):
  $6676 copies $0B-$0D to $08-$0A, the next level's start ($6388 on level 2) copies it
  back; both energies start full ($C0). Not yet in v1-dev / v2.
  The same code holds GAME OVER (100 frames, then on); not used yet: running out of
  energy still restarts the level.

## Open issues (owner, 2026-11-01; pick up 2026-11-02)
Screen numbers are the overlay's (1-based).
1. CRASH, solved 2026-11-02: not a crash. The editor had a breakpoint on
   player.gd line 1266 (in `collect`, saved in .godot/editor/script_editor_cache.cfg),
   so picking up an item paused the game under the debugger (the window froze; closing
   it looked like a crash). The owner removed it; level 4 plays through. If the game
   "freezes" when run from the editor again, look at the Debugger tab for "Breakpoint".
2. SLOW, fixed 2026-11-02: Debris._panel_texture 1.8-2.0 s -> 43-49 ms per screen,
   output pixel-identical (compared as PNGs). The screen's tiles are copied once into
   one image (_scene_image, blit_rect), panel colours read from its bytes, the flood
   fill uses packed arrays, and a fill that finds no panel marks every pixel it
   reached (`dead`) so it is not tried again from each of them. The grime (screen 2's
   weathering, brown walls) takes 60-80 ms: left as it is.
3. Brown walls, done 2026-11-02 (owner to judge): the owner chose "rusted industrial
   panels", laid out freely. tools/v2/rust_walls.py (run: python tools/v2/rust_walls.py
   game, then import in Godot) bakes game/v2/rust/<level>_<screen>.png from the
   screens' tiles inside screens.json "rust" boxes (map pixels): the browns (433900,
   6f4f25) with lattice/slat gaps closed (5x5), thin trim left out (opening 9x9),
   green dots taken in; staggered plates (seam, bevel lit top left, rivet rows), rust
   (threshold RUST_T, 0.72: about 20-30%) low down and round rivets, flaking edges,
   streaks, scratches, vents and hatches; a dark rim against what is not wall; darker
   where the C64 wall was the dark brown. Debris._draw_rust draws it instead of the
   panels / grime (decks kept, level 4 screen 7); a tile changed since (rust.json has
   the tiles it was made from) shows its pixels that are no longer wall colour. On:
   level 1 screens 4, 5 and level 4 screens 3, 4, 7 (1-based). Possible follow-up: on
   level 4 screen 3 the machine at the right becomes a block of C64 lattice when
   switched (not wall before, so not rusted).
   Redone the same day (owner: "like the grey walls, a subtle texture, in brown", with
   photos of flaking paint and rusted sheet): rust_walls.py's paint_worn (default;
   RUST_STYLE=plates for the plates) bakes a see-through layer over the wall's own v2
   look (level 4's crisp panels, level 1's grime, both back): mottled stains, rust
   streaks drawn out down the wall, and patches flaked to rust (PEEL_T 0.74) with a lit
   lip above, shade below and drips. Owner: too dark -> lighter (a light wash, fainter
   dark stains, the grime under it at half). Level 4 screens 3, 4 redrawn whole
   (screens.json rust_style "plain": paint_plain): plain brown, mottled, damp rising from
   the floor and seeping from the top with a darker tide line, rust streaks and spots, a
   dark rim. The owner liked the city glow and the lightning bolt. Then: a little
   darker (base 110, 80, 48); the lattice left between the rails and on the right of
   screen 3 (the machine that turns to wall when switched) and screen 4's right strip
   covered: the boxes widened, plain walls painted from the screen with its switched
   tiles in (tile_overrides), and in the game a tile still different shows all its own
   pixels (rust.json "_strict"). Then (owner drew it): damp only rising from the floor
   (screens.json rust_floors: the map y of each band's floor), its tide line in long
   slow waves up to about a third of the wall; one seed per level and x along the level
   so the wall runs on between screens. Red floors (68372b) textured like the green.
   The dark room behind (screens 3, 4) is Lair's "deep" hall going back. Level 4's
   yellow blobs ($84B3, $86E2) shaded (Actors._shade_frame): the black between their
   stripes inside them is a dark rounded body, lit from above, a rim, a glint.
   TODO next session (owner, 2026-11-02, "fix tomorrow"): (a) the damp has straight
   hard lines where it stops: at the foot of the upper wall (map y 63, the rail line)
   and in the patches between the rails (box [0,56,*,82]: those pixels count as the
   lower band's, so they are dry under a wet band) - the darker brown should blend
   downwards, no straight edges; (b) level 4 screens 3 and 4 plain walls a few tones
   darker again (paint_plain base, now 110, 80, 48). Rebake: python
   tools/v2/rust_walls.py game, then import.
   (c) "these boxes look terrible" (owner, confirmed with a picture): level 4 screen 3,
   bottom right (map about x 258-320, y 105-158): the flat light blue crates with
   stripes, the olive blocks stacked beside and on them (small square-slotted pieces),
   in front of the purple shutter. Redraw them properly: shaded crates with lit tops
   and edges, plank or panel lines, a little wear; the olive blocks as solid metal.
   (d) The cog / wheel in the dark room of level 4 screen 3 (olive, half a wheel with
   spokes above a slotted block, map about x 160-185, y 105-145): make it spin (owner).
   Draw it in v2 as a whole wheel turning slowly (spokes, rim, hub), the C64's static
   pixels rubbed out; keep the block below it.
   Done 2026-11-03 (owner to judge): (a) a band's damp runs on down past its floor (the
   rail in front) and fades out raggedly over 7-21 px (paint_plain, `floors` above y),
   so neither the rail line nor the patches between the rails have a straight edge;
   (b) plain walls base 94, 68, 41 (damp 58, 46, 33); (c) tools/v2/props.py (run: python
   tools/v2/props.py game, then import) bakes game/v2/props/level4_2.png: two painted
   steel crates (planks with lit lips, a frame lit top left, a batten, olive corner
   brackets with rivets, chipped edges, rust spots low down) and the olive posts and the
   shutter's frame as solid bolted steel. Debris.props draws it over the rust (Debris.
   _draw_baked, strict: a switched cell shows its own pixels, so the crates go when the
   machine turns to wall). (d) screens.json lair "2" cog {at, rub, keep}: Lair rubs the
   C64's half-wheel out to the hall and turns a whole 12-toothed cog (rim, five spokes,
   hub; one turn in 12 s) only where the C64 shows black or the old wheel, so the block
   and the wall edge stay in front.
   Owner: the red floor in front of the cog room did not look like the other red floors:
   it is 13 map px deep there, over TREAD_TALLEST (12), so it was left plain. Red floors
   may now be 14 deep (Debris.TREAD_TALLEST_RED; level 4 screen 1's big reds are not in
   green_floors).
3b. Owner 2026-11-03: "what screens look like they are using old graphics - improve them
   slightly, and make sure animations are all smooth (create mid frames)". Contact sheets
   of every screen picked, worst first: level 3 screens 6-8 (purple bricks), level 1
   screen 6 (purple pillars), level 4 screen 7 (yellow girders), level 4 screen 5 (purple
   roof), level 1 screen 4 (dark striped walls), small bits (level 1 screen 7 / level 2
   screen 3 dotted barrels and crates, level 2 screen 4's hut).
   Level 3 screens 6-8 done 2026-11-03 (props.py bricks): each brick (a patch of the
   purples >= 4x4 between black) shaded from its own shape, lit top and right as the C64
   has it, own tone, mottle, pits, chipped corners, a few cracks, the C64's pale blue
   edges kept as a cool rim; mortar dark grout with a shadow under each brick; the far
   wall's dashes dim bricks fading into the dark. The props layer (Debris.under) now sits
   over the tiles and over LevelState's copy of the foreground, under the lifts (game.gd
   deferred order: debris.under, lifts, sky, ...).
   Level 1 screen 6 done 2026-11-03 (props.py metal): the girders shaded round across
   their width (dark left, lit right, the pale blue edge a cool rim), brushed streaks,
   scratches, grime at the foot, the notches bolts; slabs wider than 12 flat and bevelled;
   the far wall's dashes dim panels.
   Level 4 screen 7 done 2026-11-03 (props.py corrugated, box 8,28-312,99): the olive
   stripes (upright 7+ deep) ridges shaded round lit from the left, the black gaps between
   them (5 or less) troughs, so the wall is corrugated sheet; laps every ~22 lines.
   Layering (fixed the same day): props (Debris.under) sit over the tiles, under the lifts
   and the sprites; LevelState's copy of the foreground (sprites behind the scenery) takes
   a prop's colour where one stands (LevelState.v2_prop = Debris.prop_at), so enemies
   behind the railing still show and still go behind; the rust leaves holes where a prop
   stands (Debris._draw_baked holes), as level 4 screen 3's rust is baked with the switched
   tiles and painted wall over the crates.
   Level 4 screen 5 done 2026-11-03 (props.py level4_4): the building's flat light purple
   (away from the gun's thin lines) weathered panels, seams every 32 and at y 52, rain
   streaks, grime low down; the roof slab the same, darker at its far edge; the window
   grid's panes dark glass with a sheen and a few stars, its bars lit along the top.
   Level 1 screen 4 done 2026-11-03 (props.py slats, boxes 8,16-232,59 and 8,128-216,160):
   the one-pixel olive lines on black lit slats, the black lines between them shadowed
   gaps, dashed lines perforated; the worn rust and grime stay over it.
   Drum racks done 2026-11-03 (props.py drums; level 1 screen 7, level 2 screen 3): each
   6 x 6 purple square in the black rack a drum's lid (lit rim, dished middle, glint).
   Animations (2026-11-03, owner: "make sure animations are all smooth; if not create
   the mid frames"):
   - Player: poses whose halves can't be mixed (crouch, low punch, handsprings, knock-
     backs, turns) now morph the whole figure (C64Sprites.pose_morph: fills and outlines,
     each colour's signed distance blended, as the enemies' tweens): 2 frames over the
     first half of the new pose's delay (PlayerSprite.tween_t). Pairs whose figures
     overlap under 30% glide only (they would melt). Upright poses keep the half mix.
   - Tiles: tools/v2/inbetween.py also writes v2/tweens/<level>.png/.json for every
     non-monster screen's animated tiles whose shape moves (colour-only changes left to
     the C64 / Displays), dropping changes whose in-betweens lose 15%+ of what moves (a
     speck jumping would blink out). TileTweens (scripts/tile_tweens.gd, just over the
     tiles and Shade) shows them over a cell for the first half of the new step's time
     (1-6 frames). 42 / 18 / 65 / 18 changes for levels 1-4. Rerun inbetween.py if the
     anims or tiles change.
   - Enemies already had in-betweens (C64Sprites.tweens), lifts and doors slide.
4. Level 4 screen 1: the water in both areas should twinkle with the night sky
   (reflected stars glinting). Done 2026-11-02 (owner to check): Water's night water
   mirrors each pixel above the surface through NightSky's star hash, so a reflection
   sits under a star of the sky; each glints on its own beat, a pixel's smear either
   way at its peak, swaying with small ripples on open water (still in the puddle),
   fainter deeper down. Screen 2's night strip along the bottom gets it too.
5. Owner to check: level 1 screen 5's green rivet dots are gone (their screenshot was
   probably from a game started before the change); level 4 screen 7's floor deck;
   level 4 screen 8 eyes (they drew red dots for where the eyes go, but the image did
   not come through: ask again if the eyes are still not right) and wire pulses;
   level 4 screen 6's calmer machine damage; level 4 screen 2's weathered buildings.
6. Never change level 1 screen 1 in bulk changes (owner).
6a. Done 2026-11-02, then redone (owner: "make all the green floors like level 1 screen
   1"): now the green mottled a step lighter / darker (80,129,61 / 96,153,73), paler
   patches (118,168,106), faint cracks, darker towards the front, at map pixels. First
   it was worn tread plate (screens.json
   green_floors; Debris._draw_tread, at the window's pixels): runs of the floor green
   (588d43), or the grey it is dithered with, 24+ map px long and no deeper than 12 (a
   green monitor is not a floor); lit front lip, shaded underside, diamond tread, plate
   seams every 40 px with rivets, paint worn to metal, grit. Made once per screen (was
   rebuilt on every tile change: 8-47 ms, many times a second on level 4 - the owner saw
   the slow-down); a changed cell whose floor pixels differ shows its own.
6c. Done 2026-11-02 (owner to judge): the tank (level 4 screen 1) has a little texture
   (Actors._armoured): each patch of colour lit along its top, shaded along its bottom,
   mottled, scuffs and pits, dirtier towards the tracks.
6b. Done 2026-11-02 (owner to judge): level 4 screens 1, 2 city light pollution
   (screens.json city_glow -> NightSky: a sodium glow low in the sky, uneven, washing out
   faint stars). Screen 1's sky "laser" (the C64's arc tiles 169-173) is now one strike
   (arcs.json strikes): a jagged bolt from the top of the sky to where the C64's lands,
   blue-white with a glow, branches, sparks where it lands, the sky flashing; the C64
   zigzag rubbed out (NightSky draws the sky under arc tiles: Arcs.plain_of). The
   explosion (owner's picture): screen 1's missile, C64 tiles 176-180 flying up from the
   right edge, bursting in 181-185 at the top right (arcs.json sky_bursts). v2 covers
   those tiles with the sky (plain_of) and draws a missile with a fire and smoke trail,
   then a flash lighting the sky, a ragged fireball white -> yellow -> orange -> red
   breaking up as it dies, embers falling away and smoke drifting off.
7. Done 2026-11-02 (owner to judge): Lights.gloom, a multiply layer over the scenery
   (z 0: under the sprites; not over a night sky's open sky, NightSky.mask):
   - screens.json "night": screen -> [r, g, b]; level 4 screen 2 (index 1) is
     [0.52, 0.58, 0.78] (owner: too bright for night). Tune there.
   - a light gone out for good gets dark round it, deepening as its glow fades (banded,
     POOL_DARK 0.42, reach 1.7x its glow); lamps the C64 flashes (2+ on/off) do not;
     listed lamps already out on entering a screen are dark from the start; machinery
     wrecked (Arcs dark) counts as out; smashed computer screens (Displays.broken())
     too. Checked by forcing every lamp out (level 1 screens 1, 3); not yet seen with a
     lamp really broken in play.
   - REMOVED 2026-11-04 (v2.1): the dark pools round lights gone out, wrecked machinery
     and smashed screens. On the Steam Deck they showed odd effects, especially round
     the electricity on level 1's first screen and the monitors. Gloom now draws only
     the night tint.
8. Done 2026-11-02 (owner to judge), level 4 screen 8 (the last boss):
   - the eyes as the status bar's face has them: a 5x2 slit in its green (6bc156), the
     upper row's middle pair bright (95ff79), in a dark socket; the bright pair leans
     towards the player, the lids shut to the lower row, flaring turns it all bright;
     the green glow round them fainter.
   - the pillars chrome (screens.json lair "chrome" boxes: shafts and capitals): banded
     cylinder lit from the upper left, joints every 24 px, a glint sliding down. Lair's
     front node now goes over LevelState's foreground copy (game.gd's deferred order),
     which had covered its foreground colours.

## To do next (owner, 2026-10-27)
1. The handspring from level 4 screen 5's ledge onto the box and up to the roof works
   (hand landing, $9BDC) but looks rough: smooth its animation.
2. Done 2026-10-29: the game's end (Hammerfist and Metalisis part, $A0DD, then the
   closing text). Item 1 too: the drop now falls 12 lines every 2 frames (owner to judge).
3. Level 4 screen 5's laser gun: what has to be hit first (breakables 52-68 chain).
4. Parked: death sequence + GAME OVER ($8167, $A06F), high scores and name entry
   ($8204, table code at $3203). VICE can play level 4 with work: a stash holds
   vice_run.py --level=4 (boots the disk, loads level 4 through level 1's end; the
   live level 4 code sits at other addresses than memory.bin, e.g. a joystick read
   at $690E). Only come back to it if a question can't be settled otherwise.

## Next: levels 2-4 (their AI, init and screen routines), sound and music
Status (2026-10-25): levels 2-4 load and play; their doors and lifts work.
- `tools/match_routines.py N --write` matches level N's actor routines to level
  1's by their code (absolute operands masked) and walks matched code side by
  side to map level 1's tables and routines to level N's addresses
  (game/levels/levelN/routines.json). The Godot code uses level 1 addresses
  everywhere and goes through `level.at()` / `level.level1_routine()`. Speed
  setups (JSR place / LDA # / PHA / LDA # into STA $1366,X) are read from the
  code in every level.
- The matcher compares routines past a JMP (a head of JSR animate / BCC / JMP made
  level 2's $99E2 look like the soldier).
- Level 2 (2026-10-26, actors.gd `_level2_init` / `_level2_ai`, level 2 addresses):
  all its actor routines are ported. Flags $B2EB tank water height (0..$4B full),
  $B2EC tank mode (0 still, 1 filling, 2 draining), $B2ED cart pushed into screen 1.
  $79 = the entrance the player came in by (`state.entrance`).
  - Screens 0/1: a cart ($9AB2) creeps right; punched off the left of screen 0 it
    moves to screen 1, off the right of screen 1 back to screen 0.
  - Screen 2: drips ($750C/$752C) when the group 6 tile animation lets one go.
  - Screen 3: a water tank (columns 2-10, rows 14-24). Entered from below (entrance
    11) it fills behind the player; else full. The terminal (door 1) drains it and
    opens its door once empty (and blows up every actor if the surface is not out);
    hitting the wall fixture ($8E5A) refills it, or, full, opens door 2. The surface
    ($99E2) repaints colour RAM rows as it moves; bubbles ($99C0) while filling.
  - Screen 4: random drops ($98E2 / $9882 = the faller at 4 lines a step).
  - Screen 5: $8B80 sinks to line $87, then chases like $7560 (= level 1 $7DE1).
  - Screen 7: the end monster's parts are breakables chained by switches 29-35;
    switch $22 (34) ends the level ($76FC / $9809).
  Not checked against VICE yet. The owner thinks movement underwater is the same.
- Level 3 (2026-10-26): inits gated by switches ($91B8/$91C2/$91CC), a drop from
  above the player ($9EBF; $9CBD once a group of screen 5 is broken), crates ($83DE,
  4 shelves), $8414, $9EEC; fallers $9E4B (2 lines a step above line $5A, 8 below)
  and $9E5F. Screen routines: jets ($B170, table $B1B6: group, half-x range) burn the
  player for 8 when their tile animation fires (screens 2-4, and screen 7's version
  $7AC9 with a height limit, ducked by crouching, forcing Metalisis to change);
  screens 6/7 put a lift where the player arrives by some entrances ($7A3A table),
  screen 7 sets lift limits from switches $1F-$21 and group 0.
- Level 4: the dropper ($86E2) lets go of a path follower ($853E) over the player;
  screen 0's beast ($A24A) cannot be hurt while it is right of the player and backs
  off while the player changes character; screen 3's lift snaps top/bottom by the
  player's height ($7D0E); screen 7: switches $23-$26 set $28, $27 beats the boss;
  the closing explosions repeat until the player is at the energy machine, then the
  game is won ($13DD: $887C holds the player still). Then $67F4, level 4's level end:
  tune 2, +1000, $A0DD: the player sprite shows Metalisis (pose $36, x $135) and
  Hammerfist (pose $15, x $221) on line $71 by turns every 4 frames, so both stand
  there; 200 frames, tune 1, on until fire is pressed ($4D bit 4: presses, $691F);
  then the closing lines as on every level (game.gd `_parting_tick`), then the high
  scores ($8204, parked: the port goes back to the title).
- The entrance list now also covers objects' respawn entrances (level 4 has 28).
- Object groups live at $02C0 in the memory image (actor code reads them).
- GitHub (done 2026-10-27): https://github.com/G0nz0uk/hammerfist-port, PRIVATE (it
  holds data from the original game; never make it public). Remote `origin`; main,
  v1-dev and v2 track it. LICENSE: all rights reserved (the game's data belongs to its owners). README.md has setup and the
  pull/push/merge routine. Push at the end of every session.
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
- tools/vice_run.py starts VICE, gets level 1 into play and records player
  (and with --actors the actor table) every frame for a scripted input, over a
  single monitor connection (VICE's monitor stalls if a client reconnects).
  tools/vice_mon.py sends one-off monitor commands.
- Godot side of the same test: `game.tscn -- --input=<json> --trace=<out>
  --start=x,y,facing,char,phase --screen=N [--shots=<dir>] [--debug]`.
