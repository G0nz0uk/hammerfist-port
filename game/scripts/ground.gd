class_name Ground
extends Node2D
## v2: grass and bare ground outdoors, in more colours. Inside the boxes of v2/ground.json,
## the C64's greens become grass shaded in 8 greens (lighter along its top where the light
## catches it, darker underneath, mottled), with blades along its top edge stirring in the
## wind; its greys become ground: the dither of its two greys smoothed into soft patches,
## grit and the odd pebble, in 8 greys. In the game's own pixels, dithered.

const DATA := "res://v2/ground.json"
const TILE := 32
const SIZE := Vector2i(320, 160)
const GRASS := [5, 13]       # C64 colours that are grass
const EARTH := [11, 12, 15]     # and bare ground

var _boxes := {}                # screen -> [Rect2i, ...]
var _mask := ImageTexture.new()
var _shown := []
var _here := []
var _clock := 0
## The grass, drawn apart from the ground: the C64 draws its greens in front of the
## sprites (LevelState's foreground), so Game puts this over that.
var grass := Node2D.new()

const SHADER := """
shader_type canvas_item;
uniform float time;
uniform int part = 0;       // 0: the bare ground; 1: the grass and its blades (Ground.grass)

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
bool grass(vec4 c) { return c.a > 0.75; }
bool earth(vec4 c) { return c.a > 0.25 && c.a < 0.75; }

vec3 greens(float v) {
	vec3 k[6] = vec3[](vec3(0.07, 0.14, 0.07), vec3(0.15, 0.27, 0.13), vec3(0.25, 0.43, 0.2),
		vec3(0.35, 0.55, 0.26), vec3(0.5, 0.68, 0.32), vec3(0.72, 0.8, 0.45));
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
	if (grass(e)) {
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
		a = part == 0 ? 1.0 : 0.0;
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
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	var mine: Dictionary = all.get(level.name, {})
	for k in mine:
		if k.is_valid_int():
			_boxes[int(k)] = mine[k].map(func(b): return Rect2i(b[0], b[1], b[2], b[3]))
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = SHADER
	material = m
	var gm := ShaderMaterial.new()
	gm.shader = m.shader
	gm.set_shader_parameter("part", 1)
	grass.material = gm
	grass.draw.connect(func(): grass.draw_texture(_mask, Vector2.ZERO))


func tick(map: TileMapLayer, screen: int) -> void:
	_clock += 1
	_here = _boxes.get(screen, [])
	visible = Smooth.enabled and not _here.is_empty() and map.tile_set != null
	grass.visible = visible
	if not visible:
		return
	position = map.position
	grass.position = map.position
	var now := [map.tile_set, screen]
	for cell in map.get_used_cells():
		now.append(map.get_cell_atlas_coords(cell))
	if now != _shown:
		_shown = now
		_build(map)
	(material as ShaderMaterial).set_shader_parameter("time", _clock / 50.0)
	(grass.material as ShaderMaterial).set_shader_parameter("time", _clock / 50.0)


func _build(map: TileMapLayer) -> void:
	var img := Image.create(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
	var atlas := (map.tile_set.get_source(0) as TileSetAtlasSource).texture.get_image()
	var green := GRASS.map(func(i): return C64Sprites.PALETTE[i])
	var earth := EARTH.map(func(i): return C64Sprites.PALETTE[i])
	for r in _here:
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				var at := map.get_cell_atlas_coords(Vector2i(x, y) / TILE)
				if at.x < 0:
					continue
				var c := atlas.get_pixelv(at * TILE + Vector2i(x, y) % TILE)
				if c.a < 0.5:
					continue
				if green.any(func(g): return c.is_equal_approx(g)):
					img.set_pixel(x, y, Color(c, 1.0))
				elif earth.any(func(g): return c.is_equal_approx(g)):
					img.set_pixel(x, y, Color(c, 0.5))
	_mask.set_image(img)
	queue_redraw()
	grass.queue_redraw()


func _draw() -> void:
	draw_texture(_mask, Vector2.ZERO)
