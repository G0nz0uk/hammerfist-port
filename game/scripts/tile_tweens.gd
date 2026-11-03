class_name TileTweens
extends Node2D
## v2: in-betweens for the animated tiles of every screen but the monsters' (owner,
## 2026-11-03: "make sure animations are all smooth; if not create the mid frames").
## The C64 swaps an animated cell's tile from one step to the next; where the shape moves
## (not only its colours), tools/v2/inbetween.py works out three frames between the two
## tiles (v2/tweens/<level>.png/.json, each colour's shape moving part of the way). When
## a cell changes from one step to the next, they are shown over it for the first half of
## the new step's time (1-6 frames), then the C64's tile again. Layered just over the
## tiles, so the v2 layers over a cell (monitor faces, electricity, rust, props) still
## cover it as they cover the tile. Hires does the same for the monster screens.

const TILE := 32
const CELLS := Vector2i(10, 5)
const MAX_TWEEN := 6

var hires: Hires                    # (its screens are its own)
var _level: LevelData
var _index := {}                    # "palette:from>to" -> [in-between, ...]
var _tweens: Texture2D
var _delays := {}                   # [screen, cell, from, to] -> the new step's delay
var _animated := {}                 # screen -> [cell, ...]
var _cells := {}                    # cell -> [tile, since, tweens, span]
var _screen := -1
var _clock := 0
var _palette := 0
var _shown := {}                    # cell -> the in-between showing (index), for redraws


func setup(level: LevelData) -> void:
	_level = level
	var path := "res://v2/tweens/%s.json" % level.name
	if not FileAccess.file_exists(path):
		return
	_index = JSON.parse_string(FileAccess.get_file_as_string(path))
	_tweens = load("res://v2/tweens/%s.png" % level.name)
	for a in level.data.anims:
		var s := int(a.screen)
		if s >= level.data.screens.size():
			continue
		var steps: Array = a.steps
		var cell := Vector2i(int(a.cell) / 5, int(a.cell) % 5)
		for i in steps.size():
			var to: Dictionary = steps[(i + 1) % steps.size()]
			_delays[[s, cell, int(steps[i].tile), int(to.tile)]] = int(to.delay)
		if not _animated.has(s):
			_animated[s] = []
		if cell not in _animated[s]:
			_animated[s].append(cell)


func tick(map: TileMapLayer, screen: int) -> void:
	_clock += 1
	var on := Smooth.enabled and _tweens != null and map.tile_set != null \
		and _animated.has(screen)
	visible = on
	if not on:
		_screen = -1
		return
	position = map.position
	if screen != _screen:
		_screen = screen
		_cells.clear()
		_shown.clear()
		_palette = int(_level.data.screens[screen].palette)
	var changed := false
	for cell: Vector2i in _animated[screen]:
		if hires and hires.covers(screen, cell):
			continue                            # (Hires has its own)
		var at := map.get_cell_atlas_coords(cell)
		var was: Array = _cells.get(cell, [])
		if was.is_empty() or was[0] != at:
			var tweens := []
			var span := 0
			if not was.is_empty() and at.x >= 0 and (was[0] as Vector2i).x >= 0:
				var a := _id(was[0])
				var b := _id(at)
				tweens = _index.get("%d:%d>%d" % [_palette, a, b], [])
				span = clampi(_delays.get([screen, cell, a, b], 4) / 2, 1, MAX_TWEEN)
			was = [at, _clock, tweens, span]
			_cells[cell] = was
		var show := -1
		var age: int = _clock - int(was[1])
		if not (was[2] as Array).is_empty() and age < int(was[3]):
			var t := (age + 0.5) / float(was[3])
			show = int(was[2][clampi(roundi(t * 4.0) - 1, 0, 2)])
		if _shown.get(cell, -1) != show:
			_shown[cell] = show
			changed = true
	if changed:
		queue_redraw()


func _id(at: Vector2i) -> int:
	return at.y * int(_level.data.atlas_columns) + at.x


func _draw() -> void:
	for cell: Vector2i in _shown:
		var i: int = _shown[cell]
		if i < 0:
			continue
		draw_texture_rect_region(_tweens, Rect2(cell * TILE, Vector2(TILE, TILE)),
			Rect2(Vector2(i % 16, i / 16) * TILE, Vector2(TILE, TILE)))
