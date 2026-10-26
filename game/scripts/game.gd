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
	state.level_complete.connect(_next_level)
	var mem := Memory.load_level(name)
	state.setup(level, mem, player, actors, map)
	actors.setup(level, mem, player.sprites, player)
	actors.state = state
	status.setup(mem, player)
	state.status = status
	player.status = status
	player.actors = actors
	player.state = state
	lines.draw.connect(_draw_lines)
	if start_screen >= 0:
		_enter_screen(start_screen)
		player.x = 400
		player.y = 100
	else:
		_go_to_entrance(0)
		player.riding = true                   # $69C7: beamed in at the level start


	_show_dev_flags()
	Sound.on_title = false
	Sound.music("game")
	_parse_test_args()


## Test mode: `-- --input=<json [[frames, joy], ...]> --trace=<out.json> --start=x,y,facing,char,phase
## --shots=<dir>` replays joystick input, logs the player every frame and quits at the end.
var _script: Array = []
var _trace_path := ""
var _shots := ""
var _trace: Array = []
var _frame := 0
var _kill_at := -1                     # test: every actor dies every this many frames


func _parse_test_args() -> void:
	for arg in OS.get_cmdline_user_args():
		var kv: PackedStringArray = arg.trim_prefix("--").split("=", true, 1)
		match kv[0]:
			"input":
				_script = JSON.parse_string(FileAccess.get_file_as_string(kv[1]))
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
	return null if a == null else {"x": a.x, "y": a.y, "state": a.state, "hp": a.hp}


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
	if _kill_at > 0 and _frame % _kill_at == _kill_at - 1:
		for a in actors.actors:
			if a and a.state & 0x80 == 0 and a.hp != 0xFF:
				actors._hurt(a, 0x3F, Rect2i())
	player.tick(j)
	actors.tick()
	state.tick()
	status.tick()
	if not _script.is_empty():
		_trace.append({"f": _frame, "in": j, "x": player.x, "y": player.y, "pose": player.view.pose,
			"act": player.action, "st": player.step, "face": player.facing, "ph": player.phase,
			"char": player.character, "morph": player.morph, "dly": player.delay,
			"screen": screen, "progress": actors.mem.byte(0x0194 + screen), "door": actors.mem.byte(0xBC32),
			"doors": range(state.first_door, state.end_door).map(func(i): return actors.mem.byte(0x1240 + i)),
			"energy": player.energy.duplicate(),
			"actors": actors.actors.map(_actor_trace)})
		if _shots and _frame % 10 == 0:
			await RenderingServer.frame_post_draw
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
	state.enter_screen(n)
	player.screen = level.screen(n)
	actors.enter_screen(n)
	lines.queue_redraw()


func _go_to_entrance(n: int) -> void:
	if state.ending:
		state.finish_level()                   # $AFF5: leaving while the level ends
		return
	var e: Dictionary = level.data.entrances[n]
	if int(e.screen) >= level.screen_count():
		_next_level()                          # the level's last exit ($AFF1 entrance $25)
		return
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


## On to the next file, as "NOW LOADING" does.
func _next_level() -> void:
	if start_level + 1 < LevelData.names().size():
		start_level += 1
		start_screen = -1
		get_tree().reload_current_scene.call_deferred()
	else:
		start_level = 0                        # the game is won (its closing text is to do)
		get_tree().change_scene_to_file.call_deferred(TITLE_SCENE)


## A small corner note while a dev option is on.
func _show_dev_flags() -> void:
	dev_label.text = "UNLIMITED ENERGY AND AMMO" if Player.unlimited_energy else ""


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
