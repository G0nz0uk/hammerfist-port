class_name C64Sprites
extends RefCounted
## Sprite frames of one level (from export_sprites.py), turned into textures on demand.
## Frames are 24x21 C64 sprites: hires (1 bit per pixel) or multicolour (2 bits, double-wide
## pixels using mc0, the sprite colour and mc1). Textures are cached per frame and colour.

const SPRITES_DIR := "res://sprites/"
const SIZE := Vector2i(24, 21)
## VICE "pepto" palette, same as export_godot.py.
const PALETTE: Array[Color] = [
	Color8(0x00, 0x00, 0x00), Color8(0xFF, 0xFF, 0xFF), Color8(0x68, 0x37, 0x2B), Color8(0x70, 0xA4, 0xB2),
	Color8(0x6F, 0x3D, 0x86), Color8(0x58, 0x8D, 0x43), Color8(0x35, 0x28, 0x79), Color8(0xB8, 0xC7, 0x6F),
	Color8(0x6F, 0x4F, 0x25), Color8(0x43, 0x39, 0x00), Color8(0x9A, 0x67, 0x59), Color8(0x44, 0x44, 0x44),
	Color8(0x6C, 0x6C, 0x6C), Color8(0x9A, 0xD2, 0x84), Color8(0x6C, 0x5E, 0xB5), Color8(0x95, 0x95, 0x95),
]

var data: Dictionary
var _cache := {}


static func load_level(level_name: String) -> C64Sprites:
	var s := C64Sprites.new()
	var path := SPRITES_DIR + level_name + "/sprites.json"
	s.data = JSON.parse_string(FileAccess.get_file_as_string(path))
	return s


func player_poses() -> Array:
	return data.player_poses


## Texture for frame `n` of table "b" (player, effects) or "a" (enemy/object poses), or null if
## the frame is empty.
func texture(table: String, n: int, colour: int) -> Texture2D:
	var fine := table == "a" and Smooth.enabled
	var key := "%s%d_%d%s" % [table, n, colour, "f" if fine else ""]
	if not _cache.has(key):
		var frame = data["frames_" + table][n]
		if frame == null:
			_cache[key] = null
		else:
			var img := _render(frame, colour)
			_cache[key] = C64Sprites.texture_of(fine_pixels(img) if fine and frame.multi else img)
	return _cache[key]


## Texture for frame data that is not in the tables (e.g. a frame with a letter drawn in);
## `key` names it in the cache.
func texture_from(frame: Dictionary, colour: int, key: String) -> Texture2D:
	var fine: bool = key.begins_with("a") and Smooth.enabled and frame.multi
	key = "%s_%d%s" % [key, colour, "f" if fine else ""]
	if not _cache.has(key):
		var img := _render(frame, colour)
		_cache[key] = C64Sprites.texture_of(fine_pixels(img) if fine else img)
	return _cache[key]


## v2: a multicolour picture at the game's own pixel size, as the players' outlines are:
## each double-wide pixel's two halves take the colour its shape runs into (Scale3x, then
## the colour most of each half has), so outlines step by half as much; no new colours.
## The same as Hires' shader.
## A texture that keeps its image (image_of): reading one back with get_image() waits
## on the GPU (a turning or dying enemy's picture: 10-40 ms on level 2's seabed).
static func texture_of(img: Image) -> ImageTexture:
	var t := ImageTexture.create_from_image(img)
	t.set_meta("image", img)
	return t


## A copy of a texture's image: the kept one if it has it, else read back.
static func image_of(t: Texture2D) -> Image:
	if t.has_meta("image"):
		return (t.get_meta("image") as Image).duplicate()
	return t.get_image()


static func fine_pixels(img: Image) -> Image:
	var w := img.get_width() / 2
	var h := img.get_height()
	var out := img.duplicate() as Image
	var px := func(x: int, y: int) -> Color:
		return img.get_pixel(clampi(x, 0, w - 1) * 2, clampi(y, 0, h - 1))
	for y in h:
		for x in w:
			var e: Color = px.call(x, y)
			var b: Color = px.call(x, y - 1)
			var hh: Color = px.call(x, y + 1)
			var d: Color = px.call(x - 1, y)
			var f: Color = px.call(x + 1, y)
			if b == hh or d == f:
				continue
			var a: Color = px.call(x - 1, y - 1)
			var c: Color = px.call(x + 1, y - 1)
			var g: Color = px.call(x - 1, y + 1)
			var i: Color = px.call(x + 1, y + 1)
			var s := [d if d == b else e,
				b if (d == b and e != c) or (b == f and e != a) else e,
				f if b == f else e,
				d if (d == b and e != g) or (d == hh and e != a) else e,
				e,
				f if (b == f and e != i) or (hh == f and e != c) else e,
				d if d == hh else e,
				hh if (d == hh and e != i) or (hh == f and e != g) else e,
				f if hh == f else e]
			for half in 2:
				var k: Array = [0, 0, 1, 3, 3, 4, 6, 6, 7] if half == 0 else [1, 2, 2, 4, 5, 5, 7, 8, 8]
				var best := 0
				var pick := e
				for m in k:
					var n := 0
					for j in k:
						if s[j] == s[m]:
							n += 1
					if n > best:
						best = n
						pick = s[m]
				out.set_pixel(x * 2 + half, y, pick)
	return out


func _render(frame: Dictionary, colour: int) -> Image:
	var bytes: PackedByteArray = String(frame.data).hex_decode()
	var colours := [Color.TRANSPARENT, PALETTE[int(data.mc0)], PALETTE[colour], PALETTE[int(data.mc1)]]
	var img := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
	for row in SIZE.y:
		for col in 3:
			var b := bytes[row * 3 + col]
			if frame.multi:
				for k in 4:
					var c: Color = colours[(b >> (6 - 2 * k)) & 3]
					img.set_pixel(col * 8 + k * 2, row, c)
					img.set_pixel(col * 8 + k * 2 + 1, row, c)
			else:
				for k in 8:
					if b & (0x80 >> k):
						img.set_pixel(col * 8 + k, row, PALETTE[colour])
	return img


## v2: `n` frames between frame `a` and frame `b` of table "a" (an enemy changing pose),
## in their own colours: each colour's shape moves part of the way from where it was to
## where it goes (its signed distances blended), then at the game's pixel size
## (fine_pixels). [] when they can't be blended (one hires, one multicolour; none there).
func tweens(a: int, b: int, colour: int, n: int) -> Array:
	var key := "t%d_%d_%d_%d" % [a, b, colour, n]
	if _cache.has(key):
		return _cache[key]
	var out := []
	var fa = data.frames_a[a]
	var fb = data.frames_a[b]
	if fa != null and fb != null and fa.multi == fb.multi:
		var multi: bool = fa.multi
		var ia := _render(fa, colour)
		var ib := _render(fb, colour)
		var w := SIZE.x / 2 if multi else SIZE.x
		var step := 2 if multi else 1
		var ca := []
		var cb := []
		for y in SIZE.y:
			for x in w:
				ca.append(ia.get_pixel(x * step, y))
				cb.append(ib.get_pixel(x * step, y))
		var colours := []
		for c in ca + cb:
			if c not in colours:
				colours.append(c)
		var hx := 2.0 if multi else 1.0
		var da := colours.map(func(c): return _signed(ca, c, w, hx))
		var db := colours.map(func(c): return _signed(cb, c, w, hx))
		for k in n:
			var t := (k + 1.0) / (n + 1.0)
			var img := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
			for y in SIZE.y:
				for x in w:
					var i := y * w + x
					var c: Color = ca[i]
					if ca[i] != cb[i]:
						var best := INF
						for j in colours.size():
							var v: float = (1.0 - t) * da[j][i] + t * db[j][i]
							if v < best:
								best = v
								c = colours[j]
					for q in step:
						img.set_pixel(x * step + q, y, c)
			out.append(C64Sprites.texture_of(fine_pixels(img) if multi and Smooth.enabled else img))
	_cache[key] = out
	return out


## v2: `n` frames morphing the player's whole figure from pose `pa` to pose `pb` (their
## fills and outlines, effects left out), for poses whose halves can't be mixed (crouches,
## the low punch, handsprings, knock-backs): each colour's shape moves part of the way,
## its signed distances blended, as for the enemies. Each is [texture, top left] in
## facing-right offsets from the anchor. [] when the two figures overlap too little to
## blend into anything (the figure would melt): those only glide.
func pose_morph(pa: Dictionary, pb: Dictionary, outline: int, n: int) -> Array:
	var key := "m%s_%s_%d_%d" % [str(pa), str(pb), outline, n]
	if _cache.has(key):
		return _cache[key]
	var out := []
	var x0 := mini(int(pa.dx), int(pb.dx))
	var y0 := mini(int(pa.dy), int(pb.dy))
	var w := maxi(int(pa.dx), int(pb.dx)) + SIZE.x - x0
	var h := maxi(int(pa.dy), int(pb.dy)) + 2 * SIZE.y - y0
	var ca := _figure(pa, outline, x0, y0, w, h)
	var cb := _figure(pb, outline, x0, y0, w, h)
	var both := 0
	var either := 0
	for i in ca.size():
		var a: bool = ca[i].a > 0.0
		var b: bool = cb[i].a > 0.0
		both += 1 if a and b else 0
		either += 1 if a or b else 0
	if either > 0 and float(both) / either >= 0.3:
		var colours := []
		for c in ca + cb:
			if c not in colours:
				colours.append(c)
		var da := colours.map(func(c): return _signed(ca, c, w, 1.0))
		var db := colours.map(func(c): return _signed(cb, c, w, 1.0))
		for k in n:
			var t := (k + 1.0) / (n + 1.0)
			var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
			for i in ca.size():
				var c: Color = ca[i]
				if ca[i] != cb[i]:
					var best := INF
					for j in colours.size():
						var v: float = (1.0 - t) * da[j][i] + t * db[j][i]
						if v < best:
							best = v
							c = colours[j]
				img.set_pixel(i % w, i / w, c)
			out.append([C64Sprites.texture_of(img), Vector2(x0, y0)])
	_cache[key] = out
	return out


## A player pose drawn into a w x h grid of colours whose top left is (x0, y0): each half's
## fill, then its outline over it.
func _figure(p: Dictionary, outline: int, x0: int, y0: int, w: int, h: int) -> Array:
	var cells := []
	cells.resize(w * h)
	cells.fill(Color.TRANSPARENT)
	for half in 2:
		var frames = p.top if half == 0 else p.legs
		if frames == null:
			continue
		var colour := int(p.top_colour if half == 0 else p.legs_colour)
		var ox := int(p.dx) - x0
		var oy := int(p.dy) + half * SIZE.y - y0
		for layer in [[1, colour], [0, outline]]:
			var f = data.frames_b[int(frames[layer[0]])]
			if f == null:
				continue
			var img := _render(f, layer[1])
			for y in SIZE.y:
				for x in SIZE.x:
					var c := img.get_pixel(x, y)
					if c.a > 0.0:
						cells[(oy + y) * w + ox + x] = c
	return cells


const _FAR := 99.0


## Each cell's signed distance to the shape of colour `c` (negative inside), two-pass
## chamfer; cells `hx` wide and 1 tall.
static func _signed(cells: Array, c: Color, w: int, hx: float) -> PackedFloat32Array:
	var h := cells.size() / w
	var inside := PackedByteArray()
	inside.resize(cells.size())
	var any := false
	for i in cells.size():
		inside[i] = 1 if cells[i] == c else 0
		any = any or inside[i] == 1
	var out := PackedFloat32Array()
	out.resize(cells.size())
	if not any:
		out.fill(_FAR)
		return out
	var to_in := _chamfer(inside, 1, w, h, hx)
	var to_out := _chamfer(inside, 0, w, h, hx)
	for i in cells.size():
		out[i] = -to_out[i] + 0.5 if inside[i] == 1 else to_in[i]
	return out


static func _chamfer(mask: PackedByteArray, want: int, w: int, h: int, hx: float) -> PackedFloat32Array:
	var hd := sqrt(hx * hx + 1.0)
	var d := PackedFloat32Array()
	d.resize(mask.size())
	for i in mask.size():
		d[i] = 0.0 if mask[i] == want else _FAR
	for y in h:
		for x in w:
			var i := y * w + x
			var v := d[i]
			if x > 0: v = minf(v, d[i - 1] + hx)
			if y > 0:
				v = minf(v, d[i - w] + 1.0)
				if x > 0: v = minf(v, d[i - w - 1] + hd)
				if x < w - 1: v = minf(v, d[i - w + 1] + hd)
			d[i] = v
	for y in range(h - 1, -1, -1):
		for x in range(w - 1, -1, -1):
			var i := y * w + x
			var v := d[i]
			if x < w - 1: v = minf(v, d[i + 1] + hx)
			if y < h - 1:
				v = minf(v, d[i + w] + 1.0)
				if x < w - 1: v = minf(v, d[i + w + 1] + hd)
				if x > 0: v = minf(v, d[i + w - 1] + hd)
			d[i] = v
	return d
