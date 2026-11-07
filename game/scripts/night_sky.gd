class_name NightSky
extends Node2D
## v2: night skies. Inside the boxes of v2/sky.json, the pixels of the sky's colour (black
## by default) become a night sky in 32 colours: deep blue, lighter down to the horizon,
## the haze of the Milky Way across it with darker lanes of dust, and stars, more of them
## in the Milky Way, twinkling, a few bright ones with a cross of light. All in the game's
## own pixels, dithered.

const DATA := "res://v2/sky.json"
const TILE := 32
const SIZE := Vector2i(320, 160)

var _boxes := {}            # screen -> [[Rect2i, sky colour], ...]
var city_glow := {}         # screen -> [r, g, b, strength, reach] (screens.json city_glow)
var _mask := ImageTexture.new()
var mask: Texture2D:            # the open sky's pixels on this screen (Lights' gloom leaves them)
	get: return _mask if visible else null
var _shown := []
var plain := func(_ts: TileSet, at: Vector2i) -> Vector2i: return at   # arcs' tiles: the sky under them
var _here := []
var _cells_for = null            # the boxes _cells was made for
var _cells := []                # the map cells under them
var _clock := 0

const SHADER := """
shader_type canvas_item;
uniform float time;
uniform float horizon = 96.0;    // map y of the horizon, for the glow low down
uniform vec2 band_a = vec2(330.0, -20.0);   // the Milky Way runs from here...
uniform vec2 band_b = vec2(-20.0, 120.0);   // ...to here
uniform vec4 glow = vec4(0.0);   // the city's lights on the haze: colour, strength (0 none)
uniform float glow_reach = 40.0; // map pixels up from the horizon it fades over

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0, a = 0.5;
	for (int i = 0; i < 4; i++) { v += a * noise(p); p *= 2.03; a *= 0.5; }
	return v;
}

float bayer(vec2 p) {
	int x = int(mod(p.x, 4.0)), y = int(mod(p.y, 4.0));
	int m[16] = int[](0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5);
	return (float(m[y * 4 + x]) + 0.5) / 16.0;
}

// 32 colours from black through night blue and the lilac of the haze to near white
vec3 ramp(float v) {
	vec3 k[5] = vec3[](vec3(0.0, 0.0, 0.02), vec3(0.04, 0.05, 0.16), vec3(0.16, 0.14, 0.32),
		vec3(0.42, 0.36, 0.55), vec3(0.85, 0.82, 0.9));
	float s = clamp(v, 0.0, 1.0) * 4.0;
	int i = int(min(floor(s), 3.0));
	return mix(k[i], k[i + 1], s - float(i));
}

void fragment() {
	float a = texture(TEXTURE, UV).a;
	vec2 p = floor(UV * vec2(320.0, 160.0));
	// the sky: darkest overhead, a faint glow down at the horizon
	float v = 0.02 + 0.1 * clamp(1.0 - (horizon - p.y) / horizon, 0.0, 1.0);
	// the Milky Way: a soft band of haze, with darker lanes of dust through it
	vec2 ab = band_b - band_a;
	float t = clamp(dot(p - band_a, ab) / dot(ab, ab), 0.0, 1.0);
	float d = length(p - (band_a + ab * t));
	float band = exp(-d * d / 900.0);
	float haze = fbm(p * 0.045 + vec2(3.0, 7.0));
	float dust = smoothstep(0.45, 0.7, fbm(p * 0.09 + vec2(11.0, 2.0)));
	v += band * (0.12 + 0.18 * haze) * (1.0 - 0.7 * dust);
	// 32 steps, dithered
	v = floor(v * 31.0 + bayer(p)) / 31.0;
	vec3 col = ramp(v);
	// light pollution: the city's sodium glow on the haze low down, uneven along it,
	// drifting slowly; it washes out the faint stars
	float up = max(horizon - p.y, 0.0);
	float city = glow.a * exp(-up / glow_reach)
		* (0.6 + 0.55 * fbm(vec2(p.x * 0.018 + time * 0.01, up * 0.03 + 4.0)));
	col += glow.rgb * floor(city * 20.0 + bayer(p + 2.0)) / 20.0;
	// stars, more in the Milky Way; they twinkle
	float h = hash(p);
	float many = 0.012 + 0.05 * band * (1.0 - dust);
	if (h < many) {
		float b = 0.45 + 0.55 * hash(p + 17.0);
		b *= 0.7 + 0.3 * sin(time * (1.5 + 3.0 * hash(p + 5.0)) + h * 400.0);
		b -= city * 2.2;
		vec3 tint = hash(p + 9.0) < 0.15 ? vec3(1.0, 0.85, 0.6) : (hash(p + 9.0) > 0.85 ? vec3(0.7, 0.8, 1.0) : vec3(1.0));
		col = max(col, tint * floor(max(b, 0.0) * 6.0) / 6.0);
	}
	// a few bright stars with a cross of light round them
	for (int i = 0; i < 6; i++) {
		vec2 s = vec2(hash(vec2(float(i), 1.0)) * 320.0, hash(vec2(float(i), 2.0)) * (horizon - 10.0));
		s = floor(s);
		vec2 o = abs(p - s);
		float tw = 0.75 + 0.25 * sin(time * 2.0 + float(i) * 1.7);
		if (o.x + o.y < 0.5) col = vec3(1.0);
		else if ((o.x < 0.5 && o.y < 2.5) || (o.y < 0.5 && o.x < 2.5))
			col = max(col, vec3(0.75, 0.8, 1.0) * tw * (o.x + o.y < 1.5 ? 0.8 : 0.45));
	}
	COLOR = vec4(col, a);
}
"""


func setup(level: LevelData) -> void:
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	var mine: Dictionary = all.get(level.name, {})
	for k in mine:
		# colour -1: everything in the box becomes sky (scenery taken out)
		_boxes[int(k)] = mine[k].map(func(b): return [Rect2i(b[0], b[1], b[2], b[3]),
			null if b.size() > 4 and int(b[4]) < 0 else C64Sprites.PALETTE[int(b[4]) if b.size() > 4 else 0],
			b.size() <= 4])
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = SHADER
	material = m


func tick(map: TileMapLayer, screen: int) -> void:
	_clock += 1
	_here = _boxes.get(screen, [])
	visible = Smooth.enabled and not _here.is_empty() and map.tile_set != null
	if not visible:
		return
	position = map.position
	# (only the cells under the sky boxes: _build reads no others. All of them every
	# frame cost ~3 ms on level 4 screen 1)
	if _cells_for != _here:
		_cells_for = _here
		var cells := {}
		for b in _here:
			var r: Rect2i = b[0]
			for cy in range(r.position.y / TILE, (r.end.y - 1) / TILE + 1):
				for cx in range(r.position.x / TILE, (r.end.x - 1) / TILE + 1):
					cells[Vector2i(cx, cy)] = true
		_cells = cells.keys()
	var now := [map.tile_set, screen]
	for cell in _cells:
		now.append(plain.call(map.tile_set, map.get_cell_atlas_coords(cell)))
	if now != _shown:
		# the same screen: only the cells that changed are worked out again (a whole
		# build is ~75 ms, and level 4 screen 1's missile, lightning and skyline change
		# tiles every few frames)
		var changed := []
		if _shown.size() == now.size() and _shown[0] == now[0] and _shown[1] == now[1]:
			for i in range(2, now.size()):
				if now[i] != _shown[i]:
					changed.append(_cells[i - 2])
		_shown = now
		_build(map, changed if not changed.is_empty() else null)
	var m := material as ShaderMaterial
	m.set_shader_parameter("time", _clock / 50.0)
	var bottom := 0
	for b in _here:
		bottom = maxi(bottom, (b[0] as Rect2i).end.y)
	m.set_shader_parameter("horizon", float(bottom))
	var g: Array = city_glow.get(screen, [0, 0, 0, 0, 40])
	m.set_shader_parameter("glow", Vector4(g[0], g[1], g[2], g[3]))
	m.set_shader_parameter("glow_reach", float(g[4]))
	queue_redraw()


var _first := Image.new()           # the boxes' sky pixels (alpha 1, 0.8 dithered)
var _open := Image.new()            # and those that are open sky: the mask


## The mask, all of it (`cells` null) or only round those map cells.
func _build(map: TileMapLayer, cells = null) -> void:
	var atlas := LevelData.atlas_image(map.tile_set)
	var areas: Array[Rect2i] = []
	if cells == null or _first.is_empty():
		_first = Image.create(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
		_open = Image.create(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
		areas.append(Rect2i(Vector2i.ZERO, SIZE))
	else:
		for c in cells:
			areas.append(Rect2i(c * TILE, Vector2i(TILE, TILE)))
	var whole := Rect2i(Vector2i.ZERO, SIZE)
	for area in areas:
		_first.fill_rect(area, Color.TRANSPARENT)
		for b in _here:
			var r: Rect2i = (b[0] as Rect2i).intersection(area)
			if r.size.x <= 0 or r.size.y <= 0:
				continue
			var mark := Color(1, 1, 1, 1.0 if b[2] else 0.8)
			for cy in range(r.position.y / TILE, (r.end.y - 1) / TILE + 1):
				for cx in range(r.position.x / TILE, (r.end.x - 1) / TILE + 1):
					var cr := r.intersection(Rect2i(cx * TILE, cy * TILE, TILE, TILE))
					var at: Vector2i = plain.call(map.tile_set, map.get_cell_atlas_coords(Vector2i(cx, cy)))
					var o := at * TILE - Vector2i(cx, cy) * TILE
					for y in range(cr.position.y, cr.end.y):
						for x in range(cr.position.x, cr.end.x):
							var c := Color.TRANSPARENT if at.x < 0 else atlas.get_pixel(o.x + x, o.y + y)
							# see-through pixels show the black behind the tiles: sky too
							# (a box's own colour, given in sky.json, is all sky, dithered or not)
							if b[1] == null or c.a < 0.5 or c.is_equal_approx(b[1]):
								_first.set_pixel(x, y, mark)
	# the sky's colour dithered with another (far mountains) isn't open sky: it stays
	for area in areas:
		var g := area.grow_individual(2, 1, 2, 1).intersection(whole)   # (it looks 2 across, 1 down)
		_open.blit_rect(_first, g, g.position)
		for y in range(g.position.y, g.end.y):
			for x in range(g.position.x, g.end.x):
				var here := _first.get_pixel(x, y).a
				if here < 0.5:
					continue
				if here < 0.95:
					_open.set_pixel(x, y, Color.WHITE)
					continue
				# open sky has more of it beside and above or below: dither and lines don't
				var across := 0
				var down := 0
				for d in [Vector2i(2, 0), Vector2i(-2, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var q: Vector2i = Vector2i(x, y) + d
					if q.x < 0 or q.y < 0 or q.x >= SIZE.x or q.y >= SIZE.y or _first.get_pixelv(q).a > 0.5:
						if d.y == 0:
							across += 1
						else:
							down += 1
				if across == 0 or down == 0:
					_open.set_pixel(x, y, Color.TRANSPARENT)
	if _mask.get_width() != SIZE.x:
		_mask.set_image(_open)
	else:
		_mask.update(_open)


func _draw() -> void:
	draw_texture(_mask, Vector2.ZERO)
