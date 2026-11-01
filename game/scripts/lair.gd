class_name Lair
extends Node2D
## v2: the boss's lair (screens.json "lair": screen -> settings). Three touches:
## - "deep": the big black areas are a dark hall going back (far girders and panels, pipes,
##   faint lights blinking far off), lit a little by the dome; black only a few pixels
##   across (outlines) stays black, and the hall fades into the black at its edges.
## - "eyes": [[x, y, cell, [tiles], [flaring tiles]], ...] (map pixels; cell = column * 5 +
##   row): green glowing eyes while that cell shows one of the tiles, the slit pupils
##   following the player; brighter on the C64's flashing frames.
## - "dome": [x, y, w, h, corner]: glass over it, tinted more towards its edges, a rim
##   lit from the upper left, highlight streaks and a glint now and then.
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
var _clock := 0
var _level: LevelData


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
		_here = _settings.get(str(screen), {})
		_shown = []
		_animated = []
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


func _hash(x: float, y: float) -> float:
	return fposmod(sin(x * 127.1 + y * 311.7 + _screen * 17.0) * 43758.5453, 1.0)


func _draw() -> void:
	if _hall and _here.get("deep", false):
		draw_texture(_hall, Vector2.ZERO)
		for l in _lights:                        # far off: one pixel, blinking
			var on: bool = (_clock + int(l[3])) % int(l[2]) < int(l[2]) / 3
			var c: Color = l[1]
			draw_rect(Rect2(l[0], Vector2.ONE), c if on else c * Color(0.3, 0.3, 0.3))


# --- eyes and glass ---

func _draw_front() -> void:
	var dome: Array = _here.get("dome", [])
	if not dome.is_empty():
		_draw_dome(Rect2(dome[0], dome[1], dome[2], dome[3]), float(dome[4]))
	var list: Array = _here.get("eyes", [])
	for i in mini(list.size(), _eyes.size()):
		if _eyes[i]:
			_draw_eye(Vector2(list[i][0], list[i][1]), _eyes[i] == 2)


func _look() -> float:
	if player == null:
		return 0.0
	return clampf((player.position.x - position.x - 160.0) / 50.0, -2.0, 2.0)


func _draw_eye(c: Vector2, flare: bool) -> void:
	var look := roundf(_look())
	for dy in range(-2, 3):
		for dx in range(-8, 9):
			var r := absf(dx) / 8.5 + pow(dy / 2.6, 2.0)
			if r > 1.0:
				continue
			var k := 1.0 - r
			var col := Color(0.08, 0.38, 0.1).lerp(Color(0.45, 1.0, 0.35), k)
			if flare:
				col = col.lightened(0.25)
			if absf(dx - look) < 1.0 and absf(dy) < 3:          # the slit
				col = Color(0.02, 0.07, 0.02)
			front.draw_rect(Rect2(c + Vector2(dx, dy), Vector2.ONE), col)
	front.draw_rect(Rect2(c + Vector2(look - 2, -1), Vector2.ONE), Color(0.9, 1, 0.85))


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
	var list: Array = _here.get("eyes", [])
	var pulse := 0.8 + 0.2 * sin(_clock * 0.08)
	for i in mini(list.size(), _eyes.size()):
		if not _eyes[i]:
			continue
		var c := Vector2(list[i][0], list[i][1])
		var k := pulse * (1.6 if _eyes[i] == 2 else 1.0)
		for g in [[14, 6, 0.05], [10, 4, 0.07], [6, 3, 0.1]]:
			_glow.draw_rect(Rect2(c - Vector2(g[0], g[1]), Vector2(g[0] * 2 + 1, g[1] * 2 + 1)),
				Color(0.2, 1.0, 0.3, g[2] * k))
	for l in _lights:
		if (_clock + int(l[3])) % int(l[2]) < int(l[2]) / 3:
			var c: Color = l[1]
			c.a = 0.12
			_glow.draw_rect(Rect2(l[0] - Vector2(1, 1), Vector2(3, 3)), c)
