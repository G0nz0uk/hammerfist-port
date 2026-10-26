class_name Debris
extends Node2D
## v2: when something breaks, the pixels that vanish from its tiles fall out as shards
## (glass from a smashed screen, bricks from a broken wall). They burst out, drop, bounce
## on the screen's floor lines and fade. Drawn only: the game never sees them.

const BLOCK := 2            # shards are 2x2 pixels (a C64 multicolour pixel is 2 wide)
const GRAVITY := 0.22
const LIFE := 90            # frames before a shard is gone
const FADE := 25            # the last frames fade out
const MAX_SHARDS := 400

var floors: Array = []      # the screen's floor lines (level.json walls.floors)
## Whether a screen point is on a computer screen's glass (Displays.is_glass): those
## shards come out as glass, pale and glinting, whatever colour the screen showed.
var glass := func(_p: Vector2) -> bool: return false
var _shards: Array = []     # [pos, vel, colour, age, resting]
var _images := {}           # tile set -> Image of its atlas


## `changes`: [cell, old atlas coords, new atlas coords] for each tile swapped.
func burst(map: TileMapLayer, changes: Array) -> void:
	if not Smooth.enabled or map.tile_set == null:
		return
	var img := _atlas(map.tile_set)
	var blocks := []
	var middle := Vector2.ZERO
	for c in changes:
		var at := map.position + Vector2(c[0] * 32)
		var o: Vector2i = c[1] * 32
		var n: Vector2i = c[2] * 32
		for by in range(0, 32, BLOCK):
			for bx in range(0, 32, BLOCK):
				var was := img.get_pixel(o.x + bx, o.y + by)
				if was == img.get_pixel(n.x + bx, n.y + by) or was.a == 0 or was.v < 0.05:
					continue
				if glass.call(at + Vector2(bx, by)):
					was = Color(0.82, 0.92, 1.0, 0.8) if randf() < 0.75 else Color(1, 1, 1, 0.95)
				blocks.append([at + Vector2(bx, by), was])
				middle += at + Vector2(bx, by)
	if blocks.is_empty():
		return
	middle /= blocks.size()
	blocks.shuffle()
	for b in blocks.slice(0, MAX_SHARDS - _shards.size()):
		var out: Vector2 = (b[0] - middle).normalized() * randf_range(0.2, 1.2)
		var vel := Vector2(out.x + randf_range(-0.4, 0.4), out.y * 0.5 - randf_range(0.0, 1.6))
		_shards.append([b[0], vel, b[1], randi_range(0, 12), false])


func tick() -> void:
	if _shards.is_empty():
		return
	var keep := []
	for s in _shards:
		s[3] += 1
		if s[3] >= LIFE:
			continue
		if not s[4]:
			var before: Vector2 = s[0]
			s[1].y += GRAVITY
			s[0] += s[1]
			var land := _floor_between(before, s[0])
			if land >= 0:
				s[0].y = land - BLOCK
				if s[1].y > 1.2:
					s[1] = Vector2(s[1].x * 0.5, -s[1].y * 0.3)    # a small bounce
				else:
					s[4] = true                                     # comes to rest
			elif s[0].y > 220:
				continue
		keep.append(s)
	_shards = keep
	queue_redraw()


func clear() -> void:
	_shards.clear()
	queue_redraw()


func _draw() -> void:
	for s in _shards:
		var c: Color = s[2]
		if s[3] > LIFE - FADE:
			c.a *= float(LIFE - s[3]) / FADE
		draw_rect(Rect2(s[0].round(), Vector2(BLOCK, BLOCK)), c)


## The y of a floor line crossed going from `a` down to `b` (screen pixels), or -1.
func _floor_between(a: Vector2, b: Vector2) -> float:
	if b.y <= a.y:
		return -1
	for f in floors:
		var fy := float(f[1]) - 51
		var x0 := float(f[0]) * 2 - 24
		var x1 := float(f[2]) * 2 - 24
		if a.y + BLOCK <= fy and b.y + BLOCK >= fy and b.x >= x0 and b.x < x1:
			return fy
	return -1


func _atlas(ts: TileSet) -> Image:
	if not _images.has(ts):
		var tex := (ts.get_source(0) as TileSetAtlasSource).texture
		_images[ts] = tex.get_image()
	return _images[ts]
