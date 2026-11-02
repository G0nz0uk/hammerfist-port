class_name Lights
extends Node2D
## v2: shadows and lights. Under the sprites: a soft shadow on the floor below the player
## and each enemy, smaller and fainter the higher they are. Added on top: the light of the
## scenery's lamps (those in res://v2/lights.json, and little white or yellow spots found
## in the tiles), round the player's shot, round explosions.
## A light's glow falls off like a real one's, in bands as a 16-bit game would draw it:
## the more pixels a lamp has and the brighter its colour, the wider and stronger it is,
## and one near a floor (or a ceiling lamp over one) lights a pool on it.

const TILE := 32
const DATA := "res://v2/lights.json"
const BANDS := 8                # steps in a glow, from its edge to its middle

var player: Player
var actors: Actors
var level: LevelData
var floors: Array = []

var shadows := Node2D.new()     # put under the sprites by Game
var _glow := Node2D.new()       # added on top
## v2: gloom, multiplying the scenery darker (under the sprites; put there by Game):
## a night screen's tint (screens.json "night": screen -> [r, g, b], not over its open
## sky), and darkness round a lamp or computer screen that has gone out for good.
var gloom := Node2D.new()
var night := {}                 # screen -> Color
var sky_mask := func() -> Texture2D: return null
var broken_screens := func() -> Array: return []
var _screen := -1
var _origin := Vector2.ZERO
const POOL_DARK := 0.42         # how dark it gets round a light that is out
const GLOOM := """
shader_type canvas_item;
render_mode blend_mul;
uniform sampler2D sky : filter_nearest;
uniform bool has_sky = false;
uniform vec2 origin;
varying vec2 local;
void vertex() { local = VERTEX; }
void fragment() {
	vec2 p = floor(local - origin);
	float open = 0.0;
	if (has_sky && p.x >= 0.0 && p.y >= 0.0 && p.x < 320.0 && p.y < 160.0)
		open = texelFetch(sky, ivec2(p), 0).a;
	COLOR = open > 0.5 ? vec4(1.0) : vec4(COLOR.rgb, 1.0);
}
"""
var _columns := 16
var _lamps := []                # [middle, radius, colour, glow reach, strength, kind] on the screen now
var _shown := []
var _found := {}                # [tile set, tile] -> lamps in it
var _listed := {}               # screen -> [[Rect2i in the map, kind], ...] (lights.json)
var _halos := {}                # glow reach -> its banded falloff texture
## Each lamp seen on this screen, by where it is: [lamp, lit, how lit it is now (0-1),
## times it went on or off]. Glows fade in and out rather than snap, and a lamp the C64
## keeps flashing glows at half strength.
var _fade := {}
var _fade_screen := -1
const FADE_STEP := 0.06         # per frame
var _clock := 0
## Whether a screen point's lamps are out (Arcs.is_dark: wrecked machinery).
var dark := func(_p: Vector2) -> bool: return false
## Whether a tile is an arc frame (Arcs.is_arc_tile): its white zigzags are not lamps.
var not_lamp := func(_ts: TileSet, _at: Vector2i) -> bool: return false


func setup(the_level: LevelData, the_player: Player, the_actors: Actors) -> void:
	level = the_level
	player = the_player
	actors = the_actors
	_columns = int(level.data.atlas_columns)
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	var mine: Dictionary = all.get(level.name, {})
	for k in mine:
		_listed[int(k)] = mine[k].map(func(e): return [Rect2i(e[0], e[1], e[2], e[3]),
			e[4] if e.size() > 4 else "lamp"])
	shadows.draw.connect(_draw_shadows)
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow.material = add
	_glow.draw.connect(_draw_glow)
	add_child(_glow)
	var gm := ShaderMaterial.new()
	gm.shader = Shader.new()
	gm.shader.code = GLOOM
	gloom.material = gm
	gloom.draw.connect(_draw_gloom)


func tick(map: TileMapLayer, screen: int) -> void:
	_clock += 1
	visible = Smooth.enabled
	shadows.visible = Smooth.enabled
	var now := [map.tile_set, screen, map.position]
	for cell in map.get_used_cells():
		var at := map.get_cell_atlas_coords(cell)
		now.append(at)
	if now != _shown:
		_shown = now
		_find_lamps(map, screen)
	shadows.queue_redraw()
	_glow.queue_redraw()
	_screen = screen
	_origin = map.position
	gloom.visible = Smooth.enabled
	var m := gloom.material as ShaderMaterial
	var sky: Texture2D = sky_mask.call()
	m.set_shader_parameter("has_sky", sky != null)
	if sky != null:
		m.set_shader_parameter("sky", sky)
	m.set_shader_parameter("origin", _origin)
	gloom.queue_redraw()


# --- shadows ---

func _draw_shadows() -> void:
	if player and player.view.visible and not player.riding:
		var cx := player.x - 280 + 12 + player.view.position.x
		var feet := player.y - 51 + Player.FEET + player.view.position.y
		_shadow(cx, feet, 18)
	if actors == null:
		return
	for a in actors.actors:
		if a == null or not is_instance_valid(a.view) or not a.view.visible or a.state >= 0xF0 and a.state != 0xFC:
			continue
		var box := _drawn_box(a)
		if box.size != Vector2.ZERO:
			# under its feet, not the middle of all of it (an arm held out with a gun);
			# only those on the ground: a flying robot's would land on the wall behind it
			var feet := _feet_span(a, box.end.y)
			if feet.size.x <= 0:
				feet = box
			_shadow(feet.get_center().x, box.end.y, clampf(feet.size.x + 6, 8, 26), 6)


var _used := {}                 # texture -> the rectangle of its coloured pixels


## Where an actor's coloured pixels are on screen now, as drawn (glide included), or an
## empty rectangle.
func _drawn_box(a: Actors.Actor) -> Rect2:
	var box := Rect2()
	var any := false
	for p in a.view.get_children():
		var sp := p as Sprite2D
		if sp == null or not sp.visible or sp.texture == null:
			continue
		var used := _used_rect(sp.texture)
		if used.size == Vector2.ZERO:
			continue
		if sp.flip_h:
			used.position.x = sp.texture.get_width() - used.end.x
		var r := Rect2(sp.global_position + used.position, used.size)
		box = r if not any else box.merge(r)
		any = true
	return box


var _soles := {}                # texture -> the span of its lowest 3 rows' pixels


## Across an actor's lowest pixels (those within 3 rows of `bottom`, as drawn).
func _feet_span(a: Actors.Actor, bottom: float) -> Rect2:
	var span := Rect2()
	var any := false
	for p in a.view.get_children():
		var sp := p as Sprite2D
		if sp == null or not sp.visible or sp.texture == null:
			continue
		var used := _used_rect(sp.texture)
		if used.size == Vector2.ZERO or absf(sp.global_position.y + used.end.y - bottom) > 1.0:
			continue
		if not _soles.has(sp.texture):
			var img := sp.texture.get_image()
			var lo := int(used.end.x)
			var hi := int(used.position.x) - 1
			for y in range(int(used.end.y) - 3, int(used.end.y)):
				for x in range(int(used.position.x), int(used.end.x)):
					if img.get_pixel(x, y).a > 0.5:
						lo = mini(lo, x)
						hi = maxi(hi, x)
			_soles[sp.texture] = Rect2(lo, used.end.y - 3, maxi(0, hi - lo + 1), 3)
		var sole: Rect2 = _soles[sp.texture]
		if sole.size.x <= 0:
			continue
		if sp.flip_h:
			sole.position.x = sp.texture.get_width() - sole.end.x
		var r := Rect2(sp.global_position + sole.position, sole.size)
		span = r if not any else span.merge(r)
		any = true
	return span


func _used_rect(t: Texture2D) -> Rect2:
	if not _used.has(t):
		_used[t] = Rect2(t.get_image().get_used_rect())
	return _used[t]


## A shadow on the first floor at or below `feet`, under `cx`.
func _shadow(cx: float, feet: float, width: float, near := 90.0) -> void:
	var best := -1.0
	for f in floors:
		var fy := float(f[1]) - 51
		var x0 := float(f[0]) * 2 - 24
		var x1 := float(f[2]) * 2 - 24
		if fy >= feet - 3 and fy - feet < near and cx >= x0 and cx < x1 and (best < 0 or fy < best):
			best = fy
	if best < 0:
		return
	var k := 1.0 - clampf((best - feet) / 90.0, 0, 0.8)
	var w := width * k
	var a := 0.38 * k
	for row in [[-1, 0.6], [0, 1.0], [1, 0.7]]:
		var rw := roundf(w * row[1])
		shadows.draw_rect(Rect2(roundf(cx - rw / 2), best + row[0], rw, 1), Color(0, 0, 0, a))


# --- lights ---

## The lamps on screen: those listed for it that are still lit, and little lamps found
## in the tiles (small spots of white or yellow with darker pixels round them).
func _find_lamps(map: TileMapLayer, screen: int) -> void:
	_lamps.clear()
	if screen != _fade_screen:
		_fade.clear()
		_fade_screen = screen
	for f in _fade.values():
		f[1] = false
	if map.tile_set == null:
		return
	var img := (map.tile_set.get_source(0) as TileSetAtlasSource).texture.get_image()
	var boxes := []
	for e in _listed.get(screen, []):
		var box: Rect2i = e[0]
		boxes.append(Rect2(box).grow(4))
		# the light is the box's brightest colour; nothing bright enough and it is out
		var top := 0.0
		for y in range(box.position.y, box.end.y):
			for x in range(box.position.x, box.end.x):
				top = maxf(top, _map_pixel(map, img, Vector2i(x, y)).get_luminance())
		if top <= 0.35:
			if not _fade.has(Vector2i(box.position)):    # out before we came: dark already
				var n := maxi(4, box.size.x * box.size.y / 4)
				_add_lamp(map.position + Vector2(box.get_center()), n, Color.WHITE, e[1])
				_fade[Vector2i(box.position)] = [_lamps.pop_back(), false, 0.0, 1, false]
			_seen(Vector2i(box.position), null)
			continue
		var sum := Vector2.ZERO
		var n := 0
		var colour := Color.WHITE
		for y in range(box.position.y, box.end.y):
			for x in range(box.position.x, box.end.x):
				var c := _map_pixel(map, img, Vector2i(x, y))
				if c.get_luminance() >= top - 0.05:
					sum += Vector2(x, y)
					n += 1
					colour = c
		_add_lamp(map.position + sum / n + Vector2(0.5, 0.5), n, colour, e[1])
		_seen(Vector2i(box.position), _lamps[-1])
	for cell in map.get_used_cells():
		var at := map.get_cell_atlas_coords(cell)
		for l in _lamps_in(map.tile_set, at):
			var mid: Vector2 = Vector2(cell * TILE) + l[0]
			if not boxes.any(func(b): return b.has_point(mid)):
				_add_lamp(map.position + mid, roundi((l[1] - 2.0) / 0.3), l[2], "lamp")
				_seen(Vector2i(mid.round()) + Vector2i(0, 100000), _lamps[-1])
	for k in _fade:                         # those not found any more went out
		var f: Array = _fade[k]
		if not f[1] and f[4]:
			f[3] += 1
		f[4] = f[1]


## Gloom: the night's tint, then darkness round each light gone out for good (a lamp
## the C64 flashes on and off is not out), deepening as its glow fades; in bands.
func _draw_gloom() -> void:
	if night.has(_screen):
		gloom.draw_rect(Rect2(_origin, Vector2(320, 160)), night[_screen])
	for f in _fade.values():
		var lit: float = 0.0 if dark.call(f[0][0]) else f[2]   # (wrecked machinery: out)
		if lit >= 1.0 or f[3] >= 2:
			continue
		_dark_pool(f[0][0], f[0][3] * 1.7, (1.0 - lit) * POOL_DARK)
	for r in broken_screens.call():
		_dark_pool((r as Rect2).get_center(), clampf(maxf(r.size.x, r.size.y) * 1.4, 18.0, 44.0), POOL_DARK * 0.8)


func _dark_pool(mid: Vector2, reach: float, depth: float) -> void:
	const BANDS := 4
	for i in BANDS:                       # each band darkens what is inside it a bit more
		var r := reach * (1.0 - float(i) / BANDS)
		var k := 1.0 - depth / BANDS
		gloom.draw_circle(mid, r, Color(k, k, k * 1.02))


## Lamp `lamp` (null: out) at `key`, for its fade.
func _seen(key: Vector2i, lamp: Variant) -> void:
	if not _fade.has(key):
		if lamp == null:
			return
		_fade[key] = [lamp, true, 1.0, 0, true]       # [.., lit before this look]
		return
	var f: Array = _fade[key]
	if lamp != null:
		f[0] = lamp
		f[1] = true
		if not f[4]:
			f[3] += 1


## A lamp of `n` pixels: its glow's reach and strength come from its size and brightness.
func _add_lamp(mid: Vector2, n: int, colour: Color, kind: String) -> void:
	var b := colour.get_luminance()
	var reach := clampf(6.0 + 3.2 * sqrt(n), 8, 40) * (0.6 + 0.4 * b)
	var strength := clampf(0.09 + 0.012 * sqrt(n), 0.1, 0.2) * (0.5 + 0.5 * b)
	_lamps.append([mid, 2.0 + n * 0.3, colour, roundi(reach), strength, kind])


func _map_pixel(map: TileMapLayer, img: Image, p: Vector2i) -> Color:
	var at := map.get_cell_atlas_coords(p / TILE)
	if at.x < 0:
		return Color.BLACK
	return img.get_pixelv(at * TILE + p % TILE)


## Is screen point `p` within `reach` pixels of a lamp on this screen?
func near_lamp(p: Vector2, reach: float) -> bool:
	for l in _lamps:
		if (l[0] as Vector2).distance_to(p) <= l[1] + reach:
			return true
	return false


func _lamps_in(ts: TileSet, at: Vector2i) -> Array:
	var key := [ts, at]
	if _found.has(key):
		return _found[key]
	if not_lamp.call(ts, at):
		_found[key] = []
		return []
	var img := (ts.get_source(0) as TileSetAtlasSource).texture.get_image()
	var o := at * TILE
	var lit := {}
	for y in TILE:
		for x in TILE:
			var c := img.get_pixel(o.x + x, o.y + y)
			if _is_lamp_colour(c):
				lit[Vector2i(x, y)] = c
	var out := []
	var seen := {}
	for start in lit:
		if seen.has(start):
			continue
		var comp: Array[Vector2i] = []
		var stack: Array[Vector2i] = [start]
		seen[start] = true
		while not stack.is_empty():
			var q: Vector2i = stack.pop_back()
			comp.append(q)
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var n: Vector2i = q + d
				if lit.has(n) and not seen.has(n):
					seen[n] = true
					stack.append(n)
		if comp.size() < 2 or comp.size() > 12:
			continue
		var mid := Vector2.ZERO
		for q in comp:
			mid += Vector2(q)
		mid = mid / comp.size() + Vector2(0.5, 0.5)
		# only a spot in the dark is a lamp: most pixels round it must be dim
		var dim := 0
		var near := 0
		for d in [Vector2i(-2, 0), Vector2i(2, 0), Vector2i(0, -2), Vector2i(0, 2), Vector2i(-3, -1), Vector2i(3, 1)]:
			var p: Vector2i = Vector2i(mid) + d
			if p.x < 0 or p.y < 0 or p.x >= TILE or p.y >= TILE:
				continue
			near += 1
			if img.get_pixel(o.x + p.x, o.y + p.y).get_luminance() < 0.35:
				dim += 1
		if near > 0 and dim * 3 >= near * 2:
			out.append([mid, 2.0 + comp.size() * 0.3, lit[comp[0]]])
	_found[key] = out
	return out


func _is_lamp_colour(c: Color) -> bool:
	return c.is_equal_approx(C64Sprites.PALETTE[1]) or c.is_equal_approx(C64Sprites.PALETTE[7])


func _draw_glow() -> void:
	for f in _fade.values():
		f[2] = move_toward(f[2], 1.0 if f[1] else 0.0, FADE_STEP)
		var l: Array = f[0]
		if f[2] <= 0.0 or dark.call(l[0]):
			continue
		var flashing := 0.5 if f[3] >= 2 else 1.0
		_light(l, (0.93 + 0.07 * sin(_clock * 0.07 + l[0].x * 0.3)) * f[2] * flashing)
	if player and player.shot_view.visible and player.shot_view.texture:
		var s := player.shot_view
		_halo(s.position + s.texture.get_size() / 2, 11, C64Sprites.PALETTE[7], 0.16)
	if actors == null:
		return
	for a in actors.actors:
		if a == null or not is_instance_valid(a.view) or not a.view.visible:
			continue
		if a.state >= 0xF4 and a.state <= 0xF7:
			var mid := Vector2((a.left + a.right) / 2.0 - 280, (a.top + a.bottom) / 2.0 - 51)
			_halo(mid, 22, Color(1, 0.85, 0.5), 0.12 * (0.7 + 0.3 * randf()))
		elif a.state < 0xF0 and actors.level.level1_routine(a.ai_routine) != 0x9566:
			_robot_light(a)


## A red light blinks on a walking robot's head now and then (on the ground: not the
## flying ones).
func _robot_light(a: Actors.Actor) -> void:
	if (_clock + a.index * 17) % 60 >= 6:
		return
	var box := _drawn_box(a)
	if box.size == Vector2.ZERO:
		return
	var below := _floor_under(box.get_center().x, box.end.y - 3)
	if below < 0 or below - box.end.y > 6:
		return
	var top := Vector2(roundf(box.get_center().x), box.position.y + 1)
	_halo(top + Vector2(0.5, 0.5), 9, Color(1, 0.2, 0.1), 0.14)
	_glow.draw_rect(Rect2(top, Vector2.ONE), Color(1, 0.4, 0.3, 0.9))


## A lamp's light: the glow round it, a cone down from a ceiling lamp, and the pool it
## lights on the floor below (fainter the further down the floor is).
func _light(l: Array, hum: float) -> void:
	var mid: Vector2 = l[0]
	var reach: int = l[3]
	var c: Color = (l[2] as Color).lightened(0.25)
	var strength: float = l[4] * hum
	if l[5] == "down":
		strength *= 0.55                    # ceiling lamps: the cone and pool are glare enough
	_halo(mid, reach, c, strength)
	var floor_y := _floor_under(mid.x, mid.y + 2)
	if floor_y < 0:
		return
	var drop := floor_y - mid.y
	if l[5] == "down":
		# the cone: bands widening towards the floor, fading as they go down
		for y in range(int(mid.y) + 2, int(floor_y) - 2):
			var t := (y - mid.y) / drop
			for band in 3:
				var w := roundf(lerpf(reach * 0.6, reach * 1.8, t) * (1.0 - band * 0.3))
				_glow.draw_rect(Rect2(roundf(mid.x - w / 2), y, w, 1), Color(c, strength * 0.22 * (1.0 - t * 0.6)))
		_pool(mid.x, floor_y, reach * 2.2, c, strength)
	elif drop < reach * 3.0:
		_pool(mid.x, floor_y, reach * 1.6, c, strength * (1.0 - drop / (reach * 3.0)))


## A pool of light on a floor: an oval in rows, brighter towards the middle.
func _pool(cx: float, floor_y: float, width: float, c: Color, strength: float) -> void:
	for row in 5:
		var e := absf(row - 1.5) / 2.5
		var w := width * sqrt(maxf(0.0, 1.0 - e * e))
		for band in 3:
			var bw := roundf(w * (1.0 - band * 0.3))
			_glow.draw_rect(Rect2(roundf(cx - bw / 2), floor_y - 2 + row, bw, 1), Color(c, strength * 0.6))


## The nearest floor line at or below `y` under `x`, or -1.
func _floor_under(x: float, y: float) -> float:
	var best := -1.0
	for f in floors:
		var fy := float(f[1]) - 51
		if fy >= y and x >= float(f[0]) * 2 - 24 and x < float(f[2]) * 2 - 24 and (best < 0 or fy < best):
			best = fy
	return best


## A glow round `mid` reaching `radius` pixels, `strength` at its middle.
func _halo(mid: Vector2, radius: float, c: Color, strength: float) -> void:
	var r := maxi(2, roundi(radius))
	_glow.draw_texture(_halo_texture(r), (mid - Vector2(r, r)).round(), Color(c, strength * 3.0))


## Light falling off as 1 / (1 + (d / r0)^2), cut to nothing at `r` and stepped into
## BANDS, in whole pixels; white, tinted when drawn.
func _halo_texture(r: int) -> Texture2D:
	if _halos.has(r):
		return _halos[r]
	var img := Image.create_empty(r * 2, r * 2, false, Image.FORMAT_RGBA8)
	var r0 := r * 0.3
	var edge := 1.0 / (1.0 + pow(r / r0, 2))
	for y in r * 2:
		for x in r * 2:
			var d := Vector2(x + 0.5 - r, y + 0.5 - r).length()
			var g := clampf((1.0 / (1.0 + pow(d / r0, 2)) - edge) / (1.0 - edge), 0, 1)
			img.set_pixel(x, y, Color(1, 1, 1, floorf(g * BANDS) / BANDS))
	_halos[r] = ImageTexture.create_from_image(img)
	return _halos[r]
