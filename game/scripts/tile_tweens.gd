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
## Each in-between with only what moves in it: pixels the same in the tile before and the
## tile after are left out, so what Shade made of them (blended stripes) shows through
## (level 3 screen 1: the C64's raw stripes flashed up over the cells, a block glitching).
var _moving := {}                   # [in-between, from, to, tile set] -> Texture2D
var _cell_tiles := {}               # cell -> [from, to] of the in-between showing
var _tween_image: Image
var _atlas_images := {}             # tile set -> its atlas Image
var _map: TileMapLayer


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
	_map = map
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
			was = [at, _clock, tweens, span, was[0] if not was.is_empty() else at]
			_cells[cell] = was
		var show := -1
		var age: int = _clock - int(was[1])
		if not (was[2] as Array).is_empty() and age < int(was[3]):
			var t := (age + 0.5) / float(was[3])
			show = int(was[2][clampi(roundi(t * 4.0) - 1, 0, 2)])
		if _shown.get(cell, -1) != show:
			_shown[cell] = show
			if show >= 0:
				_cell_tiles[cell] = [was[4], at]
			changed = true
	if changed:
		queue_redraw()


## In-between `i` (from tile `from` to tile `to`) with the pixels that stay the same cut out.
func _moving_part(i: int, from: Vector2i, to: Vector2i) -> Texture2D:
	var key := [i, from, to, _map.tile_set]
	if _moving.has(key):
		return _moving[key]
	if _tween_image == null:
		_tween_image = _tweens.get_image()
		_tween_image.convert(Image.FORMAT_RGBA8)
	var ts := _map.tile_set
	if not _atlas_images.has(ts):
		var img := (ts.get_source(0) as TileSetAtlasSource).texture.get_image()
		img.convert(Image.FORMAT_RGBA8)
		_atlas_images[ts] = img
	var atlas: Image = _atlas_images[ts]
	var out := _tween_image.get_region(Rect2i(Vector2i(i % 16, i / 16) * TILE, Vector2i(TILE, TILE)))
	for y in TILE:
		for x in TILE:
			var a := atlas.get_pixel(from.x * TILE + x, from.y * TILE + y)
			var b := atlas.get_pixel(to.x * TILE + x, to.y * TILE + y)
			if a.is_equal_approx(b) and out.get_pixel(x, y).is_equal_approx(a):
				out.set_pixel(x, y, Color.TRANSPARENT)
	var tex := ImageTexture.create_from_image(out)
	_moving[key] = tex
	return tex


func _id(at: Vector2i) -> int:
	return at.y * int(_level.data.atlas_columns) + at.x


func _draw() -> void:
	for cell: Vector2i in _shown:
		var i: int = _shown[cell]
		if i < 0:
			continue
		var ft: Array = _cell_tiles.get(cell, [])
		if ft.is_empty() or _map == null:
			draw_texture_rect_region(_tweens, Rect2(cell * TILE, Vector2(TILE, TILE)),
				Rect2(Vector2(i % 16, i / 16) * TILE, Vector2(TILE, TILE)))
		else:
			draw_texture(_moving_part(i, ft[0], ft[1]), Vector2(cell * TILE))
