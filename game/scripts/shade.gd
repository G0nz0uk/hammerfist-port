class_name Shade
extends Node2D
## v2: the scenery's shading blended. The C64 shades with patterns of two colours (lines
## that thicken towards the dark, checkers); with more colours (Shade.shades 32 or 64,
## the O key) those patterns become the colours in between: each pixel takes the mix of
## the two colours around it, weighted towards the nearest, so a run of thickening lines
## turns into a gradient. Only patterns are blended (two colours alternating at least
## three times within 7 pixels up and down: lines, or checkers when across too); edges,
## lone lines and patterns only across (a railing's posts) stay as they are.
## At 32 colours the mix is in quarters, at 64 in eighths. And plain walls (one colour
## all round) get a little texture: soft patches and grain, an eighth lighter or darker.

## How many colours the scenery's shading is blended in: 6 (the C64's patterns), 32, 64.
static var shades := 32

const TILE := 32
const SIZE := Vector2i(320, 160)
const CELLS := Vector2i(10, 5)

var _cur := Image.create(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
var _tex := ImageTexture.new()
var _shown := []
var _atlas: Image
var _atlas_of: TileSet

const SHADER := """
shader_type canvas_item;
uniform float steps = 4.0;
uniform bool blend = true;  // false: patterns are kept (screens.json "keep_patterns")
uniform bool fill = false;  // patterns made plain, the colour most of them is, then textured
                            // like a plain wall (screens.json "plain_patterns")

vec4 at(sampler2D t, ivec2 p) {
	return texelFetch(t, clamp(p, ivec2(0), ivec2(319, 159)), 0);
}

bool same(vec4 a, vec4 b) { return distance(a.rgb, b.rgb) < 0.01; }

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

// a plain wall: the same colour (not black) all round, two fat pixels across, one up
bool plain(sampler2D t, ivec2 p, vec4 e) {
	if (e.a < 0.5 || dot(e.rgb, vec3(1.0)) < 0.05)
		return false;
	for (int dy = -1; dy <= 1; dy++)
		for (int dx = -4; dx <= 4; dx += 2)
			if (!same(at(t, p + ivec2(dx, dy)), e))
				return false;
	return true;
}

// the pattern along `d` (7 samples, `d` apart) through `p`: x = how much of the other
// colour (0-1), y = 1 if it is a pattern; `other` gets that colour
vec2 pattern(sampler2D t, ivec2 p, ivec2 d, vec4 e, out vec4 other) {
	other = e;
	float w = 0.0, sum = 0.0;
	int flips = 0;
	vec4 last = at(t, p - d * 3);
	for (int i = -3; i <= 3; i++) {
		vec4 c = at(t, p + d * i);
		if (!same(c, e)) {
			if (same(other, e)) other = c;
			else if (!same(c, other)) return vec2(0.0);   // three colours: not a pattern
		}
		if (i > -3 && !same(c, last)) flips++;
		last = c;
		float k = 4.0 - abs(float(i));                     // nearer counts more
		w += k;
		sum += same(c, e) ? 0.0 : k;
	}
	return flips >= 3 ? vec2(sum / w, 1.0) : vec2(0.0);
}

void fragment() {
	ivec2 p = ivec2(floor(UV * vec2(320.0, 160.0)));
	vec4 e = at(TEXTURE, p);
	vec4 ov, oh;
	vec2 v = pattern(TEXTURE, p, ivec2(0, 1), e, ov);
	vec2 h = pattern(TEXTURE, ivec2(p.x & ~1, p.y), ivec2(2, 0), e, oh);   // fat pixels across
	vec4 c = e;
	float a = 0.0;
	bool filled = false;
	if (fill && e.a > 0.5) {
		// two colours round about (5 fat pixels across, 7 rows): spots of the fewer one
		// are filled in with the other; an even dither (many changes) becomes their mix
		vec4 o = e;
		float mine = 0.0, n = 0.0, flips = 0.0;
		bool two = true;
		for (int dy = -3; dy <= 3; dy++) {
			vec4 last = at(TEXTURE, ivec2((p.x & ~1) - 4, p.y + dy));
			for (int dx = -4; dx <= 4; dx += 2) {
				vec4 q = at(TEXTURE, ivec2((p.x & ~1) + dx, p.y + dy));
				if (!same(q, e)) {
					if (same(o, e)) o = q;
					else if (!same(q, o)) two = false;
				} else
					mine += 1.0;
				if (!same(q, last)) flips += 1.0;
				last = q;
				n += 1.0;
			}
		}
		float share = mine / n;
		if (two && !same(o, e) && dot(o.rgb, vec3(1.0)) > 0.05 && dot(e.rgb, vec3(1.0)) > 0.05) {
			if (share < 0.34) { c = o; filled = true; }
			else if (share < 0.66 && flips >= 10.0) { c = mix(e, o, 0.5); filled = true; }
			else if (share >= 0.66) { filled = true; }
		}
	} else if (!blend) {
	} else if (v.y > 0.0 && h.y > 0.0 && same(ov, oh)) {
		c = mix(e, ov, round((v.x + h.x) * 0.5 * steps) / steps);
		a = 1.0;
	} else if (v.y > 0.0) {
		c = mix(e, ov, round(v.x * steps) / steps);
		a = 1.0;
	}
	// patterns only across (posts of a railing, ribs) are detail, not shading: kept
	// plain walls get a little texture: soft patches and grain, an eighth either way
	if (filled || a == 0.0 && plain(TEXTURE, p, e)) {
		vec2 q = vec2(p);
		float v = (fbm(q * vec2(0.06, 0.1)) - 0.5) * 1.6 + (hash(q) - 0.5) * 0.5;
		v = floor(v * 1.5 + bayer(q)) / 8.0;
		// (lighter colours less: white can only go darker, which looks like dirt)
		c = vec4(c.rgb * (1.0 + v * mix(0.7, 0.2, smoothstep(0.6, 0.95, dot(c.rgb, vec3(0.3, 0.59, 0.11))))), 1.0);
		a = 1.0;
	}
	COLOR = vec4(c.rgb, a * e.a);
}
"""


func _ready() -> void:
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = SHADER
	material = m
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


var _keep := []             # screens whose patterns are detail, not shading: not blended
var _fill := []             # screens whose patterns are made plain (and textured)


func setup(level: LevelData) -> void:
	var settings: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string("res://v2/screens.json")).get(level.name, {})
	_keep = settings.get("keep_patterns", []).map(func(v): return int(v))
	_fill = settings.get("plain_patterns", []).map(func(v): return int(v))


func tick(map: TileMapLayer, screen: int) -> void:
	visible = Smooth.enabled and shades > 6 and map.tile_set != null
	if not visible:
		return
	position = map.position
	(material as ShaderMaterial).set_shader_parameter("blend", screen not in _keep)
	(material as ShaderMaterial).set_shader_parameter("fill", screen in _fill)
	(material as ShaderMaterial).set_shader_parameter("steps", 4.0 if shades <= 32 else 8.0)
	var now := [map.tile_set]
	for y in CELLS.y:
		for x in CELLS.x:
			now.append(map.get_cell_atlas_coords(Vector2i(x, y)))
	if now == _shown:
		return
	if map.tile_set != _atlas_of:
		_atlas_of = map.tile_set
		_atlas = (map.tile_set.get_source(0) as TileSetAtlasSource).texture.get_image()
		_atlas.convert(Image.FORMAT_RGBA8)
	for y in CELLS.y:
		for x in CELLS.x:
			var i := 1 + y * CELLS.x + x
			if _shown.size() == now.size() and _shown[0] == now[0] and _shown[i] == now[i]:
				continue
			var at: Vector2i = now[i]
			var r := Rect2i(Vector2i(x, y) * TILE, Vector2i(TILE, TILE))
			if at.x < 0:
				_cur.fill_rect(r, Color.TRANSPARENT)
			else:
				_cur.blit_rect(_atlas, Rect2i(at * TILE, Vector2i(TILE, TILE)), r.position)
	_shown = now
	_tex.set_image(_cur)
	queue_redraw()


func _draw() -> void:
	draw_texture_rect(_tex, Rect2(Vector2.ZERO, Vector2(SIZE)), false)
