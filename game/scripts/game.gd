class_name Game
extends Node2D
## Plays a level: the screen's tile map, the status bar and the player, ticked at 50 Hz
## like the C64. Keyboard: arrows or WASD to move, Space / Ctrl / Z for fire.
## Joypad: d-pad or left stick, A / X for fire. Up (no fire) swaps Hammerfist and Metalisis.
## F1 changes the sound (music / effects / off, as on the C64), F2 shows the collision
## lines, Esc goes back to the title screen. Dev keys: F9 unlimited energy and ammo,
## Page Up / Page Down the previous / next screen, Home completes the screen's goal.

const TITLE_SCENE := "res://title.tscn"
const STICK_DEAD_ZONE := 0.5

## Where the level viewer asked to start (Enter on a screen there).
static var start_level := 0
static var start_screen := -1
## The name YCY in the high scores pokes BNE into $98C1: F3 then also goes on to the
## next entrance (the game's own skip key). Kept until the game is closed.
static var cheat_f3 := false
## The score a level ends with, for the next ($6676 copies $0B-$0D to $08-$0A; the next
## level's start copies it back, $6388 on level 2). The energies start full ($C0) again.
static var carried_score := 0
## Test switches that set up where a run starts apply to its first level only: a scripted
## run goes on into the next level as the game does (its input, shots and trace carry on).
static var _first_load := true
static var _carried_frame := 0
static var _carried_trace: Array = []
const FIRST_ONLY := ["level", "start", "screen", "entrance", "destroy", "smash", "fire", "weapon",
	"md-park", "wreck-engine", "open-door", "energy", "score", "kill-at", "hurt-at", "wreck-all",
	"goto", "dump-mem", "poke"]

var level: LevelData
var screen := 0
var debug_lines := false

@onready var map: TileMapLayer = $Map
@onready var player: Player = $Player
@onready var actors: Actors = $Actors
@onready var status: StatusBar = $Status
@onready var state: LevelState = $LevelState
@onready var dev_label: Label = $DevLabel
@onready var label: Label = $Label
@onready var lines: Node2D = $Lines
var foreground := Foreground.new()     # v2: pillars in front of the sprites
var debris := Debris.new()             # v2: shards of what gets smashed
var blasts := Blasts.new()             # v2: explosions, in place of the C64's white puffs
var displays := Displays.new()         # v2: computer screens that show something
var water := Water.new()               # v2: the ocean outside the windows
var sky := NightSky.new()                   # v2: night skies
var shade := Shade.new()               # v2: the scenery's shading patterns blended (O key)
var ground := Ground.new()             # v2: grass and bare ground outdoors
var lifts := Lifts.new()               # v2: the lifts drawn anew, sliding smoothly
var tile_tweens := TileTweens.new()     # v2: in-betweens for the other animated tiles
var hires := Hires.new()               # v2: finer, smoother scenery (the plant monster)
var lair := Lair.new()                 # v2: the boss's hall, eyes and glass dome
var arcs := Arcs.new()                 # v2: electric arcs
var lights := Lights.new()             # v2: shadows under the sprites, glows over them


func _ready() -> void:
	Engine.physics_ticks_per_second = 50
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--level=") and _first_load:
			start_level = int(arg.get_slice("=", 1)) - 1
	var name: String = LevelData.names()[start_level]
	level = LevelData.load_level(name)
	player.sprites = C64Sprites.load_level(name)
	player.exit_zone.connect(_on_exit)
	player.out_of_energy.connect(_on_out_of_energy)
	state.level_complete.connect(_level_done)
	var mem := Memory.load_level(name)
	state.setup(level, mem, player, actors, map)
	actors.setup(level, mem, player.sprites, player)
	actors.state = state
	status.setup(mem, player)
	state.status = status
	player.status = status
	player.actors = actors
	player.state = state
	lifts.state = state
	lifts.player = player
	lines.draw.connect(_draw_lines)
	add_child(foreground)
	move_child(foreground, actors.get_index() + 1)
	foreground.setup(level)
	add_child(shade)
	move_child(shade, map.get_index() + 1)
	add_child(ground)
	move_child(ground, shade.get_index() + 1)
	ground.setup(level)
	shade.setup(level)
	ground.covers = hires.covers
	ground.recoloured = state.recoloured
	state.v2_hires = hires.covers
	state.v2_plain = shade.fills
	state.v2_walls = debris.has_walls
	state.v2_plained = shade.plained_at
	state.v2_prop = debris.prop_at
	foreground.atlas = shade.plain_texture
	add_child(ground.grass)
	add_child(lifts)
	move_child(lifts, ground.get_index() + 1)
	add_child(sky)
	move_child(sky, lifts.get_index() + 1)
	sky.setup(level)
	add_child(hires)
	move_child(hires, sky.get_index() + 1)
	hires.setup(level)
	add_child(tile_tweens)                     # just over the tiles (and Shade)
	move_child(tile_tweens, shade.get_index() + 1)
	tile_tweens.hires = hires
	tile_tweens.setup(level)
	add_child(lair)
	move_child(lair, ground.get_index() + 1)
	add_child(lair.front)
	move_child(lair.front, hires.get_index() + 1)
	lair.setup(level)
	lair.player = player
	add_child(water)
	move_child(water, hires.get_index() + 1)
	add_child(water.frame)
	move_child(water.frame, water.get_index() + 1)
	water.setup(level)
	add_child(displays)
	move_child(displays, water.get_index() + 1)
	displays.setup(level, actors.mem)
	add_child(arcs)
	move_child(arcs, displays.get_index() + 1)
	arcs.setup(level)
	add_child(lights.shadows)
	move_child(lights.shadows, arcs.get_index() + 1)
	add_child(debris)
	move_child(debris, foreground.get_index() + 1)
	add_child(debris.back)
	add_child(debris.under)                    # props: over the tiles, under the lifts and
	# sprites (LevelState's copy of the foreground takes their colours: Debris.prop_at)
	move_child(debris.under, lifts.get_index())
	add_child(debris.walls)                    # the walls redrawn (placed under the sprites below)
	add_child(state.fg_under)
	add_child(state.fg_copy)                   # the screen copied for LevelState's foreground
	move_child(debris.back, lights.shadows.get_index() + 1)
	add_child(lights)
	move_child(lights, debris.get_index() + 1)
	add_child(blasts)
	move_child(blasts, debris.get_index() + 1)
	blasts.debris = debris
	debris.blasts = blasts
	player.blasts = blasts
	blasts.underwater = water.in_sea
	# drawn over the sprites, which are at z 1 (z 0 behind the scenery)
	for n in [foreground, debris, blasts, lights]:
		n.z_index = 1
	lights.setup(level, player, actors)
	add_child(lights.gloom)
	lights.sky_mask = func() -> Texture2D: return sky.mask
	# glass: the computer screens, and the windows on the ocean
	debris.glass = func(p: Vector2) -> bool: return displays.is_glass(p) or water.is_window(p)
	debris.map = map
	debris.open_sea = func(p: Vector2) -> bool: return ground.outdoors(p) and water.is_window(p)
	debris.outdoors = ground.outdoors
	debris.sea_mask = water.mask
	debris.electric = func(p: Vector2) -> bool:
		return displays.is_glass(p) or lights.near_lamp(p, 6) or arcs.near_equipment(p, 10)
	debris.sparks_only = func(p: Vector2) -> bool:
		return lights.near_lamp(p, 6) and not displays.is_glass(p) and not arcs.near_equipment(p, 10)
	actors.debris = debris
	actors.blasts = blasts
	var v2_screens: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://v2/screens.json")).get(level.name, {})
	debris.organic = v2_screens.get("organic", []).map(func(v): return int(v))
	debris.monsters = v2_screens.get("hires", []).map(func(v): return int(v))
	debris.level_name = level.name
	var grime: Dictionary = v2_screens.get("grime", {})
	for k in grime:                            # behind the monster: map cells
		var b: Array = grime[k]
		debris.monster[int(k)] = Rect2(b[0] * 32, b[1] * 32, (b[2] - b[0]) * 32, (b[3] - b[1]) * 32)
	for k in v2_screens.get("brown_grime", []):  # the whole screen's brown walls (owner)
		debris.monster[int(k)] = Rect2(0, 0, 320, 160)
		debris.brown_only.append(int(k))
	debris.panels = v2_screens.get("panels", []).map(func(v): return int(v))
	if v2_screens.has("rust"):                 # rusted panel walls (tools/v2/rust_walls.py)
		var all_made: Dictionary = JSON.parse_string(
			FileAccess.get_file_as_string("res://v2/rust/rust.json"))
		var made: Dictionary = all_made.get(level.name, {})
		var strict: Array = all_made.get("_strict", {}).get(level.name, [])
		for k in made:
			debris.rust[int(k)] = [load("res://v2/rust/%s_%s.png" % [level.name, k]), made[k],
				strict.has(float(k)) or strict.has(int(k))]
	if FileAccess.file_exists("res://v2/props/props.json"):   # props redrawn (tools/v2/props.py)
		var drawn: Dictionary = JSON.parse_string(
			FileAccess.get_file_as_string("res://v2/props/props.json")).get(level.name, {})
		for k in drawn:
			debris.props[int(k)] = [load("res://v2/props/%s_%s.png" % [level.name, k]), drawn[k], true]
	var glows: Dictionary = v2_screens.get("city_glow", {})
	for k in glows:                            # light pollution from the city on the sky
		sky.city_glow[int(k)] = glows[k]
	var nights: Dictionary = v2_screens.get("night", {})
	for k in nights:                           # night screens: the scenery tinted darker
		var c: Array = nights[k]
		lights.night[int(k)] = Color(c[0], c[1], c[2])
	debris.green_floors = v2_screens.get("green_floors", []).map(func(v): return int(v))
	var decks: Dictionary = v2_screens.get("floors", {})
	for k in decks:
		debris.decks[int(k)] = decks[k]
	for k in v2_screens.get("weathered", []):    # concrete stained by the weather (owner)
		debris.monster[int(k)] = Rect2(0, 0, 320, 160)
		debris.weathered.append(int(k))
	var burns: Dictionary = v2_screens.get("flammable", {})
	for k in burns:
		debris.flammable[int(k)] = burns[k]
	var machines: Dictionary = v2_screens.get("machinery", {})
	for k in machines:
		debris.machinery[int(k)] = machines[k]
	player.struck.connect(debris.machine_struck)
	player.shot_at.connect(debris.shot_at)
	arcs.debris = debris
	sky.plain = arcs.plain_of
	arcs.map = map
	player.struck.connect(arcs.struck)
	lights.dark = arcs.is_dark
	lights.not_lamp = arcs.is_arc_tile
	player.underside = arcs.underside
	player.wall_struck.connect(func(at: Vector2i):
		debris.dent(Vector2(at.x - 280, at.y - 51) + Vector2(map.position.x, 0)))
	player.wall_butted.connect(func(at: Vector2i):
		var p := Vector2(at.x - 280, at.y - 51) + Vector2(map.position.x, 0)
		# just under a window's frame: the crack goes on the glass
		for dy in 12:
			if water.is_window(p + Vector2(0, dy)):
				p.y += dy + 3
				break
		debris.crack(p))
	state.tiles_broken.connect(func(changes): debris.burst(map, changes))
	if start_screen > 0:
		# from the viewer: in by the screen's first entrance, as Page Up / Page Down do
		_enter_screen(start_screen)
		player.x = 400                         # (stays if the screen has no entrance)
		player.y = 100
		_skip_screen(0)
	else:                                      # (screen 0 from the viewer too)
		_go_to_entrance(0)
		player.riding = true                   # $69C7: beamed in at the level start


	_show_dev_flags()
	Sound.on_title = false
	Sound.forced_effects = false
	Sound.forced_music = false
	Sound.music("game")
	player.score = carried_score            # $6388: the last level's (0 from the title)
	status.shown_score = carried_score      # ($11-$13 too: no counting up)
	carried_score = 0
	_parse_test_args()
	# v2: the screens and arcs go over LevelState's copy of the C64's foreground pixels
	# (added deferred, for sprites behind the scenery), or it covers them with the C64's
	# picture (the tape reels on level 1 screen 1); sprites in front stay above (z 1)
	(func():
		# (and the wall's cracks, stains and soot over the windows and screens: glass cracks)
		for n in [sky, ground.grass, water, water.frame, displays, arcs, debris.back, lair.front, lights.gloom]:
			n.get_parent().move_child(n, -1)
		_place_walls()
		# and the collision lines (F2) and the labels over all of it
		for n in [lines, $DevLabel, $Label]:
			n.get_parent().move_child(n, -1)).call_deferred()


## Test mode: `-- --input=<json [[frames, joy], ...]> --trace=<out.json> --start=x,y,facing,char,phase
## --shots=<dir>` replays joystick input, logs the player every frame and quits at the end.
var _script: Array = []
var _trace_path := ""
var _shots := ""
## md: --map-log=path: the map tiles on screen at every shot (for the Mega Drive's v2 tiles)
var _map_log_path := ""
var _arc_log_path := ""
var _map_log: Array = []
var _shot_every := 10
var _smash := []                       # test: [handler arg, frame] - break it then
var _destroy := []                     # test: [group, frame] - destroy the group then
var _dump_mem := []                    # md test: [frame, path] - save the 64 KB memory then
var _fire := []                        # test: [x, y, size, frame] - a fire there then
var _trace: Array = []
var _frame := 0
var _kill_at := -1                     # test: every actor dies every this many frames
var _hurt_at := -1                     # test: every actor takes a blow every this many frames
var _wreck_all := false                # test: smash everything on the screen at frame 30
var _goto := []                        # test: [entrance, frame] - go there then (a screen change)
var _profile := false                  # test: time each part of the frame, print it at the end
var _prof := {}                        # name -> [total usec, worst usec]
var _prof_t := 0
var _prof_frame := 0


## --profile: the time since the last mark goes to `name` ("" just starts the clock).
func _mark(name: String) -> void:
	if not _profile or _frame < 50:      # (not the first second: loading, the first screen)
		return
	var t := Time.get_ticks_usec()
	if name != "":
		var e: Array = _prof.get(name, [0, 0, 0])
		e[0] += t - _prof_t
		e[1] = maxi(e[1], t - _prof_t)
		if t - _prof_t > 8000:
			e[2] += 1                   # frames over 8 ms
		_prof[name] = e
	_prof_t = t
	if name == "":                     # once a frame: the real time between frames, the render
		if _prof_frame > 0:
			var e0: Array = _prof.get("(wall)", [0, 0, 0])
			e0[0] += t - _prof_frame
			e0[1] = maxi(e0[1], t - _prof_frame)
			if t - _prof_frame > 25000:
				e0[2] += 1              # frames late
			_prof["(wall)"] = e0
		_prof_frame = t
		var rid := get_viewport().get_viewport_rid()
		RenderingServer.viewport_set_measure_render_time(rid, true)
		for k in [["(render cpu)", RenderingServer.viewport_get_measured_render_time_cpu(rid) * 1000.0],
				["(render gpu)", RenderingServer.viewport_get_measured_render_time_gpu(rid) * 1000.0]]:
			var e: Array = _prof.get(k[0], [0, 0, 0])
			e[0] += int(k[1])
			e[1] = maxi(e[1], int(k[1]))
			_prof[k[0]] = e


func _print_profile() -> void:
	var names := _prof.keys()
	names.sort_custom(func(a, b): return _prof[a][0] > _prof[b][0])
	var n := maxi(1, _frame - 50)
	print("profile over %d frames (ms per frame: mean, worst, frames over 8 ms / wall over 25):" % n)
	for k in names:
		print("  %-16s %6.2f %6.2f %4d" % [k, _prof[k][0] / 1000.0 / n, _prof[k][1] / 1000.0, _prof[k][2]])
	print("  draw: %d objects, %d primitives, %d draw calls (last frame)" % [
		Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])


func _parse_test_args() -> void:
	var first := _first_load
	_first_load = false
	if not first:
		_frame = _carried_frame
		_trace = _carried_trace
	for arg in OS.get_cmdline_user_args():
		var kv: PackedStringArray = arg.trim_prefix("--").split("=", true, 1)
		if not first and kv[0] in FIRST_ONLY:
			continue
		match kv[0]:
			"input":
				_script = JSON.parse_string(FileAccess.get_file_as_string(kv[1]))
				seed(1)                        # replays come out the same every run
				PlayRng.rng.seed = 1
			"trace":
				_trace_path = kv[1]
			"map-log":
				_map_log_path = kv[1]
			"shots":
				_shots = kv[1]
				DirAccess.make_dir_recursive_absolute(_shots)
			"start":
				var v := Array(kv[1].split(",")).map(func(s): return int(s))
				player.x = v[0]
				player.y = v[1]
				player.facing = v[2]
				player.character = v[3]
				player.phase = v[4]
				player.riding = false
			"screen":
				_enter_screen(int(kv[1]))
			"entrance":
				_go_to_entrance(int(kv[1]))
				player.riding = false
			"debug":
				debug_lines = true
			"destroy":
				_destroy = Array(kv[1].split("@")).map(func(v): return int(v))
			"smash":
				_smash = Array(kv[1].split("@")).map(func(v): return int(v))
			"fire":
				var fv: PackedStringArray = kv[1].split("@")
				_fire = Array(fv[0].split(",")).map(func(v): return float(v)) + [int(fv[1])]
			"water-shades":
				Water.shades = int(kv[1])
			"shade-shades":
				Shade.shades = int(kv[1])
			"shot-every":
				_shot_every = maxi(1, int(kv[1]))
			"smooth":
				Smooth.enabled = kv[1] != "0"
			"weapon":
				player.weapon = int(kv[1])
			"no-actors":
				actors.enabled = false
			"no-glow":                         # md: capture v2 scenery without its lamps' glow
				lights._glow.visible = false
			"md-park":                         # md: --md-park=X,Y (after --screen): the hidden
				# player moved off every edge and exit zone, so the screen stays (capture tools;
				# level 3 screen 1: he left at once from where the level start put him)
				var pv: PackedStringArray = kv[1].split(",")
				player.x = int(pv[0])
				player.y = int(pv[1])
				player.position = Vector2(player.x - 280, player.y - 51)
				player.visible = false         # (level 4's start shows him rising: not in the shots)
			"md-capture":                      # md: arcs only rub out the C64's (no bolts,
				Arcs.md_capture = true         # pulses, flash or glow: the ROM draws its own)
			"water-mask":                      # md: save the water mask (Water._apply)
				Water.md_mask_path = kv[1]
			"wreck-engine":                    # md: this screen's engine starts wrecked
				arcs.md_wreck(int(kv[1]))
			"arc-log":                         # md: each arc tile's bolts, written on quit
				_arc_log_path = kv[1]
			"open-door":
				state.open_door(int(kv[1]))
				state.door_timer(int(kv[1]))
			"energy":
				player.energy = Array(kv[1].split(",")).map(func(s): return int(s))
			"score":
				player.score = int(kv[1])
				status.shown_score = player.score
			"kill-at":
				_kill_at = int(kv[1])
			"hurt-at":
				_hurt_at = int(kv[1])
			"wreck-all":
				_wreck_all = true
			"goto":
				_goto = Array(kv[1].split("@")).map(func(v): return int(v))
			"profile":
				_profile = true
			"dump-mem":                        # md: --dump-mem=FRAME,PATH (after that frame)
				var dv: PackedStringArray = kv[1].split(",")
				_dump_mem = [int(dv[0]), dv[1]]
			"poke":
				var av: PackedStringArray = kv[1].split(",")
				actors.mem.put(av[0].hex_to_int(), av[1].hex_to_int())


func _actor_trace(a: Actors.Actor) -> Variant:
	return null if a == null else {"x": a.x, "y": a.y, "state": a.state, "hp": a.hp, "face": a.facing, "ai": "%04X" % a.ai_routine, "anim": "%04X" % a.anim, "init": "%04X" % a.init_routine, "rec": "%04X" % a.rec, "pose": "%04X" % a.mem.word(a.anim + a.anim_i), "fr": a.mem.byte(a.mem.word(a.anim + a.anim_i) + 1)}


func _scripted_joystick() -> int:
	var f := _frame
	for entry in _script:
		if f < int(entry[0]):
			return int(entry[1])
		f -= int(entry[0])
	return -1


func _physics_process(_delta: float) -> void:
	var j := _joystick()
	if not _script.is_empty():
		j = _scripted_joystick()
		if j < 0:
			if _trace_path:
				FileAccess.open(_trace_path, FileAccess.WRITE).store_string(JSON.stringify(_trace))
			if _map_log_path:
				FileAccess.open(_map_log_path, FileAccess.WRITE).store_string(JSON.stringify(_map_log))
			if _arc_log_path:
				FileAccess.open(_arc_log_path, FileAccess.WRITE).store_string(JSON.stringify(arcs.md_log()))
			if _profile:
				_print_profile()
			get_tree().quit()
			return
	if not _hs.is_empty():
		_high_scores_tick(j)
		status.tick()
		if _shots and _frame % 10 == 0:
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(_shots.path_join("f%04d.png" % _frame))
		_frame += 1
		return
	if not _end.is_empty():
		_end_tick(j)
		status.tick()
		if _shots and _frame % _shot_every == 0:
			# no waiting for the draw: a hidden window never draws, which would stall the replay
			get_viewport().get_texture().get_image().save_png(_shots.path_join("f%04d.png" % _frame))
		_frame += 1
		return
	if _dying != -1:
		_death_tick()
		status.tick()
		if _shots and _frame % 4 == 0:
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(_shots.path_join("f%04d.png" % _frame))
		_frame += 1
		return
	if _kill_at > 0 and _frame % _kill_at == _kill_at - 1:
		for a in actors.actors:
			if a and a.state & 0x80 == 0 and a.hp != 0xFF:
				actors._hurt(a, 0x3F, Rect2i())
	if _hurt_at > 0 and _frame % _hurt_at == _hurt_at - 1:
		for a in actors.actors:
			if a and a.state & 0x80 == 0 and a.hp != 0xFF:
				actors._hurt(a, 1, Rect2i(a.left, a.top + 4, 6, 6))
	_mark("")
	player.tick(j)
	_mark("player.tick")
	actors.tick()
	_mark("actors.tick")
	state.tick()
	_mark("state.tick")
	status.tick()
	_mark("status.tick")
	foreground.sync(map)
	_mark("foreground.sync")
	debris.floors = level.screen(screen).walls.floors   # live: doors and lifts move them
	debris.field = Rect2(map.position, Vector2(320, 160))
	debris.sea_origin = water.global_position
	debris.tick()
	_mark("debris.tick")
	blasts.tick()
	_mark("blasts.tick")
	shade.tick(map, screen)
	_mark("shade.tick")
	lifts.tick(map)
	_mark("lifts.tick")
	ground.tick(map, screen)
	_mark("ground.tick")
	sky.tick(map, screen)
	_mark("sky.tick")
	hires.tick(map, screen)
	_mark("hires.tick")
	tile_tweens.tick(map, screen)
	_mark("tile_tweens.tick")
	water.tick(map, screen)
	_mark("water.tick")
	displays.floors = debris.floors
	displays.tick(map)
	_mark("displays.tick")
	lair.tick(map, screen)
	_mark("lair.tick")
	arcs.tick(map, screen)
	_mark("arcs.tick")
	lights.floors = debris.floors
	lights.tick(map, screen)
	_mark("lights.tick")
	if not _dump_mem.is_empty() and _frame == _dump_mem[0]:
		var f := FileAccess.open(_dump_mem[1], FileAccess.WRITE)
		f.store_buffer(actors.mem.bytes)
		f.close()
	if not _destroy.is_empty() and _frame == _destroy[1]:
		state.destroy_group(_destroy[0])
	if not _goto.is_empty() and _frame == _goto[1]:
		player.action = Player.Act.NONE
		player.riding = false
		_go_to_entrance(_goto[0])
	if _frame == 30 and _wreck_all:            # test: every group on the screen smashed
		for g in 8:
			state.destroy_group(g)
	if not _fire.is_empty() and _frame == _fire[3]:
		debris.ignite(Vector2(_fire[0], _fire[1]), _fire[2])
	if not _smash.is_empty() and _frame == _smash[1]:
		for k in 8:                        # hit it until it breaks
			state._breakable(_smash[0], 0xFF)
	if not _script.is_empty():
		_trace.append({"f": _frame, "in": j, "x": player.x, "y": player.y, "pose": player.view.pose,
			"act": player.action, "st": player.step, "face": player.facing, "ph": player.phase,
			"char": player.character, "morph": player.morph, "dly": player.delay,
			"screen": screen, "progress": actors.mem.byte(0x0194 + screen), "door": actors.mem.byte(0xBC32),
			"doors": range(state.first_door, state.end_door).map(func(i): return actors.mem.byte(0x1240 + i)),
			"energy": player.energy.duplicate(),
			"actors": actors.actors.map(_actor_trace)})
		if _shots and _frame % _shot_every == 0:
			# no waiting for the draw: a hidden window never draws, which would stall the replay
			get_viewport().get_texture().get_image().save_png(_shots.path_join("f%04d.png" % _frame))
			if _map_log_path:
				var cols := int(level.data.atlas_columns)
				var ids := []
				for row in 5:
					for col in 10:
						var a := map.get_cell_atlas_coords(Vector2i(col, row))
						ids.append(a.y * cols + a.x)
				_map_log.append({"f": _frame, "screen": screen, "tiles": ids})
	_frame += 1
	label.text = "%s screen %d  x %d y %d  pose %d  %s  progress %d" % [level.name, screen + 1,
		player.x, player.y, player.view.pose,
		"Hammerfist" if player.character == Player.HAMMERFIST else "Metalisis",
		actors.mem.byte(0x0194 + screen)]
	label.visible = debug_lines


## v2: the walls redrawn (Debris.walls: rust, panels, grime, tread) go just under the
## sprites: over the scenery, but under a sprite behind the scenery in one of the screen's
## boxes, which only LevelState's copy of the C64's foreground covers (on top, they hid the
## player in level 4 screen 2's cage). On those screens Ground's grass layer (the C64's
## foreground colours drawn in front of the sprites) and a full copy of the foreground go
## under the walls, as they were under them before (order: grass, fg_under, walls, player);
## on Ground.slots screens the grass goes over the walls instead, all its metal (the panels'
## slots over the rust: owner). Elsewhere grass stays over the sprites.
func _place_walls() -> void:
	var walls := debris.has_walls(screen)
	var slots := walls and screen in ground.slots
	(ground.grass.material as ShaderMaterial).set_shader_parameter("all_metal", slots)
	# (each taken out first: move_child counts the index after taking it out, so moving
	# one already just under the player put it over the player on the next screen)
	# (fg_copy last: the screen copied just before the sprites, everything else in it)
	var order: Array = [state.fg_under, debris.walls, state.fg_copy]
	if walls:
		order = [state.fg_under, debris.walls, ground.grass, state.fg_copy] if slots \
			else [ground.grass, state.fg_under, debris.walls, state.fg_copy]
	for n in order:
		move_child(n, -1)
		move_child(n, player.get_index())
	if not walls:
		move_child(ground.grass, -1)
		move_child(ground.grass, sky.get_index() + 1)


## Current input as a $DC00 joystick byte (bits clear while pressed).
func _joystick() -> int:
	var j := 0xFF
	var stick := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down", STICK_DEAD_ZONE)
	var any_pad := Input.get_connected_joypads().size() > 0
	if Input.is_action_pressed("ui_up") or _key(KEY_W) or stick.y < -STICK_DEAD_ZONE:
		j &= ~Player.UP
	if Input.is_action_pressed("ui_down") or _key(KEY_S) or stick.y > STICK_DEAD_ZONE:
		j &= ~Player.DOWN
	if Input.is_action_pressed("ui_left") or _key(KEY_A) or stick.x < -STICK_DEAD_ZONE:
		j &= ~Player.JLEFT
	if Input.is_action_pressed("ui_right") or _key(KEY_D) or stick.x > STICK_DEAD_ZONE:
		j &= ~Player.JRIGHT
	var fire := _key(KEY_SPACE) or _key(KEY_CTRL) or _key(KEY_Z)
	if any_pad:
		for pad in Input.get_connected_joypads():
			fire = fire or Input.is_joy_button_pressed(pad, JOY_BUTTON_A)   # A only
			var ax := Input.get_joy_axis(pad, JOY_AXIS_LEFT_X)
			var ay := Input.get_joy_axis(pad, JOY_AXIS_LEFT_Y)
			if ax < -STICK_DEAD_ZONE: j &= ~Player.JLEFT
			if ax > STICK_DEAD_ZONE: j &= ~Player.JRIGHT
			if ay < -STICK_DEAD_ZONE: j &= ~Player.UP
			if ay > STICK_DEAD_ZONE: j &= ~Player.DOWN
	if fire:
		j &= ~Player.FIRE
	return j


func _key(k: Key) -> bool:
	return Input.is_physical_key_pressed(k)


func _enter_screen(n: int) -> void:
	screen = n
	level.fill(map, n)
	debris.clear()
	blasts.clear()
	debris.screen = n
	if debris.walls.is_inside_tree():
		_place_walls()
	state.enter_screen(n)
	player.screen = level.screen(n)
	actors.enter_screen(n)
	lines.queue_redraw()


func _go_to_entrance(n: int) -> void:
	if state.ending:
		state.finish_level()                   # $AFF5: leaving while the level ends
		return
	# $AFF5: CMP #exit - the level's last exit ($25, $16, $28, $1C for levels 1-4)
	if n == actors.mem.byte(level.at(0xAFF5) + 6) or n >= level.data.entrances.size():
		state.finish_level()
		return
	var e: Dictionary = level.data.entrances[n]
	state.entrance = n                         # $A7A2
	_enter_screen(int(e.screen))
	player.x = int(e.x)
	player.y = int(e.y)


## Dev: jump to the first entrance of the next (or previous) screen, keeping what the
## level has done so far.
func _skip_screen(step: int) -> void:
	var target := posmod(screen + step, level.screen_count())
	for i in level.data.entrances.size():
		if int(level.data.entrances[i].screen) == target:
			player.action = Player.Act.NONE
			player.riding = false
			_go_to_entrance(i)
			return


## $6660: the level is over. The play area is cleared, the end tune plays, the score
## gets 1000 and the level's closing lines are typed in ("EXITING ... NOW LOADING");
## 250 frames after the score has caught up, the next level loads.
const END_HOLD := 250
const TYPE_FRAMES := 2                  # $1CF0: a character every 2 frames
var _end := {}


func _level_done() -> void:
	if not _end.is_empty():
		return
	_end = {"chars": [], "typed": 0, "clock": 0, "hold": -1}
	for line in _closing_lines():
		var cell: int = line[1]
		for code in line[2]:
			_end.chars.append([cell, code, line[0]])
			cell += 1
		_end.chars.append([-1, 0, 0])           # the terminator waits too
	var last := start_level + 1 >= LevelData.names().size()
	Sound.forced_music = true               # $13B3 | 1
	# $8740: tune 3, the end of a level; the game's last screen has tune 2
	Sound.music("game" if last else "level_end")
	player.add_score(1000)                  # $178F: A = 0, Y = $10
	if last:
		# $A0DD: first Hammerfist and Metalisis part, on the screen as it is
		_end.parting = 0
		for n in [actors, lines, player.shot_view]:
			n.visible = false
		player.view.visible = true
	else:
		_clear_play_area()


## $1FDC: sprites off and the play area cleared for the closing lines.
func _clear_play_area() -> void:
	for n in [map, player, actors, state, lines]:
		n.visible = false
	var back := ColorRect.new()
	back.color = C64Sprites.PALETTE[0]
	back.position = Vector2(0, 40)
	back.size = Vector2(320, 160)
	back.z_index = 2                        # v2: over the foreground, debris and lights
	add_child(back)
	_end.node = back


## $A0DD / $A109: the player sprite shows Hammerfist and Metalisis by turns, 4 frames
## each, standing apart (so both are seen); after 200 frames tune 1 plays, and they
## stay until fire is pressed ($4D bit 4, set by a press).
const PART_X := [0x135, 0x221]          # $A12B / $A12D
const PART_Y := 0x71                    # $A12F
const PART_POSE := [0x36, 0x15]         # $A131
const PART_FRAMES := 200                # $13DD = $C8


func _parting_tick(fire: bool) -> void:
	var i: int = (_end.clock >> 2) & 1
	player.x = PART_X[i]
	player.y = PART_Y
	player.position = Vector2(player.x - 280, player.y - 51)
	player.view.pose = PART_POSE[i]
	_end.parting += 1
	if _end.parting == PART_FRAMES:
		Sound.music("title")                # $8785: A = 1
		_end.fire_down = fire               # a press counts, not a held button
	elif _end.parting > PART_FRAMES:
		if fire and not _end.fire_down:
			_end.erase("parting")
			_clear_play_area()
		_end.fire_down = fire


## The closing lines in the level's code: after JSR $1FDC (sprites off, screen cleared),
## LDA #colour / JSR $1CF0 / screen offset / text / 0, as many as there are. GAME OVER
## ($A06F) is the block followed by LDX #$64.
func _closing_lines(game_over := false) -> Array:
	var b: PackedByteArray = actors.mem.bytes
	var i := 0x3400
	while true:
		i = b.find(0x20, i + 1)
		if i < 0:
			return []
		if b[i + 1] != 0xDC or b[i + 2] != 0x1F or b[i + 3] != 0xA9:
			continue
		var out := []
		var a := i + 3
		while b[a] == 0xA9 and b[a + 2] == 0x20 and b[a + 3] == 0xF0 and b[a + 4] == 0x1C:
			var codes := []
			var e := a + 7
			while b[e] != 0:
				codes.append(HighScores.screen_code(b[e]))
				e += 1
			out.append([b[a + 1], b[a + 5] | b[a + 6] << 8, codes])
			a = e + 1
		if not out.is_empty() and game_over == (b[a] == 0xA2 and b[a + 1] == 0x64):
			return out
	return []


func _end_tick(joy: int) -> void:
	_end.clock += 1
	if _end.has("parting"):
		_parting_tick(joy & Player.FIRE == 0)
		return
	if _end.typed < _end.chars.size():
		if _end.clock % TYPE_FRAMES == 0:
			var c: Array = _end.chars[_end.typed]
			_end.typed += 1
			if c[0] >= 0 and c[1] != 0:
				var sp := Sprite2D.new()
				sp.centered = false
				sp.position = Vector2((c[0] % 40) * 8, (c[0] / 40) * 8)
				sp.texture = HighScores.char_texture(actors.mem, c[1], c[2])
				_end.node.add_child(sp)
		return
	if _end.hold < 0:
		status.shown_score = player.score      # $1731 in a tight loop: it catches up at once
		_end.hold = 0
	_end.hold += 1
	if _end.has("game_over"):
		if _end.hold >= GAME_OVER_HOLD:
			_high_scores()
	elif _end.hold >= END_HOLD:
		_next_level()


## On to the next file, as "NOW LOADING" does.
func _next_level() -> void:
	if start_level + 1 < LevelData.names().size():
		start_level += 1
		carried_score = player.score          # $6676 (the 1000 points already added)
		_carried_frame = _frame
		_carried_trace = _trace
		start_screen = -1
		get_tree().reload_current_scene.call_deferred()
	else:
		_high_scores()                         # the game is won (level 4: JMP $8204)


## $8204 (level 1 $81FE): after GAME OVER or the game's end. A score that beats an entry
## of the table goes in ($8206) and is named: "O.K." and "MAKE YOUR MARK..." typed,
## the table under "HIGHEST SCORES" ($A358), then three letters, each starting where
## the last one was left: up / left the letter before, down / right the one after
## (A-Z and the dot, round), fire the next letter ($82CE, a step every 2 frames; up
## and down repeat while held, $82E3). The table then shows 32 steps (fire cuts it
## short) and the title comes back ($651B). The name YCY wakes up F3's skip ($8337).
const HS_TEXTS := [[0x151, "O[K[", 1], [0x19C, "MAKE YOUR MARK[[[", 1], HighScores.HEADING]
const HS_SHOW := 32                     # $8348: LDA #$20
var _hs := {}
var _hs_view: Node2D


func _high_scores() -> void:
	start_level = 0
	var row := HighScores.insert(player.score)
	if row < 0:
		get_tree().change_scene_to_file.call_deferred(TITLE_SCENE)
		return
	Sound.forced_music = true               # $13B3 | 1
	for c in _end.node.get_children():      # $17FB: everything under the status bar
		c.queue_free()
	_hs = {"row": row, "typed": 0, "clock": 0, "wait": 0, "n": -1, "pos": 0,
		"letter": 0x41, "edges": 0, "last": 0xFF, "show": -1}
	_hs_view = Node2D.new()
	_hs_view.z_index = 2
	add_child(_hs_view)
	_hs_view.draw.connect(_draw_high_scores)


func _high_scores_tick(joy: int) -> void:
	_hs.clock += 1
	_hs.edges |= ~joy & (joy ^ _hs.last) & 0x1F   # $676C: presses
	_hs.last = joy
	var chars := 0
	for t in HS_TEXTS:
		chars += t[1].length() + 1             # $1CF0 waits on the end byte too
	if _hs.typed < chars:
		if _hs.clock % TYPE_FRAMES == 0:
			_hs.typed += 1
			_hs_view.queue_redraw()
		return
	_hs.wait -= 1
	if _hs.wait > 0:
		return
	_hs.wait = 2                            # $1E40 with A = 2
	var e: int = _hs.edges
	_hs.edges = 0
	if _hs.show >= 0:
		_hs.show -= 1
		if _hs.show == 0 or e & Player.FIRE:
			get_tree().change_scene_to_file.call_deferred(TITLE_SCENE)
			return
	elif _hs.n >= 0:
		if e == 0:
			_hs.last |= Player.UP | Player.DOWN    # $82E3: held up / down count again
		if e & (Player.UP | Player.JLEFT):
			_hs.letter -= 1
			if _hs.letter < 0x41:
				_hs.letter += 0x1B
		if e & (Player.DOWN | Player.JRIGHT):
			_hs.letter += 1
			if _hs.letter >= 0x5C:
				_hs.letter -= 0x1B
		if e & Player.FIRE:
			_hs.pos += 1
		if _hs.pos == 3:
			if HighScores.table[_hs.row][1] == "YCY":
				cheat_f3 = true
			_hs.row = -1                       # $3201,X = 0: the line stops flashing
			_hs.show = HS_SHOW
			_hs.n = -1                         # $A379: $33 = 0
	if _hs.show < 0 and _hs.n >= 0:
		var entry: Array = HighScores.table[_hs.row]
		var name: String = entry[1]
		entry[1] = name.substr(0, _hs.pos) + char(_hs.letter) + name.substr(_hs.pos + 1)
	_hs.n += 1
	_hs_view.queue_redraw()


func _draw_high_scores() -> void:
	var left: int = _hs.typed
	for t in HS_TEXTS:
		HighScores.draw_text(_hs_view, actors.mem, t[0], t[1], t[2], left)
		left -= t[1].length() + 1
	if _hs.n >= 0:
		HighScores.draw_table(_hs_view, actors.mem, _hs.n, _hs.row)


## $98C3 (with the YCY poke): on to the next entrance, round to 0 before the level's
## last exit (the CMP # there), then F3's fists as always.
func _cheat_skip() -> void:
	var b := actors.mem.bytes
	var pat := PackedByteArray([0xA9, 0x43, 0xDD, 0x1B, 0x32, 0xD0, 0x05, 0xA9, 0xD0, 0x8D])
	var i := b.find(pat[0])
	while i >= 0 and b.slice(i, i + pat.size()) != pat:
		i = b.find(pat[0], i + 1)
	if i < 0:
		return
	var n := state.entrance + 1
	if n >= b[(b[i + 10] | b[i + 11] << 8) + 8]:
		n = 0
	player.action = Player.Act.NONE
	player.riding = false
	_go_to_entrance(n)


## v2's colour looks, the O key: [ocean colours, shading colours, note]. The second (a
## pixelated ocean with blended shading, the owner's pick of 2026-10-28) is the default.
## 128 and 256 keep the ocean at 64 (more would be a smooth gradient, no pixels left).
const LOOKS := [[6, 6, "C64 SHADING"], [6, 32, ""], [32, 32, "32 COLOURS"], [64, 64, "64 COLOURS"],
	[64, 128, "128 COLOURS"], [64, 256, "256 COLOURS"]]
var _look := 1


## A small corner note while a dev option is on.
## The pad's two shoulder buttons together (L1 + R1): unlimited energy, as F9.
func _both_shoulders(event: InputEventJoypadButton) -> bool:
	match event.button_index:
		JOY_BUTTON_LEFT_SHOULDER:
			return Input.is_joy_button_pressed(event.device, JOY_BUTTON_RIGHT_SHOULDER)
		JOY_BUTTON_RIGHT_SHOULDER:
			return Input.is_joy_button_pressed(event.device, JOY_BUTTON_LEFT_SHOULDER)
	return false


## Dev on the pad: Select held and `button` pressed.
func _pad_skip(event: InputEvent, button: JoyButton) -> bool:
	return event is InputEventJoypadButton and event.pressed and event.button_index == button 		and Input.is_joy_button_pressed(event.device, JOY_BUTTON_BACK)


func _show_dev_flags() -> void:
	var flags := []
	if Player.unlimited_energy:
		flags.append("UNLIMITED ENERGY AND AMMO - F9 / L1+R1")
	if not Smooth.enabled:
		flags.append("C64 LOOK - F6 / Y FOR V2")              # all of v2's look is off
	elif _look != 1:
		flags.append(LOOKS[_look][2] + " - O")
	dev_label.text = "  ".join(flags)


func _on_exit(entrance: int) -> void:
	var keep := player.action
	var keep_step := player.step
	_go_to_entrance(entrance)
	player.action = keep                   # a door keeps playing its walk-out
	player.step = keep_step


## $8167: both characters are spent. Play stops; the player sinks a line a frame while
## the figure is wiped from the feet up (row $33, 42 down to 0), the outline flashing
## ($8356) and effect $0E sounding each line. Once the score has caught up, GAME OVER
## ($A06F) is typed and held 100 frames, then the high scores.
const DEATH_FLASH := [0, 0, 0x0B, 0x0C, 0x0F, 0x0C, 0x0B, 0]
const GAME_OVER_HOLD := 100             # $A083: LDX #$64
var _dying := -1                        # $33


func _on_out_of_energy() -> void:
	if _dying < 0 and _end.is_empty():
		_dying = 2 * PlayerSprite.FRAME_H + 1   # (the rest of this frame's update still runs)


func _death_tick() -> void:
	if _dying > 2 * PlayerSprite.FRAME_H:
		_dying -= 1
		player.stand_to_die()
	if _dying >= 0:
		Sound.effect(Sound.SIREN)
		player.view.cut = _dying
		player.y += 1                      # INC $0315 / $0316
		player.position.y += 1
		player.view.outline_colour = DEATH_FLASH[_dying & 7]
		_dying -= 1
		if _dying < 0:
			_dying = -2                        # wiped: wait for the score
	elif status.shown_score == player.score:   # $81E4: the score counter catches up
		_end = {"chars": [], "typed": 0, "clock": 0, "hold": -1, "game_over": true}
		for line in _closing_lines(true):
			var cell: int = line[1]
			for code in line[2]:
				_end.chars.append([cell, code, line[0]])
				cell += 1
			_end.chars.append([-1, 0, 0])
		_clear_play_area()


## Collision lines in screen pixels: walls red/orange, floors green, ceilings blue, exits yellow.
func _draw_lines() -> void:
	if not debug_lines:
		return
	var s := level.screen(screen)
	var px := func(hx: int) -> float: return hx * 2 - 24
	var py := func(ry: int) -> float: return ry - 51
	for w in s.walls.left:
		lines.draw_line(Vector2(px.call(w[0]), py.call(w[1])), Vector2(px.call(w[0]), py.call(w[2])), Color.RED)
	for w in s.walls.right:
		lines.draw_line(Vector2(px.call(w[0]), py.call(w[1])), Vector2(px.call(w[0]), py.call(w[2])), Color.ORANGE)
	for f in s.walls.floors:
		lines.draw_line(Vector2(px.call(f[0]), py.call(f[1])), Vector2(px.call(f[2]), py.call(f[1])), Color.GREEN)
	for c in s.walls.ceilings:
		lines.draw_line(Vector2(px.call(c[0]), py.call(c[1])), Vector2(px.call(c[2]), py.call(c[1])), Color.CYAN)
	for z in s.zones:
		var r := Rect2(px.call(z.x[0]), py.call(z.y[0]), (z.x[1] - z.x[0]) * 2, z.y[1] - z.y[0])
		lines.draw_rect(r, Color.YELLOW if int(z.type) < 0x80 else Color.MAGENTA, false)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_tree().change_scene_to_file(TITLE_SCENE)
	elif event is InputEventKey and event.pressed and event.keycode == KEY_F2:
		debug_lines = not debug_lines
		lines.queue_redraw()
	elif (event is InputEventKey and event.pressed and event.keycode == KEY_F6) \
			or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_Y):
		Smooth.enabled = not Smooth.enabled    # v2: its whole look on / off (F6, or the pad's Y)
		_show_dev_flags()
	elif event is InputEventKey and event.pressed and event.keycode == KEY_O:
		# v2: the ocean and the scenery's shading in 6, 32 or 64 colours, to compare
		_look = (_look + 1) % LOOKS.size()
		Water.shades = LOOKS[_look][0]
		Shade.shades = LOOKS[_look][1]
		_show_dev_flags()
	elif (event is InputEventKey and event.pressed and event.keycode == KEY_F9) \
			or (event is InputEventJoypadButton and event.pressed and _both_shoulders(event)):
		Player.unlimited_energy = not Player.unlimited_energy
		if Player.unlimited_energy:
			player.ammo = 99
			player.power = 99
		_show_dev_flags()
	elif event is InputEventKey and event.pressed and event.keycode in [KEY_PAGEUP, KEY_PAGEDOWN]:
		_skip_screen(1 if event.keycode == KEY_PAGEDOWN else -1)
	elif _pad_skip(event, JOY_BUTTON_DPAD_RIGHT) or _pad_skip(event, JOY_BUTTON_DPAD_LEFT):
		# the pad: hold Select (the Deck's View button) and press left / right on the
		# D-pad: the previous / next screen, as Page Up / Page Down
		_skip_screen(1 if event.button_index == JOY_BUTTON_DPAD_RIGHT else -1)
	elif (event is InputEventKey and event.pressed and event.keycode == KEY_END) 			or _pad_skip(event, JOY_BUTTON_START):
		_level_done()                          # dev: Select + Start (or End): the level is over
	elif event is InputEventKey and event.pressed and event.keycode == KEY_HOME:
		state.add_progress(0xFF)               # dev: as if everything here were smashed
	elif event is InputEventKey and event.pressed:
		# the C64 keys ($98A6): F3 fists, F7 gun, F5 power punch
		match event.keycode:
			KEY_F3:
				if cheat_f3:
					_cheat_skip()
				player.weapon = 0
			KEY_F7:
				player.weapon = 1
			KEY_F5:
				player.weapon = 2
			KEY_SPACE:
				pass                       # Space is also fire here; facing the screen: 3 taps
			KEY_ENTER, KEY_KP_ENTER:
				player.face_screen()
