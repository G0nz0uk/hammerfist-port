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
	var key := "%s%d_%d" % [table, n, colour]
	if not _cache.has(key):
		var frame = data["frames_" + table][n]
		_cache[key] = null if frame == null else ImageTexture.create_from_image(_render(frame, colour))
	return _cache[key]


## Texture for frame data that is not in the tables (e.g. a frame with a letter drawn in);
## `key` names it in the cache.
func texture_from(frame: Dictionary, colour: int, key: String) -> Texture2D:
	key = "%s_%d" % [key, colour]
	if not _cache.has(key):
		_cache[key] = ImageTexture.create_from_image(_render(frame, colour))
	return _cache[key]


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
