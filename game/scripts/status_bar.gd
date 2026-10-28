class_name StatusBar
extends Node2D
## The status bar (character rows 0-4), drawn from the game's own screen codes, colours and
## charset in the level's memory image, and updated by ports of the C64 routines:
## energy meters and portraits ($C0FE, level 1), score counter ($1731), ammo / power
## counters ($B5B4) and the meter under the eyes ($C239). Above the raster split the
## multicolour registers are 0, 9 and 8.

const COLS := 40
const ROWS := 5
const SCREEN := 0x0400
const COLOURS := 0x04C8          # copied to $D800 at start-up ($289B)
const CHARSET := 0x2000
const BACKGROUND := [0, 9, 8]
## B5 0E D5 14 F0 5D: LDA $0E,X / CMP $14,X / BEQ: start of the energy routine (+2)
const SIGNATURE := [0xB5, 0x0E, 0xD5, 0x14, 0xF0, 0x5D]

var mem: Memory
var player: Player
var screen := PackedByteArray()
var colours := PackedByteArray()
var shown_energy := [0, 0]       # $14 / $15
var portrait := [0, 0]           # $B1 / $B2: bit 7 = can't swap to; low bits flash count
var shown_score := 0             # $11-$13
var meter := -1                  # $16
var clock := 0
## Messages in the eyes box ($A1BC): $13C0 counts down every 10 frames, the message
## ($13C1, an offset into the table at $86DC in level 1) shows on odd counts, the eyes on
## even ones. Each entry: colour, then 3 rows of 8 screen codes.
const MESSAGE_CELLS := [0x10, 0x38, 0x60]
const SECURITY_BREACHED := 0x19
const SECURITY_ACTIVE := 0x32
const MASTER_ACTIVE := 0x4B
var message_count := 0           # $13C0
var message := 0                 # $13C1
var _message_time := 0           # $13BD
var _messages := 0
var _routine := 0
var _cells: Array[Sprite2D] = []
var _textures := {}


func setup(memory: Memory, the_player: Player) -> void:
	mem = memory
	player = the_player
	# above the raster split the sprites belong to the status bar: the game's own sprites
	# go behind it (a player riding a lift to the top is hidden but for the feet)
	z_index = 2                     # over the sprites (1) and the scenery's foreground (0)
	var back := ColorRect.new()
	back.color = Color.BLACK
	back.size = Vector2(COLS * 8, ROWS * 8)
	back.show_behind_parent = true
	add_child(back)
	screen = mem.bytes.slice(SCREEN, SCREEN + COLS * ROWS)
	colours = mem.bytes.slice(COLOURS, COLOURS + COLS * ROWS)
	_routine = _find(SIGNATURE) - 2
	# $A1E3: LDA table,X / STA $2D, then rows from table+1, +9, +$11
	_messages = _find([0xBD, -1, -1, 0x85, 0x2D, 0xA0, 0x00, 0xA5, 0x2D, 0x99, 0x10, 0xD8])
	_messages = mem.word(_messages + 1)
	shown_energy = [player.energy[0], player.energy[1]]
	# the portraits' own characters and colours, kept to put back after a flash (the game
	# fills these at start-up from the screen)
	for x in 2:
		var cells := _table(0xB0) if x == 0 else _table(0xEE)
		var chars := _table(0xC6) if x == 0 else _table(0x104)
		var cols := _table(0xCC) if x == 0 else _table(0x10A)
		for i in 0x1C:
			var cell := mem.byte(cells + i)
			mem.put(chars + i, screen[cell])
			mem.put(cols + i, colours[cell])
	for i in COLS * ROWS:
		var s := Sprite2D.new()
		s.centered = false
		s.position = Vector2((i % COLS) * 8, (i / COLS) * 8)
		add_child(s)
		_cells.append(s)
	for i in COLS * ROWS:
		_draw_cell(i)
	_counters()
	_v2_setup()


func _find(pattern: Array) -> int:
	var b := mem.bytes
	var first: int = pattern[0]
	var at := b.find(first)
	while at >= 0:
		var ok := true
		for k in pattern.size():
			if pattern[k] >= 0 and b[at + k] != pattern[k]:
				ok = false
				break
		if ok:
			return at
		at = b.find(first, at + 1)
	return -1


## Operand (word) of the instruction at `offset` bytes into the energy routine.
func _table(offset: int) -> int:
	return mem.word(_routine + offset + 1)


func tick() -> void:
	clock += 1
	_energy()
	_score()
	_counters()
	_meter()
	_colour_cycles()
	_message()
	_v2_tick()


# --- v2: extras drawn over the bar (off with F6, like the rest of v2) ---

## The boxes round the two counters: the gun's ammo on the left, the power punch's on the
## right. The one in use gets a pulsing frame on its border and a glow inside.
const WEAPON_PANELS := [Rect2(6, 22, 20, 10), Rect2(294, 22, 20, 10)]
var _v2_over := Node2D.new()
var _v2_glow := Node2D.new()


## The two portraits: where they are, the middle of each face for its lighting, and
## their eyes (pixels of the bar) for blinking.
## Each eye: the white of it, and the iris inside (the iris moves when the face glances).
const FACES := [
	{"box": Rect2i(40, 0, 40, 32), "middle": Vector2(58, 13), "iris": Color(0.28, 0.33, 0.43),
		"white": Color(0.56, 0.48, 0.41), "skin": [Rect2i(56, 13, 2, 1), Rect2i(49, 14, 11, 1), Rect2i(62, 14, 11, 1),
			Rect2i(54, 15, 6, 1), Rect2i(58, 16, 2, 1), Rect2i(64, 15, 4, 1)],   # the dark lines under her eyes
		"eyes": [[Rect2i(50, 12, 6, 2), Rect2i(52, 12, 2, 2)], [Rect2i(64, 12, 6, 2), Rect2i(66, 12, 2, 2)]]},
	{"box": Rect2i(232, 0, 48, 32), "middle": Vector2(260, 13), "iris": Color(0.36, 0.26, 0.16),
		"white": Color(0.66, 0.58, 0.48),
		"eyes": [[Rect2i(250, 12, 6, 2), Rect2i(252, 12, 2, 2)], [Rect2i(265, 12, 6, 2), Rect2i(267, 12, 2, 2)]]},
]
## The monster between the meters: its two green pupils.
const MONSTER_EYES := [Rect2i(144, 14, 5, 2), Rect2i(171, 14, 5, 2)]
var _glance := [0, 0]           # where each face is looking: -1, 0, 1
var _glance_time := [60, 200]
const SKIN := Color8(0x6F, 0x4F, 0x25)
var _face_views: Array[Sprite2D] = []
var _face_keys := [PackedByteArray(), PackedByteArray()]
var _blink := [0, 0]            # frames left of a blink
var _next_blink := [90, 150]    # frames to the next one
var _hurt := [0, 0]             # frames left of a flinch
var _last_energy := [-1, -1]
var _face_normal := [PackedByteArray(), PackedByteArray()]   # the portrait when not flashing
var _sparks := []               # off the hammer: [position, velocity, age]
var _steam := []                # off the hammer: [position, velocity, age]


## v2: the bar in brass and glass (like a 16-bit game's panels): its browns a polished
## gold, each shape bevelled (lit along its top and left, shaded along its bottom and
## right, so the dotted lines read as rivets), the energy meters' green rounded glass
## tubes with a highlight along the top. The portraits and the monster keep their own.
var _bar_img: Image
var _bar_dirty := false
var _brass := Sprite2D.new()
const BRASS_SHADER := """
shader_type canvas_item;
uniform vec4 olive : source_color;
uniform vec4 brown : source_color;
uniform vec4 green : source_color;
uniform vec4 keep_a;        // rects (x, y, w, h) left as they are: the monster
uniform vec4 keep_b;
uniform vec4 keep_c;

vec4 at(sampler2D t, ivec2 p) { return texelFetch(t, clamp(p, ivec2(0), ivec2(319, 39)), 0); }
bool same(vec4 a, vec4 b) { return distance(a.rgb, b.rgb) < 0.02 && b.a > 0.5; }
bool brass(vec4 c) { return same(c, olive) || same(c, brown); }
bool inside(vec2 p, vec4 r) { return p.x >= r.x && p.y >= r.y && p.x < r.x + r.z && p.y < r.y + r.w; }

vec3 gold(float v) {
	vec3 k[7] = vec3[](vec3(0.16, 0.09, 0.02), vec3(0.32, 0.19, 0.05), vec3(0.52, 0.32, 0.08),
		vec3(0.72, 0.48, 0.13), vec3(0.88, 0.64, 0.2), vec3(0.97, 0.82, 0.42), vec3(1.0, 0.95, 0.75));
	float s = clamp(v, 0.0, 1.0) * 6.0;
	int i = int(min(floor(s), 5.0));
	return mix(k[i], k[i + 1], s - float(i));
}

void fragment() {
	ivec2 p = ivec2(floor(UV * vec2(320.0, 40.0)));
	vec4 e = at(TEXTURE, p);
	vec2 q = vec2(p);
	COLOR = vec4(0.0);
	if (inside(q, keep_a) || inside(q, keep_b) || inside(q, keep_c)) {
	} else if (brass(e)) {
		float v = same(e, brown) ? 0.55 : 0.4;
		// the bevel: how near its edges are, each side
		for (int k = 1; k <= 2; k++) {
			float f = k == 1 ? 1.0 : 0.5;
			if (!brass(at(TEXTURE, p - ivec2(0, k)))) v += 0.3 * f;
			if (!brass(at(TEXTURE, p - ivec2(k, 0)))) v += 0.12 * f;
			if (!brass(at(TEXTURE, p + ivec2(0, k)))) v -= 0.28 * f;
			if (!brass(at(TEXTURE, p + ivec2(k, 0)))) v -= 0.12 * f;
		}
		v = round(v * 6.0) / 6.0;
		COLOR = vec4(gold(v), 1.0);
	} else if (same(e, green)) {
		// a glass tube: how far through it from top to bottom
		float u = 0.0, d = 0.0;
		for (int k = 1; k <= 4; k++) {
			if (u == float(k - 1) && same(at(TEXTURE, p - ivec2(0, k)), green)) u += 1.0;
			if (d == float(k - 1) && same(at(TEXTURE, p + ivec2(0, k)), green)) d += 1.0;
		}
		float t = (u + 0.5) / (u + d + 1.0);
		vec3 c = mix(green.rgb * 1.5, green.rgb * 0.45, t);
		if (u == 0.0) c = mix(c, vec3(0.9, 1.0, 0.9), 0.5);          // the highlight along its top
		COLOR = vec4(clamp(c, 0.0, 1.0), 1.0);
	}
}
"""


func _v2_setup() -> void:
	_bar_img = Image.create_empty(COLS * 8, ROWS * 8, false, Image.FORMAT_RGBA8)
	for i in COLS * ROWS:
		_draw_cell(i)
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = BRASS_SHADER
	var pal := C64Sprites.PALETTE
	m.set_shader_parameter("olive", pal[9])
	m.set_shader_parameter("brown", pal[8])
	m.set_shader_parameter("green", pal[5])
	m.set_shader_parameter("keep_a", Vector4(126, 0, 68, 32))       # the monster
	m.set_shader_parameter("keep_b", Vector4(FACES[0].box.position.x, 0, FACES[0].box.size.x, 32))
	m.set_shader_parameter("keep_c", Vector4(FACES[1].box.position.x, 0, FACES[1].box.size.x, 32))
	_brass.material = m
	_brass.centered = false
	_brass.texture = ImageTexture.create_from_image(_bar_img)
	add_child(_brass)
	for x in 2:
		var v := Sprite2D.new()
		v.centered = false
		v.position = Vector2(FACES[x].box.position)
		add_child(v)
		_face_views.append(v)
	_v2_over.draw.connect(_v2_draw)
	add_child(_v2_over)
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_v2_glow.material = add
	_v2_glow.draw.connect(_v2_draw_glow)
	add_child(_v2_glow)


func _v2_tick() -> void:
	_brass.visible = Smooth.enabled
	if _bar_dirty:
		_bar_dirty = false
		(_brass.texture as ImageTexture).update(_bar_img)
	_v2_over.visible = Smooth.enabled
	_v2_glow.visible = Smooth.enabled
	for x in 2:
		_face_views[x].visible = Smooth.enabled
		var key := _face_key(x)
		if _face_normal[x].is_empty():
			_face_normal[x] = key
		if key != _face_keys[x]:
			_face_keys[x] = key
			_face_views[x].texture = ImageTexture.create_from_image(_face_image(x))
		_blink[x] = maxi(0, _blink[x] - 1)
		_next_blink[x] -= 1
		if _next_blink[x] <= 0:
			_blink[x] = 6
			_next_blink[x] = randi_range(120, 260) if randf() > 0.15 else 14   # now and then twice
		_glance_time[x] -= 1
		if _glance_time[x] <= 0:
			_glance[x] = [-1, 1, 0, 0][randi() % 4]
			_glance_time[x] = randi_range(50, 160)
		var e: int = player.energy[1 - x] if player else 0     # left face is Metalisis (1)
		if _last_energy[x] >= 0 and e < _last_energy[x]:
			_hurt[x] = 10
		_last_energy[x] = e
		_hurt[x] = maxi(0, _hurt[x] - 1)
		_face_views[x].position = Vector2(FACES[x].box.position) + 			(Vector2(1 if _hurt[x] % 4 < 2 else -1, 0) if _hurt[x] > 0 else Vector2.ZERO)
	_v2_over.queue_redraw()
	_v2_glow.queue_redraw()


## What the portrait's cells hold now (it flashes when the other character can be called).
func _face_key(x: int) -> PackedByteArray:
	var r: Rect2i = FACES[x].box
	var key := PackedByteArray()
	for row in range(r.position.y / 8, r.end.y / 8):
		for col in range(r.position.x / 8, r.end.x / 8):
			key.append(screen[row * COLS + col])
			key.append(colours[row * COLS + col])
	return key


## The portrait with more to it: the checker dithering blended into in-between colours,
## and the face lit from the upper left like something round, a little more contrast.
func _face_image(x: int) -> Image:
	var r: Rect2i = FACES[x].box
	var img := Image.create_empty(r.size.x, r.size.y, false, Image.FORMAT_RGBA8)
	for row in range(r.position.y / 8, r.end.y / 8):
		for col in range(r.position.x / 8, r.end.x / 8):
			var cell := row * COLS + col
			img.blit_rect(_char_image(screen[cell], colours[cell] & 15), Rect2i(0, 0, 8, 8),
				Vector2i(col * 8, row * 8) - r.position)
	_shade_face(img, FACES[x].middle - Vector2(r.position))
	# the old dark eye pixels round the new eyes: filled with the nearest skin
	if _face_normal[x].is_empty() or _face_key(x) == _face_normal[x]:
		for p: Rect2i in FACES[x].get("skin", []):
			for py in range(p.position.y, p.end.y):
				for px in range(p.position.x, p.end.x):
					var lx := px - r.position.x
					var ly := py - r.position.y
					for d in [1, -1, 2, -2, 3, 4]:
						if ly + d < 0 or ly + d >= r.size.y:
							continue
						var c := img.get_pixel(lx, ly + d)
						if c.get_luminance() > 0.16 and py + d not in [12, 13]:
							img.set_pixel(lx, ly, c)
							break
	return img


## Dark to light: the warm ramp the skin is painted in, lit from the upper left.
const SKIN_RAMP := [Color8(0x1c, 0x0e, 0x0a), Color8(0x3a, 0x1e, 0x14), Color8(0x5c, 0x32, 0x20),
	Color8(0x80, 0x4a, 0x30), Color8(0xa2, 0x66, 0x44), Color8(0xc2, 0x86, 0x5e),
	Color8(0xdc, 0xa8, 0x80), Color8(0xf2, 0xd2, 0xae)]


## The portrait shaded like a painted one: the C64's dithering blended away, its light
## and dark read as the face's form (smoothed into a height, lit from the upper left like
## something round), the skin painted in the warm ramp from deep shadow to a highlight
## on the forehead, nose and cheekbones, the rest (hair, clothes) shaded in its own colour.
func _shade_face(img: Image, mid: Vector2) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var backdrop := [C64Sprites.PALETTE[6], C64Sprites.PALETTE[5]]
	var lum := PackedFloat32Array()
	lum.resize(w * h)
	var kind := PackedByteArray()          # 0 none / backdrop, 1 skin, 2 other
	kind.resize(w * h)
	for y in h:
		for xx in w:
			var c := img.get_pixel(xx, y)
			var k := 0
			if c.get_luminance() >= 0.04 and c not in backdrop:
				k = 1 if c.r > c.g and c.g >= c.b * 0.9 and c.r > 0.25 else 2
			kind[y * w + xx] = k
			lum[y * w + xx] = c.get_luminance()
	# black inside the face (mostly skin round it) is its deepest shadow, not a hole
	var deep := []
	for y in range(1, h - 1):
		for xx in range(1, w - 1):
			if kind[y * w + xx] != 0 or img.get_pixel(xx, y) in backdrop:
				continue
			var n := 0
			for dy in [-1, 0, 1]:
				for dx in [-1, 0, 1]:
					n += 1 if kind[(y + dy) * w + xx + dx] == 1 else 0
			if n >= 4:
				deep.append(y * w + xx)
	for i in deep:
		kind[i] = 1
	# the form: the light and dark smoothed (twice over 3x3) - the dithering goes too
	var soft := lum
	for k in 2:
		var next := PackedFloat32Array()
		next.resize(w * h)
		for y in h:
			for xx in w:
				var sum := 0.0
				var n := 0.0
				for dy in [-1, 0, 1]:
					for dx in [-1, 0, 1]:
						var qx: int = clampi(xx + dx, 0, w - 1)
						var qy: int = clampi(y + dy, 0, h - 1)
						if kind[qy * w + qx] != 0:
							sum += soft[qy * w + qx]
							n += 1.0
				next[y * w + xx] = sum / n if n > 0 else soft[y * w + xx]
		soft = next
	for y in h:
		for xx in w:
			var k := kind[y * w + xx]
			if k == 0:
				continue
			var at := func(dx: int, dy: int) -> float:
				return soft[clampi(y + dy, 0, h - 1) * w + clampi(xx + dx, 0, w - 1)]
			# lit from the upper left: brighter where the form rises that way
			var slope: float = (at.call(1, 1) - at.call(-1, -1)) * 2.2
			var d := (Vector2(xx, y) - mid) / Vector2(w * 0.5, h * 0.55)
			var round_light := 0.18 * (1.0 - d.length()) - 0.1 * (d.x + d.y)
			var v: float = soft[y * w + xx] * 1.5 - 0.12 + round_light - slope
			v = 0.6 * v + 0.4 * lum[y * w + xx] * 1.5     # keep the C64's own lines
			if k == 1:
				img.set_pixel(xx, y, SKIN_RAMP[clampi(roundi(v * 7.0), 0, 7)])
			else:
				var c := img.get_pixel(xx, y)
				var l: float = clampf(v, 0.08, 1.0) / maxf(c.get_luminance(), 0.05)
				l = clampf(l, 0.55, 1.6)
				img.set_pixel(xx, y, Color(clampf(c.r * l, 0, 1), clampf(c.g * l, 0, 1), clampf(c.b * l, 0, 1)))


func _v2_draw() -> void:
	_monster()
	_flame()
	_hammer()
	for x in 2:
		var at := Vector2(_face_views[x].position) - Vector2(FACES[x].box.position)
		if _face_keys[x] != _face_normal[x]:
			continue                     # flashing: the portrait shows no face
		for eye in FACES[x].eyes:
			var w: Rect2i = eye[0]
			var o := Vector2(w.position) + at
			var lash := Color(0.16, 0.09, 0.05)
			if _blink[x] > 0 and _blink[x] not in [1, 6] and w.size.y == 1:
				_v2_over.draw_rect(Rect2(o, Vector2(w.size.x, 1)), lash)   # a slit shut: just lashes
				continue
			if _blink[x] > 0 and _blink[x] not in [1, 6]:
				# shut: lid over both rows, the lashes along the bottom
				_v2_over.draw_rect(Rect2(o + Vector2(0, -1), Vector2(w.size.x, 2)), SKIN)
				_v2_over.draw_rect(Rect2(o + Vector2(1, 1), Vector2(w.size.x - 2, 1)), lash)
				continue
			var half: bool = _blink[x] > 0
			var white: Color = FACES[x].white
			if w.size.y == 1:
				# a narrow slit of an eye under a heavy lid
				_v2_over.draw_rect(Rect2(o + Vector2(0, -1), Vector2(w.size.x, 1)), lash)
				if half:
					_v2_over.draw_rect(Rect2(o, Vector2(w.size.x, 1)), lash)
					continue
				_v2_over.draw_rect(Rect2(o + Vector2(1, 0), Vector2(w.size.x - 2, 1)), white)
				var slit := Rect2(Vector2(eye[1].position) + at + Vector2(_glance[x], 0), Vector2(eye[1].size))
				_v2_over.draw_rect(slit, FACES[x].iris)
				continue
			# the white: rounded, the top row shorter than the bottom one
			if not half:
				_v2_over.draw_rect(Rect2(o + Vector2(1, 0), Vector2(w.size.x - 2, 1)), white)
			_v2_over.draw_rect(Rect2(o + Vector2(0, 1), Vector2(w.size.x, 1)), white.darkened(0.12))
			var iris := Rect2(Vector2(eye[1].position) + at + Vector2(_glance[x], 0), Vector2(eye[1].size))
			if half:
				iris = Rect2(iris.position + Vector2(0, 1), Vector2(iris.size.x, 1))
			_v2_over.draw_rect(iris, FACES[x].iris)
			_v2_over.draw_rect(Rect2(iris.end - Vector2.ONE, Vector2.ONE), Color(0.04, 0.03, 0.03))   # pupil
			if not half:
				_v2_over.draw_rect(Rect2(iris.position, Vector2.ONE), Color(1, 1, 1, 0.55))         # glint
			# upper lid and lashes, lower when half shut
			_v2_over.draw_rect(Rect2(o + Vector2(0, 0 if half else -1), Vector2(w.size.x, 1)), lash)
		if _hurt[x] > 0:
			var box: Rect2i = FACES[x].box
			_v2_over.draw_rect(Rect2(Vector2(box.position) + at, Vector2(box.size)),
				Color(1, 0.15, 0.1, 0.25 * _hurt[x] / 10.0))
	var w: int = player.weapon if player else 0
	if w == 0:
		return
	var on: Rect2 = WEAPON_PANELS[w - 1]
	var pulse := 0.5 + 0.5 * sin(clock * 0.15)
	var c := C64Sprites.PALETTE[7].lerp(Color.WHITE, pulse)
	_v2_over.draw_rect(Rect2(on.position, Vector2(on.size.x, 1)), c)
	_v2_over.draw_rect(Rect2(on.position + Vector2(0, on.size.y - 1), Vector2(on.size.x, 1)), c)
	_v2_over.draw_rect(Rect2(on.position, Vector2(1, on.size.y)), c)
	_v2_over.draw_rect(Rect2(on.position + Vector2(on.size.x - 1, 0), Vector2(1, on.size.y)), c)


## The flame on the gun's panel: drawn fresh each frame, swaying and flickering, white
## at the heart and red at the tips. Brighter while the gun is in use.
const FLAME := Rect2i(9, 0, 15, 18)
## The hammer's head on the power punch's panel: it glows hot, a glint runs across it and
## now and then a spark flies off.
const HAMMER_HEAD := Rect2i(9, 4, 15, 8)


func _flame() -> void:
	_v2_over.draw_rect(Rect2(FLAME), Color.BLACK)
	var base := Vector2(16.5, 17)
	var tall := 15.0 + 1.5 * sin(clock * 0.31) + randf() * 1.2
	for row in int(tall):
		var t := row / tall
		var sway := sin(clock * 0.17 + t * 3.0) * t * 1.6
		# a teardrop: round at the bottom, licking up to a point
		var half := 5.5 * sqrt(1.0 - t) * minf(1.0, 0.45 + t * 3.0) * (0.85 + 0.3 * randf())
		var cx := base.x + sway
		var y := base.y - row
		for x in range(int(cx - half), int(cx + half) + 1):
			var d := absf(x + 0.5 - cx) / maxf(half, 0.5)
			var c: Color
			if d < 0.35 and t < 0.55:
				c = Color(1, 1, 0.85)
			elif d < 0.7 and t < 0.8:
				c = Color(1, 0.85, 0.3)
			elif t < 0.85:
				c = Color(1, 0.5, 0.12)
			else:
				c = Color(0.85, 0.2, 0.08)
			_v2_over.draw_rect(Rect2(x + FLAME.position.x - 9 + 0.0, y, 1, 1), c)


func _hammer() -> void:
	var on := player != null and player.weapon == 2
	var t := clock % 120
	if t < 12:                                           # a glint sliding across the head
		var gx := HAMMER_HEAD.position.x + 288 + t * 1.4
		for k in 3:
			_v2_over.draw_rect(Rect2(gx + k, HAMMER_HEAD.position.y + 5 - k * 2, 1, 2), Color(1, 1, 1, 0.75))
	if randf() < (0.08 if on else 0.02):
		_sparks.append([Vector2(288 + randf_range(10, 22), 4), Vector2(randf_range(-0.5, 0.5), -randf_range(0.6, 1.2)), 0])
	var keep := []
	for sp in _sparks:
		sp[2] += 1
		sp[1].y += 0.08
		sp[0] += sp[1]
		if sp[2] < 18 and sp[0].y < 22:
			_v2_over.draw_rect(Rect2(sp[0].round(), Vector2.ONE), Color(1, 0.7 - sp[2] * 0.03, 0.2))
			keep.append(sp)
	_sparks = keep
	# steam curling off the hot head, out to the sides and up
	if clock % 5 == 0:
		var side := -1.0 if randf() < 0.5 else 1.0
		_steam.append([Vector2(288 + 16 + side * 7, randf_range(5, 9)),
			Vector2(side * randf_range(0.12, 0.3), -randf_range(0.08, 0.2)), 0])
	keep = []
	for st in _steam:
		st[2] += 1
		st[0] += st[1] + Vector2(sin(st[2] * 0.3) * 0.08, 0)
		if st[2] < 40:
			var size := 1.0 + floorf(st[2] / 14.0)
			_v2_over.draw_rect(Rect2(st[0].round(), Vector2(size, size)),
				Color(0.88, 0.9, 0.92, 0.45 * (1.0 - st[2] / 40.0)))
			keep.append(st)
	_steam = keep


## Where the monster's pupils are now: drawn towards the player.
func _monster_look() -> Vector2:
	if player == null:
		return Vector2.ZERO
	return Vector2(clampf(roundf((player.x - 280 - 160) / 70.0), -1, 1),
		clampf(roundf((player.y - 51 - 100) / 50.0), -1, 1))


## Its colour: green, turning red as the danger meter under it fills.
func _monster_colour() -> Color:
	var d := clampf(float(player.danger if player else 0) / 0x30, 0, 1)
	return Color(0.55, 1.0, 0.45).lerp(Color(1.0, 0.25, 0.15), d)


func _monster() -> void:
	var look := _monster_look()
	var c := _monster_colour()
	for e in MONSTER_EYES:
		_v2_over.draw_rect(Rect2(Vector2(e.position) - Vector2(2, 1), Vector2(e.size) + Vector2(4, 2)), Color.BLACK)
		var p := Rect2(Vector2(e.position) + look, Vector2(e.size))
		_v2_over.draw_rect(p, c.darkened(0.3))
		_v2_over.draw_rect(p.grow_individual(-1, 0, -1, -1), c)
		_v2_over.draw_rect(Rect2(p.position + Vector2(1, 0), Vector2.ONE), Color(1, 1, 0.85))


func _v2_draw_glow() -> void:
	var throb := 0.6 + 0.4 * sin(clock * 0.09)
	var c := _monster_colour()
	for e in MONSTER_EYES:
		var p := Rect2(Vector2(e.position) + _monster_look(), Vector2(e.size))
		for g in [3, 2, 1]:
			_v2_glow.draw_rect(p.grow(g), Color(c, 0.07 * throb))
	var w: int = player.weapon if player else 0
	# the flame lights its panel; the hammer's head glows hot
	var fl := 0.8 + 0.2 * randf()
	for g in [6, 4, 2]:
		_v2_glow.draw_rect(Rect2(FLAME).grow(g - 3), Color(1, 0.6, 0.2, (0.05 if w == 1 else 0.03) * fl))
	var heat := (0.5 + 0.5 * sin(clock * 0.06)) * (1.0 if w == 2 else 0.5)
	var head := Rect2(HAMMER_HEAD.position + Vector2i(288, 0), HAMMER_HEAD.size)
	for g in [3, 1, 0]:
		_v2_glow.draw_rect(head.grow(g), Color(1, 0.3, 0.08, 0.07 * heat))
	if w == 0:
		return
	var on: Rect2 = WEAPON_PANELS[w - 1]
	var pulse := 0.5 + 0.5 * sin(clock * 0.15)
	_v2_glow.draw_rect(on.grow(-1), Color(C64Sprites.PALETTE[7], 0.10 + 0.08 * pulse))


func show_message(which: int, count: int) -> void:
	message = which
	message_count = count


func _message() -> void:
	if message_count == 0 or clock - _message_time < 10:
		return
	_message_time = clock
	message_count -= 1
	var x := message if message_count & 1 else 0
	var colour := mem.byte(_messages + x)
	for i in 8:
		for r in 3:
			_put(MESSAGE_CELLS[r] + i, mem.byte(_messages + 1 + r * 8 + x + i), colour)


func _put(cell: int, code: int, colour: int = -1) -> void:
	if cell < 0 or cell >= COLS * ROWS:
		return
	var changed := screen[cell] != code
	screen[cell] = code
	if colour >= 0 and colours[cell] != colour:
		colours[cell] = colour
		changed = true
	if changed:
		_draw_cell(cell)


func _colour(cell: int, colour: int) -> void:
	if colours[cell] != colour:
		colours[cell] = colour
		_draw_cell(cell)


func _draw_cell(i: int) -> void:
	var key := screen[i] | (colours[i] & 15) << 8
	if not _textures.has(key):
		_textures[key] = ImageTexture.create_from_image(_char_image(screen[i], colours[i] & 15))
	_cells[i].texture = _textures[key]
	if _bar_img:                                 # v2: the brass picture follows the bar
		_bar_img.blit_rect((_textures[key] as ImageTexture).get_image(), Rect2i(0, 0, 8, 8),
			Vector2i((i % COLS) * 8, (i / COLS) * 8))
		_bar_dirty = true


func _char_image(code: int, colour: int) -> Image:
	var img := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
	var pal := C64Sprites.PALETTE
	for y in 8:
		var bits := mem.byte(CHARSET + code * 8 + y)
		for x in 8:
			var c: Color
			if colour & 8:
				var v := (bits >> (6 - (x & 6))) & 3
				c = pal[[BACKGROUND[0], BACKGROUND[1], BACKGROUND[2], colour & 7][v]]
			else:
				c = pal[colour] if (bits >> (7 - x)) & 1 else pal[BACKGROUND[0]]
			img.set_pixel(x, y, c)
	return img


## $C0FE: each meter moves 4 towards the energy, one cell redrawn per frame; the
## portrait of a character that can be swapped to flashes.
func _energy() -> void:
	for x in [1, 0]:
		var e: int = player.energy[x]
		var s: int = shown_energy[x]
		if e != s:
			var rising := e > s
			var v: int
			if rising:
				s = mini(s + 4, e)
				v = s
			else:
				s = s - 4
				if s < 0 or s < e:
					s = e
				v = s + 4
			shown_energy[x] = s
			var level := ((v - 1) & 0xFF) >> 2
			var col := level & 7
			if col >= 4:
				col ^= 7
			var cell := col + mem.byte(_table(0x44) + (level >> 4)) + mem.byte(_table(0x48) + x)
			var code := mem.byte((_table(0x57) if rising else _table(0x5D)) + ((level >> 2) & 0x0F))
			_put(cell, code)
		if player.energy[x] >= 0x21:
			portrait[x] &= 0x7F
		else:
			portrait[x] |= 0x80
	var me: int = player.character
	if portrait[me] >= 0x82:
		portrait[me] -= 2
	if clock & 3:
		return
	for x in 2:
		var p: int = portrait[x]
		if p & 0x80:
			if p >= 0x89:
				continue
			portrait[x] = p + 1
		elif p == 0:
			continue
		else:
			portrait[x] = p - 1
		_draw_portrait(x, portrait[x] & 1 == 1)


func _draw_portrait(x: int, flash: bool) -> void:
	# portrait 0 ($B1) uses the tables read at +$B0.., portrait 1 ($B2) those at +$EE..
	var cells := _table(0xB0) if x == 0 else _table(0xEE)
	for i in range(0x1B, -1, -1):
		var cell := mem.byte(cells + i)
		if flash:
			var alt := _table(0xB3) if x == 0 else _table(0xF1)
			_put(cell, mem.byte(alt + i), 0x0E if x == 0 else 0x0D)
		else:
			var chars := _table(0xC6) if x == 0 else _table(0x104)
			var cols := _table(0xCC) if x == 0 else _table(0x10A)
			_put(cell, mem.byte(chars + i), mem.byte(cols + i))


## $1731: the shown score counts towards the real one, two points a frame.
func _score() -> void:
	for k in 2:
		if shown_score == player.score:
			break
		shown_score += 1 if player.score > shown_score else -1
	var digits := "%06d" % clampi(shown_score, 0, 999999)
	for k in 6:
		_put(0xB1 + k, digits.unicode_at(k) - 48 + 1)


## $B5B4 / $1779: two-digit counters for ammo (left) and power (right).
func _counters() -> void:
	for pair in [[0x79, player.ammo], [0x9D, player.power]]:
		var v: int = pair[1]
		_put(pair[0], v / 10 % 10 + 1)
		_put(pair[0] + 1, v % 10 + 1)


## $C239: the six-cell meter under the eyes shows $10.
func _meter() -> void:
	var v: int = player.danger
	if v == meter:
		return
	meter = v
	var y := v >> 3
	var last := 0x97 if (v >> 2) & 1 else 0x98
	for i in 6:
		var code: int
		if y == 0:
			code = last
		elif y < 0:
			code = 0x98
		else:
			code = 0x96
		_put(0x89 + i, code)
		y -= 1


## $C211 / $C267: the eyes blink and the side lamps keep their colour.
func _colour_cycles() -> void:
	if clock & 3 == 2:
		var c := ((clock & 4) >> 2) | 8
		for cell in [0x0C, 0x0D, 0x0E, 0x0F, 0x18, 0x19, 0x1A, 0x1B]:
			_colour(cell, c)
	if clock & 3 == 3:
		var c := mem.byte(_table(0x181) + (((clock & player.special) >> 2) & 3))
		for cell in [0x3A, 0x3D, 0x10, 0x11, 0x12, 0x14, 0x15, 0x16, 0x17]:
			_colour(cell, c)
