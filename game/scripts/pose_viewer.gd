extends Node2D
## Shows the player poses decoded from the game, 10 per row, 3 rows per page.
## Left / Right pick a pose, Up / Down change page, F faces left/right,
## H toggles the hit flash outline, Esc goes back to the level viewer.
## Run with `-- --screenshot=<dir>` to save both pages (facing right and left) and quit.

const COLS := 10
const ROWS := 3
const CELL := Vector2(32, 52)
const GRID_ORIGIN := Vector2(4, 30)
const BACK_SCENE := "res://level_viewer.tscn"

var sprites: C64Sprites
var cells: Array[PlayerSprite] = []
var selected := 0
var page := 0
var facing_left := false
var flash := false

@onready var label: Label = $Label
@onready var cursor: ColorRect = $Cursor


func _ready() -> void:
	sprites = C64Sprites.load_level("level1")
	for i in COLS * ROWS:
		var p := PlayerSprite.new()
		p.sprites = sprites
		p.position = GRID_ORIGIN + CELL * Vector2(i % COLS, i / COLS) + Vector2(4, 4)
		add_child(p)
		cells.append(p)
	_refresh()

	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--screenshot="):
			await _save_screenshots(arg.trim_prefix("--screenshot="))
			get_tree().quit()


func _pose_count() -> int:
	return sprites.player_poses().size()


func _refresh() -> void:
	page = selected / (COLS * ROWS)
	for i in cells.size():
		var n := page * COLS * ROWS + i
		cells[i].visible = n < _pose_count()
		if cells[i].visible:
			cells[i].facing_left = facing_left
			cells[i].outline_colour = 7 if flash else 0
			cells[i].pose = n
	var i := selected % (COLS * ROWS)
	cursor.position = GRID_ORIGIN + CELL * Vector2(i % COLS, i / COLS)
	cursor.size = CELL
	var p: Dictionary = sprites.player_poses()[selected]
	var who := "Metalisis" if int(p.top_colour) == 5 else "Hammerfist"   # green hair
	label.text = "pose %d (%s)  dx %d dy %d  top %s legs %s%s\nLeft/Right pose  Up/Down page  F flip  H flash  Esc back" % [
		selected, who, int(p.dx), int(p.dy), _frames(p.top), _frames(p.legs),
		"  +effect" if p.effect != null else ""]


func _frames(f) -> String:
	return "-" if f == null else "%02X/%02X" % [int(f[0]), int(f[1])]


func _select(n: int) -> void:
	selected = clampi(n, 0, _pose_count() - 1)
	_refresh()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_tree().change_scene_to_file(BACK_SCENE)
	elif event.is_action_pressed("ui_right"):
		_select(selected + 1)
	elif event.is_action_pressed("ui_left"):
		_select(selected - 1)
	elif event.is_action_pressed("ui_down"):
		_select(selected + COLS * ROWS)
	elif event.is_action_pressed("ui_up"):
		_select(selected - COLS * ROWS)
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F:
			facing_left = not facing_left
			_refresh()
		elif event.keycode == KEY_H:
			flash = not flash
			_refresh()


func _save_screenshots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	for left in [false, true]:
		facing_left = left
		for start in range(0, _pose_count(), COLS * ROWS):
			_select(start)
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			var path := dir.path_join("poses_%d%s.png" % [start, "_left" if left else ""])
			get_viewport().get_texture().get_image().save_png(path)
