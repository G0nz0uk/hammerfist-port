class_name Ground
extends Node2D
## v2: grass and bare ground outdoors, in more colours. Inside the boxes of v2/ground.json,
## the C64's greens become grass shaded in 8 greens (lighter along its top where the light
## catches it, darker underneath, mottled), with blades along its top edge stirring in the
## wind; its greys become ground: the dither of its two greys smoothed into soft patches,
## grit and the odd pebble, in 8 greys; its browns become rock, lit from above, grained
## and cracked, in 8 browns. In the game's own pixels, dithered.

const DATA := "res://v2/ground.json"
const TILE := 32
const SIZE := Vector2i(320, 160)
const CELLS := Vector2i(10, 5)
const GRASS := [5, 13]       # C64 colours that are grass
const EARTH := [11, 12, 15]     # and bare ground
const ROCK := [8, 9]            # and rock

var _boxes := {}                # screen -> [Rect2i, ...]
var _metal := {}                # screen -> [Rect2i, ...]: boxes of machinery (ground.json "metal")
## Screens (v2/screens.json "slots") whose panels' slots, the C64's metal, are drawn over the
## walls redrawn there (Debris.walls: rust): the grass layer draws all of its metal, not only
## the C64's foreground colours, and Game puts it over the walls (owner, 2026-11-05: level 4
## screens 3-4, 1-based).
var slots: Array = []
var _caves := []                # screens whose black is a cave going on back (screens.json)
var _sea_blue := []             # screens whose plant monster's light blue is shaded (Hires')
const METAL := [1, 3, 5, 8, 11, 12, 13, 15]   # the colours shaded as metal in those
var _mask := ImageTexture.new()
var _here := []
var _clock := 0
var _level: LevelData
var _screen := -1
var _tiles_of: TileSet
var _atlas: Image
var _img := Image.create(320, 160, false, Image.FORMAT_RGBA8)
var _cells := {}                # cell -> [atlas coords, left to Hires] it shows
var _tile_cache := {}
var _grass := GRASS             # this level's grass colours (ground.json "grass")
## Whether Hires redraws a cell (screen, cell) -> bool: the monster's; Ground leaves those.
var covers := func(_s: int, _c: Vector2i) -> bool: return false
## The characters LevelState draws over a map cell in their own colours (level 2's tank):
## [[screen cell, char, colour], ...]. Ground leaves them out.
var recoloured := func(_c: Vector2i) -> Array: return []
## The grass, drawn apart from the ground: the C64 draws its greens in front of the
## sprites (LevelState's foreground), so Game puts this over that.
var grass := Node2D.new()

const SHADER := """
shader_type canvas_item;
uniform float time;
uniform int part = 0;       // 0: the bare ground; 1: the grass and its blades (Ground.grass)
uniform bool all_metal = false;  // part 1 draws all the metal, not only the front (Ground.slots)

float bayer(vec2 p) {
	int x = int(mod(p.x, 4.0)), y = int(mod(p.y, 4.0));
	int m[16] = int[](0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5);
	return (float(m[y * 4 + x]) + 0.5) / 16.0;
}
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) { return 0.5 * noise(p) + 0.3 * noise(p * 2.1) + 0.2 * noise(p * 4.3); }

vec4 at(sampler2D t, vec2 p) { return texelFetch(t, ivec2(clamp(p, vec2(0.0), vec2(319.0, 159.0))), 0); }
// the mask's alpha: what it is, in sixteenths: 2 / 3 ground, 4 / 5 rock, 6 / 7 metal,
// 8 / 9 brick (odd: in front of the sprites, the C64's foreground colours), 15 grass
int code(vec4 c) { return int(round(c.a * 16.0)); }
bool grass(vec4 c) { return code(c) == 15; }
bool earth(vec4 c) { return code(c) == 2 || code(c) == 3; }
bool rock(vec4 c) { return code(c) == 4 || code(c) == 5; }
bool metal(vec4 c) { return code(c) == 6 || code(c) == 7; }
bool brick(vec4 c) { return code(c) == 8 || code(c) == 9; }
bool front(vec4 c) { return code(c) % 2 == 1 && code(c) != 1; }
// 1: a cave's black (screens.json "caves")
bool cave(vec4 c) { return code(c) == 1; }
// 10 / 11: the plant monster's light blue where Hires leaves its cells (Hires shades the rest)
bool sea_blue(vec4 c) { return code(c) == 10 || code(c) == 11; }

vec3 greens(float v) {
	vec3 k[6] = vec3[](vec3(0.07, 0.14, 0.07), vec3(0.15, 0.27, 0.13), vec3(0.25, 0.43, 0.2),
		vec3(0.35, 0.55, 0.26), vec3(0.5, 0.68, 0.32), vec3(0.72, 0.8, 0.45));
	float s = clamp(v, 0.0, 1.0) * 5.0;
	int i = int(min(floor(s), 4.0));
	return mix(k[i], k[i + 1], s - float(i));
}
vec3 browns(float v) {
	vec3 k[6] = vec3[](vec3(0.07, 0.04, 0.02), vec3(0.17, 0.11, 0.05), vec3(0.29, 0.2, 0.1),
		vec3(0.43, 0.31, 0.16), vec3(0.58, 0.44, 0.25), vec3(0.75, 0.62, 0.4));
	float s = clamp(v, 0.0, 1.0) * 5.0;
	int i = int(min(floor(s), 4.0));
	return mix(k[i], k[i + 1], s - float(i));
}
vec3 greys(float v) {
	return mix(vec3(0.14, 0.14, 0.16), vec3(0.55, 0.55, 0.57), clamp(v, 0.0, 1.0));
}

void fragment() {
	vec2 p = floor(UV * vec2(320.0, 160.0));
	vec4 e = at(TEXTURE, p);
	vec3 col = vec3(0.0);
	float a = 0.0;
	// a cave's rock thinning into the dark (the C64 fades it out in sparse dashes, rows
	// of single pixels): a soft fade, the rock's grain dimming as the dashes thin out
	bool thinning = false;
	if ((rock(e) || cave(e)) && part == 0) {
		float r = 0.0, c = 0.0, lone = 0.0;
		for (int dy = -4; dy <= 4; dy++)
			for (int dx = -6; dx <= 6; dx++) {
				vec2 q = p + vec2(float(dx), float(dy));
				vec4 n = at(TEXTURE, q);
				if (rock(n)) {
					r += 1.0;
					if (!rock(at(TEXTURE, q - vec2(0.0, 1.0))) && !rock(at(TEXTURE, q + vec2(0.0, 1.0))))
						lone += 1.0;
				} else if (cave(n))
					c += 1.0;
			}
		if (r > 2.0 && c > 0.3 * (r + c) && lone > 0.5 * r) {
			thinning = true;
			float t = smoothstep(0.0, 0.5, r / (r + c));
			float v = 0.28 + (fbm(p * vec2(0.14, 0.2)) - 0.5) * 0.4 + 0.12 * t;
			float crack = 1.0 - abs(noise(p * vec2(0.07, 0.16) + vec2(5.0, 1.0)) * 2.0 - 1.0);
			if (crack > 0.94) v -= 0.15;
			v = floor(v * 7.0 + bayer(p)) / 7.0;
			t = floor(t * 6.0 + bayer(p + 1.0)) / 6.0;
			col = browns(v) * t;
			a = 1.0;
		}
	}
	if (thinning) {
	} else if (grass(e)) {
		// how far below the grass's top edge, and above its bottom
		float down = 6.0, up = 6.0;
		for (int d = 1; d <= 5; d++) {
			if (down > 5.0 && !grass(at(TEXTURE, p - vec2(0.0, float(d))))) down = float(d) - 1.0;
			if (up > 5.0 && !grass(at(TEXTURE, p + vec2(0.0, float(d))))) up = float(d) - 1.0;
		}
		float v = 0.42 + 0.3 * (1.0 - min(down, 4.0) / 4.0) - 0.22 * (1.0 - min(up, 3.0) / 3.0);
		// mottled, and the light on the tops rippling as the wind goes over
		v += (fbm(p * vec2(0.25, 0.5)) - 0.5) * 0.35;
		v += down < 2.0 ? 0.12 * sin(p.x * 0.3 - time * 1.6) : 0.0;
		v = floor(v * 7.0 + bayer(p)) / 7.0;
		col = greens(v);
		a = part == 1 ? 1.0 : 0.0;
	} else if (sea_blue(e)) {
		// rounded: lit along its tops, darker underneath and towards its edges, mottled;
		// through a sea green into the monster's greens where they meet (as Hires does)
		float down = 4.0, up = 4.0;
		for (int d = 1; d <= 3; d++) {
			if (down > 3.0 && !sea_blue(at(TEXTURE, p - vec2(0.0, float(d))))) down = float(d);
			if (up > 3.0 && !sea_blue(at(TEXTURE, p + vec2(0.0, float(d))))) up = float(d);
		}
		float g = 0.0, b = 0.0, all = 0.0;
		for (int dy = -3; dy <= 3; dy++)
			for (int dx = -4; dx <= 4; dx++) {
				vec4 n = at(TEXTURE, p + vec2(float(dx * 2), float(dy)));
				float w = 1.0 / (1.0 + float(abs(dx)) + float(abs(dy)));
				all += w;
				g += grass(n) ? w : 0.0;
				b += sea_blue(n) ? w : 0.0;
			}
		float v = 0.5 + 0.3 * (1.0 - min(down - 1.0, 3.0) / 3.0) - 0.25 * (1.0 - min(up - 1.0, 2.0) / 2.0);
		v -= 0.5 * (1.0 - (b + g) / all) - 0.1;
		v += (fbm(p * vec2(0.25, 0.5)) - 0.5) * 0.35;
		v = floor(v * 7.0 + bayer(p)) / 7.0;
		vec3 sea = mix(e.rgb * 0.4, min(e.rgb * 1.3, vec3(1.0)), clamp(v, 0.0, 1.0));
		float k = floor(g / max(0.001, g + b) * 8.0 + bayer(p + 2.0)) / 8.0;
		col = mix(sea, greens(v), k) + vec3(-0.02, 0.05, 0.03) * sin(k * 3.14159);
		a = front(e) == (part == 1) ? 1.0 : 0.0;
	} else if (brick(e)) {
		// a brick: its face bevelled (lit along its top and left, shaded along its bottom
		// and right, from how far the mortar is), each brick a little lighter or darker
		// than the next, and grain
		float l = 4.0, r = 4.0, u = 4.0, d = 4.0;
		for (int k = 1; k <= 3; k++) {
			if (u > 3.0 && !brick(at(TEXTURE, p - vec2(0.0, float(k))))) u = float(k);
			if (d > 3.0 && !brick(at(TEXTURE, p + vec2(0.0, float(k))))) d = float(k);
			if (l > 3.0 && !brick(at(TEXTURE, p - vec2(float(k * 2), 0.0)))) l = float(k);
			if (r > 3.0 && !brick(at(TEXTURE, p + vec2(float(k * 2), 0.0)))) r = float(k);
		}
		// which brick: the mortar's line above and the one to its left name it
		vec2 id = vec2(floor((p.x - (l - 1.0) * 2.0) / 2.0), p.y - u);
		float v = (hash(id) - 0.5) * 0.35;
		v += (u < 1.5 ? 0.35 : u < 2.5 ? 0.12 : 0.0) + (l < 1.5 ? 0.15 : 0.0);
		v -= (d < 1.5 ? 0.3 : d < 2.5 ? 0.1 : 0.0) + (r < 1.5 ? 0.18 : 0.0);
		v += (fbm(p * vec2(0.2, 0.35)) - 0.5) * 0.25 + (hash(p) - 0.5) * 0.12;
		v = floor(v * 8.0 + bayer(p)) / 8.0;
		col = e.rgb * (1.0 + v * 0.75);
		a = front(e) == (part == 1) ? 1.0 : 0.0;
	} else if (metal(e)) {
		// machinery: its own colour shaded, lit along its tops with a shine, darker
		// underneath
		float down = 4.0, up = 4.0;
		for (int d = 1; d <= 3; d++) {
			if (down > 3.0 && !metal(at(TEXTURE, p - vec2(0.0, float(d))))) down = float(d);
			if (up > 3.0 && !metal(at(TEXTURE, p + vec2(0.0, float(d))))) up = float(d);
		}
		float v = 0.5;              // (not smoothed: its patterns stay crisp)
		v += 0.3 * max(0.0, 1.0 - (down - 1.0) / 3.0) - 0.25 * max(0.0, 1.0 - (up - 1.0) / 2.0);
		// in eighths either side of its own colour: flat parts stay exactly that
		v = floor((v - 0.5) * 8.0 + bayer(p)) / 8.0;
		col = e.rgb * (1.0 + v * 0.9);
		if (down < 1.5 && hash(vec2(floor(p.x / 3.0), p.y)) > 0.6)
			col = mix(col, vec3(1.0), 0.35);           // the shine on its top edge
		a = (front(e) || (all_metal && part == 1)) == (part == 1) ? 1.0 : 0.0;
		// shading the C64 drew in lines or checks (two colours changing often up and down)
		// is left to Shade, which blends it
		int flips = 0;
		vec4 last = at(TEXTURE, p - vec2(0.0, 3.0));
		for (int k = -2; k <= 3; k++) {
			vec4 o = at(TEXTURE, p + vec2(0.0, float(k)));
			if (distance(o.rgb, last.rgb) > 0.01) flips++;
			last = o;
		}
		if (flips >= 3) a = 0.0;
	} else if (rock(e)) {
		// the two browns' dither smoothed into the rock's form, lit from above: a bright
		// rim along its tops, darker underneath, grain, and cracks running through it
		float light = 0.0;
		for (int dy = -1; dy <= 1; dy++)
			for (int dx = -2; dx <= 2; dx++)
				light += at(TEXTURE, p + vec2(float(dx), float(dy))).r > 0.35 ? 1.0 : 0.0;
		float v = 0.22 + 0.4 * light / 15.0;
		float down = 4.0, up = 4.0;
		for (int d = 1; d <= 3; d++) {
			if (down > 3.0 && !rock(at(TEXTURE, p - vec2(0.0, float(d))))) down = float(d);
			if (up > 3.0 && !rock(at(TEXTURE, p + vec2(0.0, float(d))))) up = float(d);
		}
		v += 0.28 * max(0.0, 1.0 - (down - 1.0) / 3.0) - 0.16 * max(0.0, 1.0 - (up - 1.0) / 2.0);
		v += (fbm(p * vec2(0.14, 0.2)) - 0.5) * 0.3;
		float crack = 1.0 - abs(noise(p * vec2(0.07, 0.16) + vec2(5.0, 1.0)) * 2.0 - 1.0);
		if (crack > 0.94) v -= 0.22;
		else if (crack > 0.9) v += 0.06;               // the lit lip of a crack
		if (hash(p) > 0.95) v += 0.08;
		v = floor(v * 7.0 + bayer(p)) / 7.0;
		col = browns(v);
		a = front(e) == (part == 1) ? 1.0 : 0.0;
	} else if (cave(e)) {
		// the dark beyond the rocks: a cave going on back. Big caverns, black and deep;
		// between them far rock, faint, in layers, lit a little along its tops; and a
		// little light on the walls near the C64's own rock
		float near = 14.0;
		for (int k = 1; k <= 14; k++) {
			if (near > 13.5 && (!cave(at(TEXTURE, p + vec2(float(k), 0.0))) || !cave(at(TEXTURE, p - vec2(float(k), 0.0)))
					|| !cave(at(TEXTURE, p + vec2(0.0, float(k)))) || !cave(at(TEXTURE, p - vec2(0.0, float(k))))))
				near = float(k);
		}
		float wall = 0.5 * (1.0 - near / 14.0);
		vec2 warp = vec2(fbm(p * 0.03), fbm(p * 0.03 + vec2(4.0, 9.0))) * 30.0;
		float far = smoothstep(0.47, 0.6, fbm((p + warp) * vec2(0.016, 0.026)));
		float above = smoothstep(0.47, 0.6, fbm((p - vec2(0.0, 3.0) + warp) * vec2(0.016, 0.026)));
		float layers = fbm(vec2(p.x * 0.02, p.y * 0.14) + warp * 0.05);
		float rockv = 0.2 + 0.35 * layers + (fbm(p * vec2(0.2, 0.3)) - 0.5) * 0.25;
		rockv += far > above + 0.05 ? 0.3 : 0.0;               // the lit lip of a ledge
		float crack = 1.0 - abs(noise(p * vec2(0.05, 0.11) + vec2(11.0, 3.0)) * 2.0 - 1.0);
		if (crack > 0.96) rockv -= 0.15;
		float v = max(wall, rockv * far * 0.8);
		v = clamp(floor(v * 6.0 + bayer(p)) / 6.0, 0.0, 1.0);
		col = vec3(0.13, 0.085, 0.05) * v;
		a = part == 0 && v > 0.0 ? 1.0 : 0.0;
	} else if (earth(e)) {
		// the two greys' dither smoothed: how much of the lighter one round about
		float light = 0.0;
		for (int dy = -1; dy <= 1; dy++)
			for (int dx = -2; dx <= 2; dx++)
				light += at(TEXTURE, p + vec2(float(dx), float(dy))).r > 0.35 ? 1.0 : 0.0;
		float v = 0.25 + 0.4 * light / 15.0 + (fbm(p * 0.12) - 0.5) * 0.3;
		// grit, and the odd pebble: a light top, a dark shadow under it
		float g = hash(p);
		if (g > 0.93) v += 0.12;
		else if (g < 0.05) v -= 0.1;
		vec2 cell = floor(p / vec2(7.0, 4.0));
		vec2 peb = cell * vec2(7.0, 4.0) + floor(vec2(hash(cell) * 5.0, hash(cell + 3.0) * 2.0));
		if (hash(cell + 7.0) < 0.25) {
			if (p == peb || p == peb + vec2(1.0, 0.0)) v = 0.85;
			else if (p == peb + vec2(0.0, 1.0) || p == peb + vec2(1.0, 1.0)) v = 0.05;
		}
		v = floor(v * 7.0 + bayer(p)) / 7.0;
		col = greys(v);
		a = front(e) == (part == 1) ? 1.0 : 0.0;
		// blades of grass along the top of the grass below, stirring in the wind
		for (int dx = -1; dx <= 1; dx++) {
			vec2 c = p + vec2(float(dx), 0.0);
			float h = hash(vec2(c.x, 5.0));
			if (h > 0.55) continue;
			float tall = 1.0 + floor(h * 5.5);             // 1 to 3 pixels
			for (int d = 1; d <= 3; d++) {
				if (float(d) > tall) break;
				vec2 root = c + vec2(0.0, float(d));
				if (grass(at(TEXTURE, root)) && !grass(at(TEXTURE, root - vec2(0.0, 1.0)))) {
					float sway = float(d) == tall && tall > 1.0 ? floor(sin(time * 1.3 + c.x * 0.35) * 1.2 + 0.5) : 0.0;
					if (c.x + sway == p.x && part == 1) {
						col = greens(0.55 + 0.25 * float(d) / tall);
						a = 1.0;
					}
				}
			}
		}
	}
	COLOR = vec4(col, a);
}
"""


func setup(level: LevelData) -> void:
	_level = level
	var settings: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string("res://v2/screens.json")).get(level.name, {})
	_caves = settings.get("caves", []).map(func(v): return int(v))
	if "green" in settings.get("hires_shade", []):
		_sea_blue = settings.get("hires", []).map(func(v): return int(v))
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	var mine: Dictionary = all.get(level.name, {})
	for k in mine:
		if k == "grass":
			_grass = mine[k]
		elif k.is_valid_int():
			_boxes[int(k)] = mine[k].map(func(b): return Rect2i(b[0], b[1], b[2], b[3]))
			_metal[int(k)] = mine[k].filter(func(b): return b.size() > 4) 				.map(func(b): return [Rect2i(b[0], b[1], b[2], b[3]), b[4]])
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = SHADER
	material = m
	var gm := ShaderMaterial.new()
	gm.shader = m.shader
	gm.set_shader_parameter("part", 1)
	grass.material = gm
	slots = settings.get("slots", []).map(func(v): return int(v))
	grass.draw.connect(func(): grass.draw_texture(_mask, Vector2.ZERO))


## Is `p` (screen pixels) outdoors: in one of this screen's ground boxes, not machinery?
func outdoors(p: Vector2) -> bool:
	if not visible:
		return false
	var q := Vector2i((p - position).floor())
	var metal: Array = _metal.get(_screen, [])
	return _here.any(func(b: Rect2i): return b.has_point(q)) \
		and not metal.any(func(m: Array): return (m[0] as Rect2i).has_point(q))


func tick(map: TileMapLayer, screen: int) -> void:
	_clock += 1
	_here = _boxes.get(screen, [])
	visible = Smooth.enabled and not _here.is_empty() and map.tile_set != null
	grass.visible = visible
	if not visible:
		_cells.clear()
		return
	position = map.position
	grass.position = map.position
	if screen != _screen or map.tile_set != _tiles_of:
		_screen = screen
		_tiles_of = map.tile_set
		_atlas = (map.tile_set.get_source(0) as TileSetAtlasSource).texture.get_image()
		_cells.clear()
	# only the cells that changed (the C64's tile animations) are worked out again
	var changed := false
	for y in CELLS.y:
		for x in CELLS.x:
			var cell := Vector2i(x, y)
			var now := [map.get_cell_atlas_coords(cell), covers.call(screen, cell), recoloured.call(cell)]
			if _cells.get(cell, []) == now:
				continue
			_cells[cell] = now
			_build_cell(cell, now[0], now[1])
			for ch in now[2]:                        # (the C64's own colours show there)
				_img.fill_rect(Rect2i((ch[0] % 40) * 8, (ch[0] / 40 - 5) * 8, 8, 8), Color.TRANSPARENT)
			changed = true
	if changed:
		_mask.set_image(_img)
		queue_redraw()
		grass.queue_redraw()
	(material as ShaderMaterial).set_shader_parameter("time", _clock / 50.0)
	(grass.material as ShaderMaterial).set_shader_parameter("time", _clock / 50.0)


func _build_cell(cell: Vector2i, at: Vector2i, covered: bool) -> void:
	var r := Rect2i(cell * TILE, Vector2i(TILE, TILE))
	var inside := _here.filter(func(b): return (b as Rect2i).intersects(r))
	if at.x < 0 or covered or inside.is_empty():
		_img.fill_rect(r, Color.TRANSPARENT)
		if covered and at.x >= 0 and not inside.is_empty() and _screen in _caves:
			# (Hires draws the monster there, its black clear: the cave goes on behind it)
			var cl := _classified(at)
			for y in TILE:
				for x in TILE:
					var c := cl.get_pixel(x, y)
					if c.a > 0.0 and c.a < 0.1:
						_img.set_pixel(r.position.x + x, r.position.y + y, c)
		return
	var metal: Array = _metal.get(_screen, []).filter(func(b): return (b[0] as Rect2i).intersects(r))
	if not metal.is_empty():
		_img.blit_rect(_classified(at, metal[0][1]), Rect2i(Vector2i.ZERO, Vector2i(TILE, TILE)), r.position)
		if not metal.any(func(b): return (b[0] as Rect2i).encloses(r)):
			var ground := _classified(at)
			for y in range(r.position.y, r.end.y):
				for x in range(r.position.x, r.end.x):
					if not metal.any(func(b): return (b[0] as Rect2i).has_point(Vector2i(x, y))):
						_img.set_pixel(x, y, ground.get_pixel(x - r.position.x, y - r.position.y))
	else:
		_img.blit_rect(_classified(at), Rect2i(Vector2i.ZERO, Vector2i(TILE, TILE)), r.position)
	if not inside.any(func(b): return (b as Rect2i).encloses(r)):
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				if not inside.any(func(b): return (b as Rect2i).has_point(Vector2i(x, y))):
					_img.set_pixel(x, y, Color.TRANSPARENT)


## A tile's pixels as the mask has them (colour, and what it is in the alpha), worked out
## once per tile and screen colours.
func _classified(at: Vector2i, kind := "") -> Image:
	var colours: Array = _level.data.screens[_screen].colours
	var cave := kind == "" and _screen in _caves
	var slotted := kind == "metal" and _screen in slots
	var key := [_tiles_of, at, colours, kind, cave, slotted]
	if _tile_cache.has(key):
		return _tile_cache[key]
	var pal := C64Sprites.PALETTE
	var green := _grass.map(func(i): return pal[i])
	var earth := EARTH.map(func(i): return pal[i])
	var rock := ROCK.map(func(i): return pal[i])
	var metal := METAL.map(func(i): return pal[i])
	# the C64 draws its foreground colours (all but the background's two) over the sprites
	var back := [pal[int(colours[0])], pal[int(colours[1])]]
	var img := Image.create(TILE, TILE, false, Image.FORMAT_RGBA8)
	for y in TILE:
		for x in TILE:
			var c := _atlas.get_pixelv(at * TILE + Vector2i(x, y))
			if c.a < 0.5:
				continue
			if cave and c.get_luminance() < 0.02:
				img.set_pixel(x, y, Color(c, 1 / 16.0))
				continue
			var fg := 0 if back.any(func(g): return c.is_equal_approx(g)) else 1
			if kind == "city" and green.any(func(g): return c.is_equal_approx(g)):
				img.set_pixel(x, y, Color(c, 15 / 16.0))  # buildings, and grass at their feet
			elif kind == "metal" or kind == "city":
				if metal.any(func(g): return c.is_equal_approx(g)):
					img.set_pixel(x, y, Color(c, (6 + fg) / 16.0))
			elif kind == "brick":
				# all but the black and the mortar (the background's second colour)
				if c.get_luminance() > 0.02 and not c.is_equal_approx(back[1]):
					img.set_pixel(x, y, Color(c, (8 + fg) / 16.0))
			elif green.any(func(g): return c.is_equal_approx(g)):
				img.set_pixel(x, y, Color(c, 15 / 16.0))
			elif _screen in _sea_blue and c.is_equal_approx(pal[3]):
				img.set_pixel(x, y, Color(c, (10 + fg) / 16.0))
			elif rock.any(func(g): return c.is_equal_approx(g)):
				img.set_pixel(x, y, Color(c, (4 + fg) / 16.0))
			elif earth.any(func(g): return c.is_equal_approx(g)):
				img.set_pixel(x, y, Color(c, (2 + fg) / 16.0))
	if slotted:
		_slot_edges(at, img)
	_tile_cache[key] = img
	return img


## v2 (Ground.slots screens): the panels' squares without the C64's lighter right edge (level
## 4 screen 2's, by the cages and left of the grille: olive only) get it, so their slots show
## over the rust as on the rest of the wall: a run of olive (C64 9) 5-8 pixels wide ending in
## black has its last fat pixel orange (C64 8), as metal in front (as the C64's own edges).
func _slot_edges(at: Vector2i, img: Image) -> void:
	var pal := C64Sprites.PALETTE
	var olive: Color = pal[9]
	var edge := Color(pal[8], 7 / 16.0)
	var added := {}
	for y in TILE:
		var run := 0
		for x in TILE:
			var c := _atlas.get_pixelv(at * TILE + Vector2i(x, y))
			if c.is_equal_approx(olive):
				run += 1
				continue
			if run >= 5 and run <= 8 and c.a > 0.5 and c.get_luminance() < 0.02 and x >= 2:
				for k in [x - 2, x - 1]:
					added[Vector2i(k, y)] = true
			run = 0
	# and through the rows of the slot (its black splits the run there; not the black between
	# the squares, where the C64's own edges break too): a strip broken every few rows reads
	# as shading to the metal shader, which leaves it out. Only between edges added here: the
	# C64's own are left as they are.
	var fill: Array[Vector2i] = []
	for q: Vector2i in added.keys():
		for d in range(1, 3):
			var g := q + Vector2i(0, d)
			if g.y >= TILE or added.has(g):
				break
			if not _atlas.get_pixelv(at * TILE + g).is_equal_approx(olive):
				break
			for e in range(1, 3):
				if added.has(g + Vector2i(0, e)):
					for f in range(1, d + 1):
						fill.append(q + Vector2i(0, f))
					break
	for q in fill:
		added[q] = true
	for q: Vector2i in added.keys():
		img.set_pixelv(q, edge)


func _draw() -> void:
	draw_texture(_mask, Vector2.ZERO)


## The mask Ground and its grass draw (LevelState draws the grass again over sprites behind
## the scenery on Ground.slots screens).
func mask_texture() -> Texture2D:
	return _mask
