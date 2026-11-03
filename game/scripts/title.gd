extends Node2D
## Title screen, as the C64 runs it ($6544 / $1ECB / $A354): the status bar is live, the
## big logo stays, and each page's text is typed in, one character every 2 frames ($1CF0
## with Y = 2). After the credits the two characters' energies trade places every 64
## frames, four times ($1F34), so the meters slide and the low one's portrait flashes;
## then "HIGHEST SCORES" is typed and the table ($A354, HighScores) shown 192 steps of
## 2 frames, its lines cycling colours, and the loop starts again. The title tune plays.
## Any key, click or joypad button starts the game; V opens the level viewer;
## F1 changes the sound (music / effects / off).

const PAGES := ["res://title/credits.png", "res://title/scores.png"]
const GAME_SCENE := "res://game.tscn"
const VIEWER_SCENE := "res://level_viewer.tscn"
const FIRST_TEXT_ROW := 13        # rows above this (the HAMMERFIST logo) are not typed
const TYPE_FRAMES := 2
const SWAP_FRAMES := 64
const SWAPS := 4
const SCORES_HOLD := 0xC0 * 2           # $A354: LDA #$C0, $1E40 with A = 2
const TABLE_ROW := 15                    # scores.png rows from here are the table

var page := 0
var _pages: Array[Texture2D] = []
var _rows: Array = []             # per page: [[row, first col, last col], ...]
var _typed := 0                   # characters typed on this page
var _clock := 0
var _phase := "type"
var _phase_start := 0
var _stand_in: Player
var _status: StatusBar
var _mem: Memory


func _ready() -> void:
	Engine.physics_ticks_per_second = 50
	if OS.get_environment("SteamDeck") == "1":       # (Steam sets it on the Deck)
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	Sound.on_title = true
	Sound.music("title")
	for path in PAGES:
		var tex: Texture2D = load(path)
		_pages.append(tex)
		_rows.append(_text_rows(tex.get_image()))
	_rows[1] = _rows[1].filter(func(r): return r[0] < TABLE_ROW)   # the table is live
	# the status bar runs on a stand-in player with the start values
	_stand_in = Player.new()
	_stand_in.visible = false
	add_child(_stand_in)
	_stand_in.energy = [0xC0, 0xC0]
	_stand_in.ammo = 0
	_stand_in.power = 0
	_status = StatusBar.new()
	add_child(_status)
	_mem = Memory.load_level("level1")
	_status.setup(_mem, _stand_in)
	_start_page(0)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--screenshot="):
			_test_screenshots(arg.trim_prefix("--screenshot="))


## Text rows of a page image: the cells that are not black, below the logo.
func _text_rows(img: Image) -> Array:
	var rows := []
	for r in range(FIRST_TEXT_ROW, 25):
		var first := -1
		var last := -1
		for c in 40:
			if _cell_used(img, c, r):
				if first < 0:
					first = c
				last = c
		if first >= 0:
			rows.append([r, first, last])
	return rows


func _cell_used(img: Image, c: int, r: int) -> bool:
	for y in 8:
		for x in 8:
			if img.get_pixel(c * 8 + x, r * 8 + y).get_luminance() > 0.02:
				return true
	return false


func _start_page(n: int) -> void:
	page = n
	_typed = 0
	_phase = "type"
	queue_redraw()


func _physics_process(_delta: float) -> void:
	_clock += 1
	_status.tick()
	match _phase:
		"type":
			if _clock % TYPE_FRAMES == 0:
				_typed += 1
				queue_redraw()
				if _typed >= _total_chars():
					_phase = "swap" if page == 0 else "hold"
					_phase_start = _clock
		"swap":
			var t := _clock - _phase_start
			if t > 0 and t % SWAP_FRAMES == 0:
				var e: Array = _stand_in.energy
				_stand_in.energy = [0x20, 0xC0] if e[0] >= 0x21 else [0xC0, 0x20]
				if t >= SWAP_FRAMES * SWAPS:
					_stand_in.energy = [0xC0, 0xC0]
					_start_page(1)
		"hold":
			if _clock - _phase_start >= SCORES_HOLD:
				_start_page(0)
			elif (_clock - _phase_start) % 2 == 0:
				queue_redraw()


func _total_chars() -> int:
	var n := 0
	for row in _rows[page]:
		n += row[2] - row[1] + 1
	return n


## The page: the logo rows whole, then the text typed so far (status bar rows are live).
func _draw() -> void:
	var tex := _pages[page]
	draw_texture_rect_region(tex, Rect2(0, 40, 320, (FIRST_TEXT_ROW - 5) * 8),
		Rect2(0, 40, 320, (FIRST_TEXT_ROW - 5) * 8))
	var left := _typed
	for row in _rows[page]:
		var width: int = row[2] - row[1] + 1
		var shown := mini(left, width)
		if shown > 0:
			var r := Rect2(row[1] * 8, row[0] * 8, shown * 8, 8)
			draw_texture_rect_region(tex, r, r)
		left -= width
		if left <= 0:
			break
	if page == 1 and _phase == "hold":
		HighScores.draw_table(self, _mem, (_clock - _phase_start) / 2)


## Test: `-- --screenshot=<dir>` saves frames through the first loop and quits.
func _test_screenshots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	for k in 40:
		for f in 20:
			await get_tree().physics_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(dir.path_join("t%02d.png" % k))
	get_tree().quit()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.keycode == KEY_F1:
		return
	if (event is InputEventKey or event is InputEventMouseButton or event is InputEventJoypadButton) \
			and event.pressed:
		if event is InputEventKey and event.keycode == KEY_V:
			get_tree().change_scene_to_file(VIEWER_SCENE)
		else:
			Game.start_screen = -1
			get_tree().change_scene_to_file(GAME_SCENE)
