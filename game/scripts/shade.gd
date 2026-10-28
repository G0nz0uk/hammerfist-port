class_name Shade
extends Node2D
## v2: the scenery's shading blended. The C64 shades with patterns of two colours (lines
## that thicken towards the dark, checkers); with more colours (Shade.shades 32 or 64,
## the O key) those patterns become the colours in between: each pixel takes the mix of
## the two colours around it, weighted towards the nearest, so a run of thickening lines
## turns into a gradient. Only patterns are blended (two colours alternating at least
## three times within 7 pixels up and down: lines, or checkers when across too); edges,
## lone lines and patterns only across (a railing's posts) stay as they are.
## At 32 colours the mix is in quarters, at 64 in eighths.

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

vec4 at(sampler2D t, ivec2 p) {
	return texelFetch(t, clamp(p, ivec2(0), ivec2(319, 159)), 0);
}

bool same(vec4 a, vec4 b) { return distance(a.rgb, b.rgb) < 0.01; }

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
	if (v.y > 0.0 && h.y > 0.0 && same(ov, oh)) {
		c = mix(e, ov, round((v.x + h.x) * 0.5 * steps) / steps);
		a = 1.0;
	} else if (v.y > 0.0) {
		c = mix(e, ov, round(v.x * steps) / steps);
		a = 1.0;
	}
	// patterns only across (posts of a railing, ribs) are detail, not shading: kept
	COLOR = vec4(c.rgb, a * e.a);
}
"""


func _ready() -> void:
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = SHADER
	material = m
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func tick(map: TileMapLayer) -> void:
	visible = Smooth.enabled and shades > 6 and map.tile_set != null
	if not visible:
		return
	position = map.position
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
