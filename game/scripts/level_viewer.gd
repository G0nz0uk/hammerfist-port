extends Node2D
## Shows the screens of an extracted level as TileMapLayers.
## Left / Right (or left click) switch screens, Up / Down (or right click) switch levels,
## Tab shows all screens of the level at once, P opens the player pose viewer,
## Esc goes back to the title screen.
## Run with `-- --screenshot=<dir>` to save every screen of every level and quit.

const LEVELS_DIR := "res://levels/"
const TILE_SIZE := Vector2i(32, 32)
const OVERVIEW_COLS := 4
const TITLE_SCENE := "res://title.tscn"
const POSE_SCENE := "res://pose_viewer.tscn"

var level_names: Array
var level_index := 0
var level: Dictionary
var tile_sets: Array[TileSet] = []
var screen := 0

@onready var map: TileMapLayer = $Map
@onready var label: Label = $Label
@onready var overview: Node2D = $Overview


func _ready() -> void:
	level_names = JSON.parse_string(FileAccess.get_file_as_string(LEVELS_DIR + "index.json"))
	load_level(0)

	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--screenshot="):
			await _save_screenshots(arg.trim_prefix("--screenshot="))
			get_tree().quit()


func load_level(n: int) -> void:
	level_index = posmod(n, level_names.size())
	var dir: String = LEVELS_DIR + level_names[level_index] + "/"
	level = JSON.parse_string(FileAccess.get_file_as_string(dir + "level.json"))
	tile_sets.clear()
	for i in level.palettes.size():
		tile_sets.append(_make_tile_set(load(dir + "tiles_%d.png" % i)))
	show_screen(0)


func _make_tile_set(texture: Texture2D) -> TileSet:
	var source := TileSetAtlasSource.new()
	source.texture = texture
	source.texture_region_size = TILE_SIZE
	for n in int(level.tile_count):
		source.create_tile(_atlas_coords(n))
	var tile_set := TileSet.new()
	tile_set.tile_size = TILE_SIZE
	tile_set.add_source(source, 0)
	return tile_set


func _atlas_coords(n: int) -> Vector2i:
	var cols := int(level.atlas_columns)
	return Vector2i(n % cols, n / cols)


func show_screen(n: int) -> void:
	screen = posmod(n, level.screens.size())
	if overview.visible:
		_show_overview()
		return
	_fill(map, level.screens[screen])
	label.text = "%s  screen %d / %d" % [level_names[level_index], screen + 1, level.screens.size()]


func _fill(layer: TileMapLayer, data: Dictionary) -> void:
	layer.tile_set = tile_sets[int(data.palette)]
	layer.clear()
	for row in data.tiles.size():
		for col in data.tiles[row].size():
			layer.set_cell(Vector2i(col, row), 0, _atlas_coords(int(data.tiles[row][col])))


## All screens of the level at quarter size, in play order, 4 per row.
func _show_overview() -> void:
	for child in overview.get_children():
		child.free()
	var screen_px := Vector2(TILE_SIZE) * Vector2(10, 5)
	for n in level.screens.size():
		var layer := TileMapLayer.new()
		overview.add_child(layer)
		layer.position = screen_px * Vector2(n % OVERVIEW_COLS, n / OVERVIEW_COLS)
		_fill(layer, level.screens[n])
	label.text = "%s  all screens  (Tab: back)" % level_names[level_index]


func _toggle_overview() -> void:
	overview.visible = not overview.visible
	map.visible = not overview.visible
	show_screen(screen)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_tree().change_scene_to_file(TITLE_SCENE)
	elif event is InputEventKey and event.pressed and event.keycode == KEY_P:
		get_tree().change_scene_to_file(POSE_SCENE)
	elif event.is_action_pressed("ui_focus_next"):
		_toggle_overview()
	elif event.is_action_pressed("ui_right"):
		show_screen(screen + 1)
	elif event.is_action_pressed("ui_left"):
		show_screen(screen - 1)
	elif event.is_action_pressed("ui_down"):
		load_level(level_index + 1)
	elif event.is_action_pressed("ui_up"):
		load_level(level_index - 1)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			show_screen(screen + 1)
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			load_level(level_index + 1)


func _save_screenshots(dir: String) -> void:
	label.hide()
	DirAccess.make_dir_recursive_absolute(dir)
	for l in level_names.size():
		load_level(l)
		for n in level.screens.size():
			show_screen(n)
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			var path := dir.path_join("%s_screen%d.png" % [level_names[l], n + 1])
			get_viewport().get_texture().get_image().save_png(path)
		_toggle_overview()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(dir.path_join("%s_all.png" % level_names[l]))
		_toggle_overview()
