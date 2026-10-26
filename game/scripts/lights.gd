class_name Lights
extends Node2D
## v2: shadows and lights. Under the sprites: a soft shadow on the floor below the player
## and each enemy, smaller and fainter the higher they are. Added on top: a halo round
## the scenery's little lamps (small white or yellow spots), round the player's shot,
## round explosions, and on robots their bright bits glow and a beacon blinks.

const TILE := 32

var player: Player
var actors: Actors
var level: LevelData
var floors: Array = []

var shadows := Node2D.new()     # put under the sprites by Game
var _glow := Node2D.new()       # added on top
var _columns := 16
var _lamps := []                # [middle, radius, colour] on the screen now
var _shown := []
var _found := {}                # [tile set, tile] -> lamps in it
var _bright := {}               # texture -> its bright pixels
var _clock := 0
## Whether a screen point's lamps are out (Arcs.is_dark: wrecked machinery).
var dark := func(_p: Vector2) -> bool: return false


func setup(the_level: LevelData, the_player: Player, the_actors: Actors) -> void:
	level = the_level
	player = the_player
	actors = the_actors
	_columns = int(level.data.atlas_columns)
	shadows.draw.connect(_draw_shadows)
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow.material = add
	_glow.draw.connect(_draw_glow)
	add_child(_glow)


func tick(map: TileMapLayer) -> void:
	_clock += 1
	visible = Smooth.enabled
	shadows.visible = Smooth.enabled
	var now := [map.tile_set]
	for cell in map.get_used_cells():
		var at := map.get_cell_atlas_coords(cell)
		now.append(at)
	if now != _shown:
		_shown = now
		_find_lamps(map)
	shadows.queue_redraw()
	_glow.queue_redraw()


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
		# from what is drawn: the lowest coloured pixel row and the middle of the pieces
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
		if any:
			_shadow(box.get_center().x, box.end.y, clampf(box.size.x, 8, 26))


var _used := {}                 # texture -> the rectangle of its coloured pixels


func _used_rect(t: Texture2D) -> Rect2:
	if not _used.has(t):
		_used[t] = Rect2(t.get_image().get_used_rect())
	return _used[t]


## A shadow on the first floor at or below `feet`, under `cx`.
func _shadow(cx: float, feet: float, width: float) -> void:
	var best := -1.0
	for f in floors:
		var fy := float(f[1]) - 51
		var x0 := float(f[0]) * 2 - 24
		var x1 := float(f[2]) * 2 - 24
		if fy >= feet - 3 and fy - feet < 90 and cx >= x0 and cx < x1 and (best < 0 or fy < best):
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

## Little lamps in the tiles on screen: small spots of white or yellow with darker
## pixels round them.
func _find_lamps(map: TileMapLayer) -> void:
	_lamps.clear()
	if map.tile_set == null:
		return
	for cell in map.get_used_cells():
		var at := map.get_cell_atlas_coords(cell)
		for l in _lamps_in(map.tile_set, at):
			_lamps.append([map.position + Vector2(cell * TILE) + l[0], l[1], l[2]])


func _lamps_in(ts: TileSet, at: Vector2i) -> Array:
	var key := [ts, at]
	if _found.has(key):
		return _found[key]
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
	for l in _lamps:
		if dark.call(l[0]):
			continue
		var pulse := 0.8 + 0.2 * sin(_clock * 0.07 + l[0].x * 0.3)
		_halo(l[0], l[1], l[2], 0.10 * pulse)
	if player and player.shot_view.visible and player.shot_view.texture:
		var s := player.shot_view
		_halo(s.position + s.texture.get_size() / 2, 7, C64Sprites.PALETTE[7], 0.16)
	if actors == null:
		return
	for a in actors.actors:
		if a == null or not is_instance_valid(a.view) or not a.view.visible:
			continue
		if a.state >= 0xF4 and a.state <= 0xF7:
			var mid := Vector2((a.left + a.right) / 2.0 - 280, (a.top + a.bottom) / 2.0 - 51)
			_halo(mid, 14, Color(1, 0.85, 0.5), 0.12 * (0.7 + 0.3 * randf()))
		elif a.state < 0xF0 and actors.level.level1_routine(a.ai_routine) != 0x9566:
			_robot_lights(a)


## A robot's bright pixels glow softly, and a red beacon blinks on its top.
func _robot_lights(a: Actors.Actor) -> void:
	var pulse := 0.75 + 0.25 * sin(_clock * 0.12 + a.index)
	for p in a.view.get_children():
		var s := p as Sprite2D
		if s == null or not s.visible or s.texture == null:
			continue
		for b in _bright_of(s.texture):
			var at: Vector2 = b
			if s.flip_h:
				at.x = s.texture.get_width() - 1 - at.x
			_glow.draw_rect(Rect2(s.global_position + at - Vector2(1, 1), Vector2(3, 3)), Color(1, 1, 1, 0.07 * pulse))
	if (_clock + a.index * 17) % 60 < 6:
		var top := Vector2(roundf((a.left + a.right) / 2.0 - 280 + a.view.position.x), a.top - 51 + a.view.position.y)
		_glow.draw_rect(Rect2(top + Vector2(-1, -1), Vector2(3, 3)), Color(1, 0.2, 0.1, 0.35))
		_glow.draw_rect(Rect2(top, Vector2.ONE), Color(1, 0.4, 0.3, 0.9))


func _bright_of(t: Texture2D) -> Array:
	if not _bright.has(t):
		var img := t.get_image()
		var out := []
		for y in img.get_height():
			for x in img.get_width():
				var c := img.get_pixel(x, y)
				if c.a > 0 and c.get_luminance() > 0.7:
					out.append(Vector2(x, y))
		_bright[t] = out.slice(0, 24)
	return _bright[t]


func _halo(mid: Vector2, radius: float, c: Color, strength: float) -> void:
	for k in 3:
		var r := radius * (1.0 - k * 0.3)
		_glow.draw_rect(Rect2(mid - Vector2(r, r * 0.8), Vector2(r * 2, r * 1.6)).abs(), Color(c, strength))
