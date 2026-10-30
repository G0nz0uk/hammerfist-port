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
var displays := Displays.new()         # v2: computer screens that show something
var water := Water.new()               # v2: the ocean outside the windows
var sky := NightSky.new()                   # v2: night skies
var shade := Shade.new()               # v2: the scenery's shading patterns blended (O key)
var ground := Ground.new()             # v2: grass and bare ground outdoors
var lifts := Lifts.new()               # v2: the lifts drawn anew, sliding smoothly
var hires := Hires.new()               # v2: finer, smoother scenery (the plant monster)
var arcs := Arcs.new()                 # v2: electric arcs
var lights := Lights.new()             # v2: shadows under the sprites, glows over them


func _ready() -> void:
	Engine.physics_ticks_per_second = 50
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--level="):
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
	state.v2_plained = shade.plained_at
	foreground.atlas = shade.plained_texture
	add_child(ground.grass)
	add_child(lifts)
	move_child(lifts, ground.get_index() + 1)
	add_child(sky)
	move_child(sky, lifts.get_index() + 1)
	sky.setup(level)
	add_child(hires)
	move_child(hires, sky.get_index() + 1)
	hires.setup(level)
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
	move_child(debris.back, lights.shadows.get_index() + 1)
	add_child(lights)
	move_child(lights, debris.get_index() + 1)
	# drawn over the sprites, which are at z 1 (z 0 behind the scenery)
	for n in [foreground, debris, lights]:
		n.z_index = 1
	lights.setup(level, player, actors)
	# glass: the computer screens, and the windows on the ocean
	debris.glass = func(p: Vector2) -> bool: return displays.is_glass(p) or water.is_window(p)
	debris.map = map
	debris.open_sea = func(p: Vector2) -> bool: return ground.outdoors(p) and water.is_window(p)
	debris.outdoors = ground.outdoors
	debris.electric = func(p: Vector2) -> bool:
		return displays.is_glass(p) or lights.near_lamp(p, 6) or arcs.near_equipment(p, 10)
	debris.sparks_only = func(p: Vector2) -> bool:
		return lights.near_lamp(p, 6) and not displays.is_glass(p) and not arcs.near_equipment(p, 10)
	actors.debris = debris
	var v2_screens: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://v2/screens.json")).get(level.name, {})
	debris.organic = v2_screens.get("organic", []).map(func(v): return int(v))
	var grime: Dictionary = v2_screens.get("grime", {})
	for k in grime:                            # behind the monster: map cells
		var b: Array = grime[k]
		debris.monster[int(k)] = Rect2(b[0] * 32, b[1] * 32, (b[2] - b[0]) * 32, (b[3] - b[1]) * 32)
	var burns: Dictionary = v2_screens.get("flammable", {})
	for k in burns:
		debris.flammable[int(k)] = burns[k]
	player.shot_at.connect(debris.shot_at)
	arcs.debris = debris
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
	_parse_test_args()
	# v2: the screens and arcs go over LevelState's copy of the C64's foreground pixels
	# (added deferred, for sprites behind the scenery), or it covers them with the C64's
	# picture (the tape reels on level 1 screen 1); sprites in front stay above (z 1)
	(func():
		# (and the wall's cracks, stains and soot over the windows and screens: glass cracks)
		for n in [sky, ground.grass, water, water.frame, displays, arcs, debris.back]:
			n.get_parent().move_child(n, -1)
		# and the collision lines (F2) and the labels over all of it
		for n in [lines, $DevLabel, $Label]:
			n.get_parent().move_child(n, -1)).call_deferred()


## Test mode: `-- --input=<json [[frames, joy], ...]> --trace=<out.json> --start=x,y,facing,char,phase
## --shots=<dir>` replays joystick input, logs the player every frame and quits at the end.
var _script: Array = []
var _trace_path := ""
var _shots := ""
var _shot_every := 10
var _smash := []                       # test: [handler arg, frame] - break it then
var _destroy := []                     # test: [group, frame] - destroy the group then
var _fire := []                        # test: [x, y, size, frame] - a fire there then
var _trace: Array = []
var _frame := 0
var _kill_at := -1                     # test: every actor dies every this many frames


func _parse_test_args() -> void:
	for arg in OS.get_cmdline_user_args():
		var kv: PackedStringArray = arg.trim_prefix("--").split("=", true, 1)
		match kv[0]:
			"input":
				_script = JSON.parse_string(FileAccess.get_file_as_string(kv[1]))
				seed(1)                        # replays come out the same every run
			"trace":
				_trace_path = kv[1]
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
			"open-door":
				state.open_door(int(kv[1]))
				state.door_timer(int(kv[1]))
			"kill-at":
				_kill_at = int(kv[1])
			"poke":
				var av: PackedStringArray = kv[1].split(",")
				actors.mem.put(av[0].hex_to_int(), av[1].hex_to_int())


func _actor_trace(a: Actors.Actor) -> Variant:
	return null if a == null else {"x": a.x, "y": a.y, "state": a.state, "hp": a.hp, "face": a.facing}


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
			get_tree().quit()
			return
	if not _end.is_empty():
		_end_tick(j)
		status.tick()
		if _shots and _frame % _shot_every == 0:
			# no waiting for the draw: a hidden window never draws, which would stall the replay
			get_viewport().get_texture().get_image().save_png(_shots.path_join("f%04d.png" % _frame))
		_frame += 1
		return
	if _kill_at > 0 and _frame % _kill_at == _kill_at - 1:
		for a in actors.actors:
			if a and a.state & 0x80 == 0 and a.hp != 0xFF:
				actors._hurt(a, 0x3F, Rect2i())
	player.tick(j)
	actors.tick()
	state.tick()
	status.tick()
	foreground.sync(map)
	debris.floors = level.screen(screen).walls.floors   # live: doors and lifts move them
	debris.field = Rect2(map.position, Vector2(320, 160))
	debris.tick()
	shade.tick(map, screen)
	lifts.tick(map)
	ground.tick(map, screen)
	sky.tick(map, screen)
	hires.tick(map, screen)
	water.tick(map, screen)
	displays.floors = debris.floors
	displays.tick(map)
	arcs.tick(map, screen)
	lights.floors = debris.floors
	lights.tick(map, screen)
	if not _destroy.is_empty() and _frame == _destroy[1]:
		state.destroy_group(_destroy[0])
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
	_frame += 1
	label.text = "%s screen %d  x %d y %d  pose %d  %s  progress %d" % [level.name, screen + 1,
		player.x, player.y, player.view.pose,
		"Hammerfist" if player.character == Player.HAMMERFIST else "Metalisis",
		actors.mem.byte(0x0194 + screen)]
	label.visible = debug_lines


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
			fire = fire or Input.is_joy_button_pressed(pad, JOY_BUTTON_A) \
					or Input.is_joy_button_pressed(pad, JOY_BUTTON_X)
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
	debris.screen = n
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
## LDA #colour / JSR $1CF0 / screen offset / text / 0, as many as there are.
func _closing_lines() -> Array:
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
				codes.append(_screen_code(b[e]))
				e += 1
			out.append([b[a + 1], b[a + 5] | b[a + 6] << 8, codes])
			a = e + 1
		if not out.is_empty():
			return out
	return []


## $1D26: text bytes to the title character set's codes.
func _screen_code(c: int) -> int:
	if c == 0x20:
		return 0
	return (c + (0xCA if c >= 0x40 else 0xD1)) & 0xFF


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
				sp.texture = _title_char(c[1], c[2])
				_end.node.add_child(sp)
		return
	if _end.hold < 0:
		status.shown_score = player.score      # $1731 in a tight loop: it catches up at once
		_end.hold = 0
	_end.hold += 1
	if _end.hold >= END_HOLD:
		_next_level()


## A character of the title / status bar set ($2000), hires in `colour` on black.
func _title_char(code: int, colour: int) -> Texture2D:
	var img := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
	var b: PackedByteArray = actors.mem.bytes
	for y in 8:
		var bits := b[0x2000 + code * 8 + y]
		for x in 8:
			if (bits >> (7 - x)) & 1:
				img.set_pixel(x, y, C64Sprites.PALETTE[colour & 15])
	return ImageTexture.create_from_image(img)


## On to the next file, as "NOW LOADING" does.
func _next_level() -> void:
	if start_level + 1 < LevelData.names().size():
		start_level += 1
		start_screen = -1
		get_tree().reload_current_scene.call_deferred()
	else:
		start_level = 0                        # the game is won (high scores, $8204, to do)
		get_tree().change_scene_to_file.call_deferred(TITLE_SCENE)


## v2's colour looks, the O key: [ocean colours, shading colours, note]. The second (a
## pixelated ocean with blended shading, the owner's pick of 2026-10-28) is the default.
## 128 and 256 keep the ocean at 64 (more would be a smooth gradient, no pixels left).
const LOOKS := [[6, 6, "C64 SHADING"], [6, 32, ""], [32, 32, "32 COLOURS"], [64, 64, "64 COLOURS"],
	[64, 128, "128 COLOURS"], [64, 256, "256 COLOURS"]]
var _look := 1


## A small corner note while a dev option is on.
func _show_dev_flags() -> void:
	var flags := []
	if Player.unlimited_energy:
		flags.append("UNLIMITED ENERGY AND AMMO")
	if not Smooth.enabled:
		flags.append("C64 LOOK - F6 FOR V2")              # all of v2's look is off
	elif _look != 1:
		flags.append(LOOKS[_look][2] + " - O")
	dev_label.text = "  ".join(flags)


func _on_exit(entrance: int) -> void:
	var keep := player.action
	var keep_step := player.step
	_go_to_entrance(entrance)
	player.action = keep                   # a door keeps playing its walk-out
	player.step = keep_step


## Both characters are spent: start the level again (game over comes with the status bar).
func _on_out_of_energy() -> void:
	start_screen = -1
	get_tree().reload_current_scene.call_deferred()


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
	elif event is InputEventKey and event.pressed and event.keycode == KEY_F6:
		Smooth.enabled = not Smooth.enabled    # v2: its whole look on / off
		_show_dev_flags()
	elif event is InputEventKey and event.pressed and event.keycode == KEY_O:
		# v2: the ocean and the scenery's shading in 6, 32 or 64 colours, to compare
		_look = (_look + 1) % LOOKS.size()
		Water.shades = LOOKS[_look][0]
		Shade.shades = LOOKS[_look][1]
		_show_dev_flags()
	elif event is InputEventKey and event.pressed and event.keycode == KEY_F9:
		Player.unlimited_energy = not Player.unlimited_energy
		if Player.unlimited_energy:
			player.ammo = 99
			player.power = 99
		_show_dev_flags()
	elif event is InputEventKey and event.pressed and event.keycode in [KEY_PAGEUP, KEY_PAGEDOWN]:
		_skip_screen(1 if event.keycode == KEY_PAGEDOWN else -1)
	elif event is InputEventKey and event.pressed and event.keycode == KEY_HOME:
		state.add_progress(0xFF)               # dev: as if everything here were smashed
	elif event is InputEventKey and event.pressed:
		# the C64 keys ($98A6): F3 fists, F7 gun, F5 power punch
		match event.keycode:
			KEY_F3:
				player.weapon = 0
			KEY_F7:
				player.weapon = 1
			KEY_F5:
				player.weapon = 2
			KEY_SPACE:
				pass                       # Space is also fire here; facing the screen: 3 taps
			KEY_ENTER, KEY_KP_ENTER:
				player.face_screen()
