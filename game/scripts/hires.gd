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
## Water (v2/screens.json "water") is left out: the Water layer draws that.

const TILE := 32
const SIZE := Vector2i(320, 160)
const CELLS := Vector2i(10, 5)
const MAX_TWEEN := 6        # frames the in-betweens last, at most
## (v2/screens.json "hires_tween": "full": the in-betweens take the whole time the new tile
## is held, its anim delay (up to 16 frames), so the monster never stops between frames;
## level 2's has long holds, up to 26 frames, and only half of each moved)
var _full := false
const MAX_FULL := 16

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
var _only := {}             # screen -> {cell: true}: only these are redrawn (hires_cells)

const SHADER := """
shader_type canvas_item;
uniform vec4 water;
uniform bool cave = false;  // a cave screen (screens.json caves): its black clear, Ground's cave behind
// v2/screens.json "hires_shade": the monster's colours shaded in more of them
uniform bool shade_green = false;
uniform bool shade_rock = false;
uniform bool shade_yellow = false;
uniform vec4 yellow;        // the C64's yellow (level 3's beast)
uniform vec4 green_a;       // the C64's greens
uniform vec4 green_b;
uniform vec4 blue;          // its light blue, blended into the green where they meet
uniform vec4 rock_a;        // the browns (rock_a the lighter)
uniform vec4 rock_b;
uniform float time;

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
vec3 greens(float v) {
	vec3 k[6] = vec3[](vec3(0.07, 0.14, 0.07), vec3(0.15, 0.27, 0.13), vec3(0.25, 0.43, 0.2),
		vec3(0.35, 0.55, 0.26), vec3(0.5, 0.68, 0.32), vec3(0.72, 0.8, 0.45));
	float s = clamp(v, 0.0, 1.0) * 5.0;
	int i = int(min(floor(s), 4.0));
	return mix(k[i], k[i + 1], s - float(i));
}
vec3 yellows(float v) {
	vec3 k[6] = vec3[](vec3(0.16, 0.15, 0.05), vec3(0.32, 0.31, 0.12), vec3(0.5, 0.52, 0.24),
		vec3(0.66, 0.7, 0.38), vec3(0.8, 0.84, 0.52), vec3(0.94, 0.95, 0.74));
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

vec4 px(sampler2D t, ivec2 p) {
	p = clamp(p, ivec2(0), ivec2(159, 159));
	return texelFetch(t, ivec2(p.x * 2, p.y), 0);
}

bool same(vec4 a, vec4 b) { return distance(a, b) < 0.01; }
bool is_green(vec4 c) { return same(c, green_a) || same(c, green_b); }
bool is_rock(vec4 c) { return same(c, rock_a) || same(c, rock_b); }

// how far (fat pixels, up to 4) up and down `p` stays green (kind 0), rock (1) or the
// light blue (2)
vec2 reach(sampler2D t, ivec2 p, int kind) {
	vec2 r = vec2(4.0);
	for (int d = 1; d <= 3; d++) {
		vec4 u = px(t, p - ivec2(0, d)), w = px(t, p + ivec2(0, d));
		bool iu = kind == 0 ? is_green(u) : kind == 1 ? is_rock(u) : same(u, blue);
		bool iw = kind == 0 ? is_green(w) : kind == 1 ? is_rock(w) : same(w, blue);
		if (r.x > 3.0 && !iu) r.x = float(d);
		if (r.y > 3.0 && !iw) r.y = float(d);
	}
	return r;
}

// the monster's colour `c` at fat pixel `p` (game pixel `q`), shaded: its greens in 8,
// lit along their tops, with its light blue blended in where the two meet; its browns
// as rock
vec4 shade(sampler2D t, ivec2 p, vec2 q, vec4 c) {
	vec4 o = c;
	if (shade_green && (is_green(c) || same(c, blue))) {
		// (round about over 4 fat pixels, nearer ones counting more: a wide, soft blend)
		float g = 0.0, b = 0.0, all = 0.0;
		for (int dy = -3; dy <= 3; dy++)
			for (int dx = -4; dx <= 4; dx++) {
				vec4 n = px(t, p + ivec2(dx, dy));
				float w = 1.0 / (1.0 + float(abs(dx)) + float(abs(dy)));
				all += w;
				g += is_green(n) ? w : 0.0;
				b += same(n, blue) ? w : 0.0;
			}
		// (lit along the tops of its own colour: the blue's patches away from the
		// green are rounded too, not flat)
		vec2 r = reach(t, p, is_green(c) ? 0 : 2);
		float v = 0.42 + 0.3 * (1.0 - min(r.x - 1.0, 3.0) / 3.0) - 0.22 * (1.0 - min(r.y - 1.0, 2.0) / 2.0);
		v += (fbm(q * vec2(0.25, 0.5)) - 0.5) * 0.35;
		v += r.x < 2.0 ? 0.08 * sin(q.x * 0.3 - time * 1.6) : 0.0;
		// the blue's own patches away from the green: darker towards their edges, rounded
		if (!is_green(c)) {
			v += 0.2 * (1.0 - min(r.x - 1.0, 3.0) / 3.0) - 0.2 * (1.0 - min(r.y - 1.0, 2.0) / 2.0);
			v -= 0.7 * (1.0 - (b + g) / all) - 0.15;
		}
		v = floor(v * 7.0 + bayer(q)) / 7.0;
		vec3 leaf = greens(v);
		vec3 sea = mix(blue.rgb * 0.4, min(blue.rgb * 1.3, vec3(1.0)), clamp(v + 0.1, 0.0, 1.0));
		// the share of the other colour round about, in eighths, dithered; half way it
		// passes through a sea green, not grey
		float k = (is_green(c) ? b : g) / max(0.001, g + b);
		k = floor(k * 8.0 + bayer(q + 2.0)) / 8.0;
		vec3 mixed = is_green(c) ? mix(leaf, sea, k) : mix(sea, leaf, k);
		mixed += vec3(-0.02, 0.05, 0.03) * sin(k * 3.14159);
		o = vec4(clamp(mixed, 0.0, 1.0), c.a);
	} else if (shade_yellow && same(c, yellow)) {
		// its hide: lit along its tops, darker underneath, mottled and scaled
		vec2 r = vec2(4.0);
		for (int d = 1; d <= 3; d++) {
			if (r.x > 3.0 && !same(px(t, p - ivec2(0, d)), yellow)) r.x = float(d);
			if (r.y > 3.0 && !same(px(t, p + ivec2(0, d)), yellow)) r.y = float(d);
		}
		float v = 0.5 + 0.3 * (1.0 - min(r.x - 1.0, 3.0) / 3.0) - 0.3 * (1.0 - min(r.y - 1.0, 2.0) / 2.0);
		v += (fbm(q * vec2(0.3, 0.45)) - 0.5) * 0.3;
		float scale = noise(q * vec2(0.5, 0.7));
		if (scale > 0.8) v -= 0.12;
		v = floor(v * 7.0 + bayer(q)) / 7.0;
		o = vec4(yellows(v), c.a);
	} else if (shade_rock && is_rock(c)) {
		float light = 0.0;
		for (int dy = -1; dy <= 1; dy++)
			for (int dx = -2; dx <= 2; dx++)
				light += same(px(t, p + ivec2(dx, dy)), rock_a) ? 1.0 : 0.0;
		vec2 r = reach(t, p, 1);
		float v = 0.22 + 0.4 * light / 15.0;
		v += 0.28 * max(0.0, 1.0 - (r.x - 1.0) / 3.0) - 0.16 * max(0.0, 1.0 - (r.y - 1.0) / 2.0);
		v += (fbm(q * vec2(0.14, 0.2)) - 0.5) * 0.3;
		float crack = 1.0 - abs(noise(q * vec2(0.07, 0.16) + vec2(5.0, 1.0)) * 2.0 - 1.0);
		if (crack > 0.94) v -= 0.22;
		else if (crack > 0.9) v += 0.06;
		v = floor(v * 7.0 + bayer(q)) / 7.0;
		o = vec4(browns(v), c.a);
	} else if (dot(c.rgb, vec3(1.0)) > 0.05) {
		// a plain wall (the same colour all round) gets a little texture, as Shade gives
		// the rest of the scenery: soft patches and grain, an eighth either way
		bool even = true;
		for (int dy = -1; dy <= 1; dy++)
			for (int dx = -2; dx <= 2; dx++)
				even = even && same(px(t, p + ivec2(dx, dy)), c);
		if (even) {
			float v = (fbm(q * vec2(0.14, 0.2)) - 0.5) * 0.3 + (fbm(q * vec2(0.04, 0.06)) - 0.5) * 0.25;
			float crack = 1.0 - abs(noise(q * vec2(0.07, 0.16) + vec2(5.0, 1.0)) * 2.0 - 1.0);
			if (crack > 0.95) v -= 0.18;
			else if (crack > 0.92) v += 0.05;
			if (hash(q) > 0.95) v += 0.06;
			v = floor(v * 8.0 + bayer(q)) / 8.0;     // the rocks' texture, in its own colour
			o = vec4(c.rgb * (1.0 + v * mix(0.7, 0.2, smoothstep(0.6, 0.95, dot(c.rgb, vec3(0.3, 0.59, 0.11))))), c.a);
		}
	}
	return o;
}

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
	if ((water.a > 0.0 && same(c, water)) || (cave && dot(c.rgb, vec3(1.0)) < 0.03))
		c.a = 0.0;
	else
		c = shade(TEXTURE, p, floor(UV * vec2(320.0, 160.0)), c);
	COLOR = c;
}
"""


var _caves := []            # screens.json caves: black left clear


func setup(level: LevelData) -> void:
	_level = level
	var settings: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string("res://v2/screens.json")).get(level.name, {})
	_screens = settings.get("hires", []).map(func(v): return int(v))
	_caves = settings.get("caves", []).map(func(v): return int(v))
	# (and the lair's, where Lair draws a hall behind the monster)
	_caves.append_array(settings.get("lair", {}).keys().map(func(v): return int(v)))
	if settings.has("water"):
		_water = C64Sprites.PALETTE[int(settings.water)]
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = SHADER
	m.set_shader_parameter("water", _water)
	_full = settings.get("hires_tween", "") == "full"
	var kinds: Array = settings.get("hires_shade", [])
	m.set_shader_parameter("shade_green", "green" in kinds)
	m.set_shader_parameter("shade_rock", "rock" in kinds)
	m.set_shader_parameter("shade_yellow", "yellow" in kinds)
	m.set_shader_parameter("yellow", C64Sprites.PALETTE[7])
	var pal := C64Sprites.PALETTE
	for k in [["green_a", 5], ["green_b", 13], ["blue", 3], ["rock_a", 8], ["rock_b", 9]]:
		m.set_shader_parameter(k[0], pal[k[1]])
	material = m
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
			if settings.get("hires_cells", "") == "animated":
				if not _only.has(int(a.screen)):
					_only[int(a.screen)] = {}
				_only[int(a.screen)][cell] = true


## Do these in-betweens lose a good part of what the tiles have (level 2 screen 8's
## claw: moving across cells, an in-between had only a piece of it, a gap)? Then none.
func _gappy(tweens: Array, from: Vector2i, to: Vector2i) -> bool:
	# (against the fuller of the two: a part coming into an empty cell, or leaving it,
	# fading in there while the cell beside has it whole, was cut in two)
	var most := maxi(_cover(_atlas, from * TILE), _cover(_atlas, to * TILE))
	for i in tweens:
		if _cover(_tweens, Vector2i(int(i) % 16, int(i) / 16) * TILE) < most * 0.85:
			return true
	return false


var _covers := {}           # [image, corner] -> how many pixels of the tile there aren't black


func _cover(img: Image, corner: Vector2i) -> int:
	var key := [img.get_instance_id(), corner]
	if not _covers.has(key):
		var n := 0
		for y in TILE:
			for x in TILE:
				var c := img.get_pixelv(corner + Vector2i(x, y))
				if c.a > 0.5 and c.r + c.g + c.b > 0.15:
					n += 1
		_covers[key] = n
	return _covers[key]


## Does this redraw `cell` (32-pixel cell of the map) on `screen`? Ground leaves those.
func covers(screen: int, cell: Vector2i) -> bool:
	return Smooth.enabled and screen in _screens and (not _only.has(screen) or _only[screen].has(cell))


func tick(map: TileMapLayer, screen: int) -> void:
	_clock += 1
	(material as ShaderMaterial).set_shader_parameter("time", _clock / 50.0)
	(material as ShaderMaterial).set_shader_parameter("cave", screen in _caves)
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
			if _only.has(screen) and not _only[screen].has(cell):
				continue                        # left blank: the scenery's own layers show
			var at := map.get_cell_atlas_coords(cell)
			var was: Array = _cells.get(cell, [])
			if was.is_empty() or was[0] != at:
				var tweens := []
				var span := 0
				if not was.is_empty() and at.x >= 0 and was[0].x >= 0:
					var a := _id(was[0])
					var b := _id(at)
					tweens = _tween_index.get("%d:%d>%d" % [_palette, a, b], [])
					if _gappy(tweens, was[0], at):
						tweens = []                 # (straight to the new tile)
					span = clampi(_delays.get([screen, cell, a, b], 4) / 2, 1, MAX_TWEEN)
					if _full:                       # all the time the new tile is held
						span = clampi(_delays.get([screen, cell, a, b], 4), 1, MAX_FULL)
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
		queue_redraw()


func _id(at: Vector2i) -> int:
	return at.y * int(_level.data.atlas_columns) + at.x


func _draw() -> void:
	draw_texture_rect(_tex, Rect2(Vector2.ZERO, Vector2(SIZE)), false)
