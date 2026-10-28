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
## Whether a screen point is on or by electrical equipment (screens, lamps, arcs, the
## engine; set by Game). Fires only start there, never on plain walls.
var electric := func(_p: Vector2) -> bool: return false
## Whether a point is on a small fitting, a lamp, that only sparks when broken, never burns
## (set by Game).
var sparks_only := func(_p: Vector2) -> bool: return false
var _shards: Array = []     # [pos, vel, colour, age, resting]
var _images := {}           # tile set -> Image of its atlas
var _bodies := []           # people falling: [sprite, age, direction, width, feet y]
## What is left smouldering where things broke, per screen: [position, kind, age, seed],
## kind "fire" (a small flame that dies down to smoke) or "sparks" (crackles now and then).
var _spots := {}
var screen := 0
var organic: Array = []     # screens whose broken things bleed (v2/screens.json)
const BLOOD := Color(0.42, 0.85, 0.22)
const BLOOD_DARK := Color(0.16, 0.42, 0.08)
## The smouldering spots are part of the scenery: drawn on `back`, which Game puts
## behind the sprites (the flying pieces stay in front).
var back := Node2D.new()
var _glow := Node2D.new()
## What is drawn on `back` (fires, smoke, scorch marks, dents, wires) is on `_art`, cut
## off at the edges of the playfield (`field`, set by Game): `back` only draws its shape.
var _art := Node2D.new()
var field := Rect2(0, 0, 320, 160)
const FIRE_LIFE := 1500     # frames a fire burns at most (each picks its own, shorter or not)
## Loose wires hanging out of broken equipment, per screen: [anchor, length, angle, swing,
## colour, seed, tail angle]. The blast sets them swinging; they slow to a stop.
var _wires := {}
const WIRE_COLOURS := [Color(0.85, 0.2, 0.15), Color(0.95, 0.8, 0.2), Color(0.55, 0.6, 0.7),
	Color(0.25, 0.6, 0.3), Color(0.2, 0.35, 0.8)]
const COPPER := Color(0.95, 0.6, 0.3)
var _chunks := []           # robot pieces: [sprite, velocity, spin, age, resting]


func _ready() -> void:
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow.material = add
	_glow.draw.connect(_draw_glow)
	back.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	back.draw.connect(func(): back.draw_rect(field, Color.WHITE))
	back.add_child(_art)
	_art.draw.connect(_draw_spots)
	back.add_child(_glow)


## Leave something burning or crackling at `at` (screen pixels) on this screen; fires
## come in all sizes, mostly small, now and then a big one (which smokes).
func smoulder(at: Vector2, kind: String) -> void:
	if not _spots.has(screen):
		_spots[screen] = []
	var inside := field.grow(-8)
	at = at.clamp(inside.position, inside.end)
	var size := randf_range(0.5, 1.3) if randf() < 0.7 else randf_range(1.5, 2.8)
	_spots[screen].append([at.round(), kind, 0, randi() % 1000, size,
		randi_range(200, FIRE_LIFE)])


const SMOKY := 1.5          # fires this big (smoke from smaller ones only once they're out)


## A few random spots of what just broke start to smoulder.
func _smoulder_some(blocks: Array) -> void:
	# on a screen that bleeds (the plant monster's), machines broken there still burn
	var bleeds := screen in organic and not blocks.any(
		func(b): return b.size() > 2 and b[2] and electric.call(b[0]))
	# fires only where electrical equipment broke (screens, lamps, arcs, the engine),
	# never plain walls; a random few of its pieces, at random spots
	var kit := blocks if bleeds else blocks.filter(
		func(b): return b.size() > 2 and b[2] and electric.call(b[0]))
	kit.shuffle()
	if not bleeds:                                       # wires hang from the top of the hole
		var top := kit.duplicate()
		top.sort_custom(func(p, q): return p[0].y < q[0].y)
		top = top.slice(0, maxi(1, top.size() / 5))
		top.shuffle()
		for k in mini(randi_range(1, 3), top.size()):
			_add_wire(top[k][0])
	for k in mini(randi_range(1, 4), kit.size()):
		var b: Array = kit[k]
		var at: Vector2 = b[0] + Vector2(randi_range(0, BLOCK - 1), randi_range(0, BLOCK - 1))
		if bleeds:
			smoulder(at, "blood")
		elif sparks_only.call(at):
			smoulder(at, "sparks")
		else:                                            # screens mostly spark, the rest burn more
			smoulder(at, "fire" if randf() < (0.3 if glass.call(at) else 0.6) else "sparks")
	if bleeds:                                           # a spray of green blood
		var middle: Vector2 = blocks[blocks.size() / 2][0]
		for k in 40:
			_shards.append([middle + Vector2(randf_range(-6, 6), randf_range(-4, 4)),
				Vector2(randf_range(-1.6, 1.6), randf_range(-2.2, 0.4)),
				BLOOD if randf() < 0.6 else BLOOD_DARK, randi_range(0, 20), false])


## Dents where blows landed on walls, per screen: [position, seed, hits].
var _dents := {}
const DENT := Color(0.05, 0.04, 0.04, 0.8)
const DENT_EDGE := Color(1, 1, 1, 0.35)


## v2: a blow landed on the scenery at `at` (screen pixels): dust and chips fly, and a
## dent with cracks is left; another blow near it makes it worse.
func dent(at: Vector2) -> void:
	if not Smooth.enabled:
		return
	if not _dents.has(screen):
		_dents[screen] = []
	at += Vector2(randi_range(-1, 1), randi_range(-4, 4))     # never quite the same spot
	var d: Array = []
	for o in _dents[screen]:
		if (o[0] as Vector2).distance_to(at) < 3:
			d = o
	if d.is_empty():
		_dents[screen].append([at.round(), randi() % 1000, randi_range(0, 2)])
	else:
		d[2] = mini(d[2] + randi_range(1, 2), 5)
	for k in 8:
		var grey := randf_range(0.35, 0.65)
		_shards.append([at, Vector2(randf_range(-1.4, 1.4), randf_range(-2.0, 0.2)),
			Color(grey, grey * 0.95, grey * 0.9, 0.9), randi_range(0, 30), false])


## A dent: a dark pit with a pale lip, and cracks running out from it, longer and more
## of them the more it has been hit. The same shape every frame (from its seed).
func _draw_dents() -> void:
	for d in _dents.get(screen, []):
		var at: Vector2 = d[0]
		var hits: int = d[2]
		var rng := RandomNumberGenerator.new()
		rng.seed = d[1]
		var r := rng.randi_range(0, 1) + (hits + 1) / 2      # the pit grows with each blow
		for y in range(-r, r + 1):
			for x in range(-r, r + 1):
				var q := Vector2(x, y)
				if q.length() > r + 0.3:
					continue
				var c := DENT if q.length() < r - 0.5 else Color(0.12, 0.1, 0.1, 0.7)
				if x + y < -r + 1 and q.length() >= r - 0.5:
					c = DENT_EDGE                            # its lit upper-left lip
				_art.draw_rect(Rect2(at + q, Vector2.ONE), c)
		for c in rng.randi_range(1, 2) + hits:
			var dir := Vector2.RIGHT.rotated(rng.randf() * TAU)
			var p := at + dir * r
			for step in rng.randi_range(1, 3) + hits * rng.randi_range(1, 3):
				dir = dir.rotated(rng.randf_range(-0.6, 0.6))
				p += dir
				_art.draw_rect(Rect2(p.floor(), Vector2.ONE), DENT)
				_art.draw_rect(Rect2(p.floor() + Vector2(0, 1), Vector2.ONE), DENT_EDGE)


## A wire left hanging from `at` (screen pixels), thrown sideways by the blast.
func _add_wire(at: Vector2) -> void:
	if not _wires.has(screen):
		_wires[screen] = []
	var a := randf_range(-1.1, 1.1)
	_wires[screen].append([at.round(), randf_range(9, 18), a, randf_range(-0.12, 0.12),
		WIRE_COLOURS[randi() % WIRE_COLOURS.size()], randi() % 1000, a])


## Swing: a damped pendulum; the far half trails behind the near one.
func _tick_wires() -> void:
	for w in _wires.get(screen, []):
		var swing: float = w[3] - 0.3 / w[1] * sin(w[2])
		w[3] = swing * 0.985
		w[2] += w[3]
		w[6] += (w[2] - w[6]) * 0.25
		if Smooth.enabled and absf(w[3]) > 0.03 and randf() < 0.04:
			var tip := _wire_tip(w)
			for k in randi_range(2, 4):
				_shards.append([tip, Vector2(randf_range(-0.8, 0.8), randf_range(-1.2, 0.2)),
					Color(1, randf_range(0.75, 1.0), 0.4), LIFE - 18, false])


func _wire_tip(w: Array) -> Vector2:
	var half: float = w[1] / 2
	var knee: Vector2 = w[0] + Vector2(sin(w[2]), cos(w[2])) * half
	return knee + Vector2(sin(w[6]), cos(w[6])) * half


func _draw_wires() -> void:
	for w in _wires.get(screen, []):
		var half: float = w[1] / 2
		var knee: Vector2 = w[0] + Vector2(sin(w[2]), cos(w[2])) * half
		var tip := _wire_tip(w)
		var c: Color = w[4]
		for seg in [[w[0], knee], [knee, tip]]:
			var a: Vector2 = seg[0]
			var b: Vector2 = seg[1]
			var steps := maxi(1, int(a.distance_to(b)))
			for i in steps + 1:                        # one pixel at a time: no blur
				_art.draw_rect(Rect2(a.lerp(b, float(i) / steps).floor(), Vector2.ONE), c)
		_art.draw_rect(Rect2(tip.floor(), Vector2.ONE), COPPER)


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
				var kit: bool = was.get_luminance() > 0.55        # lamps and bright fittings
				if glass.call(at + Vector2(bx, by)):
					was = Color(0.82, 0.92, 1.0, 0.8) if randf() < 0.75 else Color(1, 1, 1, 0.95)
					kit = true
				blocks.append([at + Vector2(bx, by), was, kit])
				middle += at + Vector2(bx, by)
	if blocks.is_empty():
		return
	_launch(blocks, middle / blocks.size())
	_smoulder_some(blocks)


## Pieces of the scenery in `area` (map pixels) knocked loose: some of its pixels fly out.
func burst_area(map: TileMapLayer, area: Rect2, share := 0.35) -> void:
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
			if c.v < 0.15 or randf() > share:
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


## v2: puffs of smoke and dust (a vehicle's exhaust, what its tracks kick up): [position,
## velocity, colour, age, life, size]. They drift, grow a little and fade.
var _puffs := []


func puff(at: Vector2, vel: Vector2, colour: Color, life: int, size := 1.0) -> void:
	if Smooth.enabled and _puffs.size() < 120:
		_puffs.append([at, vel, colour, 0, life, size])


func _tick_puffs() -> void:
	var keep := []
	for p in _puffs:
		p[3] += 1
		if p[3] < p[4]:
			p[0] += p[1]
			p[1] *= 0.96
			keep.append(p)
	_puffs = keep


func tick() -> void:
	_tick_puffs()
	if not _puffs.is_empty():
		queue_redraw()
	_tick_bodies()
	_tick_chunks()
	_tick_spots()
	_tick_wires()
	_glow.queue_redraw()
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


func _tick_spots() -> void:
	for s in _spots.get(screen, []):
		s[2] += 1
		if s[1] == "blood" and (s[2] + s[3]) % 37 == 0 and Smooth.enabled:
			_shards.append([s[0] + Vector2(randi_range(-1, 1), 1), Vector2(0, 0.2),
				BLOOD if randf() < 0.5 else BLOOD_DARK, 20, false])    # a drop falls
		if s[1] == "sparks" and (s[2] + s[3]) % 60 < 1 and randf() < 0.8 and Smooth.enabled:
			for k in randi_range(3, 6):
				_shards.append([s[0], Vector2(randf_range(-1.2, 1.2), randf_range(-1.8, -0.2)),
					Color(1, randf_range(0.7, 1.0), 0.35), LIFE - 22, false])
	back.visible = Smooth.enabled
	back.queue_redraw()
	_art.queue_redraw()


func _draw_spots() -> void:
	_draw_dents()
	_draw_wires()
	for s in _spots.get(screen, []):
		var at: Vector2 = s[0]
		if s[1] == "blood":                                  # a wet green glob, glistening
			_art.draw_rect(Rect2(at + Vector2(-1, 0), Vector2(3, 2)), BLOOD_DARK)
			_art.draw_rect(Rect2(at, Vector2(1, 1)), BLOOD)
			var swell: int = (s[2] + s[3]) % 37
			if swell > 24:                                   # the next drop forming
				_art.draw_rect(Rect2(at + Vector2(0, 2), Vector2(1, 1 + (swell - 24) / 7)), BLOOD)
			continue
		var burning: bool = s[1] == "fire" and s[2] < _fire_life(s)
		if s[1] == "fire" and not burning:
			_scorch(s)
		if burning:
			# tongues of flame side by side, each leaping up and dropping back on its own,
			# so the fire's top is all peaks and troughs; the middle ones run tallest
			var size: float = s[4] if s.size() > 4 else 1.0
			var width := int(1 + size * 2.2)
			for x in range(-width, width + 1):
				var seed: int = s[3] + x * 37
				var middle := 1.0 - absf(x) / (width + 1.0)
				var leap := 0.5 + 0.5 * sin(_t * (0.35 + (seed % 7) * 0.06) + seed)
				var tall := floorf((1.5 + 5.0 * middle * leap + randf() * 1.5) * size)
				for row in int(tall):
					var t := row / maxf(tall, 1.0)
					var c := Color(1, 0.95, 0.6) if t < 0.3 and absf(x) < width * 0.6 						else (Color(1, 0.65, 0.15) if t < 0.7 else Color(0.9, 0.25, 0.08))
					_art.draw_rect(Rect2(at.x + x, at.y - row, 1, 1), c)
		# smoke: off big fires, and thinly once a fire is out
		var big: bool = (s[4] if s.size() > 4 else 1.0) >= SMOKY
		if burning and not big:
			continue
		var puffs := 5 if burning or s[1] == "sparks" else 3
		for k in puffs:
			var phase := fmod(_t * 0.4 + k * 9.0 + s[3], 45.0)
			var p := at + Vector2(sin(phase * 0.17 + k + s[3]) * 2.5, -4 - phase * 0.7)
			var size := 1.0 + floorf(phase / 15.0)
			_art.draw_rect(Rect2(p.round(), Vector2(size, size)), Color(0.45, 0.45, 0.48, 0.3 * (1.0 - phase / 45.0)))


func _fire_life(s: Array) -> int:
	return s[5] if s.size() > 5 else FIRE_LIFE


## Where a fire has burnt out: a dark, ragged scorch mark the size of the fire, darkest
## in the middle, the same shape every frame (from the spot's seed).
func _scorch(s: Array) -> void:
	var at: Vector2 = s[0]
	var size: float = s[4] if s.size() > 4 else 1.0
	var r := int(ceilf(1.5 + size * 1.5))
	var seed: int = s[3]
	for dy in range(-r, 2):
		for dx in range(-r, r + 1):
			var d := Vector2(dx, dy * 1.4).length() / r
			var n := ((seed * 7 + dx * 13 + dy * 31) * 2654435761) % 100 / 100.0
			if d + n * 0.45 > 1.0:
				continue
			var a := 0.75 if d < 0.45 else 0.45
			_art.draw_rect(Rect2(at + Vector2(dx, dy), Vector2.ONE), Color(0.06, 0.04, 0.03, a))


func _draw_glow() -> void:
	if not Smooth.enabled:
		return
	for s in _spots.get(screen, []):
		if s[1] == "fire" and s[2] < _fire_life(s):
			var f := 0.7 + 0.3 * randf()
			var size: float = s[4] if s.size() > 4 else 1.0
			for g in [6, 4, 2]:
				var gs: float = g * size
				_glow.draw_rect(Rect2(s[0] - Vector2(gs, gs + 2), Vector2(gs * 2 + 1, gs * 2)), Color(1, 0.5, 0.15, 0.05 * f))


var _t := 0


func _draw() -> void:
	_t += 1
	for s in _shards:
		var c: Color = s[2]
		if s[3] > LIFE - FADE:
			c.a *= float(LIFE - s[3]) / FADE
		draw_rect(Rect2(s[0].round(), Vector2(BLOCK, BLOCK)), c)
	for p in _puffs:
		var k: float = float(p[3]) / p[4]
		var size := roundf(p[5] * (1.0 + k * 1.5))
		var c: Color = p[2]
		c.a *= 1.0 - k
		draw_rect(Rect2((p[0] as Vector2).round(), Vector2(size, size)), c)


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
