class_name Memory
extends RefCounted
## A level's 64KB memory image (export_sprites.py writes it). Gameplay code reads the
## game's own tables from it by address, and writes the few it changes (object records,
## switches), so each play session works on its own copy.

var bytes: PackedByteArray


static func load_level(level_name: String) -> Memory:
	var m := Memory.new()
	m.bytes = FileAccess.get_file_as_bytes(C64Sprites.SPRITES_DIR + level_name + "/memory.bin")
	return m


func byte(a: int) -> int:
	return bytes[a & 0xFFFF]


func sbyte(a: int) -> int:
	var v := bytes[a & 0xFFFF]
	return v - 256 if v & 0x80 else v


func word(a: int) -> int:
	return bytes[a & 0xFFFF] | bytes[(a + 1) & 0xFFFF] << 8


func put(a: int, v: int) -> void:
	bytes[a & 0xFFFF] = v & 0xFF


static func addr(s: String) -> int:
	return s.trim_prefix("$").hex_to_int()
