class_name Arcs
extends Node2D
## v2: electric arcs. The C64 flashes small zigzags by swapping tiles (the capsule tops on
## level 1's first screen). While one of those tiles shows, v2 rubs its zigzags out and
## draws its own bolts between the same ends: a shadow on the wall behind, a glow, a white
## core that jumps to a new shape every couple of frames, now and then a fork, and a flash
## of light on the wall round it. res://v2/arcs.json says which tiles are arc frames.

const DATA := "res://v2/arcs.json"
const TILE := 32
const RESHAPE := 2          # frames between new bolt shapes

var _plain := {}            # arc tile id -> the plain tile under it
var _columns := 16
var _shown := []
var _bolts := []            # [path: [Vector2], colour, erase: [[Vector2, Color]]]
var _shapes := []           # per bolt: the points of its current shape (and its fork)
var _clock := 0
var _glow := Node2D.new()
var _found := {}            # [tile set, arc tile] -> its bolts, worked out once


func setup(level: LevelData) -> void:
	_columns = int(level.data.atlas_columns)
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	var mine: Dictionary = all.get(level.name, {})
	for k in mine:
		if not k.begins_with("_"):
			_plain[int(k)] = int(mine[k])
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow.material = add
	_glow.draw.connect(_draw_glow)
	add_child(_glow)


func tick(map: TileMapLayer) -> void:
	_clock += 1
	visible = Smooth.enabled
	position = map.position
	var now := [map.tile_set]
	for cell in map.get_used_cells():
		var at := map.get_cell_atlas_coords(cell)
		var id := at.y * _columns + at.x
		if _plain.has(id):
			now.append_array([cell, id])
	if now != _shown:
		_shown = now
		_build(map)
	if _clock % RESHAPE == 0 or _shapes.size() != _bolts.size():
		_shapes = _bolts.map(func(b): return _shape(b[0]))
	queue_redraw()
	_glow.queue_redraw()


func _build(map: TileMapLayer) -> void:
	_bolts.clear()
	if map.tile_set == null:
		return
	for i in range(1, _shown.size(), 2):
		var cell: Vector2i = _shown[i]
		for b in _arcs_of(map.tile_set, _shown[i + 1]):
			var at := Vector2(cell * TILE)
			_bolts.append([b[0].map(func(q): return at + q), b[1],
				b[2].map(func(e): return [at + e[0], e[1]])])
	_shapes = _bolts.map(func(b): return _shape(b[0]))


## The zigzags of arc tile `id`: the bright, thin shapes where it differs from its plain
## tile. Each: [its pixels in order from one end, its brightest colour, the plain pixels
## that rub it out].
func _arcs_of(ts: TileSet, id: int) -> Array:
	var key := [ts, id]
	if _found.has(key):
		return _found[key]
	var img := (ts.get_source(0) as TileSetAtlasSource).texture.get_image()
	var a := Vector2i(id % _columns, id / _columns) * TILE
	var p := Vector2i(_plain[id] % _columns, _plain[id] / _columns) * TILE
	var diff := {}
	for y in TILE:
		for x in TILE:
			var c := img.get_pixel(a.x + x, a.y + y)
			if c != img.get_pixel(p.x + x, p.y + y) and c.get_luminance() > 0.35:
				diff[Vector2i(x, y)] = c
	var out := []
	var seen := {}
	for start in diff:
		if seen.has(start):
			continue
		var comp: Array[Vector2i] = []
		var stack: Array[Vector2i] = [start]
		seen[start] = true
		while not stack.is_empty():
			var q: Vector2i = stack.pop_back()
			comp.append(q)
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
					Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
				var n: Vector2i = q + d
				if diff.has(n) and not seen.has(n):
					seen[n] = true
					stack.append(n)
		var box := Rect2i(comp[0], Vector2i.ONE)
		for q in comp:
			box = box.expand(q).expand(q + Vector2i.ONE)
		if comp.size() < 3 or comp.size() > 0.6 * box.get_area():
			continue                     # a dot or a solid block (a lamp), not an arc
		var ends := [comp[0], comp[0]]
		var far := -1
		var bright: Color = diff[comp[0]]
		for i in comp.size():
			if diff[comp[i]].get_luminance() > bright.get_luminance():
				bright = diff[comp[i]]
			for j in range(i + 1, comp.size()):
				var dd := comp[i].distance_squared_to(comp[j])
				if dd > far:
					far = dd
					ends = [comp[i], comp[j]]
		var erase := comp.map(func(q): return [Vector2(q), img.get_pixel(p.x + q.x, p.y + q.y)])
		out.append([_walk(comp, ends[0]), bright, erase])
	_found[key] = out
	return out


## The arc's pixels in order along it, from one end: each step to the nearest one left.
func _walk(pixels: Array[Vector2i], from: Vector2i) -> Array:
	# one point per double-wide C64 pixel, in its middle
	var comp: Array[Vector2i] = []
	for q in pixels:
		var c := Vector2i(q.x & ~1, q.y)
		if c not in comp:
			comp.append(c)
	from = Vector2i(from.x & ~1, from.y)
	var left := comp.duplicate()
	var path := []
	var at := from
	left.erase(at)
	path.append(Vector2(at) + Vector2(1.0, 0.5))
	while not left.is_empty():
		var best: Vector2i = left[0]
		for q in left:
			if at.distance_squared_to(q) < at.distance_squared_to(best):
				best = q
		left.erase(best)
		at = best
		path.append(Vector2(at) + Vector2(1.0, 0.5))
	return path


## A new crackle of the arc: its path with the middle points jumping a pixel about, and
## sometimes a short fork off it.
func _shape(path: Array) -> Array:
	var pts: Array[Vector2] = []
	for i in path.size():
		var q: Vector2 = path[i]
		if i > 0 and i < path.size() - 1 and randf() < 0.3:
			q += Vector2(randi_range(-1, 1), randi_range(-1, 1))
		pts.append(q)
	var fork: Array[Vector2] = []
	if randf() < 0.35 and pts.size() > 4:
		var from := pts[randi_range(1, pts.size() - 2)]
		var dir := (pts[-1] - pts[0]).normalized().rotated(randf_range(-1.6, 1.6))
		fork = [from, (from + dir * randf_range(3, 5)).round() + Vector2(0.5, 0.5)]
	return [pts, fork]


func _draw() -> void:
	for i in _bolts.size():
		var b: Array = _bolts[i]
		for e in b[2]:
			draw_rect(Rect2(e[0], Vector2.ONE), e[1])          # rub out the C64 zigzag
		var shape: Array = _shapes[i] if i < _shapes.size() else [[], []]
		var shadow := Color(0, 0, 0, 0.45)
		_polyline(shape[0], Vector2(2, 2), shadow)
		_polyline(shape[1], Vector2(2, 2), shadow)
		_polyline(shape[0], Vector2.ZERO, (b[1] as Color).lightened(0.75))
		_polyline(shape[1], Vector2.ZERO, (b[1] as Color).lightened(0.4))


func _draw_glow() -> void:
	for i in _bolts.size():
		var b: Array = _bolts[i]
		var c: Color = b[1]
		var shape: Array = _shapes[i] if i < _shapes.size() else [[], []]
		var flick := 0.7 + 0.3 * randf()
		for o in [Vector2(-1, 0), Vector2(1, 0)]:
			_polyline(shape[0], o, Color(c, 0.18 * flick), _glow)
		var box := Rect2(b[0][0], Vector2.ZERO)
		for q in b[0]:
			box = box.expand(q)
		for g in [6, 4, 2]:
			_glow.draw_rect(box.grow(g), Color(c, 0.035 * flick))


func _polyline(pts: Array, off: Vector2, c: Color, on: CanvasItem = self) -> void:
	for i in range(1, pts.size()):
		on.draw_line(pts[i - 1] + off, pts[i] + off, c, 1.0)
