class_name Hires
extends Node2D
## v2: finer, smoother scenery on the screens listed in v2/screens.json "hires" (level 1's
## plant monster). The screen's true pixels (the C64's double-wide multicolour ones) are
## enlarged with Scale3x, drawn at the window's own resolution (each fat pixel 6x3 window
## pixels), so its curves and diagonals come out smooth instead of in steps. And when the
## C64 swaps one of its tiles for the next frame of its animation, that cell blends from
## the old frame to the new over as long as the frame before it was held, so it moves
## every frame instead of jumping.
## Water (v2/screens.json "water") is left out: the Water layer draws that.

const TILE := 32
const SIZE := Vector2i(320, 160)
const CELLS := Vector2i(10, 5)
const MAX_BLEND := 8        # frames, at most

var _screens := []
var _water := Color.TRANSPARENT
var _cur := Image.create(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
var _prev := Image.create(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
var _cur_tex := ImageTexture.new()
var _prev_tex := ImageTexture.new()
var _blend := Image.create(CELLS.x, CELLS.y, false, Image.FORMAT_RF)
var _blend_tex := ImageTexture.new()
var _cells := {}            # cell -> [atlas coords, frame it changed, blend frames]
var _key := []              # [tile set, screen] the picture is of
var _atlas: Image
var _clock := 0

const SHADER := """
shader_type canvas_item;
uniform sampler2D cur : filter_nearest;
uniform sampler2D prev : filter_nearest;
uniform sampler2D blend : filter_nearest;
uniform vec4 water;

vec4 px(sampler2D t, ivec2 p) {
	p = clamp(p, ivec2(0), ivec2(159, 159));
	return texelFetch(t, ivec2(p.x * 2, p.y), 0);
}

bool same(vec4 a, vec4 b) { return distance(a, b) < 0.01; }

// Scale3x of fat pixel `p`, sub-pixel `s` (0-2, 0-2)
vec4 scale3x(sampler2D t, ivec2 p, ivec2 s, vec2 uv) {
	// a true hires pixel (the pair differs): no smoothing there
	if (!same(texelFetch(t, ivec2(p.x * 2, p.y), 0), texelFetch(t, ivec2(p.x * 2 + 1, p.y), 0)))
		return texture(t, uv);
	vec4 nA = px(t, p + ivec2(-1, -1)), nB = px(t, p + ivec2(0, -1)), nC = px(t, p + ivec2(1, -1));
	vec4 nD = px(t, p + ivec2(-1, 0)), nE = px(t, p), nF = px(t, p + ivec2(1, 0));
	vec4 nG = px(t, p + ivec2(-1, 1)), nH = px(t, p + ivec2(0, 1)), nI = px(t, p + ivec2(1, 1));
	if (same(nB, nH) || same(nD, nF))
		return nE;
	int k = s.y * 3 + s.x;
	if (k == 0) return same(nD, nB) ? nD : nE;
	if (k == 1) return (same(nD, nB) && !same(nE, nC)) || (same(nB, nF) && !same(nE, nA)) ? nB : nE;
	if (k == 2) return same(nB, nF) ? nF : nE;
	if (k == 3) return (same(nD, nB) && !same(nE, nG)) || (same(nD, nH) && !same(nE, nA)) ? nD : nE;
	if (k == 5) return (same(nB, nF) && !same(nE, nI)) || (same(nH, nF) && !same(nE, nC)) ? nF : nE;
	if (k == 6) return same(nD, nH) ? nD : nE;
	if (k == 7) return (same(nD, nH) && !same(nE, nI)) || (same(nH, nF) && !same(nE, nG)) ? nH : nE;
	if (k == 8) return same(nH, nF) ? nF : nE;
	return nE;
}

void fragment() {
	vec2 f = UV * vec2(160.0, 160.0);
	ivec2 p = ivec2(floor(f));
	ivec2 s = ivec2(floor(fract(f) * 3.0));
	vec4 now = scale3x(cur, p, s, UV);
	vec4 was = scale3x(prev, p, s, UV);
	float t = texture(blend, UV).r;
	vec4 c = mix(was, now, t);
	if (water.a > 0.0 && same(now, water) && same(was, water))
		c.a = 0.0;
	COLOR = c;
}
"""


func setup(level: LevelData) -> void:
	var settings: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string("res://v2/screens.json")).get(level.name, {})
	_screens = settings.get("hires", []).map(func(v): return int(v))
	if settings.has("water"):
		_water = C64Sprites.PALETTE[int(settings.water)]
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = SHADER
	m.set_shader_parameter("water", _water)
	material = m


func tick(map: TileMapLayer, screen: int) -> void:
	_clock += 1
	visible = Smooth.enabled and screen in _screens and map.tile_set != null
	if not visible:
		_key = []
		return
	position = map.position
	var fresh := _key != [map.tile_set, screen]
	if fresh:
		_key = [map.tile_set, screen]
		_atlas = (map.tile_set.get_source(0) as TileSetAtlasSource).texture.get_image()
		_atlas.convert(Image.FORMAT_RGBA8)
		_cells.clear()
	var changed := false
	for y in CELLS.y:
		for x in CELLS.x:
			var cell := Vector2i(x, y)
			var at := map.get_cell_atlas_coords(cell)
			var was: Array = _cells.get(cell, [])
			if not was.is_empty() and was[0] == at:
				continue
			changed = true
			var r := Rect2i(cell * TILE, Vector2i(TILE, TILE))
			if fresh or was.is_empty():
				_cells[cell] = [at, _clock, 0]
			else:
				# blend over as long as the last frame was held, so the motion keeps its pace
				_prev.blit_rect(_cur, r, r.position)
				_cells[cell] = [at, _clock, clampi(_clock - int(was[1]), 1, MAX_BLEND)]
			if at.x < 0:
				_cur.fill_rect(r, Color.BLACK)
			else:
				_cur.blit_rect(_atlas, Rect2i(at * TILE, Vector2i(TILE, TILE)), r.position)
			if fresh or was.is_empty():
				_prev.blit_rect(_cur, r, r.position)
	if changed:
		_cur_tex.set_image(_cur)
		_prev_tex.set_image(_prev)
	for cell in _cells:
		var c: Array = _cells[cell]
		var t := 1.0 if c[2] == 0 else clampf(float(_clock - int(c[1])) / c[2], 0, 1)
		_blend.set_pixelv(cell, Color(t, 0, 0))
	_blend_tex.set_image(_blend)
	var m := material as ShaderMaterial
	m.set_shader_parameter("cur", _cur_tex)
	m.set_shader_parameter("prev", _prev_tex)
	m.set_shader_parameter("blend", _blend_tex)
	queue_redraw()


func _draw() -> void:
	draw_texture_rect(_cur_tex, Rect2(Vector2.ZERO, Vector2(SIZE)), false)
