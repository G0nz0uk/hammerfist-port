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
var _bodies := []           # people falling: [sprite, age, direction, width, feet y]
var _chunks := []           # robot pieces: [sprite, velocity, spin, age, resting]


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
	_launch(blocks, middle / blocks.size())


## Pieces of the scenery in `area` (map pixels) knocked loose: some of its pixels fly out.
func burst_area(map: TileMapLayer, area: Rect2) -> void:
	if not Smooth.enabled or map.tile_set == null:
		return
	var img := _atlas(map.tile_set)
	var blocks := []
	var middle := Vector2.ZERO
	for by in range(int(area.position.y), int(area.end.y), BLOCK):
		for bx in range(int(area.position.x), int(area.end.x), BLOCK):
			var at := map.get_cell_atlas_coords(Vector2i(bx / 32, by / 32))
			if at.x < 0:
				continue
			var c := img.get_pixel(at.x * 32 + bx % 32, at.y * 32 + by % 32)
			if c.v < 0.15 or randf() > 0.35:
				continue
			blocks.append([map.position + Vector2(bx, by), c])
			middle += map.position + Vector2(bx, by)
	if not blocks.is_empty():
		_launch(blocks, middle / blocks.size())


func _launch(blocks: Array, middle: Vector2) -> void:
	blocks.shuffle()
	for b in blocks.slice(0, MAX_SHARDS - _shards.size()):
		var out: Vector2 = (b[0] - middle).normalized() * randf_range(0.2, 1.2)
		var vel := Vector2(out.x + randf_range(-0.4, 0.4), out.y * 0.5 - randf_range(0.0, 1.6))
		_shards.append([b[0], vel, b[1], randi_range(0, 12), false])


## v2: an enemy's death. A robot breaks into 6x6 chunks that fly apart spinning; a
## person falls over away from the player (`away`), lies there a while and flickers out.
func body(img: Image, at: Vector2, human: bool, away: int) -> void:
	var tex := ImageTexture.create_from_image(img)
	if human:
		var s := Sprite2D.new()
		s.texture = tex
		s.centered = false
		s.offset = Vector2(-img.get_width() / 2.0, -img.get_height())   # turn about the feet
		s.position = at + Vector2(img.get_width() / 2.0, img.get_height())
		add_child(s)
		_bodies.append([s, 0, away, img.get_width(), s.position.y])
		return
	var middle := at + Vector2(img.get_size()) / 2
	for y in range(0, img.get_height(), 6):
		for x in range(0, img.get_width(), 6):
			var part := img.get_region(Rect2i(x, y, 6, 6))
			if part.is_invisible():
				continue
			var piece := AtlasTexture.new()
			piece.atlas = tex
			piece.region = Rect2(x, y, 6, 6)
			var s := Sprite2D.new()
			s.texture = piece
			s.position = at + Vector2(x + 3, y + 3)
			add_child(s)
			var out := (s.position - middle).normalized()
			var vel := out * randf_range(1.0, 2.6) + Vector2(randf_range(-0.5, 0.5), -randf_range(1.0, 2.5))
			_chunks.append([s, vel, randf_range(-0.35, 0.35), 0, false])


func tick() -> void:
	_tick_bodies()
	_tick_chunks()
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
	for b in _bodies:
		b[0].queue_free()
	for c in _chunks:
		c[0].queue_free()
	_bodies.clear()
	_chunks.clear()
	queue_redraw()


const FALL := 16            # frames to topple over
const LIE := 70             # frames lying on the floor
const FLICKER := 30         # frames flickering out


func _tick_bodies() -> void:
	var keep := []
	for b in _bodies:
		var s: Sprite2D = b[0]
		b[1] += 1
		var t: int = b[1]
		if t <= FALL:
			var k := float(t) / FALL
			var angle := k * k * PI / 2                         # speeding up as it goes
			if t == FALL - 2:
				angle = PI / 2 * 1.06                           # a small bounce
			s.rotation = angle * b[2]
			s.position.y = b[4] - sin(minf(angle, PI / 2)) * b[3] / 2.0   # lies on the floor, not in it
		elif t > FALL + LIE:
			s.visible = (t / 2) % 2 == 0
			if t > FALL + LIE + FLICKER:
				s.queue_free()
				continue
		keep.append(b)
	_bodies = keep


func _tick_chunks() -> void:
	var keep := []
	for c in _chunks:
		var s: Sprite2D = c[0]
		c[3] += 1
		if c[3] >= LIFE:
			s.queue_free()
			continue
		if not c[4]:
			var before := s.position
			c[1].y += GRAVITY
			s.position += c[1]
			s.rotation += c[2]
			var land := _floor_between(before, s.position)
			if land >= 0:
				s.position.y = land - 3
				if c[1].y > 1.5:
					c[1] = Vector2(c[1].x * 0.5, -c[1].y * 0.35)
					c[2] *= 0.5
				else:
					c[4] = true
					s.rotation = roundf(s.rotation / (PI / 2)) * (PI / 2)   # settles flat
			elif s.position.y > 220:
				s.queue_free()
				continue
		if c[3] > LIFE - FADE:
			s.modulate.a = float(LIFE - c[3]) / FADE
		keep.append(c)
	_chunks = keep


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
