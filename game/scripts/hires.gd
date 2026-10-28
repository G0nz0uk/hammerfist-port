class_name Hires
extends Node2D
## v2: finer, smoother scenery on the screens listed in v2/screens.json "hires" (level 1's
## plant monster), at the size of the game's own pixels like the players' outlines.
## Each of the C64's double-wide multicolour pixels is split into its two halves, and each
## half takes the colour its shape runs into (Scale3x, then the colour most of each half
## has), so the steps along curves and diagonals are half as wide; no new colours.
## And it moves more often: when the C64 swaps one of its tiles for the next frame of its
## animation, frames between the two are shown first, for the first half of the new
## frame's time (v2/hires/<level>.png, made by tools/v2/inbetween.py from the two tiles).
## Then the same again at the window's resolution (each game pixel 3x3 window pixels):
## flat areas keep the game's pixel size, edges and diagonals get the small pixels.
## Water (v2/screens.json "water") is left out: the Water layer draws that.

const TILE := 32
const SIZE := Vector2i(320, 160)
const CELLS := Vector2i(10, 5)
const MAX_TWEEN := 6        # frames the in-betweens last, at most

var _screens := []
var _water := Color.TRANSPARENT
var _level: LevelData
var _cur := Image.create(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
var _tex := ImageTexture.new()
var _cells := {}            # cell -> [atlas coords, frame it changed, in-betweens, their frames, shown]
var _key := []              # [tile set, screen] the picture is of
var _atlas: Image
var _tweens: Image          # the in-between tiles
var _tween_index := {}      # "palette:from>to" -> [tile at 1/4, 1/2, 3/4]
var _delays := {}           # [cell, from, to] -> the C64's frames for `to`
var _palette := 0
var _clock := 0
var _sub := SubViewport.new()   # the first pass, at the game's pixel size
var _split := Sprite2D.new()

const SHADER := """
shader_type canvas_item;
uniform vec4 water;

vec4 px(sampler2D t, ivec2 p) {
	p = clamp(p, ivec2(0), ivec2(159, 159));
	return texelFetch(t, ivec2(p.x * 2, p.y), 0);
}

bool same(vec4 a, vec4 b) { return distance(a, b) < 0.01; }

void fragment() {
	vec2 f = UV * vec2(160.0, 160.0);
	ivec2 p = ivec2(floor(f));
	int half = int(floor(fract(f.x) * 2.0));
	vec4 nE = px(TEXTURE, p);
	vec4 c = nE;
	// a true hires pair (the two halves differ) is left as it is
	if (!same(texelFetch(TEXTURE, ivec2(p.x * 2, p.y), 0), texelFetch(TEXTURE, ivec2(p.x * 2 + 1, p.y), 0))) {
		c = texelFetch(TEXTURE, ivec2(p.x * 2 + half, p.y), 0);
	} else {
		vec4 nA = px(TEXTURE, p + ivec2(-1, -1)), nB = px(TEXTURE, p + ivec2(0, -1)), nC = px(TEXTURE, p + ivec2(1, -1));
		vec4 nD = px(TEXTURE, p + ivec2(-1, 0)), nF = px(TEXTURE, p + ivec2(1, 0));
		vec4 nG = px(TEXTURE, p + ivec2(-1, 1)), nH = px(TEXTURE, p + ivec2(0, 1)), nI = px(TEXTURE, p + ivec2(1, 1));
		if (!same(nB, nH) && !same(nD, nF)) {
			vec4 e[9];
			e[0] = same(nD, nB) ? nD : nE;
			e[1] = (same(nD, nB) && !same(nE, nC)) || (same(nB, nF) && !same(nE, nA)) ? nB : nE;
			e[2] = same(nB, nF) ? nF : nE;
			e[3] = (same(nD, nB) && !same(nE, nG)) || (same(nD, nH) && !same(nE, nA)) ? nD : nE;
			e[4] = nE;
			e[5] = (same(nB, nF) && !same(nE, nI)) || (same(nH, nF) && !same(nE, nC)) ? nF : nE;
			e[6] = same(nD, nH) ? nD : nE;
			e[7] = (same(nD, nH) && !same(nE, nI)) || (same(nH, nF) && !same(nE, nG)) ? nH : nE;
			e[8] = same(nH, nF) ? nF : nE;
			// the half's window pixels are sub-columns 0,0,1 (left) or 1,2,2 (right) of each row
			int k[9] = half == 0 ? int[](0, 0, 1, 3, 3, 4, 6, 6, 7) : int[](1, 2, 2, 4, 5, 5, 7, 8, 8);
			int best = 0;
			for (int i = 0; i < 9; i++) {
				int n = 0;
				for (int j = 0; j < 9; j++)
					n += same(e[k[i]], e[k[j]]) ? 1 : 0;
				if (n > best) { best = n; c = e[k[i]]; }
			}
		}
	}
	if (water.a > 0.0 && same(c, water))
		c.a = 0.0;
	COLOR = c;
}
"""


## The second pass: Scale3x of the first pass's game pixels, at the window's resolution.
const FINE := """
shader_type canvas_item;

vec4 px(sampler2D t, ivec2 p) {
	return texelFetch(t, clamp(p, ivec2(0), ivec2(319, 159)), 0);
}

bool same(vec4 a, vec4 b) { return distance(a, b) < 0.01; }

void fragment() {
	vec2 f = UV * vec2(320.0, 160.0);
	ivec2 p = ivec2(floor(f));
	ivec2 s = ivec2(floor(fract(f) * 3.0));
	vec4 nA = px(TEXTURE, p + ivec2(-1, -1)), nB = px(TEXTURE, p + ivec2(0, -1)), nC = px(TEXTURE, p + ivec2(1, -1));
	vec4 nD = px(TEXTURE, p + ivec2(-1, 0)), nE = px(TEXTURE, p), nF = px(TEXTURE, p + ivec2(1, 0));
	vec4 nG = px(TEXTURE, p + ivec2(-1, 1)), nH = px(TEXTURE, p + ivec2(0, 1)), nI = px(TEXTURE, p + ivec2(1, 1));
	vec4 c = nE;
	if (!same(nB, nH) && !same(nD, nF)) {
		int k = s.y * 3 + s.x;
		if (k == 0) c = same(nD, nB) ? nD : nE;
		else if (k == 1) c = (same(nD, nB) && !same(nE, nC)) || (same(nB, nF) && !same(nE, nA)) ? nB : nE;
		else if (k == 2) c = same(nB, nF) ? nF : nE;
		else if (k == 3) c = (same(nD, nB) && !same(nE, nG)) || (same(nD, nH) && !same(nE, nA)) ? nD : nE;
		else if (k == 5) c = (same(nB, nF) && !same(nE, nI)) || (same(nH, nF) && !same(nE, nC)) ? nF : nE;
		else if (k == 6) c = same(nD, nH) ? nD : nE;
		else if (k == 7) c = (same(nD, nH) && !same(nE, nI)) || (same(nH, nF) && !same(nE, nG)) ? nH : nE;
		else if (k == 8) c = same(nH, nF) ? nF : nE;
	}
	COLOR = c;
}
"""


func setup(level: LevelData) -> void:
	_level = level
	var settings: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string("res://v2/screens.json")).get(level.name, {})
	_screens = settings.get("hires", []).map(func(v): return int(v))
	if settings.has("water"):
		_water = C64Sprites.PALETTE[int(settings.water)]
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = SHADER
	m.set_shader_parameter("water", _water)
	_split.material = m
	_split.centered = false
	_split.texture = _tex
	_sub.size = SIZE
	_sub.transparent_bg = true
	_sub.disable_3d = true
	_sub.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	_sub.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_sub.add_child(_split)
	add_child(_sub)
	var fine := ShaderMaterial.new()
	fine.shader = Shader.new()
	fine.shader.code = FINE
	material = fine
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var path := "res://v2/hires/%s.json" % level.name
	if not _screens.is_empty() and FileAccess.file_exists(path):
		_tween_index = JSON.parse_string(FileAccess.get_file_as_string(path))
		_tweens = (load("res://v2/hires/%s.png" % level.name) as Texture2D).get_image()
		_tweens.convert(Image.FORMAT_RGBA8)
	for a in level.data.anims:
		if int(a.screen) not in _screens:
			continue
		var steps: Array = a.steps
		for i in steps.size():
			var to: Dictionary = steps[(i + 1) % steps.size()]
			var cell := Vector2i(int(a.cell) / 5, int(a.cell) % 5)
			_delays[[int(a.screen), cell, int(steps[i].tile), int(to.tile)]] = int(to.delay)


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
		_palette = int(_level.data.screens[screen].palette)
		_cells.clear()
	var changed := false
	for y in CELLS.y:
		for x in CELLS.x:
			var cell := Vector2i(x, y)
			var at := map.get_cell_atlas_coords(cell)
			var was: Array = _cells.get(cell, [])
			if was.is_empty() or was[0] != at:
				var tweens := []
				var span := 0
				if not was.is_empty() and at.x >= 0 and was[0].x >= 0:
					var a := _id(was[0])
					var b := _id(at)
					tweens = _tween_index.get("%d:%d>%d" % [_palette, a, b], [])
					span = clampi(_delays.get([screen, cell, a, b], 4) / 2, 1, MAX_TWEEN)
				was = [at, _clock, tweens, span, Vector2i(-2, -2)]
				_cells[cell] = was
			# what to show now: an in-between (nearest to how far through it is), or the tile
			var show := Vector2i(-1, -1)
			var age: int = _clock - int(was[1])
			if not (was[2] as Array).is_empty() and age < int(was[3]):
				var t := (age + 0.5) / float(was[3])
				show = Vector2i(-3 - clampi(roundi(t * 4.0) - 1, 0, 2), 0)
			if show == was[4]:
				continue
			was[4] = show
			changed = true
			var r := Rect2i(cell * TILE, Vector2i(TILE, TILE))
			if show.x <= -3:
				var i: int = was[2][-3 - show.x]
				_cur.blit_rect(_tweens, Rect2i(Vector2i(i % 16, i / 16) * TILE, Vector2i(TILE, TILE)), r.position)
			elif at.x < 0:
				_cur.fill_rect(r, Color.BLACK)
			else:
				_cur.blit_rect(_atlas, Rect2i(at * TILE, Vector2i(TILE, TILE)), r.position)
	if changed:
		_tex.set_image(_cur)
		_sub.render_target_update_mode = SubViewport.UPDATE_ONCE
		queue_redraw()


func _id(at: Vector2i) -> int:
	return at.y * int(_level.data.atlas_columns) + at.x


func _draw() -> void:
	draw_texture_rect(_sub.get_texture(), Rect2(Vector2.ZERO, Vector2(SIZE)), false)
