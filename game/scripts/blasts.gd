class_name Blasts
extends Node2D
## v2: explosions. When an enemy blows up, the C64's little white explosion sprites are
## hidden (Actors.draw_actor) and this draws one instead, over the sprites, sized by the
## C64's explosion: a white flash, a shock ring, a ragged fireball (more than one for the
## big ones) going white -> yellow -> orange -> red and breaking up as it cools, embers
## and sparks flying out, and smoke rising after. Display only: the C64's explosion
## still runs (its timing, its pickup after). Machinery smashed (Debris.burst) goes up
## the same way, in a chain of blasts across it (wreck). Also: a blow landing (impact:
## a hot star and sparks, in place of the C64's sprite going white) and robots arriving
## (portal: energy spiralling in and popping, in place of the C64's white sparkle), and
## people dying (dissolve: sinking, blurring, fading, in place of the white explosion),
## fireballs flying (flame: a burning ball trailing flames, in place of the sprite), and
## the monsters smashed (goo: splashes, flying globs, drips, puddles; no fire).

var debris: Debris                  # sparks that bounce on the floors (set by Game)
var underwater := func(_p: Vector2) -> bool: return true   # in the sea there? (set by Game)
var _glow := Node2D.new()           # added on top: the light of it

var _balls := []                    # [centre, radius, delay, age, seed]
var _flashes := []                  # [centre, size, age, colour]
var _rings := []                    # [centre, size, age, colour]
var _portals := {}                  # an arriving robot's key -> [centre, age, still there]
var _motes := []                    # energy spiralling in: [centre, angle, radius, age, life, colour]
var _embers := []                   # [position, velocity, age, life]
var _smoke := []                    # [position, velocity, age (< 0: still to come), life, size]
var _pending := []                  # blasts still to go off: [frames to wait, box]
var _ghosts := []                   # people dying: [texture, top left, age, size]
var _specks := []                   # specks off them: [position, velocity, age, life, colour]
var _fires := {}                    # a fireball's key -> [centre, last centre, radius, age, still there]
var _flames := []                   # off fireballs: [position, velocity, age, life, size, its key]
var _splashes := []                 # goo bursting: [centre, size, age, seed, colour]
var _globs := []                    # goo flying, stuck, dripping or lying: see goo()
var _zaps := []                     # electricity crackling out of a wound: [centre, size, age, life]
const SPLASH_LIFE := 16
var _bubbles := []                  # off sea creatures: [position, velocity, age, life, size, wobble]
var _mist := []                     # blood in the water: [position, velocity, age, life, radius, colour, alpha]
var _puffs: Array[ImageTexture] = []  # a dithered round puff per radius (_puff)
## Blood in the sea: darker than on land, going brown-red as it thins.
const BLOOD := [Color(0.55, 0.03, 0.06), Color(0.42, 0.02, 0.05), Color(0.68, 0.08, 0.09), Color(0.5, 0.06, 0.08)]
const MIST_MAX := 9                 # the biggest puff's radius
const GHOST_LIFE := 34

const BALL_LIFE := 28               # frames a fireball burns
const FLASH_LIFE := 5
const RING_LIFE := 9
const HOT := Color(1, 0.95, 0.8)
const ENERGY := [Color(0.75, 0.95, 1.0), Color(0.45, 0.75, 1.0), Color(0.85, 0.7, 1.0), Color(1, 1, 1)]


func _ready() -> void:
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow.material = add
	_glow.draw.connect(_draw_glow)
	add_child(_glow)


## An explosion where the C64's explosion sprites are (`box`, screen pixels).
func start(box: Rect2) -> void:
	var c := box.get_center()
	var s := clampf(maxf(box.size.x, box.size.y) * 0.5, 6.0, 22.0)
	_flashes.append([c, s, 0, HOT])
	_rings.append([c, s, 0, HOT])
	_balls.append([c, s * 0.75, 0, 0, randi() % 1000])
	var lobes := 1 if s < 10.0 else (2 if s < 16.0 else 4)    # big ones billow
	for k in lobes:
		var off := Vector2(randf_range(-0.4, 0.4) * box.size.x, randf_range(-0.4, 0.3) * box.size.y)
		_balls.append([c + off, s * randf_range(0.45, 0.65), randi_range(2, 7), 0, randi() % 1000])
	for k in int(10 + s):
		var v := Vector2.from_angle(randf() * TAU) * randf_range(0.6, 2.4) * (0.6 + s / 22.0)
		_embers.append([c, v + Vector2(0, -0.4), 0, randi_range(18, 45)])
	for k in int(4 + s * 0.4):
		var off := Vector2(randf_range(-0.5, 0.5) * box.size.x, randf_range(-0.4, 0.2) * box.size.y)
		_smoke.append([c + off, Vector2(randf_range(-0.08, 0.08), randf_range(-0.32, -0.15)),
			-randi_range(8, 18), randi_range(55, 95), randf_range(2.0, 3.0) + s * 0.08])
	if debris:
		debris.sparks(c, int(8 + s * 0.6))


## Machinery smashed (`box`: what broke, screen pixels): a big blast in the middle,
## then smaller ones going off across it over the next half second.
func wreck(box: Rect2) -> void:
	var mid := box.get_center()
	var core := Rect2(mid - Vector2(16, 14), Vector2(32, 28)).intersection(box.grow(6))
	start(core)
	var more := clampi(int(box.get_area() / 500.0), 1, 4)
	for k in more:
		var at := box.position + Vector2(randf() * box.size.x, randf() * box.size.y)
		var s := randf_range(8.0, 16.0)
		_pending.append([randi_range(4, 10) + k * randi_range(5, 9), Rect2(at - Vector2(s, s) / 2, Vector2(s, s))])


## A blow landing at `at`: a small hot star and a few sparks (no fire); on a person
## just the star.
func impact(at: Vector2, strong: bool, person := false) -> void:
	_flashes.append([at, 3.5 if strong else 2.5, 1, HOT])
	_rings.append([at, 3.0 if strong else 2.0, 2, HOT])
	if person:
		return
	for k in (7 if strong else 4):
		var v := Vector2.from_angle(randf() * TAU) * randf_range(0.8, 2.0)
		_embers.append([at, v, 0, randi_range(6, 14)])
	if debris:
		debris.sparks(at, 4 if strong else 2)


## Something bursting at `at` (a breakable smashed, a door blown, the energy machine
## overloading): a hot flash, a small fireball and sparks. (Big machinery adds its own
## chain of blasts: wreck.)
func pop(at: Vector2) -> void:
	start(Rect2(at - Vector2(7, 7), Vector2(14, 14)))


## A panel used: a blue-white flash and ring, a few motes.
func glint(at: Vector2) -> void:
	_flashes.append([at, 4.0, 0, ENERGY[0]])
	_rings.append([at, 5.0, 0, ENERGY[1]])
	for k in 6:
		var v := Vector2.from_angle(randf() * TAU) * randf_range(0.5, 1.4)
		_embers.append([at, v, 6, randi_range(8, 16)])


## A person dying (`img` the last picture of them, its top left at `at`): instead of the
## C64's white explosion the body flickers, blurring and fading where it stands (full
## size), while specks of its own colours drift up off it.
## `sea`: in the water it comes apart in bubbles instead, with its blood clouding the
## water among them; how many, how big and how long the cloud hangs go by its size.
## `diver`: a person (level 2's diver): air gushing out of his tank, and more blood.
func dissolve(img: Image, at: Vector2, sea := false, diver := false) -> void:
	var size := Vector2(img.get_size())
	_ghosts.append([ImageTexture.create_from_image(img), at, 0, size, sea])
	var used := img.get_used_rect()
	if sea:
		_bleed(img, at, used, diver)
		# first a burst: a soft pop and a ring, bubbles shooting out of its middle that
		# slow in the water and float up
		# (owner: was a small puff; now a proper blast of bubbles)
		var mid := at + Vector2(used.get_center())
		var big := clampf(maxf(used.size.x, used.size.y) * 0.5, 5.0, 14.0)
		_flashes.append([mid, big * 0.9, 0, Color(0.7, 0.88, 1.0)])
		_rings.append([mid, big * 0.9, 0, Color(0.8, 0.93, 1.0)])
		_rings.append([mid, big * 1.5, -3, Color(0.6, 0.82, 1.0)])     # a second, wider shock
		for k in int(45 + big * 3.0):                  # a spray thrown out hard all round
			var v := Vector2.from_angle(randf() * TAU) * randf_range(1.2, 4.2) * (0.7 + big / 14.0)
			_bubbles.append([mid + v * 0.5, v, -randi_range(0, 3), randi_range(34, 64), randf_range(0.4, 1.4),
				randf() * TAU, Color(0.85, 0.95, 1.0), true])
		for k in int(6 + big * 0.6):                   # and big bubbles, slower, wobbling up
			var v := Vector2.from_angle(randf() * TAU) * randf_range(0.6, 2.0)
			_bubbles.append([mid + v, v, -randi_range(0, 6), randi_range(50, 80), randf_range(1.8, 3.2),
				randf() * TAU, Color(0.85, 0.95, 1.0), true])
		# then it comes apart into small bubbles: each starts on one of its own pixels, in
		# its colour, and goes pale as it rises; the body fades under them
		var made := 0
		for k in 400:
			if made >= 120:
				break
			var q := Vector2i(used.position.x + randi() % maxi(1, used.size.x), used.position.y + randi() % maxi(1, used.size.y))
			var c := img.get_pixelv(q)
			if c.a < 0.5:
				continue
			made += 1
			var out := (at + Vector2(q) - mid).normalized() * randf_range(0.2, 0.9)   # pushed out by the blast
			if randf() < 0.3:                          # some come out tinged with its blood
				c = c.lerp(BLOOD.pick_random(), 0.75)
			_bubbles.append([at + Vector2(q) + Vector2(0.5, 0.5), out + Vector2(randf_range(-0.05, 0.05), randf_range(-0.45, -0.15)),
				-randi_range(3, 19), randi_range(30, 60), randf_range(0.35, 0.85), randf() * TAU, c])
		return
	for k in 40:
		var q := Vector2i(used.position.x + randi() % maxi(1, used.size.x), used.position.y + randi() % maxi(1, used.size.y))
		var c := img.get_pixelv(q)
		if c.a < 0.5:
			continue
		_specks.append([at + Vector2(q), Vector2(randf_range(-0.15, 0.15), randf_range(-0.5, -0.15)),
			-randi_range(0, 18), randi_range(18, 34), c])


## Blood clouding the water round a creature dying in the sea, and a diver's air: a few
## dark threads first, then puffs that spread, drift up and thin out. By its size (its
## pixels): a little fish leaves a wisp, a big one a cloud that hangs for seconds.
func _bleed(img: Image, at: Vector2, used: Rect2i, diver: bool) -> void:
	var n := 0
	var spots: Array[Vector2] = []
	for y in range(used.position.y, used.end.y):
		for x in range(used.position.x, used.end.x):
			if img.get_pixel(x, y).a > 0.5:
				n += 1
				if randi() % 6 == 0:
					spots.append(at + Vector2(x, y) + Vector2(0.5, 0.5))
	if spots.is_empty():
		return
	var mid := at + Vector2(used.get_center())
	var k := clampf(sqrt(float(n)) / 14.0, 0.35, 1.6)    # ~0.4 a little fish, 1 a big one
	if diver:
		k = maxf(k, 1.3) * 1.25
	for i in int(5 + 22 * k):
		var from: Vector2 = spots.pick_random()
		var v := (from - mid).normalized() * randf_range(0.15, 0.9) * (0.6 + k * 0.5) \
			+ Vector2(randf_range(-0.2, 0.2), randf_range(-0.25, 0.1))
		_mist.append([from, v, -randi_range(0, 10), int(randf_range(80, 140) * (0.7 + k * 0.45)),
			randf_range(1.0, 2.0 + 2.5 * k), BLOOD.pick_random(), randf_range(0.55, 0.85)])
	for i in int(3 + 8 * k):                        # threads: small dark drops trailing out
		var v := Vector2.from_angle(randf() * TAU) * randf_range(0.5, 1.6) * (0.7 + k * 0.4)
		_mist.append([mid, v, -randi_range(0, 4), randi_range(40, 80), 0.6, BLOOD[1], 0.9])
	if diver:
		# his air: big bubbles gushing up out of the tank in pulses, wobbling as they go
		var tank := Vector2(at.x + used.get_center().x, at.y + used.position.y + used.size.y * 0.3)
		for i in 34:
			var v := Vector2(randf_range(-0.5, 0.5), randf_range(-1.6, -0.5))
			_bubbles.append([tank + Vector2(randf_range(-3, 3), randf_range(-2, 2)), v,
				-(i / 6) * 7 - randi_range(0, 4), randi_range(55, 95), randf_range(1.6, 3.4), randf() * TAU,
				Color(0.85, 0.95, 1.0), true])


## A soft round puff in whole pixels for blood in the water: a disc dithered thinner
## towards its edge (an ordered 4x4 pattern), radius `r` (1-MIST_MAX).
func _puff(r: int) -> ImageTexture:
	if _puffs.is_empty():
		var bayer := [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
		for rr in range(1, MIST_MAX + 1):
			var img := Image.create_empty(rr * 2 + 1, rr * 2 + 1, false, Image.FORMAT_RGBA8)
			for y in rr * 2 + 1:
				for x in rr * 2 + 1:
					var d := Vector2(x - rr, y - rr).length() / (rr + 0.5)
					var dense := clampf(1.0 - d, 0.0, 1.0) * 1.3
					if dense * 16.0 > bayer[(y % 4) * 4 + x % 4] + 0.5:
						img.set_pixel(x, y, Color.WHITE)
			_puffs.append(ImageTexture.create_from_image(img))
	return _puffs[clampi(r, 1, MIST_MAX) - 1]


## v2 (mock-up for the owner): a person dying bursts into pixel blood and flesh in place
## of fading: a red burst, the body torn into little chunks of its own pixels soaked red
## (Debris.body, 3 px), and blood sprayed out that sticks to the walls, drips and pools.
const GORE := [Color(0.62, 0.04, 0.04), Color(0.45, 0.02, 0.02), Color(0.78, 0.1, 0.08), Color(0.32, 0.01, 0.02)]


func gore(img: Image, at: Vector2) -> void:
	var used := img.get_used_rect()
	var box := Rect2(at + Vector2(used.position), Vector2(used.size))
	var mid := box.get_center()
	var flesh := img.duplicate() as Image
	flesh.convert(Image.FORMAT_RGBA8)
	for y in flesh.get_height():
		for x in flesh.get_width():
			var c := flesh.get_pixel(x, y)
			if c.a > 0.5:
				var red: Color = GORE[(x * 7 + y * 3) % GORE.size()]
				flesh.set_pixel(x, y, c.lerp(red, randf_range(0.35, 0.8)))
	if debris:
		debris.body(flesh, at, false, 0, 3, 1.15)
	_splashes.append([mid, clampf(box.size.y * 0.35, 6.0, 12.0), 0, randi() % 1000, GORE[0]])
	goo(box, GORE, false, 0.5)                # (smaller drops than a monster's goo, owner)
	goo(box.grow(-box.size.x * 0.2), GORE, false, 0.5)


## A monster's flesh smashed (`box`, screen pixels; `tint` its colour): no fire, thick
## messy goo. A lumpy splash bursts out of it, globs fly and fall, some sticking to the
## wall and dripping down it, the rest splatting on the floor into puddles that lie
## there a while. `electric`: and it crackles with electricity, sparks flying.
## A glob: [position, velocity, radius, state (0 flying, 1 stuck, 2 lying), age, life,
## colour, where it stuck (y)].
func goo(box: Rect2, tints: Array, electric := false, drop := 1.0) -> void:
	var c := box.get_center()
	var s := clampf(maxf(box.size.x, box.size.y) * 0.4, 6.0, 18.0)
	_splashes.append([c, s, 0, randi() % 1000, tints[0]])
	if tints.size() > 1:
		_splashes.append([c + Vector2(randf_range(-4, 4), randf_range(-3, 3)), s * 0.7, 2, randi() % 1000, tints[1]])
	for k in int(18 + s * 1.5):
		var at := c + Vector2(randf_range(-0.4, 0.4) * box.size.x, randf_range(-0.4, 0.4) * box.size.y)
		var v := Vector2.from_angle(randf_range(-PI * 0.95, -PI * 0.05)) * randf_range(0.8, 3.0)
		if randf() < 0.3:
			v.y = absf(v.y) * 0.5                     # some thrown down and out
		var r := (randf_range(0.6, 2.2) if randf() < 0.8 else randf_range(2.2, 3.4)) * drop
		var tint: Color = tints.pick_random()
		_globs.append([at, v, r, 0, 0, randi_range(260, 520), tint.lerp(Color.BLACK, randf_range(0.0, 0.25)), 0.0])
	if electric:
		_zaps.append([c, s, 0, randi_range(50, 80)])
		_flashes.append([c, s * 0.5, 1, ENERGY[0]])
		if debris:
			debris.sparks(c, int(10 + s))


## A fireball flying (`box`: where its sprite is): called every frame while it flies.
func flame(key: int, box: Rect2) -> void:
	var c := box.get_center()
	var r := clampf(minf(box.size.x, box.size.y) * 0.3, 3.0, 8.0)
	if _fires.has(key):
		var f: Array = _fires[key]
		f[0] = c
		f[2] = r
		f[4] = true
	else:
		_fires[key] = [c, c, r, 0, true]


## A robot arriving (the C64 sparkles there first): energy spirals into `box` while it
## is called every frame; when the calls stop, it pops and the robot is there.
func portal(key: int, box: Rect2) -> void:
	var c := box.get_center()
	if _portals.has(key):
		_portals[key][0] = c
		_portals[key][2] = true
	else:
		_portals[key] = [c, 0, true]


func clear() -> void:
	_splashes.clear()
	_globs.clear()
	_zaps.clear()
	_fires.clear()
	_flames.clear()
	_bubbles.clear()
	_mist.clear()
	_ghosts.clear()
	_specks.clear()
	_portals.clear()
	_motes.clear()
	_pending.clear()
	_balls.clear()
	_flashes.clear()
	_rings.clear()
	_embers.clear()
	_smoke.clear()


var _tick_count := 0


func tick() -> void:
	_tick_count += 1
	var due := []
	for p in _pending:
		p[0] -= 1
		if p[0] <= 0:
			due.append(p)
	for p in due:
		_pending.erase(p)
		start(p[1])
	for key in _portals.keys():
		var p: Array = _portals[key]
		if not p[2]:                          # it's here: the portal pops
			_flashes.append([p[0], 7.0, 0, ENERGY[0]])
			_rings.append([p[0], 9.0, 0, ENERGY[1]])
			for k in 10:
				var v := Vector2.from_angle(randf() * TAU) * randf_range(0.8, 2.2)
				_embers.append([p[0], v, 4, randi_range(10, 22)])
			_portals.erase(key)
			continue
		p[2] = false
		p[1] += 1
		for k in 2:                           # motes start out wide and spiral in
			_motes.append([p[0], randf() * TAU, randf_range(10.0, 16.0), 0, randi_range(10, 16),
				ENERGY.pick_random()])
	for sp in _splashes:
		sp[2] += 1
	_splashes = _splashes.filter(func(sp): return sp[2] < SPLASH_LIFE)
	for z in _zaps:
		z[2] += 1
		if debris and randf() < 0.12:
			debris.sparks(z[0] + Vector2(randf_range(-z[1], z[1]), randf_range(-z[1], z[1])) * 0.5, 3)
	_zaps = _zaps.filter(func(z): return z[2] < z[3])
	for g in _globs:
		g[4] += 1
		match g[3]:
			0:                                    # flying: heavy, falling
				var before: Vector2 = g[0]
				g[1].y += 0.16
				g[1] *= 0.985
				g[0] += g[1]
				var land: float = debris._floor_between(before, g[0]) if debris else -1.0
				if land >= 0.0:
					g[0].y = land - 1.0
					g[3] = 2                      # splat
					g[2] = g[2] * 1.6
				elif g[4] > 6 and randf() < 0.035:
					g[3] = 1                      # it sticks to the wall
					g[7] = g[0].y
			1:                                    # stuck: oozing slowly down, now and then letting go
				g[0].y += 0.04 + 0.03 * g[2]
				if g[0].y - g[7] > 6.0 + g[2] * 4.0 and randf() < 0.02:
					g[3] = 0
					g[1] = Vector2.ZERO
					g[2] *= 0.7                   # a drop falls off; a smear stays
	_globs = _globs.filter(func(g): return g[4] < g[5])
	for key in _fires.keys():
		var f: Array = _fires[key]
		if not f[4]:
			_fires.erase(key)
			continue
		f[4] = false
		f[3] += 1
		var motion: Vector2 = f[0] - f[1]
		f[1] = f[0]
		for k in 4:                           # flames stream off behind it and upwards
			var off: Vector2 = Vector2.from_angle(randf() * TAU) * f[2] * randf_range(0.2, 0.8)
			var v := -motion * randf_range(0.3, 0.6) + Vector2(randf_range(-0.25, 0.25), randf_range(-0.7, -0.3))
			_flames.append([f[0] + off, v, 0, randi_range(8, 16), f[2] * randf_range(0.35, 0.6), key])
		if randf() < 0.3:
			_embers.append([f[0], Vector2(randf_range(-0.8, 0.8), randf_range(-1.2, -0.2)) - motion * 0.3, 0, randi_range(10, 20)])
	for fl in _flames:
		fl[2] += 1
		fl[0] += fl[1]
		fl[1] *= 0.94
		fl[1].y -= 0.03
	_flames = _flames.filter(func(fl): return fl[2] < fl[3])
	for g in _ghosts:
		g[2] += 1
	_ghosts = _ghosts.filter(func(g): return g[2] < GHOST_LIFE)
	for sp in _specks:
		sp[2] += 1
		if sp[2] > 0:
			sp[1].x += randf_range(-0.03, 0.03)
			sp[0] += sp[1]
	_specks = _specks.filter(func(sp): return sp[2] < sp[3])
	for b in _bubbles:
		b[2] += 1
		if b[2] > 0:
			b[0] += b[1] + Vector2(sin(b[2] * 0.25 + b[5]) * 0.25, 0)
			if b.size() > 7:                  # burst: the water slows it, then it floats up
				b[1] *= 0.86
				b[1].y -= 0.045
			else:
				b[1].y *= 1.01                # speeding up as they rise
	_bubbles = _bubbles.filter(func(b): return b[2] < b[3])
	for m in _mist:                                # blood: slowed by the water, rising, drifting
		m[2] += 1
		if m[2] > 0:
			m[0] += m[1]
			m[1] *= 0.93
			m[1] += Vector2(sin(m[2] * 0.05 + m[4]) * 0.006, -0.004)
	_mist = _mist.filter(func(m): return m[2] < m[3])
	for m in _motes:
		m[3] += 1
		m[1] += 0.28
		m[2] *= 0.86
	_motes = _motes.filter(func(m): return m[3] < m[4] and m[2] > 0.8)
	for b in _balls:
		if b[2] > 0:
			b[2] -= 1
		else:
			b[3] += 1
			b[0].y -= 0.12                    # the fire rises a little as it burns
	_balls = _balls.filter(func(b): return b[3] < BALL_LIFE)
	for f in _flashes:
		f[2] += 1
	_flashes = _flashes.filter(func(f): return f[2] < FLASH_LIFE)
	for r in _rings:
		r[2] += 1
	_rings = _rings.filter(func(r): return r[2] < RING_LIFE)
	for e in _embers:
		e[2] += 1
		e[1] *= 0.95
		e[1].y += 0.06
		e[0] += e[1]
	_embers = _embers.filter(func(e): return e[2] < e[3])
	for s in _smoke:
		s[2] += 1
		if s[2] > 0:
			s[0] += s[1]
			s[1].x += randf_range(-0.01, 0.01)
	_smoke = _smoke.filter(func(s): return s[2] < s[3])
	queue_redraw()
	_glow.queue_redraw()


## The explosions' colours by heat: white, yellow, orange, red, dark red, soot.
static func _fire_colour(hot: float) -> Color:
	if hot > 0.85:
		return Color(1, 1, 0.9)
	if hot > 0.68:
		return Color(1, 0.9, 0.42)
	if hot > 0.5:
		return Color(1, 0.6, 0.15)
	if hot > 0.34:
		return Color(0.88, 0.28, 0.07)
	if hot > 0.22:
		return Color(0.5, 0.14, 0.06)
	return Color(0.22, 0.1, 0.07)


static func _bayer4(x: int, y: int) -> float:
	const M := [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
	return (M[(y & 3) * 4 + (x & 3)] + 0.5) / 16.0


static func _noise(x: int, y: int) -> float:
	var n := (x * 374761393 + y * 668265263) & 0x7fffffff
	n = ((n ^ (n >> 13)) * 1274126177) & 0x7fffffff
	return float(n % 1000) / 1000.0


func _draw() -> void:
	# smoke behind the fire: dark grey puffs, dithered, swelling and thinning as they rise
	for s in _smoke:
		if s[2] < 0:
			continue
		var life: float = float(s[2]) / s[3]
		var r: float = s[4] + life * 4.0
		var fade: float = (1.0 - life) * minf(1.0, s[2] / 6.0) * 0.6
		var p: Vector2 = s[0]
		for y in range(int(-r), int(r) + 1):
			for x in range(int(-r), int(r) + 1):
				var d := Vector2(x, y).length() / r
				if d > 1.0:
					continue
				var px := int(p.x) + x
				var py := int(p.y) + y
				if (1.0 - d) * fade * 1.7 < _bayer4(px, py):
					continue
				var g := 0.2 + 0.14 * (1.0 - d) - 0.07 * float(y) / r
				draw_rect(Rect2(px, py, 1, 1), Color(g, g * 0.96, g * 0.93, 0.85))
	# the shock ring: a thin bright ring racing out and fading
	for r in _rings:
		if r[2] < 0:
			continue                                        # (still to come)
		var t: float = float(r[2]) / RING_LIFE
		var rad: float = r[1] * (0.6 + 1.4 * t)
		draw_arc(r[0], rad, 0.0, TAU, int(8 + rad), Color(r[3], 0.55 * (1.0 - t)), 1.0)
	# the fireballs
	for b in _balls:
		if b[2] > 0:
			continue
		var t: int = b[3]
		var at: Vector2 = b[0]
		var r: float = b[1] * (0.4 + 0.6 * (1.0 - exp(-t / 3.5)))
		var heat := clampf(1.0 - float(t) / BALL_LIFE, 0.0, 1.0)
		for y in range(int(-r) - 1, int(r) + 2):
			for x in range(int(-r) - 1, int(r) + 2):
				var n := _noise(x + b[4], y + (t >> 1))
				var d := Vector2(x, y * 1.1).length() / (r * (0.72 + 0.45 * n))
				if d > 1.0:
					continue
				var px := int(at.x) + x
				var py := int(at.y) + y
				var hot := heat * (1.15 - d * 0.75) + 0.12 * n - 0.05 * float(y) / r
				if hot < 0.1 + _bayer4(px, py) * 0.25:
					continue                                # it breaks up into holes as it dies
				var c := Color(0.22, 0.1, 0.07)             # sooty edge
				if hot > 0.85:
					c = Color(1, 1, 0.9)
				elif hot > 0.68:
					c = Color(1, 0.9, 0.42)
				elif hot > 0.5:
					c = Color(1, 0.6, 0.15)
				elif hot > 0.34:
					c = Color(0.88, 0.28, 0.07)
				elif hot > 0.22:
					c = Color(0.5, 0.14, 0.06)
				draw_rect(Rect2(px, py, 1, 1), c)
	# the flash: a white-hot core, the first few frames
	for f in _flashes:
		var t: float = float(f[2]) / FLASH_LIFE
		draw_circle(f[0], f[1] * (0.5 + 0.4 * t), Color(f[3].lerp(Color.WHITE, 0.5), 0.9 * (1.0 - t)))
	# people dying: sinking, crumpling, blurring out
	for g in _ghosts:
		var t: float = float(g[2]) / GHOST_LIFE
		var size: Vector2 = g[3]
		var squash := 1.0                                   # (full size as they fade: owner)
		var wide := 1.0
		var h: float = size.y * squash
		var w: float = size.x * wide
		var foot: Vector2 = g[1] + Vector2(size.x / 2.0, size.y)
		var base := Rect2(foot - Vector2(w / 2.0, h), Vector2(w, h))
		if g[4]:                                            # a sea creature: just fading fast
			draw_texture_rect(g[0], base, false, Color(1, 1, 1, clampf(1.0 - t * 1.8, 0.0, 1.0)))
			continue
		var fade := (1.0 - t) * (0.75 + 0.25 * randf() if t < 0.4 else 1.0)  # flickering at first
		var spread := 0.5 + 3.0 * t                         # and blurring more and more
		var tint := Color(1.0, 0.92, 0.85).lerp(Color(0.6, 0.55, 0.6), t)
		for o in [Vector2(-spread, 0), Vector2(spread, 0), Vector2(0, -spread * 0.6), Vector2(0, spread * 0.4)]:
			draw_texture_rect(g[0], Rect2(base.position + o, base.size), false, Color(tint, fade * 0.3))
		draw_texture_rect(g[0], base, false, Color(tint, fade * 0.55))
	for sp in _specks:
		if sp[2] < 0:
			continue
		var life: float = float(sp[2]) / sp[3]
		draw_rect(Rect2(sp[0], Vector2.ONE), Color(sp[4], 0.85 * (1.0 - life)))
	for m in _mist:                            # blood clouding the water, under the bubbles
		if m[2] < 0:
			continue
		var life: float = float(m[2]) / m[3]
		var r: float = m[4] * (1.0 + 1.6 * sqrt(life))                 # spreading as it thins
		var a: float = m[6] * (1.0 - life) * minf(1.0, m[2] / 4.0)
		if r < 1.0:
			draw_rect(Rect2((m[0] as Vector2).floor(), Vector2.ONE), Color(m[5], a))
			continue
		var tex := _puff(int(r + 0.5))
		var c: Color = (m[5] as Color).lerp(Color(0.32, 0.08, 0.12), life * 0.6)
		draw_texture(tex, ((m[0] as Vector2) - tex.get_size() / 2.0).floor(), Color(c, a))
	for b in _bubbles:                         # in whole pixels: a rim and a glint
		if b[2] < 0:
			continue
		var life: float = float(b[2]) / b[3]
		var fade: float = 1.0 - life
		var r: float = b[4] + life * 0.5
		var rim := Color(0.75, 0.9, 1.0)
		if b.size() > 6:                                # off a creature: its colour at first
			rim = (b[6] as Color).lerp(rim, minf(1.0, float(b[2]) / 12.0))
		var p := Vector2i((b[0] as Vector2).floor())
		var col := Color(rim, 0.8 * fade)
		if r < 0.9:                                     # the smallest: one pixel
			draw_rect(Rect2(p, Vector2.ONE), col)
		elif r < 1.6:                                   # small: a plus, hollow
			for o in [Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, 1)]:
				draw_rect(Rect2(p + o, Vector2.ONE), col)
		else:                                           # bigger: a pixel ring, a glint
			var ri := int(r + 0.5)
			for y in range(-ri, ri + 1):
				for x in range(-ri, ri + 1):
					var d := sqrt(float(x * x + y * y))
					if absf(d - r) < 0.55:
						draw_rect(Rect2(p + Vector2i(x, y), Vector2.ONE), col)
			draw_rect(Rect2(p + Vector2i(-ri / 2, -ri / 2), Vector2.ONE), Color(1, 1, 1, 0.9 * fade))
	# goo: puddles and smears, the flying globs, then the splash over it all
	for g in _globs:
		var fade: float = clampf(float(g[5] - g[4]) / 60.0, 0.0, 1.0)     # (lying goo dries away)
		var c: Color = g[6]
		var dark := c.lerp(Color.BLACK, 0.5)
		var shine := c.lerp(Color.WHITE, 0.45)
		var p: Vector2 = (g[0] as Vector2).floor()
		var r: float = g[2]
		if g[3] == 2:                                   # a puddle: flat, lumpy, wet on top
			var w := int(r * 2.0) + 1
			draw_rect(Rect2(p.x - w, p.y, w * 2 + 1, 1), Color(dark, fade))
			draw_rect(Rect2(p.x - w + 1, p.y - 1, w * 2 - 1, 1), Color(c, fade))
			if r > 2.0:
				draw_rect(Rect2(p.x - 1, p.y - 2, 3, 1), Color(c, fade))
			draw_rect(Rect2(p.x - w / 2, p.y - 1, 1, 1), Color(shine, fade))
			continue
		if g[3] == 1:                                   # stuck: a smear trailing up the wall
			var top := floorf(g[7])
			if p.y > top:
				draw_rect(Rect2(p.x, top, 1, p.y - top), Color(dark, 0.8 * fade))
		var ri := int(r + 0.5)
		for y in range(-ri, ri + 1):
			for x in range(-ri, ri + 1):
				if x * x + y * y > r * r + 0.5:
					continue
				var col := c
				if y > 0 or x * x + y * y > (r - 1.0) * (r - 1.0):
					col = dark                              # its underside and rim darker
				draw_rect(Rect2(p.x + x, p.y + y, 1, 1), Color(col, fade))
		draw_rect(Rect2(p.x - (1 if ri > 1 else 0), p.y - (1 if ri > 0 else 0), 1, 1), Color(shine, fade))
	for sp in _splashes:                                 # the burst: a lumpy dithered blob
		var t: float = float(sp[2]) / SPLASH_LIFE
		var r: float = sp[1] * (0.4 + 0.8 * (1.0 - exp(-sp[2] / 3.0)))
		var c: Color = sp[4]
		var dark := c.lerp(Color.BLACK, 0.5)
		var shine := c.lerp(Color.WHITE, 0.5)
		var mid: Vector2 = sp[0]
		for y in range(int(-r) - 1, int(r) + 2):
			for x in range(int(-r) - 1, int(r) + 2):
				var n := _noise(x + sp[3], y + (sp[2] >> 2))
				var d := Vector2(x, y).length() / (r * (0.6 + 0.6 * n))
				if d > 1.0:
					continue
				var px := int(mid.x) + x
				var py := int(mid.y) + y
				var thick := (1.0 - t) * (1.1 - d * 0.5) + 0.15 * n
				if thick < 0.15 + _bayer4(px, py) * 0.3:
					continue                                # it tears into holes as it thins
				var col := c if d < 0.7 else dark
				if n > 0.85 and d < 0.6:
					col = shine                             # wet glints
				draw_rect(Rect2(px, py, 1, 1), col)
	for z in _zaps:                                      # electricity arcing out of the wound
		if randf() < 0.45:
			continue
		for k in 2:
			var a: Vector2 = z[0]
			var dir := Vector2.from_angle(randf() * TAU)
			for j in 4:
				var b := a + dir * randf_range(2.0, z[1] * 0.35) + Vector2(randf_range(-2, 2), randf_range(-2, 2))
				draw_line(a.floor(), b.floor(), Color(0.8, 0.92, 1.0, 0.9), 1.0)
				a = b
	# fireballs, in whole pixels as the explosions are: one field of heat (the ball, and
	# the flames streaming off it, cooling as they go), dithered into the same colours
	for key in _fires:
		var f: Array = _fires[key]
		var heat := {}                                    # pixel -> heat
		var r: float = f[2]
		var mid: Vector2 = f[0]
		for y in range(int(-r) - 2, int(r) + 3):
			for x in range(int(-r) - 2, int(r) + 3):
				var n := _noise(x + key % 97, y + (_tick_count >> 1))
				var d := Vector2(x, y).length() / (r * (0.8 + 0.35 * n))
				if d <= 1.0:
					var q := Vector2i(int(mid.x) + x, int(mid.y) + y)
					heat[q] = maxf(heat.get(q, 0.0), 1.2 - d * 0.75 + 0.12 * n)
		for fl in _flames:
			if fl[5] != key:
				continue
			var t: float = float(fl[2]) / fl[3]
			var fr: float = fl[4] * (1.0 - t * 0.5)
			var at: Vector2 = fl[0]
			for y in range(int(-fr) - 1, int(fr) + 2):
				for x in range(int(-fr) - 1, int(fr) + 2):
					var d := Vector2(x, y).length() / maxf(fr, 0.5)
					if d > 1.0:
						continue
					var q := Vector2i(int(at.x) + x, int(at.y) + y)
					heat[q] = maxf(heat.get(q, 0.0), (0.85 - t * 0.7) * (1.1 - d * 0.6))
		for q in heat:
			var hot: float = heat[q]
			if hot < 0.12 + _bayer4(q.x, q.y) * 0.25:
				continue                                  # ragged, breaking up at the tips
			draw_rect(Rect2(q.x, q.y, 1, 1), _fire_colour(hot))
	# arriving robots: energy spiralling into a bright core, crackling
	for m in _motes:
		var at: Vector2 = m[0] + Vector2.from_angle(m[1]) * m[2]
		var tail: Vector2 = m[0] + Vector2.from_angle(m[1] - 0.35) * m[2] * 1.16
		draw_line(tail.floor(), at.floor(), Color(m[5], 0.45), 1.0)
		draw_rect(Rect2(at.floor(), Vector2.ONE), m[5])
	for key in _portals:
		var p: Array = _portals[key]
		var r := minf(1.0 + p[1] * 0.25, 4.0) * (0.85 + 0.3 * randf())
		draw_circle(p[0], r + 1.5, Color(0.45, 0.75, 1.0, 0.5))
		draw_circle(p[0], r, Color(0.9, 0.97, 1.0))
		if randf() < 0.5:                     # a crackle out from the core
			var a: Vector2 = p[0]
			var dir := Vector2.from_angle(randf() * TAU)
			for k in 3:
				var b := a + dir * randf_range(2.0, 4.0) + Vector2(randf_range(-1.5, 1.5), randf_range(-1.5, 1.5))
				draw_line(a.floor(), b.floor(), Color(0.8, 0.92, 1.0, 0.85), 1.0)
				a = b
	# embers flying out, cooling and flickering
	for e in _embers:
		var life: float = float(e[2]) / e[3]
		if life > 0.5 and randf() < life * 0.6:
			continue
		var c := Color(1, 0.95, 0.65)
		if life > 0.65:
			c = Color(0.85, 0.3, 0.08)
		elif life > 0.3:
			c = Color(1, 0.6, 0.18)
		draw_rect(Rect2((e[0] as Vector2).floor(), Vector2.ONE), c)


func _draw_glow() -> void:
	for f in _flashes:
		var t: float = float(f[2]) / FLASH_LIFE
		_glow.draw_circle(f[0], f[1] * 3.0, Color(f[3].lerp(Color(1, 0.8, 0.5), 0.4), 0.22 * (1.0 - t)))
	for key in _fires:
		var f: Array = _fires[key]
		var flick := 0.85 + 0.15 * randf()
		_glow.draw_circle(f[0], f[2] * 4.5, Color(1, 0.5, 0.15, 0.07 * flick))
		_glow.draw_circle(f[0], f[2] * 2.5, Color(1, 0.65, 0.25, 0.12 * flick))
	for key in _portals:
		var p: Array = _portals[key]
		var k := minf(p[1] / 12.0, 1.0) * (0.8 + 0.2 * randf())
		_glow.draw_circle(p[0], 14.0, Color(0.35, 0.6, 1.0, 0.08 * k))
		_glow.draw_circle(p[0], 7.0, Color(0.5, 0.8, 1.0, 0.12 * k))
	for b in _balls:
		if b[2] > 0:
			continue
		var heat := clampf(1.0 - float(b[3]) / BALL_LIFE, 0.0, 1.0)
		var flicker := 0.85 + 0.15 * randf()
		for k in 3:                                         # banded, as the lamps' glows
			var g: float = b[1] * (1.4 + k * 0.7)
			_glow.draw_circle(b[0], g, Color(1, 0.55, 0.2, 0.06 * heat * flicker))
