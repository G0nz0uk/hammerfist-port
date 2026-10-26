class_name Displays
extends Node2D
## v2: the computer screens in the scenery come alive: scrolling text on the big ones,
## level meters and traces on the small ones, in shades of the screen's own colour, with
## a glint of glass. Which tiles, where their screens are and what they show is in
## res://v2/displays.json. A smashed screen's tile changes, so it goes dark by itself.

const DATA := "res://v2/displays.json"
const TILE := 32

var _faces := {}            # tile id -> [[Rect2i, kind], ...]
var _columns := 16
var _shown := []            # [tile set, cell, id, ...] as in Foreground
var _screens := []          # [Rect2 on screen, kind, colour, seed]
var _clock := 0


func setup(level: LevelData) -> void:
	_columns = int(level.data.atlas_columns)
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	var mine: Dictionary = all.get(level.name, {})
	for k in mine:
		var list := []
		for f in mine[k]:
			list.append([Rect2i(f[0], f[1], f[2] - f[0], f[3] - f[1]), f[4]])
		_faces[int(k)] = list


func tick(map: TileMapLayer) -> void:
	_clock += 1
	visible = Smooth.enabled
	position = map.position
	var now := [map.tile_set]
	for cell in map.get_used_cells():
		var at := map.get_cell_atlas_coords(cell)
		var id := at.y * _columns + at.x
		if _faces.has(id):
			now.append_array([cell, id])
	if now != _shown:
		_shown = now
		_build(map)
	if visible and not _screens.is_empty():
		queue_redraw()


func _build(map: TileMapLayer) -> void:
	_screens.clear()
	if map.tile_set == null:
		return
	var img := (map.tile_set.get_source(0) as TileSetAtlasSource).texture.get_image()
	for i in range(1, _shown.size(), 2):
		var cell: Vector2i = _shown[i]
		var id: int = _shown[i + 1]
		var origin := Vector2i(id % _columns, id / _columns) * TILE
		for k in _faces[id].size():
			var f: Array = _faces[id][k]
			var r: Rect2i = f[0]
			var colour := img.get_pixelv(origin + r.position)
			_screens.append([Rect2(cell * TILE + r.position, r.size), f[1], colour,
				(cell.x * 7919 + cell.y * 104729 + k * 31) & 0xFFFF])


## Is screen point `p` (in the parent's coordinates) on the glass of one of the screens?
func is_glass(p: Vector2) -> bool:
	for s in _screens:
		if (s[0] as Rect2).has_point(p - position):
			return true
	return false


func _draw() -> void:
	for s in _screens:
		var r: Rect2 = s[0]
		var c: Color = s[2]
		var ink := c.lightened(0.6)
		draw_rect(r, c.darkened(0.55))
		match s[1]:
			"text":
				_text(r, ink, s[3])
			"bars":
				_bars(r, ink, s[3])
			"graph":
				_graph(r, ink, s[3])
		# glass: a bright corner and a faint line across it
		draw_rect(Rect2(r.position + Vector2(1, 1), Vector2(2, 1)), Color(1, 1, 1, 0.55))
		draw_rect(Rect2(r.position + Vector2(1, 2), Vector2(1, 1)), Color(1, 1, 1, 0.35))
		var scan := int(_clock / 3 + s[3]) % int(r.size.y)
		draw_rect(Rect2(r.position + Vector2(0, scan), Vector2(r.size.x, 1)), Color(1, 1, 1, 0.08))


## Lines of "text" (runs of dots) scrolling up a row every 12 frames, with a cursor.
func _text(r: Rect2, ink: Color, seed: int) -> void:
	var rows := int((r.size.y - 2) / 2)
	var top := _clock / 12
	for i in rows:
		var line := top + i
		var h := _hash(seed + line * 97)
		var length := 3 + h % int(maxf(1, r.size.x - 6))
		var x := 2
		var y := r.position.y + 2 + i * 2
		while x < 2 + length and x < r.size.x - 2:
			var word := 1 + (_hash(h + x) % 4)
			draw_rect(Rect2(r.position.x + x, y, mini(word, int(r.size.x) - 2 - x), 1),
				ink if i < rows - 1 else ink.darkened(0.2))
			x += word + 1
		if i == rows - 1 and (_clock / 16) % 2 == 0:
			draw_rect(Rect2(r.position.x + x, y, 1, 1), Color(1, 1, 1, 0.9))


## A level meter: one-pixel bars rising and falling.
func _bars(r: Rect2, ink: Color, seed: int) -> void:
	var n := int(r.size.x / 2)
	for i in n:
		var t := _clock * 0.11 + i * 1.7 + seed
		var level := 0.5 + 0.3 * sin(t) + 0.2 * sin(t * 2.3 + i)
		var h := clampi(int(round(level * (r.size.y - 1))), 1, int(r.size.y) - 1)
		draw_rect(Rect2(r.position.x + i * 2 + 1, r.end.y - h, 1, h), ink)


## A trace running across the screen.
func _graph(r: Rect2, ink: Color, seed: int) -> void:
	var mid := r.size.y / 2.0
	for x in int(r.size.x):
		var t := (x + _clock * 0.5 + seed) * 0.7
		var y := mid + (mid - 1.2) * sin(t) * (0.6 + 0.4 * sin(t * 0.21))
		draw_rect(Rect2(r.position.x + x, r.position.y + clampf(round(y), 0, r.size.y - 1), 1, 1), ink)


func _hash(v: int) -> int:
	v = ((v >> 16) ^ v) * 0x45d9f3b
	v = ((v >> 16) ^ v) * 0x45d9f3b
	return ((v >> 16) ^ v) & 0x7FFFFFFF
