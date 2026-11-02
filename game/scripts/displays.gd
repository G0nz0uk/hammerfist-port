class_name Displays
extends Node2D
## v2: the computer screens in the scenery come alive: scrolling text on the big ones,
## level meters and traces on the small ones, in shades of the screen's own colour, with
## a glint of glass. Which tiles, where their screens are and what they show is in
## res://v2/displays.json. A smashed screen's tile changes, so it goes dark by itself.
## Each screen also throws its light: a glow round it and a pool on the floor below,
## in bands as a 16-bit game would draw it, added on top of the scenery.

const DATA := "res://v2/displays.json"
const TILE := 32

var _faces := {}            # LevelData.tile_key -> [[Rect2i, kind, params], ...]
var _level: LevelData
var _columns := 16
var _shown := []            # [tile set, cell, id, ...] as in Foreground
var _screens := []          # [Rect2 on screen, kind, colour, seed, params]
var _clock := 0
var _mem: Memory            # for screens that show the state of the level
var floors: Array = []      # the screen's floor lines (level.json walls.floors), for the light
var _glow := Node2D.new()   # the light, drawn adding to what is under it


func setup(level: LevelData, mem: Memory) -> void:
	_mem = mem
	_level = level
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow.material = add
	_glow.show_behind_parent = true
	_glow.draw.connect(_draw_glow)
	add_child(_glow)
	_columns = int(level.data.atlas_columns)
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	var mine: Dictionary = all.get(level.name, {})
	for k in mine:
		var list := []
		for f in mine[k]:
			list.append([Rect2i(f[0], f[1], f[2] - f[0], f[3] - f[1]), f[4],
				f[5] if f.size() > 5 else []])
		_faces[LevelData.parse_tile_key(k)] = list


func tick(map: TileMapLayer) -> void:
	_clock += 1
	visible = Smooth.enabled
	position = map.position
	var now := [map.tile_set]
	var g := _level.gfx_set_of(map.tile_set)
	for cell in map.get_used_cells():
		var at := map.get_cell_atlas_coords(cell)
		var id := at.y * _columns + at.x
		if _faces.has(LevelData.tile_key(id, g)):
			now.append_array([cell, id])
	if now != _shown:
		_shown = now
		_build(map)
		queue_redraw()                  # (none here now: clear what the last screen showed)
		_glow.queue_redraw()
	if visible and not _screens.is_empty():
		queue_redraw()
		_glow.queue_redraw()


func _build(map: TileMapLayer) -> void:
	_screens.clear()
	if map.tile_set == null:
		return
	var img := (map.tile_set.get_source(0) as TileSetAtlasSource).texture.get_image()
	var g := _level.gfx_set_of(map.tile_set)
	for i in range(1, _shown.size(), 2):
		var cell: Vector2i = _shown[i]
		var id: int = _shown[i + 1]
		var origin := Vector2i(id % _columns, id / _columns) * TILE
		var faces: Array = _faces[LevelData.tile_key(id, g)]
		for k in faces.size():
			var f: Array = faces[k]
			var r: Rect2i = f[0]
			var colour := img.get_pixelv(origin + r.position)
			# a face inside an earlier one (a section of a split screen) shares its light
			var inner := faces.slice(0, k).any(func(o): return (o[0] as Rect2i).encloses(r))
			var seed := (cell.x * 7919 + cell.y * 104729 + k * 31) & 0xFFFF
			# a list of kinds: the same monitor tile shows one of them, picked by where it is
			var kind: Variant = f[1]
			if kind is Array:
				kind = kind[_hash(seed) % kind.size()]
			_screens.append([Rect2(cell * TILE + r.position, r.size), kind, colour, seed, f[2], inner])


## The light of each screen: a soft edge round it and a pool on the floor in front of
## it. It flickers a little with what the screen shows.
func _draw_glow() -> void:
	for s in _screens:
		var r: Rect2 = s[0]
		if s[1] == "reels" or s[5]:
			continue
		if s[1] == "broken":
			if _spark_now(s[3]):                  # a spark lights it up for a moment
				for g in [6, 3]:
					_glow.draw_rect(Rect2(_impact(r, s[3]) - Vector2(g, g), Vector2(g, g) * 2), Color(1, 0.8, 0.4, 0.12))
			continue
		var c: Color = (s[2] as Color).lightened(0.35)
		var k := 0.85 + 0.15 * sin(_clock * 0.37 + s[3]) * sin(_clock * 0.11)
		for i in [3, 2, 1]:
			_glow.draw_rect(r.grow(i), Color(c, 0.07 * k))
		var floor_y := _floor_below(r)
		if floor_y < 0:
			continue
		# the pool on the floor in front: an oval in rows, brightest in the middle
		var full := r.size.x * 2.2
		for row in 7:
			var e := absf(row - 2.5) / 3.5
			var w := full * sqrt(maxf(0.0, 1.0 - e * e))
			for band in 3:
				var bw := w * (1.0 - band * 0.3)
				_glow.draw_rect(Rect2(roundf(r.get_center().x - bw / 2), floor_y - 2 + row, roundf(bw), 1),
					Color(c, 0.09 * k))


## The nearest floor line under the middle of `r` (this node's coordinates), or -1.
func _floor_below(r: Rect2) -> float:
	var best := -1.0
	var cx := r.get_center().x
	for f in floors:
		var fy := float(f[1]) - 51 - position.y
		var x0 := float(f[0]) * 2 - 24
		var x1 := float(f[2]) * 2 - 24
		if fy > r.end.y and fy - r.end.y < 120 and cx >= x0 and cx < x1 and (best < 0 or fy < best):
			best = fy
	return best


## A smashed screen: cracks running out from where it was hit, holes in the glass, now
## and then a spark spitting out, and smoke curling up from it.
func _broken(r: Rect2, seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var hit := _impact(r, seed)
	var crack := Color(0.78, 0.82, 0.86, 0.75)
	for k in rng.randi_range(6, 9):
		var dir := Vector2.from_angle(rng.randf() * TAU)
		var reach := rng.randf_range(0.4, 1.0) * r.size.length() * 0.5
		var p := hit
		var steps := int(reach / 2)
		for i in steps:
			var q := (p + dir * 2 + Vector2(rng.randi_range(-1, 1), rng.randi_range(-1, 1)) * 0.6).round()
			if not r.has_point(q):
				break
			draw_line(p + Vector2(0.5, 0.5), q + Vector2(0.5, 0.5), crack, 1.0)
			p = q
	for k in rng.randi_range(2, 4):                         # holes punched through
		var at := (hit + Vector2(rng.randf_range(-5, 5), rng.randf_range(-4, 4))).round()
		var size := Vector2(rng.randi_range(2, 5), rng.randi_range(2, 4))
		draw_rect(Rect2(at - size / 2, size).intersection(r), Color(0.02, 0.02, 0.03))
	if _spark_now(seed):
		for k in 5:
			var sp := hit + Vector2(randf_range(-4, 4), randf_range(-4, 3))
			draw_rect(Rect2(sp.round(), Vector2.ONE), Color(1, 0.9, 0.5) if k % 2 == 0 else Color(1, 1, 1))
		var b := hit + Vector2(randf_range(-6, 6), randf_range(-5, 5))
		draw_line(hit + Vector2(0.5, 0.5), b.round() + Vector2(0.5, 0.5), Color(0.85, 0.95, 1.0), 1.0)
	for k in 7:                                             # smoke rising off the top
		var phase := fmod(_clock * 0.5 + k * 13.0 + seed, 44.0)
		var y := r.position.y - phase * 0.7
		var x := hit.x + sin(phase * 0.18 + k) * 3.0 + phase * 0.08
		var size := 1.0 + floorf(phase / 15.0)
		draw_rect(Rect2(Vector2(x, y).round(), Vector2(size, size)), Color(0.55, 0.55, 0.58, 0.28 * (1.0 - phase / 44.0)))


## Two tape reels side by side, drawn in whole C64 pixels (chunky, like the rest of the
## scenery, with more colours): a yellow flange lit from the top left with three windows, the brown tape
## wound on it (one pack shrinking as the other grows), a grey hub with notches. Each
## turns faster the less tape it holds, so the tape between them runs at one speed.
const REEL_SUB := 1
const TAPE := Color(0.30, 0.17, 0.08)
const TAPE_LIGHT := Color(0.40, 0.24, 0.12)
const HUB := Color(0.78, 0.78, 0.80)


func _reels(r: Rect2) -> void:
	var yellow := C64Sprites.PALETTE[7]
	var px := Vector2.ONE / REEL_SUB
	draw_rect(r, Color(0.04, 0.04, 0.05))                          # over the C64's reels
	var wound := 0.5 + 0.5 * sin(_clock * 0.0015)                  # 0..1: tape on the right
	var packs := [lerpf(3.2, 1.6, wound), lerpf(1.6, 3.2, wound)]
	var mids := []
	for k in 2:
		var mid := r.position + Vector2(4 + k * 8, r.size.y / 2)     # where the C64's are
		mids.append(mid)
		var turn: float = _clock * 0.32 / packs[k]
		for j in 8 * REEL_SUB:
			for i in 8 * REEL_SUB:
				var p := mid + (Vector2(i, j) + Vector2(0.5, 0.5)) / REEL_SUB - Vector2(4, 4)
				var d := p - mid
				var dist := d.length()
				if dist > 3.9:
					continue
				var c: Color
				var lit := -d.normalized().dot(Vector2(0.7, 0.7)) if dist > 0.01 else 0.0
				if dist > 3.35:                                    # the flange's rim
					c = yellow.darkened(0.3 - 0.3 * lit)
				elif dist <= 1.4:                                  # the hub: three bright spokes
					c = Color(0.35, 0.35, 0.38)
					for n in 3:
						if absf(angle_difference(d.angle(), turn + n * TAU / 3)) < 0.45:
							c = HUB.lightened(0.2 * lit)
					if dist < 0.4:
						c = Color(0.15, 0.15, 0.17)                # the spindle
				else:
					# the flange covers the reel, except three windows that go round with
					# it: through them, the tape wound on (or the dark beyond it)
					var window := false
					for n in 3:
						if dist > 1.7 and dist < 3.1 and absf(angle_difference(d.angle(), turn + n * TAU / 3 + PI / 3)) < 0.62:
							window = true
					if not window:
						c = yellow.darkened(0.4 - 0.25 * lit)
					elif dist <= packs[k]:
						c = TAPE_LIGHT if int(dist * REEL_SUB) % 2 == 0 else TAPE
					else:
						c = Color(0.06, 0.05, 0.04)
				draw_rect(Rect2(p - px / 2, px), c)
	# the tape from the bottom of one pack, under the head, to the bottom of the other
	var y: float = r.position.y + r.size.y - 0.6
	var left: Vector2 = mids[0] + Vector2(0, packs[0])
	var right: Vector2 = mids[1] + Vector2(0, packs[1])
	for s in 16 * REEL_SUB:
		var x := r.position.x + float(s) / REEL_SUB
		var t := clampf((x - left.x) / (right.x - left.x), 0, 1)
		var ty := minf(lerpf(left.y, right.y, t), y) if absf(x - r.position.x - 8) > 1.2 else y
		if x >= left.x and x <= right.x:
			draw_rect(Rect2(Vector2(x, ty), px), TAPE)
	draw_rect(Rect2(r.position + Vector2(7, r.size.y - 1.3), Vector2(2, 1.3)), Color(0.55, 0.56, 0.6))   # the head


## Where a smashed screen was hit (the same place every time for that screen).
func _impact(r: Rect2, seed: int) -> Vector2:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed * 7 + 3
	return (r.get_center() + Vector2(rng.randf_range(-0.25, 0.25) * r.size.x, rng.randf_range(-0.2, 0.2) * r.size.y)).round()


## Sparks come in short bursts, at a different moment for each screen.
func _spark_now(seed: int) -> bool:
	return (_clock + seed * 13) % 70 < 5 and randf() < 0.8


## The smashed screens on this screen, as rectangles in screen pixels (Lights darkens
## round them: their light is gone).
func broken() -> Array:
	var out := []
	for s in _screens:
		if s[1] == "broken":
			out.append(Rect2((s[0] as Rect2).position + position, (s[0] as Rect2).size))
	return out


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
		if s[1] == "broken":
			_broken(r, s[3])
			continue
		if s[1] == "reels":
			_reels(r)
			continue
		var ink := c.lightened(0.6)
		draw_rect(r, c.darkened(0.8 if s[1] == "frame" else 0.55))
		match s[1]:
			"text":
				_text(r, ink, s[3])
			"bars":
				_bars(r, ink, s[3])
			"graph":
				_graph(r, ink, s[3])
			"vitals":
				_vitals(r, s[4])
			"radar":
				_radar(r, ink, s[3])
			"wave":
				_wave(r, ink, s[3])
			"digits":
				_digits(r, ink, s[3])
			"status":
				_status(r, ink, s[3])
			"terrain":
				_terrain(r, ink, s[3])
	# glass: a bright corner and a faint line across it (once over a split screen, after
	# its sections)
	for s in _screens:
		var r: Rect2 = s[0]
		if s[5] or s[1] == "broken" or s[1] == "reels":
			continue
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


## Life signs, one row per capsule: a heartbeat running across, and a light. `flags` are
## the capsules' tile override flags: once one is smashed its line goes flat and red.
func _vitals(r: Rect2, flags: Array) -> void:
	var n := flags.size()
	var h := floorf((r.size.y - 2) / n)
	var live := Color(0.55, 1.0, 0.6)
	var dead := Color(1.0, 0.3, 0.25)
	for i in n:
		var top := r.position.y + 1 + i * h
		var base := top + h - 3
		var gone := _mem != null and _mem.byte(0x0100 + int(flags[i])) != 0
		var lamp := dead if gone else (live if (_clock / 25 + i) % 2 == 0 else live.darkened(0.5))
		draw_rect(Rect2(r.position.x + 2, top + 1, 3, 2), lamp)
		var prev := base
		for x in range(7, int(r.size.x) - 1):
			var y := base
			if not gone:
				var period := 26 + i * 5
				var p := (x + _clock / (2 + i % 2) + i * 11) % period
				y = base - _beat(p, h - 3)
			var ink := (dead.darkened(0.3) if gone else live)
			var a := minf(y, prev)
			draw_rect(Rect2(r.position.x + x, a, 1, absf(y - prev) + 1), ink)
			prev = y
		draw_rect(Rect2(r.position.x + 1, top + h - 1, r.size.x - 2, 1), Color(1, 1, 1, 0.07))


## The height of a heartbeat at step `p` of its cycle.
func _beat(p: int, tall: float) -> float:
	match p:
		2, 3:
			return 1.0
		7:
			return -1.0
		8:
			return tall
		9:
			return -2.0
		13, 14, 15:
			return 1.5
	return 0.0


## A radar: a sweep going round, leaving a fading trail, a range ring and cross, and
## blips that light up as the sweep passes them and fade until it comes round again.
func _radar(r: Rect2, ink: Color, seed: int) -> void:
	var mid := (r.get_center() - Vector2(0.5, 0.5)).floor() + Vector2(0.5, 0.5)
	var radius := floorf(minf(r.size.x, r.size.y) / 2.0) - 1.0
	var sweep := fposmod(_clock * 0.06 + seed, TAU)
	for y in int(r.size.y):
		for x in int(r.size.x):
			var p := r.position + Vector2(x, y) + Vector2(0.5, 0.5)
			var d := p - mid
			var dist := d.length()
			if dist > radius + 0.5:
				continue
			var behind := fposmod(sweep - d.angle(), TAU)        # how far the sweep has gone past
			var a := 0.0
			if absf(dist - radius) < 0.5 or absf(d.x) < 0.5 or absf(d.y) < 0.5:
				a = 0.3                                             # the ring and the cross
			if behind < 1.4:
				a = maxf(a, 0.75 * (1.0 - behind / 1.4))
			if a > 0.1:
				draw_rect(Rect2(p - Vector2(0.5, 0.5), Vector2.ONE), Color(ink, ceilf(a * 4) / 4))
	for k in 4:                                                     # blips
		var h := _hash(seed * 13 + k)
		var at := mid + Vector2.from_angle((h % 628) / 100.0) * (2 + (h >> 10) % int(maxf(1, radius - 2)))
		var behind := fposmod(sweep - (at - mid).angle(), TAU)
		draw_rect(Rect2(at.floor(), Vector2.ONE), Color(1, 1, 1, 1.0 - behind / TAU))


## An oscilloscope: a faint grid and two traces, one a wave that changes shape slowly,
## one a sharper signal with spikes.
func _wave(r: Rect2, ink: Color, seed: int) -> void:
	for y in range(2, int(r.size.y), 4):
		for x in range(2, int(r.size.x), 4):
			draw_rect(Rect2(r.position + Vector2(x, y), Vector2.ONE), Color(ink, 0.2))
	var mid := r.size.y / 2.0
	for trace in 2:
		var prev := -1.0
		for x in int(r.size.x):
			var t := (x + _clock * (0.6 + trace * 0.5)) * (0.3 + trace * 0.25) + seed
			var y: float
			if trace == 0:
				y = mid + (mid - 2) * sin(t) * (0.55 + 0.45 * sin(_clock * 0.013 + seed))
			else:
				y = mid + 2 - (mid - 2) * (1.0 if int(t) % 9 == 0 else 0.15 * sin(t * 3.0))
			y = clampf(roundf(y), 0, r.size.y - 1)
			if prev < 0:
				prev = y
			var c := ink if trace == 0 else Color(ink.lightened(0.4), 0.7)
			draw_rect(Rect2(r.position.x + x, r.position.y + minf(y, prev), 1, absf(y - prev) + 1), c)
			prev = y


const FONT := [0x7B6F, 0x2C97, 0x73E7, 0x73CF, 0x5BC9, 0x79CF, 0x79EF, 0x7292, 0x7BEF, 0x7BCF]


## Rows of numbers in a 3x5 pixel font: some count up, some flicker to new values, and
## the odd one flashes as if over a limit.
func _digits(r: Rect2, ink: Color, seed: int) -> void:
	var rows := int((r.size.y - 1) / 6)
	var cols := int((r.size.x - 1) / 4)
	for row in rows:
		var h := _hash(seed + row * 7)
		var value: int
		match row % 3:
			0:
				value = _clock / (3 + h % 5) + h
			1:
				value = _hash(h + _clock / (20 + h % 30))
			_:
				value = int(5000 + 4000 * sin(_clock * 0.01 + h))
		var warn := row % 3 == 2 and (_clock / 40 + h) % 7 == 0 and (_clock / 8) % 2 == 0
		var c := Color(1, 0.45, 0.35) if warn else ink
		for col in cols:
			var digit: int = (value / int(pow(10, cols - 1 - col))) % 10
			var bits: int = FONT[digit]
			for k in 15:
				if bits & (1 << (14 - k)):
					draw_rect(Rect2(r.position + Vector2(1 + col * 4 + k % 3, 1 + row * 6 + k / 3), Vector2.ONE), c)


## A grid of little status lights, each blinking at its own rate; a few amber or red.
func _status(r: Rect2, ink: Color, seed: int) -> void:
	for y in range(1, int(r.size.y) - 1, 3):
		for x in range(1, int(r.size.x) - 1, 3):
			var h := _hash(seed + x * 31 + y * 977)
			var c := ink
			if h % 11 == 0:
				c = Color(1, 0.35, 0.3)
			elif h % 7 == 0:
				c = Color(1, 0.8, 0.35)
			var on := ((_clock + h) / (8 + h % 40)) % (2 + h % 3) != 0
			draw_rect(Rect2(r.position + Vector2(x, y), Vector2(2, 2)), c if on else Color(c, 0.2))


## A map: a landscape's outline scrolling past, a level line, and a marker blinking on
## the ground under the middle.
func _terrain(r: Rect2, ink: Color, seed: int) -> void:
	var base := r.size.y - 2
	var at := _clock / 4
	var mid_height := 0.0
	for x in int(r.size.x):
		var u := float(at + x + seed) * 0.15
		var height := clampf(roundf((r.size.y - 4) * (0.35 + 0.25 * sin(u) + 0.15 * sin(u * 2.7 + 1.0) + 0.08 * sin(u * 6.1))), 1, r.size.y - 3)
		if x == int(r.size.x / 2):
			mid_height = height
		draw_rect(Rect2(r.position.x + x, r.position.y + base - height, 1, 1), ink)
		draw_rect(Rect2(r.position.x + x, r.position.y + base - height + 1, 1, height), Color(ink, 0.25))
	for x in range(0, int(r.size.x), 2):
		draw_rect(Rect2(r.position.x + x, r.position.y + base - floorf(r.size.y * 0.45), 1, 1), Color(ink, 0.35))
	if (_clock / 10) % 2 == 0:
		draw_rect(Rect2(r.position + Vector2(floorf(r.size.x / 2) - 1, base - mid_height - 3), Vector2(3, 2)), Color(1, 0.4, 0.3))


## A trace running across the screen.
func _graph(r: Rect2, ink: Color, seed: int) -> void:
	var mid := r.size.y / 2.0
	var prev := -1.0
	for x in int(r.size.x):
		var t := (x + _clock * 0.25 + seed) * 0.35
		var y := clampf(round(mid + (mid - 1.2) * sin(t) * (0.6 + 0.4 * sin(t * 0.21))), 0, r.size.y - 1)
		if prev < 0:
			prev = y
		draw_rect(Rect2(r.position.x + x, r.position.y + minf(y, prev), 1, absf(y - prev) + 1), ink)
		prev = y


func _hash(v: int) -> int:
	v = ((v >> 16) ^ v) * 0x45d9f3b
	v = ((v >> 16) ^ v) * 0x45d9f3b
	return ((v >> 16) ^ v) & 0x7FFFFFFF
