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
## md: capturing the scenery for the Mega Drive: only the rub-outs are drawn
static var md_capture := false

var _plain := {}            # LevelData.tile_key of an arc tile -> the plain tile under it
var _level: LevelData
var _columns := 16
var _shown := []
var _bolts := []            # [path: [Vector2], colour, erase: [[Vector2, Color]]]
var _shapes := []           # per bolt: the points of its current shape (and its fork)
var _clock := 0
var _glow := Node2D.new()
var _found := {}            # [tile set, arc tile] -> its bolts, worked out once
## Pipes energy runs down (arcs.json "pulses"), and the C64's own pulse frames to rub out.
var _pipes := {}            # screen -> [[x, top, bottom], ...]
var _pulse_plain := {}      # LevelData.tile_key of a pulse tile -> plain tile
var _rub := []              # [[pixel, colour], ...] rubbing out the C64 pulse on screen now
var _screen := -1
## Machinery the player can wreck (arcs.json "engines"): screen -> its box, lamps, hits.
var _engines := {}
var _wrecked := {}          # screen -> true once its engine is broken
var _dents := {}            # screen -> hits taken so far
var _last_dent := -99
var _sparks := []           # flying sparks: [position, velocity, age]
var _pops := []             # secondary explosions still to come: [frame, position]
var _flashes := []          # explosions going off: [position, age]
var debris: Debris
## Screens whose arcs are one strike down from the sky (arcs.json "strikes"): one bolt
## from the top of the sky to where the C64's lands, thick, blue-white, branching.
var _strike_screens := []
var _strike := []           # [main path, [branch paths]], made afresh now and then
var _strike_age := 0
## A missile the C64 flies up the sky in tiles and bursts (arcs.json "sky_bursts"): v2
## covers its tiles with the sky and draws a missile with a trail, then a burst.
var _sky_bursts := {}       # screen -> {tiles, burst, path, plain}
var _fx_plain := {}         # tile id (gfx set 0) -> the plain tile (the sky shows there)
var _missile := -1.0        # how far along its path (0..1), -1 none
var _missile_step := -1
var _missile_since := 0
var _trail := []            # the missile's last positions
var _burst := []            # bursts going off: [centre, age, seed]
var _embers := []           # [position, velocity, age, life]
var _smoke := []            # [position, velocity, age, life, size]
var _was_burst := false
var map: TileMapLayer
## While a bolt crackles, the shadows (the dark parts of the scenery) flicker lighter, all
## over the playfield; what is lit stays as it is. No glare round the bolt (owner).
var _flash := Node2D.new()
var _white := ImageTexture.create_from_image(Image.create(2, 2, false, Image.FORMAT_RGBA8))

const FLASH := """
shader_type canvas_item;
render_mode blend_add;
uniform sampler2D screen : hint_screen_texture, filter_nearest;

void fragment() {
	vec3 under = texture(screen, SCREEN_UV).rgb;
	float lum = dot(under, vec3(0.3, 0.59, 0.11));
	// the shadows: dark, but not the black of empty space
	float shadow = smoothstep(0.32, 0.12, lum) * smoothstep(0.0, 0.04, lum);
	COLOR = vec4(under * COLOR.a * shadow, 1.0);
}
"""


func setup(level: LevelData) -> void:
	_level = level
	_columns = int(level.data.atlas_columns)
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	var mine: Dictionary = all.get(level.name, {})
	for k in mine:
		if not k.begins_with("_"):
			_plain[LevelData.parse_tile_key(k)] = int(mine[k])
	var pipes: Dictionary = all.get("pulses", {}).get(level.name, {})
	for k in pipes:
		_pipes[int(k)] = pipes[k]
	var engines: Dictionary = all.get("engines", {}).get(level.name, {})
	for k in engines:
		_engines[int(k)] = engines[k]
	_strike_screens = all.get("strikes", {}).get(level.name, []).map(func(v): return int(v))
	var bursts: Dictionary = all.get("sky_bursts", {}).get(level.name, {})
	for k in bursts:
		var b: Dictionary = bursts[k]
		b.tiles = b.tiles.map(func(v): return int(v))
		_sky_bursts[int(k)] = b
		for id in b.tiles:
			_fx_plain[id] = int(b.plain)
	var tiles: Dictionary = all.get("pulse_tiles", {}).get(level.name, {})
	for k in tiles:
		_pulse_plain[LevelData.parse_tile_key(k)] = int(tiles[k])
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow.material = add
	_glow.draw.connect(_draw_glow)
	add_child(_glow)
	var fm := ShaderMaterial.new()
	fm.shader = Shader.new()
	fm.shader.code = FLASH
	_flash.material = fm
	_flash.show_behind_parent = true
	_flash.draw.connect(_draw_flash)
	add_child(_flash)
	var w := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	w.fill(Color.WHITE)
	_white.set_image(w)


func tick(map: TileMapLayer, screen: int) -> void:
	_clock += 1
	_screen = screen
	visible = Smooth.enabled
	position = map.position
	var now := [map.tile_set]
	var pulses := []
	var g := _level.gfx_set_of(map.tile_set)
	for cell in map.get_used_cells():
		var at := map.get_cell_atlas_coords(cell)
		var id := at.y * _columns + at.x
		if _plain.has(LevelData.tile_key(id, g)):
			now.append_array([cell, id])
		elif _pulse_plain.has(LevelData.tile_key(id, g)):
			pulses.append_array([cell, id])
	if now != _shown:
		_shown = now
		_build(map)
	_rub_pulses(map, pulses)
	_tick_burst(map)
	if _clock % RESHAPE == 0 or _shapes.size() != _bolts.size():
		_shapes = _bolts.map(func(b): return _shape(b[0]))
	if _striking():
		_strike_age += 1
		if _strike.is_empty() or _clock % 5 == 0:
			_strike = _strike_shape()
		if _strike_age == 1 or randf() < 0.15:          # sparks where it lands
			var at: Vector2 = _strike[0][-1]
			for k in 6:
				_sparks.append([at, Vector2(randf_range(-1.6, 1.6), randf_range(-2.0, -0.3)), 0])
	else:
		_strike_age = 0
		_strike = []
	queue_redraw()
	_glow.queue_redraw()
	_flash.queue_redraw()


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
	var img := LevelData.atlas_image(ts)
	var a := Vector2i(id % _columns, id / _columns) * TILE
	var plain: int = _plain[LevelData.tile_key(id, _level.gfx_set_of(ts))]
	var p := Vector2i(plain % _columns, plain / _columns) * TILE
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


func _striking() -> bool:
	return _screen in _strike_screens and not _bolts.is_empty()


## The strike: from the top of the sky over the C64's bolt down to its lowest point, the
## line between broken up by halving it again and again with a sideways jolt each time;
## a few branches off it, down and away.
func _strike_shape() -> Array:
	var top := Vector2(0, 999)
	var bottom := Vector2(0, -999)
	for b in _bolts:
		for q in b[0]:
			if q.y < top.y:
				top = q
			if q.y > bottom.y:
				bottom = q
	top = Vector2(top.x + randf_range(-6, 6), 0)
	var main := _jag(top, bottom, 22.0, 6)
	var branches := []
	for k in randi_range(2, 4):
		var i := randi_range(2, maxi(2, main.size() * 3 / 4))
		var from: Vector2 = main[i]
		var side := -1.0 if randf() < 0.5 else 1.0
		var to := from + Vector2(side * randf_range(8, 22), randf_range(8, 22))
		branches.append(_jag(from, to, 7.0, 3))
	return [main, branches]


func _jag(a: Vector2, b: Vector2, jolt: float, depth: int) -> Array:
	var pts := [a, b]
	var j := jolt
	for d in depth:
		var next := [pts[0]]
		for i in range(1, pts.size()):
			var m: Vector2 = (pts[i - 1] + pts[i]) / 2.0
			var n: Vector2 = (pts[i] - pts[i - 1]).orthogonal().normalized()
			next.append(m + n * randf_range(-j, j))
			next.append(pts[i])
		pts = next
		j *= 0.5
	return pts.map(func(q): return q.floor() + Vector2(0.5, 0.5))


## The colours a bolt crackles in, picked afresh with each new shape.
const COLOURS := [Color(0.75, 0.85, 1.0), Color(0.55, 0.9, 1.0), Color(0.75, 0.6, 1.0),
	Color(1.0, 0.6, 0.9), Color(1.0, 0.95, 0.55), Color(0.65, 1.0, 0.7)]

## A new crackle of the arc: from its first end, a random length (from half the C64's
## zigzag to half again past it, reaching on in jags the way it was going), its middle
## points jumping a pixel about, sometimes a short fork off it, and a random colour.
func _shape(path: Array) -> Array:
	var pts: Array[Vector2] = []
	var keep := clampi(roundi(path.size() * randf_range(0.5, 1.0)), mini(3, path.size()), path.size())
	for i in keep:
		var q: Vector2 = path[i]
		if i > 0 and i < keep - 1 and randf() < 0.3:
			q += Vector2(randi_range(-1, 1), randi_range(-1, 1))
		pts.append(q)
	if keep == path.size() and path.size() > 1 and randf() < 0.5:
		var dir := ((path[-1] as Vector2) - (path[0] as Vector2)).normalized()
		var side := dir.orthogonal()
		for k in randi_range(1, maxi(1, path.size() / 2)):
			pts.append((pts[-1] + dir * 2.0 + side * randi_range(-1, 1)).floor() + Vector2(0.5, 0.5))
	var fork: Array[Vector2] = []
	if randf() < 0.35 and pts.size() > 4:
		var from := pts[randi_range(1, pts.size() - 2)]
		var dir := (pts[-1] - pts[0]).normalized().rotated(randf_range(-1.6, 1.6))
		fork = [from, (from + dir * randf_range(3, 5)).round() + Vector2(0.5, 0.5)]
	return [pts, fork, COLOURS[randi() % COLOURS.size()]]


## v2: a blow or a shot reached `box` (game coordinates). On machinery, it dents it and
## throws sparks; enough of them and it's wrecked.
func struck(box: Rect2i) -> void:
	if not Smooth.enabled or not _engines.has(_screen) or _wrecked.has(_screen):
		return
	var e: Dictionary = _engines[_screen]
	var area := Rect2(e.box[0], e.box[1], e.box[2] - e.box[0], e.box[3] - e.box[1])
	var hit := Rect2(box.position.x - 280, box.position.y - 51 - position.y, box.size.x, box.size.y)
	# (reach: blows this far below it count, for machinery just over the player's head)
	var target := area.grow_side(SIDE_BOTTOM, float(e.get("reach", 0)))
	if not target.intersects(hit) or _clock - _last_dent < 10:
		return
	_last_dent = _clock
	var at := hit.intersection(target).get_center().clamp(area.position, area.end)
	for k in 10:
		_sparks.append([at, Vector2(randf_range(-1.5, 1.5), randf_range(-2.0, 0.5)), 0])
	Sound.effect(Sound.HURT)
	_dents[_screen] = _dents.get(_screen, 0) + 1
	if _dents[_screen] >= int(e.get("hits", 3)):
		_wrecked[_screen] = true
		Sound.effect(Sound.BREAK)
		if debris and map:
			debris.burst_area(map, area, 0.55)
			for k in 4:                                  # it keeps burning and crackling
				debris.smoulder(position + area.position + Vector2(randf() * area.size.x, area.size.y * randf_range(0.2, 0.95)),
					"fire" if k % 2 == 0 else "sparks")
		_flashes.append([area.get_center(), 0])
		for k in 5:                                      # then goes off again, bit by bit
			_pops.append([_clock + 12 + k * randi_range(10, 22),
				area.position + Vector2(randf() * area.size.x, randf() * area.size.y)])
		for k in 30:
			_sparks.append([area.get_center() + Vector2(randf_range(-12, 12), randf_range(-8, 8)),
				Vector2(randf_range(-2, 2), randf_range(-2.5, 0.5)), 0])


## The game line of this screen's engine's underside if `box` (game coordinates) is under
## it and has risen to it, else -1 (wrecked or not, it's still there).
func underside(box: Rect2i) -> int:
	if not _engines.has(_screen):
		return -1
	var e: Dictionary = _engines[_screen]
	var bottom := int(e.get("underside", e.box[3])) + 51 + int(position.y)
	var left := int(e.box[0]) + 280
	var right := int(e.box[2]) + 280
	if box.end.x <= left or box.position.x >= right or box.position.y > bottom:
		return -1
	return bottom


## Is screen point `p` (parent coordinates) by electrical gear: an arc's ends, or the
## screen's engine?
func near_equipment(p: Vector2, reach: float) -> bool:
	var q := p - position
	for b in _bolts:
		var path: Array = b[0]
		if (path[0] as Vector2).distance_to(q) <= reach or (path[-1] as Vector2).distance_to(q) <= reach:
			return true
	if _engines.has(_screen):
		var e: Dictionary = _engines[_screen]
		if Rect2(e.box[0], e.box[1], e.box[2] - e.box[0], e.box[3] - e.box[1]).grow(reach).has_point(q):
			return true
	return false


## Is screen point `p` (parent coordinates) on wrecked machinery? Its lamps are out.
func is_dark(p: Vector2) -> bool:
	if not _wrecked.has(_screen):
		return false
	var e: Dictionary = _engines[_screen]
	return Rect2(e.box[0], e.box[1], e.box[2] - e.box[0], e.box[3] - e.box[1]).has_point(p - position)


## Rub out the C64's pulse on the pipes (only near the pipe: the lamps keep theirs).
func _rub_pulses(map: TileMapLayer, cells: Array) -> void:
	_rub.clear()
	if map.tile_set == null or not _pipes.has(_screen):
		return
	var img := LevelData.atlas_image(map.tile_set)
	for i in range(0, cells.size(), 2):
		var cell: Vector2i = cells[i]
		var id: int = cells[i + 1]
		var a := Vector2i(id % _columns, id / _columns) * TILE
		var plain: int = _pulse_plain[LevelData.tile_key(id, _level.gfx_set_of(map.tile_set))]
		var p := Vector2i(plain % _columns, plain / _columns) * TILE
		for pipe in _pipes[_screen]:
			for y in TILE:
				for x in range(int(pipe[0]) - 2, int(pipe[0]) + 3):
					var lx: int = x - cell.x * TILE
					if lx < 0 or lx >= TILE:
						continue
					var plain_c := img.get_pixel(p.x + lx, p.y + y)
					if img.get_pixel(a.x + lx, a.y + y) != plain_c:
						_rub.append([Vector2(x, cell.y * TILE + y), plain_c])


## Where the pulse in a pipe is: its head's y, or -1 between pulses.
func _pulse_at(pipe: Array, k: int) -> float:
	var travel := 40.0
	var t := float((_clock + k * 23) % 64)
	if t > travel:
		return -1
	return lerpf(float(pipe[1]), float(pipe[2]), t / travel)


func _draw() -> void:
	for r in _rub:
		draw_rect(Rect2(r[0], Vector2.ONE), r[1])
	if md_capture:
		for b in _bolts:
			for e in b[2]:
				draw_rect(Rect2(e[0], Vector2.ONE), e[1])
		_draw_wreck()                     # (only what stays: no sparks, smoke, arcing)
		return
	_draw_burst()
	_draw_wreck()
	if _pipes.has(_screen):
		for k in _pipes[_screen].size():
			var pipe: Array = _pipes[_screen][k]
			var head := _pulse_at(pipe, k)
			if head < 0 or _wrecked.has(_screen):
				continue
			var x := float(pipe[0]) - 1
			for i in 8:                                   # a bright head and a fading tail
				var y := head - i
				if y < float(pipe[1]):
					break
				draw_rect(Rect2(x, roundf(y), 3, 1), Color(1, 1, 1, 1.0 - i / 8.0))
			if randf() < 0.4:                             # a spark jumps off it
				var side := 1.0 if randf() < 0.5 else -1.0
				var a := Vector2(x + 1 + side * 2, roundf(head))
				var b := a + Vector2(side * randf_range(2, 4), randf_range(-3, 1)).round()
				draw_line(a + Vector2(0.5, 0.5), b + Vector2(0.5, 0.5), Color(0.85, 0.95, 1.0), 1.0)
	if _striking():
		for b in _bolts:
			for e in b[2]:                                 # rub out the C64 zigzags (the
				if (e[1] as Color).v > 0.02:                # night sky covers them on black)
					draw_rect(Rect2(e[0], Vector2.ONE), e[1])
		var fade := 1.0 if _clock % 5 < 3 else 0.6          # it flickers as it re-forms
		for br in _strike[1]:
			_polyline(br, Vector2.ZERO, Color(0.7, 0.8, 1.0, 0.8 * fade))
		_polyline(_strike[0], Vector2(1, 0), Color(0.75, 0.88, 1.0, fade))
		_polyline(_strike[0], Vector2.ZERO, Color(1, 1, 1, fade))
		return
	for i in _bolts.size():
		var b: Array = _bolts[i]
		for e in b[2]:
			draw_rect(Rect2(e[0], Vector2.ONE), e[1])          # rub out the C64 zigzag
		var shape: Array = _shapes[i] if i < _shapes.size() else [[], [], b[1]]
		var shadow := Color(0, 0, 0, 0.45)
		_polyline(shape[0], Vector2(2, 2), shadow)
		_polyline(shape[1], Vector2(2, 2), shadow)
		_polyline(shape[0], Vector2.ZERO, (shape[2] as Color).lightened(0.5))
		_polyline(shape[1], Vector2.ZERO, shape[2])


func _draw_glow() -> void:
	if md_capture:
		return
	_draw_burst_glow()
	if _pipes.has(_screen):
		for k in _pipes[_screen].size():
			var pipe: Array = _pipes[_screen][k]
			var head := _pulse_at(pipe, k)
			if head >= 0 and not _wrecked.has(_screen):
				for g in [5, 3, 2]:
					_glow.draw_rect(Rect2(float(pipe[0]) - 1 - g, head - 6 - g, 3 + g * 2, 8 + g * 2),
						Color(0.6, 0.85, 1.0, 0.06))
	if _striking():
		var flick := 0.75 + 0.25 * randf()
		var blue := Color(0.45, 0.6, 1.0)
		for r in [3, 2, 1]:                                 # its glow, wider and fainter
			for o in [Vector2(-r, 0), Vector2(r + 1, 0)]:
				_polyline(_strike[0], o, Color(blue, 0.09 * flick * (4 - r)), _glow)
		for br in _strike[1]:
			_polyline(br, Vector2(1, 0), Color(blue, 0.15 * flick), _glow)
		var at: Vector2 = _strike[0][-1]                    # the glow where it lands
		for g in [10, 6, 3]:
			_glow.draw_rect(Rect2(at - Vector2(g, g * 0.6), Vector2(g * 2, g * 1.2)),
				Color(0.55, 0.7, 1.0, 0.07 * flick))
		# the whole sky lights up a moment as it strikes, then less
		var sky := 0.2 if _strike_age < 4 else 0.05 * flick
		_glow.draw_rect(Rect2(0, 0, 320, 160), Color(0.35, 0.42, 0.6, sky))
		return
	for i in _bolts.size():
		var b: Array = _bolts[i]
		var shape: Array = _shapes[i] if i < _shapes.size() else [[], [], b[1]]
		var c: Color = shape[2]
		var flick := 0.7 + 0.3 * randf()
		for o in [Vector2(-1, 0), Vector2(1, 0)]:
			_polyline(shape[0], o, Color(c, 0.18 * flick), _glow)


## The tile the C64 draws its arc frame `at` (of tile set `ts`) on; `at` if not one.
func plain_of(ts: TileSet, at: Vector2i) -> Vector2i:
	var id := at.y * _columns + at.x
	if _sky_bursts.has(_screen) and _level.gfx_set_of(ts) == 0 and _fx_plain.has(id):
		var p: int = _fx_plain[id]
		return Vector2i(p % _columns, p / _columns)
	var k = LevelData.tile_key(id, _level.gfx_set_of(ts))
	if not _plain.has(k):
		return at
	var plain: int = _plain[k]
	return Vector2i(plain % _columns, plain / _columns)


## Is tile `at` of tile set `ts` one of the C64's arc frames?
func is_arc_tile(ts: TileSet, at: Vector2i) -> bool:
	return _plain.has(LevelData.tile_key(at.y * _columns + at.x, _level.gfx_set_of(ts)))


func _draw_flash() -> void:
	if _bolts.is_empty() or map == null or md_capture:
		return
	# how much lighter: up to about half again, jumping with the bolt
	_flash.draw_texture_rect(_white, Rect2(Vector2.ZERO, Vector2(320, 160)), false,
		Color(1, 1, 1, 0.5 * randf() * minf(1.0, _bolts.size() / 2.0)))


## A wrecked engine: its lamps out, scorch marks, sparks spitting now and then and smoke.
func _draw_wreck() -> void:
	var due := []
	for p in _pops:
		if _clock >= p[0]:
			_flashes.append([p[1], 0])
			Sound.effect(Sound.HURT)
			for k in 8:
				_sparks.append([p[1], Vector2(randf_range(-1.8, 1.8), randf_range(-2.2, 0.4)), 0])
			if debris and map:
				debris.burst_area(map, Rect2(p[1] - Vector2(6, 6), Vector2(12, 12)), 0.6)
		else:
			due.append(p)
	_pops = due
	var lit := []
	for f in _flashes:                                   # a white-hot puff, cooling as it grows
		f[1] += 1
		if f[1] < 10:
			var r: float = 2.0 + f[1] * 0.9
			var c := Color(1, 1, 0.85).lerp(Color(1, 0.45, 0.1), f[1] / 10.0)
			draw_rect(Rect2(f[0] - Vector2(r, r * 0.8), Vector2(r * 2, r * 1.6)).abs(), Color(c, 0.85 - f[1] * 0.07))
			lit.append(f)
	_flashes = lit
	var keep := []
	for sp in _sparks:                                   # sparks from blows, either way
		sp[2] += 1
		sp[1].y += 0.15
		sp[0] += sp[1]
		if sp[2] < 22:
			draw_rect(Rect2(sp[0].round(), Vector2.ONE), Color(1, 0.85 - sp[2] * 0.02, 0.3))
			keep.append(sp)
	_sparks = keep
	if not _wrecked.has(_screen):
		return
	var e: Dictionary = _engines[_screen]
	var area := Rect2(e.box[0], e.box[1], e.box[2] - e.box[0], e.box[3] - e.box[1])
	for l in e.lamps:
		draw_rect(Rect2(l[0] - 1, l[1], 3, 2), Color(0.08, 0.06, 0.04))
		if randf() < 0.01 and not md_capture:                               # a dying lamp flickers once in a while
			draw_rect(Rect2(l[0], l[1], 1, 1), Color(1, 0.9, 0.5))
	var rng := RandomNumberGenerator.new()
	rng.seed = _screen * 31 + 7
	for k in 6:                                          # scorch marks
		var spot := area.position + Vector2(rng.randf() * area.size.x, rng.randf() * area.size.y)
		draw_rect(Rect2(spot.round(), Vector2(rng.randi_range(3, 7), rng.randi_range(2, 4))), Color(0, 0, 0, 0.35))
	for k in 3:                                          # holes torn in it, with ragged edges
		var hole := area.position + Vector2(rng.randf_range(4, area.size.x - 10), rng.randf_range(4, area.size.y - 10))
		var w := rng.randi_range(4, 8)
		for row in rng.randi_range(3, 6):
			var cut := rng.randi_range(0, 2)
			draw_rect(Rect2(hole.x + cut, hole.y + row, w - cut - rng.randi_range(0, 2), 1), Color(0.02, 0.02, 0.02))
	if e.has("pipe_break") and _pipes.has(_screen):     # the pipe snapped, arcing across the gap
		for pipe in _pipes[_screen]:
			var gy := float(e.pipe_break)
			draw_rect(Rect2(float(pipe[0]) - 2, gy, 5, 5), Color(0.05, 0.04, 0.02))
			draw_rect(Rect2(float(pipe[0]) - 1, gy - 1, 3, 1), Color(0.6, 0.5, 0.35))
			draw_rect(Rect2(float(pipe[0]) - 1, gy + 5, 3, 1), Color(0.6, 0.5, 0.35))
			if (_clock / 3) % 5 < 2 and not md_capture:
				var a := Vector2(float(pipe[0]) + 0.5, gy - 0.5)
				var b := Vector2(float(pipe[0]) + 0.5, gy + 5.5)
				var mid := (a + b) / 2 + Vector2(randf_range(-2, 2), 0).round()
				draw_line(a, mid, Color(0.85, 0.95, 1.0), 1.0)
				draw_line(mid, b, Color(0.85, 0.95, 1.0), 1.0)
	if md_capture:
		return
	if (_clock % 50) < 4 and randf() < 0.7:
		var from := area.position + Vector2(randf() * area.size.x, area.size.y * randf_range(0.5, 0.9))
		for k in 4:
			_sparks.append([from, Vector2(randf_range(-1.2, 1.2), randf_range(-1.6, 0.2)), 0])
	for k in 8:                                          # smoke from the top
		var phase := fmod(_clock * 0.45 + k * 11.0, 50.0)
		var x := area.position.x + 8 + k * 5 + sin(phase * 0.15 + k) * 3.0
		var y := area.position.y + 4 - phase * 0.6
		var size := 1.0 + floorf(phase / 16.0)
		draw_rect(Rect2(Vector2(x, y).round(), Vector2(size, size)), Color(0.5, 0.5, 0.52, 0.3 * (1.0 - phase / 50.0)))


func _polyline(pts: Array, off: Vector2, c: Color, on: CanvasItem = self) -> void:
	for i in range(1, pts.size()):
		on.draw_line(pts[i - 1] + off, pts[i] + off, c, 1.0)


## The sky burst followed from the C64's tiles: a missile tile on screen says how far
## along it is (eased between its steps); the burst tile appearing starts a burst.
func _tick_burst(map: TileMapLayer) -> void:
	var cfg: Dictionary = _sky_bursts.get(_screen, {})
	var bursting := false
	if not cfg.is_empty() and map.tile_set != null and _level.gfx_set_of(map.tile_set) == 0:
		var tiles: Array = cfg.tiles
		var first_burst := tiles.find(int(cfg.burst))
		var step := -1
		for cell in map.get_used_cells():
			var at := map.get_cell_atlas_coords(cell)
			var i := tiles.find(at.y * _columns + at.x)
			if i < 0:
				continue
			if i < first_burst:
				step = maxi(step, i)
			elif i == first_burst:
				bursting = true
		if step >= 0:
			if step != _missile_step:
				_missile_step = step
				_missile_since = _clock
			var along := (step + minf((_clock - _missile_since) / 3.0, 1.0)) / float(first_burst)
			_missile = clampf(along, 0.0, 1.0)
			var path: Array = cfg.path
			_trail.push_front(Vector2(path[0], path[1]).lerp(Vector2(path[2], path[3]), _missile))
		else:
			_missile_step = -1
			_missile = -1.0
		if bursting and not _was_burst:
			_start_burst(Vector2(cfg.path[2], cfg.path[3]))
	_was_burst = bursting
	if _missile < 0.0 and not _trail.is_empty():
		_trail.pop_back()                                # the trail thins out behind it
	while _trail.size() > 14:
		_trail.pop_back()
	for b in _burst:
		b[1] += 1
	_burst = _burst.filter(func(b): return b[1] < 40)
	for e in _embers:
		e[2] += 1
		e[1] *= 0.97
		e[1].y += 0.025
		e[0] += e[1]
	_embers = _embers.filter(func(e): return e[2] < e[3])
	for s in _smoke:
		s[2] += 1
		if s[2] > 0:
			s[0] += s[1]
			s[1] *= 0.985
	_smoke = _smoke.filter(func(s): return s[2] < s[3])


func _start_burst(at: Vector2) -> void:
	_burst.append([at, 0, randi() % 1000])
	for k in 36:
		var v := Vector2.from_angle(randf() * TAU) * randf_range(0.4, 2.2)
		_embers.append([at, v, 0, randi_range(30, 75)])
	for k in 9:
		var off := Vector2(randf_range(-5, 5), randf_range(-4, 4))
		_smoke.append([at + off, Vector2(randf_range(0.02, 0.12), randf_range(-0.08, 0.0)),
			-randi_range(4, 16), randi_range(90, 150), randf_range(2.5, 4.5)])


func _bayer4(x: int, y: int) -> float:
	const M := [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
	return (M[(y & 3) * 4 + (x & 3)] + 0.5) / 16.0


func _hash_noise(x: int, y: int) -> float:
	var n := (x * 374761393 + y * 668265263) & 0x7fffffff
	n = ((n ^ (n >> 13)) * 1274126177) & 0x7fffffff
	return float(n % 1000) / 1000.0


func _draw_burst() -> void:
	# the missile: a smoke trail, fire close behind, a white-hot head
	for i in range(_trail.size() - 1, -1, -1):
		var q: Vector2 = _trail[i]
		var f := float(i) / 14.0
		var c := Color(1, 0.95, 0.7)
		if i >= 4:
			c = Color(0.45, 0.43, 0.42, 0.55 * (1.0 - f))
		elif i > 0:
			c = Color(1, 0.55, 0.15, 1.0 - f)
		draw_rect(Rect2(q.floor(), Vector2.ONE), c)
	# smoke left by bursts: soft grey puffs, dithered, drifting, fading
	for s in _smoke:
		if s[2] < 0:
			continue
		var life: float = float(s[2]) / s[3]
		var r: float = s[4] + life * 4.0
		var fade: float = (1.0 - life) * minf(1.0, s[2] / 8.0) * 0.55
		var p: Vector2 = s[0]
		for y in range(int(-r), int(r) + 1):
			for x in range(int(-r), int(r) + 1):
				var d := Vector2(x, y).length() / r
				if d > 1.0:
					continue
				var px := int(p.x) + x
				var py := int(p.y) + y
				if (1.0 - d) * fade * 1.6 < _bayer4(px, py):
					continue
				var g := 0.3 + 0.12 * (1.0 - d) - 0.08 * float(y) / r
				draw_rect(Rect2(px, py, 1, 1), Color(g, g * 0.97, g * 0.95, 0.7))
	# the fireball: ragged, white to yellow to orange to red as it swells and dies
	for b in _burst:
		var t: int = b[1]
		var at: Vector2 = b[0]
		var r := 2.0 + 9.0 * (1.0 - exp(-t / 5.0))
		var heat := clampf(1.0 - t / 32.0, 0.0, 1.0)
		for y in range(int(-r) - 1, int(r) + 2):
			for x in range(int(-r) - 1, int(r) + 2):
				var n := _hash_noise(x + b[2], y + (t >> 2))
				var d := Vector2(x, y).length() / (r * (0.75 + 0.4 * n))
				if d > 1.0:
					continue
				var px := int(at.x) + x
				var py := int(at.y) + y
				var hot := heat * (1.0 - d * 0.7) + 0.15 * n
				if hot < 0.12 + _bayer4(px, py) * 0.25:
					continue                                # it breaks up into holes as it dies
				var c := Color(0.35, 0.12, 0.06)
				if hot > 0.8:
					c = Color(1, 1, 0.85)
				elif hot > 0.6:
					c = Color(1, 0.88, 0.35)
				elif hot > 0.42:
					c = Color(1, 0.55, 0.12)
				elif hot > 0.28:
					c = Color(0.8, 0.22, 0.06)
				draw_rect(Rect2(px, py, 1, 1), c)
	# embers falling away, flickering out
	for e in _embers:
		var life: float = float(e[2]) / e[3]
		if randf() < life * 0.5:
			continue
		var c := Color(0.75, 0.25, 0.08)
		if life < 0.3:
			c = Color(1, 0.9, 0.5)
		elif life < 0.7:
			c = Color(1, 0.55, 0.15)
		draw_rect(Rect2((e[0] as Vector2).floor(), Vector2.ONE), c)


func _draw_burst_glow() -> void:
	if not _trail.is_empty() and _missile >= 0.0:
		var h: Vector2 = _trail[0]
		for g in [4.0, 2.5]:
			_glow.draw_circle(h + Vector2(0.5, 0.5), g, Color(1, 0.6, 0.2, 0.12))
	for b in _burst:
		var t: int = b[1]
		var at: Vector2 = b[0]
		var k := exp(-t / 8.0)
		for g in [26.0, 20.0, 15.0, 10.0, 6.0]:            # soft and round
			_glow.draw_circle(at, g, Color(1, 0.6, 0.25, 0.05 * k))
		if t < 3:                                        # the flash lights the whole sky
			_glow.draw_rect(Rect2(0, 0, 320, 160), Color(1, 0.75, 0.5, 0.12))


## md: the bolts of every arc tile seen: {"tile id": [[path [x, y, ...], colour [r, g, b]], ...]}
func md_log() -> Dictionary:
	var out := {}
	for key in _found:
		var bolts := []
		for b in _found[key]:
			var pts := []
			for q in b[0]:
				pts.append_array([q.x, q.y])
			bolts.append([pts, [b[1].r, b[1].g, b[1].b]])
		out[str(key[1])] = bolts
	return out


## md: start with this screen's engine wrecked (to capture how it looks)
func md_wreck(screen: int) -> void:
	_wrecked[screen] = true
