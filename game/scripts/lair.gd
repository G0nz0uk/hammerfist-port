class_name Lair
extends Node2D
## v2: the boss's lair (screens.json "lair": screen -> settings). Three touches:
## - "deep": the big black areas are a dark hall going back (far girders and panels, pipes,
##   faint lights blinking far off), lit a little by the dome; black only a few pixels
##   across (outlines) stays black, and the hall fades into the black at its edges.
## - "eyes": [[x, y, cell, [tiles], [flaring tiles]], ...] (map pixels; cell = column * 5 +
##   row): green glowing eyes while that cell shows one of the tiles: a small iris in
##   the middle of the dark socket, as on the status bar's face, its slit pupil following
##   the player; brighter on the C64's flashing frames. They open, close, brighten and
##   look round smoothly (eased each frame), not in the C64's jumps.
## - "dome": [x, y, w, h, corner]: glass over it, tinted more towards its edges, a rim
##   lit from the upper left, highlight streaks and a glint now and then.
## - "wires": [[cell, [plain tile, pulse tiles...]], ...]: the C64 sends a blip of energy
##   along a wire by swapping in tiles with the blip further on each time. v2 rubs those
##   out and runs its own pulse smoothly along the wire, glowing as it goes (the path is
##   where the C64's blips are, in the order they come), crackling where it arrives.
## - "cog": {"at": [x, y], "rub": [x0, y0, x1, y1], "keep": [x0, y0, x1, y1]} (map pixels;
##   owner, 2026-11-03): the C64's still half-wheel in the rub box (its olive, outside the
##   keep box: the block it stands on) is rubbed out to the hall, and a whole cog turns
##   slowly about `at` (rim, teeth, spokes, hub, lit from the upper left), only where the
##   C64 shows black or the old wheel, so the block and the wall stay in front of it.
## Layered over Ground (under Hires, whose black is left clear here) for the hall, and
## a second node over Hires for the eyes and the glass.

const DATA := "res://v2/screens.json"
const SIZE := Vector2i(320, 160)
const STEPS := 10               # brightness bands of the hall (pixel art, not a blur)

var front := Node2D.new()       # eyes and glass, over the monster
var player: Node2D
var _glow := Node2D.new()       # added light: eyes, the far lights
var _settings := {}
var _here: Dictionary = {}
var _screen := -1
var _columns := 16
var _animated := []             # cells the level animates on this screen
var _shown := []                # what the hall was made from
var _hall: ImageTexture
var _lights := []               # [position, colour, period, phase]
var _eyes := []                 # per eye: 0 shut, 1 open, 2 flaring
var _lit := []                  # per eye, eased towards that: 0 shut .. 1 open .. FLARE
var _gaze := 0.0                # where the pupils look, eased
const FLARE := 1.5
var _wires := []                # per wire: [cell origin, rub per pulse tile, path, started, was]
var _wires_of: TileSet
const RUN := 22                 # frames a pulse takes along its wire
const TAIL := 0.22              # how much of the wire it lights at once
const EASE := 0.12
var _clock := 0
var _level: LevelData
var _hall_img: Image
var _cog_mask := PackedByteArray()      # per rub box pixel: 0 in front, 1 black, 2 old wheel
var _cog_tex: ImageTexture
const COG_OLIVE := Color8(0x43, 0x39, 0x00)
const COG := [Color8(22, 19, 4), Color8(40, 35, 8), Color8(62, 54, 12), Color8(86, 75, 24),
	Color8(116, 102, 44), Color8(152, 138, 76)]


func setup(level: LevelData) -> void:
	_level = level
	_columns = int(level.data.atlas_columns)
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA)).get(level.name, {})
	_settings = all.get("lair", {})
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow.material = add
	_glow.draw.connect(_draw_glow)
	front.add_child(_glow)
	front.draw.connect(_draw_front)


## Screens whose black Hires leaves clear (the hall shows behind the monster).
func screens() -> Array:
	return _settings.keys().map(func(k): return int(k))


func tick(map: TileMapLayer, screen: int) -> void:
	_clock += 1
	position = map.position
	front.position = map.position
	if screen != _screen:
		_screen = screen
		_wires_of = null
		_here = _settings.get(str(screen), {})
		_shown = []
		_animated = []
		_cog_tex = null
		_hall_img = null
		for a in _level.data.anims:
			if int(a.screen) == screen:
				_animated.append(int(a.cell))
	var on := Smooth.enabled and not _here.is_empty()
	visible = on
	front.visible = on
	if not on:
		return
	if _here.get("deep", false) and _clock % 10 == 1:
		var now := [map.tile_set]
		for c in 50:
			if not c in _animated:
				now.append(map.get_cell_atlas_coords(Vector2i(c / 5, c % 5)))
		if now != _shown:
			_shown = now
			_make_hall(map)
	_eyes = []
	for e in _here.get("eyes", []):
		var at := map.get_cell_atlas_coords(Vector2i(int(e[2]) / 5, int(e[2]) % 5))
		var id := float(at.y * _columns + at.x)       # (JSON numbers are floats)
		_eyes.append(2 if id in e[4] else (1 if id in e[3] else 0))
	_lit.resize(_eyes.size())
	for i in _eyes.size():
		var want := [0.0, 1.0, FLARE][_eyes[i]] as float
		var was: float = _lit[i] if _lit[i] != null else want
		_lit[i] = was + (want - was) * EASE * (2.0 if want < was else 1.0)
	_gaze += (_look() - _gaze) * 0.06
	_tick_wires(map)
	if _here.has("cog") and _hall_img != null and _clock % 2 == 0:
		_make_cog()
	queue_redraw()
	front.queue_redraw()
	_glow.queue_redraw()


# --- the hall ---

func _make_hall(map: TileMapLayer) -> void:
	var atlas := (map.tile_set.get_source(0) as TileSetAtlasSource).texture.get_image()
	var w := SIZE.x
	var h := SIZE.y
	# how far each black pixel is from anything that is not black (8 = far enough)
	var d := PackedInt32Array()
	d.resize(w * h)
	for cy in 5:
		for cx in 10:
			var at := map.get_cell_atlas_coords(Vector2i(cx, cy))
			for y in 32:
				for x in 32:
					var black := at.x < 0 or atlas.get_pixel(at.x * 32 + x, at.y * 32 + y).get_luminance() < 0.03
					d[(cy * 32 + y) * w + cx * 32 + x] = 8 if black else 0
	# the cog: the old wheel's pixels count as black (the hall goes behind them)
	var cog: Dictionary = _here.get("cog", {})
	if not cog.is_empty():
		var rub: Array = cog.rub
		var keep: Array = cog.get("keep", [0, 0, 0, 0])
		var bw := int(rub[2]) - int(rub[0])
		_cog_mask.resize(bw * (int(rub[3]) - int(rub[1])))
		for y in range(int(rub[1]), int(rub[3])):
			for x in range(int(rub[0]), int(rub[2])):
				var at := map.get_cell_atlas_coords(Vector2i(x / 32, y / 32))
				var c: Color = Color.BLACK if at.x < 0 else atlas.get_pixel(at.x * 32 + x % 32, at.y * 32 + y % 32)
				var kept: bool = x >= keep[0] and x < keep[2] and y >= keep[1] and y < keep[3]
				var m := 0
				if c.get_luminance() < 0.03:
					m = 1
				elif not kept and c.is_equal_approx(COG_OLIVE):
					m = 2
					d[y * w + x] = 8
				_cog_mask[(y - int(rub[1])) * bw + x - int(rub[0])] = m
	for y in h:                                   # (a two-pass chamfer distance)
		for x in w:
			var i := y * w + x
			if d[i] == 0:
				continue
			var m := d[i]
			if x > 0: m = mini(m, d[i - 1] + 1)
			if y > 0: m = mini(m, d[i - w] + 1)
			d[i] = m
	for y in range(h - 1, -1, -1):
		for x in range(w - 1, -1, -1):
			var i := y * w + x
			if d[i] == 0:
				continue
			var m := d[i]
			if x < w - 1: m = mini(m, d[i + 1] + 1)
			if y < h - 1: m = mini(m, d[i + w] + 1)
			d[i] = m
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	var spots := []
	for y in h:
		for x in w:
			var k := d[y * w + x]
			if k < 2:
				continue
			var fade := clampf((k - 1) / 4.0, 0.0, 1.0)
			img.set_pixel(x, y, _hall_colour(x, y, fade))
			if k >= 5 and _hash(x, y) < 0.0016:
				spots.append(Vector2(x, y))
	_hall = ImageTexture.create_from_image(img)
	_hall_img = img
	_lights = []
	for p in spots.slice(0, 14):
		var c: Color = [Color(1, 0.25, 0.15), Color(1, 0.7, 0.2), Color(0.3, 1, 0.4),
			Color(0.4, 0.8, 1)][int(_hash(p.x, p.y + 7) * 4)]
		_lights.append([p, c, 40 + int(_hash(p.y, p.x) * 120), int(_hash(p.x + 3, p.y) * 100)])


## The far hall at map pixel (x, y): dark steel, girders and panels going back, pipes
## nearer, lit teal from the dome; `fade` darkens it into the black at its edges.
func _hall_colour(x: int, y: int, fade: float) -> Color:
	var lit := exp(-Vector2(x - 160, (y - 58) * 1.4).length() / 75.0)
	var v := 0.028 + 0.05 * lit
	# the far wall: panels a step apart, girders and columns between them
	var panel := _hash(int(x / 24), int(y / 20) + 50)
	v += (panel - 0.5) * 0.012
	if y % 20 == 0 or x % 24 == 0:
		v += 0.018
	if y % 40 == 39 or y % 40 == 1:
		v -= 0.008
	# braces across every other bay
	var bx := x % 48
	var by := y % 40
	if (bx * 40 / 48 == by or bx * 40 / 48 == 40 - by) and (x / 48) % 2 == 0:
		v += 0.012
	# pipes nearer, lit on the side towards the dome
	for px in [18, 58, 262, 302]:
		var off: int = x - px
		if off >= 0 and off < 4:
			var toward := off if px < 160 else 3 - off
			v = 0.04 + 0.03 * lit + toward * 0.012
	v = floorf(v * 100.0 / STEPS * 10.0) / (100.0 / STEPS * 10.0)    # banded
	v *= 0.35 + 0.65 * fade
	var cool := Color(0.75, 0.9, 1.1)
	var teal := Color(0.6, 1.25, 1.2)
	var tint := cool.lerp(teal, lit)
	return Color(v * tint.r * 1.6, v * tint.g * 1.6, v * tint.b * 1.6, 1.0)


## The cog at this moment: a wheel of olive steel turning slowly (one turn in about 12 s),
## drawn where the C64 shows black or its old wheel; the hall where the old wheel was.
func _make_cog() -> void:
	var cog: Dictionary = _here.cog
	var rub: Array = cog.rub
	var x0 := int(rub[0])
	var y0 := int(rub[1])
	var bw := int(rub[2]) - x0
	var bh := int(rub[3]) - y0
	var c := Vector2(cog.at[0], cog.at[1])
	var turn := _clock * TAU / 720.0
	var img := Image.create_empty(bw, bh, false, Image.FORMAT_RGBA8)
	const RIM_IN := 10.5
	const RIM_OUT := 13.5
	const TOOTH := 16.0
	var light := Vector2(-0.6, -0.8)
	for y in bh:
		for x in bw:
			var m := _cog_mask[y * bw + x]
			if m == 0:
				continue
			var p := Vector2(x0 + x + 0.5, y0 + y + 0.5) - c
			var r := p.length()
			var a := p.angle() - turn
			var v := -1.0                          # (no wheel here)
			var n := p / maxf(r, 0.01)             # the surface's slope, for the light
			if r < RIM_OUT and r >= RIM_IN:
				# the rim: rounded, lit along its upper left, its inner edge shaded
				var across := (r - RIM_IN) / (RIM_OUT - RIM_IN)
				v = 2.8 + 1.6 * n.dot(light) * (across * 2.0 - 1.0) - 0.4 * absf(across - 0.5)
				if across < 0.2:
					v = 1.2
			elif r >= RIM_OUT and r < TOOTH:
				# twelve teeth: flat tops, lit faces towards the light
				var t := fposmod(a * 12.0 / TAU, 1.0)
				if t > 0.18 and t < 0.62:
					v = 2.6 + 1.8 * n.dot(light)
					if r > TOOTH - 1.0:
						v -= 0.6
			elif r < 3.5:
				v = 3.2 + 1.8 * n.dot(light) if r > 1.5 else 1.0   # the hub and its axle hole
			elif r < RIM_IN:
				# five spokes, each lit on its leading side
				var s := fposmod(a * 5.0 / TAU + 0.5, 1.0) - 0.5
				var half := 0.11 + 0.6 / maxf(r, 1.0)
				if absf(s) < half:
					v = 3.4 + (1.2 if s < 0.0 else -0.9)
					v += 0.6 * Vector2(cos(a + turn), sin(a + turn)).dot(light)
					if absf(s) > half * 0.7:
						v -= 1.2
			if v < 0.0:
				if m == 2:                             # the old wheel's pixels: the hall
					img.set_pixel(x, y, _hall_img.get_pixel(x0 + x, y0 + y))
				continue
			v = clampf(v, 0.0, 5.0)
			var i := int(v)
			if i < 5 and v - i > _bayer(x0 + x, y0 + y):
				i += 1
			img.set_pixel(x, y, COG[i])
	if _cog_tex == null or _cog_tex.get_size() != Vector2(bw, bh):
		_cog_tex = ImageTexture.create_from_image(img)
	else:
		_cog_tex.update(img)


func _hash(x: float, y: float) -> float:
	return fposmod(sin(x * 127.1 + y * 311.7 + _screen * 17.0) * 43758.5453, 1.0)


func _draw() -> void:
	if _hall and _here.get("deep", false):
		draw_texture(_hall, Vector2.ZERO)
		for l in _lights:                        # far off: one pixel, blinking
			var on: bool = (_clock + int(l[3])) % int(l[2]) < int(l[2]) / 3
			var c: Color = l[1]
			draw_rect(Rect2(l[0], Vector2.ONE), c if on else c * Color(0.3, 0.3, 0.3))


# --- wires ---

func _tick_wires(map: TileMapLayer) -> void:
	if _wires_of != map.tile_set:
		_wires_of = map.tile_set
		_wires = []
		var atlas := (map.tile_set.get_source(0) as TileSetAtlasSource).texture.get_image()
		atlas.convert(Image.FORMAT_RGBA8)
		for w in _here.get("wires", []):
			_wires.append(_make_wire(atlas, int(w[0]), w[1].map(func(v): return int(v))))
	for w in _wires:
		var cell: Vector2i = w[0] / 32
		var at := map.get_cell_atlas_coords(cell)
		var id := at.y * _columns + at.x
		var pulsing: bool = w[1].has(id)
		if pulsing and not w[4] and _clock - int(w[3]) > RUN * (1.0 + TAIL):
			w[3] = _clock                               # a blip set off: run one (once the last is through)
		w[4] = pulsing
		w[5] = id


## A wire's path from its tiles: [origin, {pulse tile: [[pixel, plain colour]]}, path
## [[pixel, t 0..1, wire colour]], started, was pulsing, tile shown].
func _make_wire(atlas: Image, cell: int, tiles: Array) -> Array:
	var px := func(id: int, x: int, y: int) -> Color:
		return atlas.get_pixel((id % _columns) * 32 + x, (id / _columns) * 32 + y)
	var plain: int = tiles[0]
	var rub := {}
	var centres := []
	var on := {}
	for id in tiles.slice(1):
		var list := []
		var sum := Vector2.ZERO
		for y in 32:
			for x in 32:
				var c: Color = px.call(id, x, y)
				var p: Color = px.call(plain, x, y)
				if c != p:
					list.append([Vector2(x, y), p])
					sum += Vector2(x, y)
					on[Vector2(x, y)] = p
		rub[id] = list
		centres.append(sum / maxf(list.size(), 1.0))
	var dir: Vector2 = (centres[-1] - centres[0]).normalized() if centres.size() > 1 else Vector2.RIGHT
	var lo := INF
	var hi := -INF
	for q in on:
		lo = minf(lo, q.dot(dir))
		hi = maxf(hi, q.dot(dir))
	var path := []
	for q in on:
		var c: Color = on[q]
		if c.v < 0.05:
			c = Color(0.35, 0.2, 0.12)                  # (blip over black: a dark wire)
		path.append([q, (q.dot(dir) - lo) / maxf(hi - lo, 1.0), c])
	return [Vector2i(cell / 5, cell % 5) * 32, rub, path, -999, false, -1]


func _draw_wires() -> void:
	for w in _wires:
		var o := Vector2(w[0])
		for r in w[1].get(w[5], []):                    # the C64's blip rubbed out
			front.draw_rect(Rect2(o + r[0], Vector2.ONE), r[1])
		var t := float(_clock - int(w[3])) / RUN
		if t > 1.0 + TAIL:
			continue
		for p in w[2]:
			var k := _blip(t, p[1])
			if k > 0.02:
				var hot := Color(0.55, 0.9, 1.0).lerp(Color(1, 1, 1), clampf(k * 1.4 - 0.4, 0.0, 1.0))
				front.draw_rect(Rect2(o + p[0], Vector2.ONE), (p[2] as Color).lerp(hot, k))


## How lit a point `along` the wire is, the pulse `t` of the way there (a soft head,
## a fading tail behind it).
func _blip(t: float, along: float) -> float:
	var d := t - along
	if d < -0.06 or d > TAIL:
		return 0.0
	return 1.0 - d / TAIL if d >= 0.0 else 1.0 + d / 0.06


func _draw_wire_glow() -> void:
	for w in _wires:
		var o := Vector2(w[0])
		var t := float(_clock - int(w[3])) / RUN
		if t > 1.0 + TAIL:
			continue
		var n := 0
		for p in w[2]:
			var k := _blip(t, p[1])
			n += 1
			if k > 0.3 and n % 2 == 0:
				_glow.draw_rect(Rect2(o + p[0] - Vector2(2, 2), Vector2(5, 5)), Color(0.3, 0.7, 1.0, 0.1 * k))
		if t > 0.85 and t < 1.0 + TAIL:                  # it arrives: a crackle at the end
			var end := Vector2.ZERO
			var best := -1.0
			for p in w[2]:
				if p[1] > best:
					best = p[1]
					end = p[0]
			var a := 0.5 * (1.0 - absf(t - 1.0) / TAIL)
			_glow.draw_rect(Rect2(o + end - Vector2(4, 4), Vector2(9, 9)), Color(0.4, 0.8, 1.0, a * 0.3))
			var q := o + end
			for i in 3:
				var nxt := q + Vector2(randf_range(-3, 3), randf_range(-3, 3))
				_glow.draw_line(q, nxt, Color(0.8, 0.95, 1.0, a), 1.0)
				q = nxt


# --- eyes and glass ---

## Chrome (owner: the pillars should look like chrome): "chrome": [[x0, y0, x1, y1], ...]
## in map pixels; a box taller than wide is a shaft (a cylinder lit from the upper left:
## a white highlight, a deep shadow, a dim rim reflected on the right; a joint every
## 24 pixels; a glint sliding down now and then), else a capital (a bar lit from above).
const CHROME := [Color8(14, 16, 24), Color8(34, 40, 56), Color8(62, 72, 94), Color8(98, 110, 134),
	Color8(140, 152, 176), Color8(184, 196, 214), Color8(222, 230, 242), Color8(255, 255, 255)]


func _chrome(across: float) -> float:
	# 0 left edge .. 1 right edge: how lit (0..1)
	var lit := exp(-pow((across - 0.24) / 0.13, 2.0))            # the highlight
	var body := 0.55 - 0.5 * across                                # darker to the right
	var rim := 0.28 * exp(-pow((across - 0.86) / 0.06, 2.0))      # light bounced back
	var edge := 0.6 if across < 0.05 or across > 0.95 else 1.0
	return clampf((body * 0.6 + lit * 0.75 + rim) * edge, 0.0, 1.0)


var _chrome_tex: Texture2D = null
var _chrome_for: Array = []


## The chrome of all the boxes, made once for them (the glint is drawn on top live).
func _chrome_texture(boxes: Array) -> Texture2D:
	if _chrome_for == boxes and _chrome_tex != null:
		return _chrome_tex
	var img := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
	for b in boxes:
		var r := Rect2i(int(b[0]), int(b[1]), int(b[2] - b[0]), int(b[3] - b[1]))
		var shaft := r.size.y > r.size.x
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				var v: float
				if shaft:
					v = _chrome((x - r.position.x + 0.5) / r.size.x)
					var k := (y - r.position.y) % 24
					if k == 0:
						v *= 0.35                              # a joint
					elif k == 1:
						v = minf(1.0, v + 0.25)                # its lit lip
				else:
					var down := (y - r.position.y + 0.5) / r.size.y
					v = 0.95 - 0.8 * down + 0.15 * sin(down * 9.0)
					v *= 1.0 - 0.25 * absf((x - r.position.x + 0.5) / r.size.x - 0.4)
				var i := clampi(int(floorf(v * 7.0 + _bayer(x, y) - 0.5)), 0, 7)
				img.set_pixel(x, y, CHROME[i])
	_chrome_for = boxes.duplicate(true)
	_chrome_tex = ImageTexture.create_from_image(img)
	return _chrome_tex


## Now and then a glint slides down a shaft's highlight.
func _chrome_glint(b: Array, n: int) -> void:
	var r := Rect2(b[0], b[1], b[2] - b[0], b[3] - b[1])
	if r.size.y <= r.size.x:
		return
	var t := (_clock + n * 150) % 300
	if t >= 60:
		return
	var gy := r.position.y - 10 + t * (r.size.y + 20) / 60.0
	var gx := roundf(r.position.x + r.size.x * 0.24) - 1
	var top := maxf(gy - 3, r.position.y)
	var bottom := minf(gy + 3, r.end.y)
	if bottom > top:
		front.draw_rect(Rect2(gx, top, 2, bottom - top), CHROME[7])
		front.draw_rect(Rect2(gx - 1, clampf(gy, r.position.y, r.end.y - 1), 4, 1), CHROME[7])


func _bayer(x: int, y: int) -> float:
	const M := [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
	return (M[(y & 3) * 4 + (x & 3)] + 0.5) / 16.0


func _draw_front() -> void:
	if _here.has("cog") and _cog_tex != null:
		front.draw_texture(_cog_tex, Vector2(_here.cog.rub[0], _here.cog.rub[1]))
	var chrome: Array = _here.get("chrome", [])
	if not chrome.is_empty():
		front.draw_texture(_chrome_texture(chrome), Vector2.ZERO)
		for n in chrome.size():
			_chrome_glint(chrome[n], n)
	var dome: Array = _here.get("dome", [])
	if not dome.is_empty():
		_draw_dome(Rect2(dome[0], dome[1], dome[2], dome[3]), float(dome[4]))
	_draw_wires()
	var list: Array = _here.get("eyes", [])
	for i in mini(list.size(), _eyes.size()):
		if _lit[i] > 0.05:
			_draw_eye(Vector2(list[i][0], list[i][1]), _lit[i])


func _look() -> float:
	if player == null:
		return 0.0
	return clampf((player.position.x - position.x - 160.0) / 60.0, -1.4, 1.4)


## The eyes as the status bar's face has them (owner: they should match): a slit 5
## across and 2 down in its green, the upper row's middle two pixels its bright green,
## in a dark socket fading out in very dark greens. The bright pair leans the way the
## player is; the lids shut it to its lower row; flaring, it turns bright all over.
const EYE := Color8(107, 193, 86)
const EYE_LIT := Color8(149, 255, 121)
const SOCKET := [Color8(9, 15, 6), Color8(6, 10, 4), Color8(3, 5, 2)]   # outer .. inner


func _draw_eye(c: Vector2, lit: float) -> void:
	var open := minf(lit, 1.0)                      # the lids
	var bright := clampf(lit - 1.0, 0.0, 1.0) / (FLARE - 1.0)
	var a := minf(open * 1.5, 1.0)
	var o := (c - Vector2(2, 1)).floor()            # the slit's top left
	for i in SOCKET.size():                         # the socket, darker towards the eye
		var g := SOCKET.size() - i
		front.draw_rect(Rect2(o - Vector2(g + 1, g), Vector2(5 + 2 * (g + 1), 2 + 2 * g)), Color(SOCKET[i], a))
	var look := clampi(roundi(_gaze), -1, 1)
	for dx in 5:
		var top := EYE_LIT if dx == 2 + look or dx == 3 + look else EYE
		if open > 0.5:
			front.draw_rect(Rect2(o + Vector2(dx, 0), Vector2.ONE), Color(top.lerp(EYE_LIT, bright), a))
		front.draw_rect(Rect2(o + Vector2(dx, 1), Vector2.ONE), Color(EYE.lerp(EYE_LIT, bright), a))


func _draw_dome(r: Rect2, corner: float) -> void:
	var mid := r.get_center().x
	for y in range(int(r.position.y), int(r.end.y)):
		var x0 := r.position.x
		var x1 := r.end.x
		var top := y - r.position.y
		if top < corner:                                         # the rounded shoulders
			var cut := corner - sqrt(maxf(0.0, corner * corner - pow(corner - top, 2.0)))
			x0 += cut
			x1 -= cut
		# tint: thin glass in the middle, thicker seen edge-on (banded)
		for x in range(int(x0), int(x1)):
			var e := absf(x + 0.5 - mid) / ((x1 - x0) / 2.0)
			var a := floorf((0.04 + 0.16 * pow(e, 4.0)) * 40.0) / 40.0
			if top < 3:
				a += 0.06
			front.draw_rect(Rect2(x, y, 1, 1), Color(0.55, 0.85, 1.0, a))
		# the rim, lit from the upper left
		var lit := 0.5 if y < r.position.y + corner else 0.3
		front.draw_rect(Rect2(x0 + 1, y, 1, 1), Color(0.85, 0.97, 1.0, lit))
		front.draw_rect(Rect2(x1 - 2, y, 1, 1), Color(0.7, 0.9, 1.0, lit * 0.45))
	front.draw_rect(Rect2(r.position.x + corner, r.position.y + 1, r.size.x - corner * 2, 1),
		Color(0.85, 0.97, 1.0, 0.45))
	# highlight streaks down the left, a fainter one on the right
	var h := r.size.y
	for i in int(h * 0.7):
		var y := r.position.y + corner * 0.7 + i
		var k := sin(PI * i / (h * 0.7))
		front.draw_rect(Rect2(r.position.x + 7, y, 2, 1), Color(1, 1, 1, 0.28 * k))
		front.draw_rect(Rect2(r.position.x + 11, y, 1, 1), Color(1, 1, 1, 0.12 * k))
		if i < h * 0.45:
			front.draw_rect(Rect2(r.end.x - 9, y + 6, 1, 1), Color(1, 1, 1, 0.1 * k))
	# a glint sliding down the main streak every few seconds
	var t := _clock % 240
	if t < 50:
		var gy := r.position.y + corner * 0.7 + t * (h * 0.7) / 50.0
		front.draw_rect(Rect2(r.position.x + 6, gy - 2, 4, 4), Color(1, 1, 1, 0.25))
		front.draw_rect(Rect2(r.position.x + 7, gy - 1, 2, 2), Color(1, 1, 1, 0.6))


func _draw_glow() -> void:
	_draw_wire_glow()
	var list: Array = _here.get("eyes", [])
	var pulse := 0.8 + 0.2 * sin(_clock * 0.08)
	for i in mini(list.size(), _eyes.size()):
		if _lit[i] <= 0.05:
			continue
		var c := Vector2(list[i][0], list[i][1])
		var k: float = pulse * _lit[i] * _lit[i]
		for g in [[7, 3, 0.012], [4, 2, 0.025]]:        # faint: the status bar's eyes hardly glow
			_glow.draw_rect(Rect2(c - Vector2(g[0], g[1]), Vector2(g[0] * 2 + 1, g[1] * 2 + 1)),
				Color(0.2, 1.0, 0.3, g[2] * k))
	for l in _lights:
		if (_clock + int(l[3])) % int(l[2]) < int(l[2]) / 3:
			var c: Color = l[1]
			c.a = 0.12
			_glow.draw_rect(Rect2(l[0] - Vector2(1, 1), Vector2(3, 3)), c)
