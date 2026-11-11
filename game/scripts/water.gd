class_name Water
extends Node2D
## v2: the ocean outside level 1's windows comes alive. Inside the boxes of v2/water.json,
## the pixels of the water colour (v2/screens.json "water") are redrawn as deep water:
## lighter near the top, dark at the bottom, in dithered bands, with light shafts and
## rippling light from the surface. Fish, specks, bubbles and swaying weed are drawn by
## `_life`, clipped to the water pixels, so they pass behind the window frames.

const DATA := "res://v2/water.json"
const TILE := 32
const SIZE := Vector2i(320, 160)
## How many colours the water is shaded in (the test option --water-shades sets it).
static var shades := 6
## md: where to save the water mask (the Mega Drive keeps its fish to the water's cells)
static var md_mask_path := ""

var _boxes := {}            # screen -> [[Rect2i, bed], ...]
var _colour := Color.TRANSPARENT  # the level's water colour (v2/screens.json "water")
const MARK := Color(1, 0, 1)     # water pixels in the mask, whatever their colour
const HIDE := Color(0, 1, 0)     # a pool's spray in the mask: drawn black
const POOL_ALPHA := 0.55         # _base's alpha for a pool's water (else deep's 0.5)
var _base := ImageTexture.new()  # their own colour; alpha 1: surface water, 0.5: the deep
var _shown := []            # [tile set, screen, map position, cells] the mask was made for
var _mask := ImageTexture.new()
var _mask_image: Image          # the same, to look up (is_window)
## Only the water pixels of _mask (and their edges): what Water draws, so its fish and
## bubbles (clipped to what it draws) show through the water alone, not the scenery in
## its boxes.
var _wet := ImageTexture.new()
var _life := Node2D.new()
var _clock := 0
var _fish := []             # [y, speed, phase, kind, colour, start x, school]
var _bubbles := []          # [x, bottom, top, phase, speed]
var _weed := []             # [base, height, phase, colour]
var _specks := []           # [x, y, phase]
var _pending := []          # the cells as they are now, and since when (per cell)
var _settled_at: Array[int] = []
const SETTLE := 8
var _here := []             # the current screen's boxes
var _built := {}            # this screen's cells' hash -> [cells, mask, wet, base] built for them
const BUILT_MAX := 48
var _job := -1              # the WorkerThreadPool task building one, or -1
var _job_out := []          # what it made: [cells, mask, wet, base], or empty
var _job_key := 0
var _job_cells := []
var _job_for := 0           # _job_gen when it started
var _job_gen := 0           # goes up on each new screen: what was building is dropped
var _want := []             # the next to build: [key, input], or empty
## The window frames and edges inside the boxes, drawn smooth over the water and what
## swims in it (Game puts it right after the Water node).
var frame := Node2D.new()

const MIN_WATER := 120      # pixels: fewer joined up are scenery of the water's colour
const MIN_WIDE := 10        # pixels across: narrower is scenery too
const FISH := {             # facing right; # body, o belly, e eye
	"small": ["#..###.", ".####e#", "#..ooo."],
	"medium": ["......###.", "#...######", "##.#####e#", "#...oooooo", "......oo.."],
	"big": ["...........#####......", "#.......##########....", "###..##############e##",
		"#.......oooooooooooo..", "...........ooo........"],
}
const FISH_COLOURS := [
	[Color8(0x1c, 0x1a, 0x4c), Color8(0x2e, 0x30, 0x6c)],      # dark, far off
	[Color8(0x8a, 0x9c, 0xc8), Color8(0xd8, 0xe4, 0xf0)],      # silver
	[Color8(0xd8, 0x80, 0x30), Color8(0xf0, 0xd0, 0x70)],      # orange
	[Color8(0x40, 0x9c, 0x90), Color8(0x9a, 0xd8, 0xc0)],      # teal
]
const WEED_COLOURS := [Color8(0x1e, 0x50, 0x38), Color8(0x2c, 0x6c, 0x40), Color8(0x18, 0x3c, 0x40)]

const SHADER := """
shader_type canvas_item;
uniform float time;
uniform float shades = 6.0;
uniform vec4 water;
uniform vec4 hide;          // a pool's spray in the mask: drawn black
uniform sampler2D base : filter_nearest;
uniform sampler2D full : filter_nearest;   // the box's pixels, the water's marked
uniform int part = 0;       // 0: the water; 1: the frames and edges in it (Water.frame)
uniform bool rocky = false; // Ground textures this screen's rock: the frames leave its browns
uniform vec4 rock0;
uniform vec4 rock1;
uniform vec3 c0 : source_color;
uniform vec3 c1 : source_color;
uniform vec3 c2 : source_color;
uniform vec3 c3 : source_color;
uniform vec3 c4 : source_color;
uniform vec3 c5 : source_color;

float bayer(vec2 p) {
	int x = int(mod(p.x, 4.0));
	int y = int(mod(p.y, 4.0));
	int m[16] = int[](0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5);
	return (float(m[y * 4 + x]) + 0.5) / 16.0;
}

vec4 fat(sampler2D t, ivec2 p) {
	return texelFetch(t, ivec2(clamp(p.x, 0, 159) * 2, clamp(p.y, 0, 159)), 0);
}

bool same(vec4 a, vec4 b) { return distance(a, b) < 0.01; }

// the box's pixels (map colours, clear outside the boxes) enlarged with Scale3x at the
// window's resolution, so the frames' diagonals and curves are smooth
vec4 smooth_px(sampler2D t, vec2 uv) {
	vec2 f = uv * vec2(160.0, 160.0);
	ivec2 p = ivec2(floor(f));
	ivec2 s = ivec2(floor(fract(f) * 3.0));
	vec4 nA = fat(t, p + ivec2(-1, -1)), nB = fat(t, p + ivec2(0, -1)), nC = fat(t, p + ivec2(1, -1));
	vec4 nD = fat(t, p + ivec2(-1, 0)), nE = fat(t, p), nF = fat(t, p + ivec2(1, 0));
	vec4 nG = fat(t, p + ivec2(-1, 1)), nH = fat(t, p + ivec2(0, 1)), nI = fat(t, p + ivec2(1, 1));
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
	vec4 here = smooth_px(full, UV);
	bool wet = here.a > 0.5 && same(here, water);
	// a line one window pixel thin in the water (level 2 screen 5's wire down to the
	// charging point) falls between the fat pixels smooth_px looks at: keep it
	ivec2 q = ivec2(floor(UV * vec2(320.0, 160.0)));
	vec4 exact = texelFetch(full, q, 0);
	if (exact.a > 0.5 && !same(exact, water) && same(texelFetch(full, q - ivec2(1, 0), 0), water)
			&& same(texelFetch(full, q + ivec2(1, 0), 0), water))
		wet = false;
	if (part == 1) {
		// only the frames and edges: what is within two pixels of the water
		ivec2 p = ivec2(floor(UV * vec2(160.0, 160.0)));
		bool near = false;
		for (int dy = -2; dy <= 2; dy++)
			for (int dx = -2; dx <= 2; dx++)
				near = near || same(fat(full, p + ivec2(dx, dy)), water);
		COLOR = wet || here.a < 0.5 || !near || same(here, hide) || same(here, water)
			|| (rocky && (same(here, rock0) || same(here, rock1))) ? vec4(0.0) : here;
	} else {
	float a = wet ? 1.0 : 0.0;
	vec2 p = floor(UV * vec2(320.0, 160.0));
	vec4 own = texelFetch(base, ivec2(p), 0);
	if (own.a > 0.75) {
		// surface water seen from the side: ripples running across, lighter crests and
		// darker troughs round its own colour, now and then a glint
		float w = sin(p.x * 0.11 + time * 1.2 + p.y * 1.7) * 0.6 + sin(p.x * 0.047 - time * 0.6 + p.y * 0.9) * 0.4;
		float v = 0.5 + 0.3 * smoothstep(0.45, 0.95, w) - 0.3 * smoothstep(-0.45, -0.95, w);
		v = clamp(floor(v * (shades - 1.0) + bayer(p)) / (shades - 1.0), 0.0, 1.0);
		vec3 dark = own.rgb * 0.55, light = mix(own.rgb, vec3(0.85, 0.9, 1.0), 0.4);
		vec3 col = v < 0.5 ? mix(dark, own.rgb, v * 2.0) : mix(own.rgb, light, (v - 0.5) * 2.0);
		float g = fract(sin(dot(p + floor(time * 5.0), vec2(12.9898, 78.233))) * 43758.5453);
		if (g > 0.996 && w > 0.3) col = vec3(0.95, 0.97, 1.0);
		if (own.a < 0.95) {
			// at night: near black and still, with the odd ripple: a short line of light
			// here and there that drifts, brightens and fades, like a lake at night
			col = own.rgb * 0.08 + vec3(0.01, 0.01, 0.03);
			bool puddle = own.a < 0.81;   // a puddle is still: its stars hardly move
			// the night sky's stars reflected (owner: the water should twinkle with the sky):
			// the point mirrored above the surface, through NightSky's own star hash, so a
			// reflection sits under a star of the sky; each glints on its own beat, smeared
			// a pixel either way and shifted by the small ripples, fainter deeper down
			int top = 0;
			for (int k = 1; k <= 64; k++)
				if (top == 0 && !same(texelFetch(full, ivec2(p) - ivec2(0, k), 0), water)) top = k;
			float below = float(top > 0 ? top : 64);          // pixels under the surface
			float sway = puddle ? 0.0 : floor(sin(p.y * 1.3 + time * 1.7) * 1.2 + 0.5);
			vec2 m = vec2(p.x + sway, p.y - 2.0 * below + 1.0);
			for (int dx = -1; dx <= 1; dx++) {
				vec2 s = m + vec2(float(dx), 0.0);
				float h = fract(sin(dot(s, vec2(127.1, 311.7))) * 43758.5453);
				if (h < (puddle ? 0.03 : 0.022)) {
					float b = 0.45 + 0.55 * fract(sin(dot(s + 17.0, vec2(127.1, 311.7))) * 43758.5453);
					float beat = fract(sin(dot(s + 5.0, vec2(127.1, 311.7))) * 43758.5453);
					float glint = pow(0.5 + 0.5 * sin(time * (puddle ? 1.2 : 3.0 + 5.0 * beat) + h * 900.0), 3.0);
					b *= (0.2 + 1.1 * glint) * (dx == 0 ? 1.0 : 0.4 * glint);
					b *= puddle ? 0.9 : clamp(1.0 - below / 80.0, 0.4, 1.0);
					col = max(col, vec3(0.8, 0.84, 1.0) * floor(b * 6.0) / 6.0);
				}
			}
			vec2 cell = vec2(28.0, 7.0);
			for (int k = 0; k < (puddle ? 0 : 2); k++) {
				vec2 q = p + vec2(float(k) * 14.0 + time * 1.5, float(k) * 3.0);
				vec2 id = floor(q / cell);
				float r = fract(sin(dot(id, vec2(12.9898, 78.233))) * 43758.5453);
				float life = fract(time * (0.08 + 0.06 * r) + r * 7.0);   // each ripple's own time
				float on = r < 0.18 ? sin(life * 3.14159) : 0.0;
				vec2 f = q - id * cell;
				float len = 3.0 + floor(fract(r * 37.0) * 9.0);
				float x0 = floor(4.0 + fract(r * 53.0) * 12.0);
				if (on > 0.25 && floor(f.y) == 3.0 && f.x >= x0 && f.x < x0 + len) {
					float edge = min(f.x - x0, x0 + len - 1.0 - f.x);   // dimmer at its ends
					float b = on * (edge < 1.0 ? 0.45 : 1.0);
					col = mix(col, vec3(0.85, 0.88, 1.0), b > 0.7 ? 0.9 : 0.4);
				}
			}
		}
		COLOR = vec4(col, a);
	} else {
	float depth = p.y / 160.0;
	float v = 0.66 - depth * 0.7;
	// shafts of light slanting down from the surface, slowly moving
	float s = p.x + p.y * 0.45;
	float ray = (sin(s * 0.07 + time * 0.35) * 0.5 + 0.5) * (sin(s * 0.023 - time * 0.21) * 0.5 + 0.5);
	v += pow(ray, 3.0) * 0.26 * (1.0 - depth);
	// light rippling down from the surface, near the top
	float c = sin(p.x * 0.19 + time * 1.1 + sin(p.y * 0.23 + time * 0.7) * 1.6)
		+ sin(p.y * 0.31 - time * 0.8 + sin(p.x * 0.13 - time * 0.5) * 1.4);
	float caustic = (1.0 - smoothstep(0.0, 0.35, abs(c))) * max(0.0, 1.0 - depth * 2.2);
	v += caustic * 0.16;
	// `shades` steps from the darkest to the lightest, the ramp's colours in between
	float level = clamp(floor(v * (shades - 1.0) + bayer(p)), 0.0, shades - 1.0) / (shades - 1.0) * 5.0;
	vec3 ramp[6] = vec3[](c0, c1, c2, c3, c4, c5);
	int i = int(min(floor(level), 4.0));
	vec3 col = mix(ramp[i], ramp[i + 1], level - float(i));
	if (abs(own.a - 0.55) < 0.02) {
		// a pool: gentle ripples along its top, white where the light catches them
		int d = 0;
		for (int k = 1; k <= 2; k++)
			if (d == 0 && !same(texelFetch(full, ivec2(p) - ivec2(0, k), 0), water)) d = k;
		if (d > 0) {
			float r = sin(p.x * 0.17 + time * 1.1) * 0.6 + sin(p.x * 0.061 - time * 0.55 + 2.0) * 0.4;
			vec3 lit = vec3(0.92, 0.96, 1.0);
			if (d == 1)
				col = mix(col, lit, r > 0.5 ? 0.85 : r > 0.0 ? 0.3 : 0.1);
			else if (r > 0.75)
				col = mix(col, lit, 0.35);
		}
	}
	COLOR = vec4(col, a);
	}
	if (same(exact, hide))
		COLOR = vec4(0.0, 0.0, 0.0, 1.0);
	}
}
"""


var _rocky := []            # screens whose rock Ground textures
var _level: LevelData

## Weed on the seabed outside the windows (owner: "animate a little better"): cells showing
## one of these tiles (per tile set, i.e. palette) are open water in the mask, and the weed
## in them is drawn swaying by _draw_life instead. The C64 swaps its three weed tiles
## (52-54, every 6-14 frames); here each clump bends with the current from its root, tips
## the most, in whole pixels. Level 2 palette 0 (screens 0-2): 50 still, 52-54 animated.
const WEED_TILES := {"level2": {0: [50, 52, 53, 54]}}
const OPEN := Vector2i(-2, -2)      # a cell taken as all water
var _sway := []                     # this screen's weed: [cell top left, [[pixel, height 0-1, tip]]]


func setup(level: LevelData) -> void:
	_level = level
	var settings: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string("res://v2/screens.json")).get(level.name, {})
	if settings.has("water"):
		_colour = C64Sprites.PALETTE[int(settings.water)]
	# screens Ground draws rock on (a box of ground.json with no kind): its edges by
	# the water are Ground's, textured, not the C64's flat brown
	var ground: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string("res://v2/ground.json")).get(level.name, {})
	for k in ground:
		if k.is_valid_int() and ground[k].any(func(b): return b.size() < 5):
			_rocky.append(int(k))
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	var mine: Dictionary = all.get(level.name, {})
	for k in mine:
		if not k.is_valid_int():
			continue
		# [x, y, w, h, bed?] or [x, y, w, h, {"bed", "colour", "kind": "deep" / "surface", "dry"}]
		_boxes[int(k)] = mine[k].map(func(b):
			var o: Dictionary = b[4] if b.size() > 4 and b[4] is Dictionary else {"bed": b.size() > 4 and b[4]}
			return [Rect2i(b[0], b[1], b[2], b[3]), o.get("bed", false),
				C64Sprites.PALETTE[int(o.colour)] if o.has("colour") else _colour, o.get("kind", "deep"),
				o.get("dry", []).map(func(d): return Rect2i(d[0], d[1], d[2], d[3])), o.get("pool", false)])
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = SHADER
	var ramp := [Color8(0x10, 0x0e, 0x36), Color8(0x1e, 0x1a, 0x58), Color8(0x35, 0x28, 0x79),
		Color8(0x34, 0x40, 0x96), Color8(0x3a, 0x62, 0xb0), Color8(0x6c, 0xa4, 0xd8)]
	for i in ramp.size():
		m.set_shader_parameter("c%d" % i, ramp[i])
	m.set_shader_parameter("water", MARK)
	m.set_shader_parameter("hide", HIDE)
	m.set_shader_parameter("base", _base)
	m.set_shader_parameter("full", _mask)
	material = m
	var fm := ShaderMaterial.new()
	fm.shader = m.shader
	fm.set_shader_parameter("water", MARK)
	fm.set_shader_parameter("hide", HIDE)
	fm.set_shader_parameter("part", 1)
	fm.set_shader_parameter("rock0", C64Sprites.PALETTE[8])
	fm.set_shader_parameter("rock1", C64Sprites.PALETTE[9])
	fm.set_shader_parameter("full", _mask)
	frame.material = fm
	frame.draw.connect(func(): frame.draw_texture(_mask, Vector2.ZERO))
	clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	_life.draw.connect(_draw_life)
	add_child(_life)


func tick(map: TileMapLayer, screen: int) -> void:
	_clock += 1
	_here = _boxes.get(screen, [])
	visible = Smooth.enabled and not _here.is_empty()
	frame.visible = visible
	if not visible:
		return
	position = map.position
	frame.position = map.position
	(frame.material as ShaderMaterial).set_shader_parameter("rocky", screen in _rocky)
	# Rebuilt (24 ms) at once for a new screen; when tiles in the water's boxes change on
	# the same screen, only once they have stayed put for SETTLE frames (an animation in
	# level 1 screen 2's window ran for 20 frames on coming in: a rebuild every 2 frames,
	# a stutter)
	var now := [map.tile_set, screen]
	for b in _here:
		var r: Rect2i = b[0]
		for cy in range(r.position.y / TILE, (r.end.y - 1) / TILE + 1):
			for cx in range(r.position.x / TILE, (r.end.x - 1) / TILE + 1):
				now.append(_cell_tile(map, Vector2i(cx, cy)))
	# each cell settles on its own: one that animates all the time (level 2 screen 6's, every
	# 2 frames) must not hold back a broken rock's new cell
	if _pending.size() != now.size():
		_pending = now.duplicate()
		_settled_at.resize(now.size())
		_settled_at.fill(_clock)
	var settled := false
	for i in range(2, now.size()):
		if now[i] != _pending[i]:
			_pending[i] = now[i]
			_settled_at[i] = _clock
		elif _shown.size() == now.size() and now[i] != _shown[i] and _clock - _settled_at[i] >= SETTLE:
			settled = true
	var new_screen: bool = _shown.size() < 2 or _shown[0] != now[0] or _shown[1] != now[1]
	if now != _shown and (new_screen or settled):
		_shown = now
		if new_screen:
			_built.clear()
		# a state of the cells built before on this screen is taken from _built
		var key := now.hash()
		if _built.has(key) and _built[key][0] == now:
			_apply(_built[key])
		elif new_screen:
			_job_gen += 1                   # (one still running is for the last screen)
			var e := _compute(_job_input(map, now))
			_keep(key, e)
			_apply(e)
		else:
			# on the same screen, built on a worker thread (60-75 ms in a frame stuttered
			# level 2's seabed, whose tiles animate all the time), shown when it is done
			_want = [key, _job_input(map, now)]
		if new_screen:
			_populate(_mask_image, screen)
			_find_weed(map)
	_run_jobs()
	(material as ShaderMaterial).set_shader_parameter("time", _clock / 50.0)
	(material as ShaderMaterial).set_shader_parameter("shades", float(shades))
	queue_redraw()
	_life.queue_redraw()
	frame.queue_redraw()


## A cell's tile for the mask: OPEN for a weed tile (its weed is drawn swaying).
func _cell_tile(map: TileMapLayer, cell: Vector2i) -> Vector2i:
	var at := map.get_cell_atlas_coords(cell)
	if at.x < 0 or _level == null:
		return at
	var weed: Array = WEED_TILES.get(_level.name, {}).get(_level.tile_sets.find(map.tile_set), [])
	if not weed.is_empty() and at.y * 16 + at.x in weed:
		return OPEN
	return at


## This screen's weed, from the tile each weed cell shows on coming in (one pose: the
## sway is its animation): its pixels, how high up the plant each is, which are tips.
func _find_weed(map: TileMapLayer) -> void:
	_sway.clear()
	var atlas := LevelData.atlas_image(map.tile_set)
	for cell in map.get_used_cells():
		if _cell_tile(map, cell) != OPEN:
			continue
		var at := map.get_cell_atlas_coords(cell)
		var px := []
		for y in TILE:
			for x in TILE:
				var c := atlas.get_pixel(at.x * TILE + x, at.y * TILE + y)
				if c.a > 0.5 and not c.is_equal_approx(_colour):
					var above := y > 0 and not atlas.get_pixel(at.x * TILE + x, at.y * TILE + y - 1).is_equal_approx(_colour)
					px.append([Vector2i(x, y), (TILE - 1 - y) / float(TILE - 1), not above, c])
		if not px.is_empty():
			_sway.append([cell * TILE, px])


func _exit_tree() -> void:
	if _job >= 0:
		WorkerThreadPool.wait_for_task_completion(_job)


## The worker thread: one build at a time; a newer state waits, then the latest is built.
func _run_jobs() -> void:
	if _job >= 0:
		if not WorkerThreadPool.is_task_completed(_job):
			return
		WorkerThreadPool.wait_for_task_completion(_job)
		_job = -1
		if _job_for == _job_gen and not _job_out.is_empty():
			_keep(_job_key, _job_out)
			if _job_out[0] == _shown:
				_apply(_job_out)
		_job_out = []
	if _want.is_empty():
		return
	var w := _want
	_want = []
	_job_key = w[0]
	_job_for = _job_gen
	var input: Dictionary = w[1]
	_job = WorkerThreadPool.add_task(func(): _job_out = _compute(input))


## What a build needs, read on the main thread: the boxes, the atlas, each cell's tile.
func _job_input(map: TileMapLayer, now: Array) -> Dictionary:
	var tiles := {}
	for b in _here:
		var r: Rect2i = b[0]
		for cy in range(r.position.y / TILE, (r.end.y - 1) / TILE + 1):
			for cx in range(r.position.x / TILE, (r.end.x - 1) / TILE + 1):
				tiles[Vector2i(cx, cy)] = _cell_tile(map, Vector2i(cx, cy))
	return {"now": now, "here": _here.duplicate(), "atlas": LevelData.atlas_image(map.tile_set), "tiles": tiles}


func _keep(key: int, e: Array) -> void:
	if _built.size() >= BUILT_MAX:
		_built.clear()
	_built[key] = e


func _apply(e: Array) -> void:
	_mask_image = e[1]
	if md_mask_path:
		(e[1] as Image).save_png(md_mask_path)
	_mask.set_image(e[1])
	_wet.set_image(e[2])
	_base.set_image(e[3])


## Builds the mask, the wet edge and the base colours for one state of the screen's cells
## (`input` from _job_input). Touches no nodes: it runs on a worker thread too.
func _compute(input: Dictionary) -> Array:
	var here: Array = input["here"]
	var tiles: Dictionary = input["tiles"]
	var img := Image.create(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
	var base := Image.create(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
	var atlas: Image = input["atlas"]
	for b in here:
		var r: Rect2i = b[0]
		var colour: Color = b[2]
		var wet := {}
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				var at: Vector2i = tiles.get(Vector2i(x, y) / TILE, Vector2i(-1, -1))
				if at.x >= 0 or at == OPEN:
					var c := colour if at == OPEN else atlas.get_pixelv(at * TILE + Vector2i(x, y) % TILE)
					img.set_pixel(x, y, c)
					if c.is_equal_approx(colour) and not (b[4] as Array).any(func(d): return d.has_point(Vector2i(x, y))):
						wet[Vector2i(x, y)] = true
		# open water has more of it beside and above or below: its colour dithered or in
		# lines with another (the far ridges under the sea) is scenery
		var lone := []
		for q in wet:
			var across: bool = wet.has(q + Vector2i(2, 0)) or wet.has(q - Vector2i(2, 0))
			var down: bool = wet.has(q + Vector2i(0, 1)) or wet.has(q - Vector2i(0, 1))
			if not (across and down):
				lone.append(q)
		for q in lone:
			wet.erase(q)
		# only stretches of water: the odd pixels of its colour in the scenery round it
		# (shading on a wall) stay as they are; and none in the box's "dry" rects (scenery
		# of the water's colour joined to it: the plant monster's shadows)
		var seen := {}
		for start in wet:
			if seen.has(start):
				continue
			var part: Array[Vector2i] = [start]
			seen[start] = true
			var i := 0
			while i < part.size():
				var q := part[i]
				i += 1
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var n: Vector2i = q + d
					if wet.has(n) and not seen.has(n):
						seen[n] = true
						part.append(n)
			if part.size() < MIN_WATER:
				continue
			# nor a narrow upright strip of it: a door's bars (level 2 screens 2 and 3),
			# not a window
			var left := part[0].x
			var right := part[0].x
			for q in part:
				left = mini(left, q.x)
				right = maxi(right, q.x)
			if right - left < MIN_WIDE:
				continue
			for q in part:
				img.set_pixelv(q, MARK)
				base.set_pixelv(q, Color(colour, {"surface": 1.0, "night": 0.85, "puddle": 0.78}.get(b[3],
					POOL_ALPHA if b[5] else 0.5)))
		# a pool: the C64's spray, its colour in specks just over the surface, goes
		if b[5]:
			for y in range(r.position.y, r.end.y):
				for x in range(r.position.x, r.end.x):
					if not img.get_pixel(x, y).is_equal_approx(colour):
						continue
					for d in range(1, 9):
						if y + d < SIZE.y and img.get_pixel(x, y + d) == MARK:
							img.set_pixel(x, y, HIDE)
							break
	# and a fat pixel round them, where the water's smoothed edge reaches (the frames,
	# drawn over it, cover the fish there)
	var wet := Image.create(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
	for y in SIZE.y:
		for x in SIZE.x:
			if img.get_pixel(x, y) == MARK:
				wet.fill_rect(Rect2i(x - 2, y - 1, 5, 3).intersection(Rect2i(Vector2i.ZERO, SIZE)), MARK)
	return [input["now"], img, wet, base]


## Is a point (in the parent's coordinates) inside this screen's deep water (a box of
## water.json of kind deep: the sea, a cave's pool), dark far water included? Blasts:
## creatures dying there go in bubbles.
func in_sea(p: Vector2) -> bool:
	if not visible or _mask_image == null:
		return false
	var q := Vector2i((p - position).floor())
	for b in _here:
		if b[3] != "deep" or not (b[0] as Rect2i).has_point(q):
			continue
		# water round it: open water (MARK) or the water's colour in the scenery (the far
		# water in lines), not a box that only holds dry cave
		for dy in range(-20, 21, 4):
			for dx in range(-20, 21, 4):
				var r := q + Vector2i(dx, dy)
				if Rect2i(Vector2i.ZERO, SIZE).has_point(r):
					var c := _mask_image.get_pixelv(r)
					if c == MARK or c.is_equal_approx(b[2]):
						return true
	return false


## The sea seen through this screen's windows (water pixels Color(1, 0, 1)), or null
## when there is none showing. Debris keeps the fires' smoke off it.
func mask() -> Texture2D:
	return _mask if visible and _mask_image != null else null


## Is a point (in the parent's coordinates) on a window's water, or within `reach`
## pixels of it? Headbutted there the glass cracks (Debris).
func is_window(p: Vector2, reach := 0) -> bool:
	if not visible or _mask_image == null:
		return false
	var at := Vector2i(p - position)
	for dy in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var q := at + Vector2i(dx, dy)
			if Rect2i(Vector2i.ZERO, SIZE).has_point(q) and _mask_image.get_pixelv(q) == MARK:
				return true
	return false


## What lives on this screen: the same every time it is shown.
func _populate(img: Image, screen: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242 + screen
	_fish.clear()
	_bubbles.clear()
	_weed.clear()
	_specks.clear()
	var top := SIZE.y
	var bottom := 0
	var deep := _here.filter(func(b): return b[3] == "deep")
	if deep.is_empty():
		return                                      # surface water: nothing swims in sight
	for b in deep:
		top = mini(top, (b[0] as Rect2i).position.y)
		bottom = maxi(bottom, (b[0] as Rect2i).end.y)
	# fish swim right across the screen and only show through the water
	for k in rng.randi_range(5, 8):
		var kind: String = ["small", "small", "small", "medium", "medium", "big"][rng.randi() % 6]
		var far := kind == "big" or rng.randf() < 0.3
		_fish.append([rng.randf_range(top + 3, bottom - 6),
			rng.randf_range(0.12, 0.35) * (1 if rng.randf() < 0.5 else -1) * (0.5 if far else 1.0),
			rng.randf() * TAU, kind,
			FISH_COLOURS[0] if far else FISH_COLOURS[rng.randi_range(1, 3)],
			rng.randf_range(0, 600), rng.randi_range(1, 5) if kind == "small" else 1])
	for b in deep:
		var r: Rect2i = b[0]
		for k in maxi(1, r.size.x / 50):
			_bubbles.append([rng.randf_range(r.position.x + 2, r.end.x - 2), r.end.y,
				r.position.y, rng.randf() * TAU, rng.randf_range(0.25, 0.5)])
		for k in r.size.x * r.size.y / 120:
			_specks.append([rng.randf_range(r.position.x, r.end.x), rng.randf_range(r.position.y, r.end.y),
				rng.randf() * TAU])
		if b[1]:                                    # the seabed: weed
			var x := r.position.x + rng.randi_range(0, 4)
			while x < r.end.x:
				_weed.append([Vector2(x, r.end.y), rng.randf_range(0.25, 0.7) * r.size.y,
					rng.randf() * TAU, WEED_COLOURS[rng.randi() % WEED_COLOURS.size()]])
				x += rng.randi_range(3, 9)


func _draw() -> void:
	draw_texture(_wet, Vector2.ZERO)


func _draw_life() -> void:
	if Arcs.md_capture:
		return                                      # (md: the Mega Drive draws its own)
	var t := _clock / 50.0
	for s in _specks:                               # drifting specks
		var p := Vector2(fposmod(s[0] + t * 1.5 + sin(t * 0.4 + s[2]) * 3, SIZE.x),
			fposmod(s[1] + sin(t * 0.3 + s[2] * 2) * 4 - t * 0.6, SIZE.y)).floor()
		_life.draw_rect(Rect2(p, Vector2.ONE), Color(0.6, 0.75, 0.9, 0.25 + 0.15 * sin(t + s[2])))
	for w in _weed:                                 # weed swaying with the current
		var base: Vector2 = w[0]
		var h: float = w[1]
		var p := base
		for k in int(h):
			var f := k / h
			p = base + Vector2(sin(t * 0.9 + w[2] - f * 1.6) * f * f * h * 0.35, -k)
			var c: Color = w[3] if k % 5 != 2 else (w[3] as Color).lightened(0.25)
			_life.draw_rect(Rect2(p.floor(), Vector2.ONE), c)
			if k % 4 == 1 and f > 0.2:                  # leaves
				var side := 1.0 if k % 8 == 1 else -1.0
				_life.draw_rect(Rect2(p.floor() + Vector2(side, 0), Vector2.ONE), c)
	for w in _sway:                                 # the seabed weed outside, swaying
		var top: Vector2i = w[0]
		for e in w[1]:
			var q: Vector2i = e[0]
			var h: float = e[1]
			var gx := top.x + q.x
			var clump := float(gx / 5)                  # a clump every few pixels: its own beat
			var bend := sin(t * 1.15 + clump * 1.7 - h * 1.4) * 2.4 + sin(t * 0.43 + clump * 0.6) * 1.1
			var dx := roundf(bend * pow(h, 1.5) * 1.6)
			var c: Color = e[3]
			if e[2]:                                    # tips catch a little green
				c = Color(0.1, 0.24, 0.12)
			elif h > 0.25 and (q.x + q.y) % 3 == 0:
				c = Color(0.04, 0.11, 0.06)
			_life.draw_rect(Rect2(Vector2(gx + dx, top.y + q.y), Vector2.ONE), c)
	for f in _fish:
		var kind: String = f[3]
		var shape: Array = FISH[kind]
		var w: int = (shape[0] as String).length()
		var speed: float = f[1]
		var span := SIZE.x + w * 2 + 40
		for n in int(f[6]):                         # a school swims together
			var x := fposmod(f[5] + _clock * absf(speed) + n * 9, span) - w - 20
			if speed < 0:
				x = SIZE.x - x - w
			var y: float = f[0] + sin(t * 0.8 + f[2] + n) * 2.5 + (n % 2) * 4 - n
			_draw_fish(Vector2(x, y).floor(), shape, speed < 0, f[4])
	for b in _bubbles:                              # bubbles rising and wobbling
		var rise: float = b[1] - b[2]
		for n in 3:
			var h := fposmod(_clock * b[4] + n * rise / 3 + b[3] * 20, rise)
			var p := Vector2(b[0] + sin(t * 3 + b[3] + n) * 1.5, b[1] - h).floor()
			var c := Color(0.75, 0.88, 1.0, 0.7 * (0.4 + 0.6 * h / rise))
			if (n + int(b[3] * 3)) % 3 == 0:            # a bigger one: a ring
				_life.draw_rect(Rect2(p + Vector2(-1, 0), Vector2(1, 1)), c)
				_life.draw_rect(Rect2(p + Vector2(1, 0), Vector2(1, 1)), c)
				_life.draw_rect(Rect2(p + Vector2(0, -1), Vector2(1, 1)), c)
				_life.draw_rect(Rect2(p + Vector2(0, 1), Vector2(1, 1)), c)
			else:
				_life.draw_rect(Rect2(p, Vector2.ONE), c)


func _draw_fish(at: Vector2, shape: Array, left: bool, colours: Array) -> void:
	var w: int = (shape[0] as String).length()
	for row in shape.size():
		var line: String = shape[row]
		for col in w:
			var ch := line[col]
			if ch == ".":
				continue
			var c: Color = colours[1] if ch == "o" else colours[0]
			if ch == "e":
				c = Color(0.05, 0.05, 0.1)
			var x := w - 1 - col if left else col
			_life.draw_rect(Rect2(at + Vector2(x, row), Vector2.ONE), c)
