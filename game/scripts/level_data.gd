class_name LevelData
extends RefCounted
## One extracted level (level.json + tile atlases) and how to draw its screens.

const LEVELS_DIR := "res://levels/"
const TILE_SIZE := Vector2i(32, 32)

var name: String
var data: Dictionary
var tiles: Array = []               # tiles.json: chars and colours of each 4x4 tile
var tile_sets: Array[TileSet] = []
## routines.json (tools/match_routines.py): this level's routines that are level 1's code
## moved elsewhere (address -> level 1 address), and where level 1's tables and routines
## are in this level (level 1 address -> address). Empty for level 1.
var routines := {}
var addresses := {}
var _charsets := {}


## A tile set's atlas as an Image, read back once and kept (get_image() copies it back
## from the GPU: done on every tile change it cost tens of ms a time, level 4 screen 1's
## animated tiles making it lag). Shared: don't change it.
static var _atlas_images := {}
static func atlas_image(ts: TileSet) -> Image:
	if not _atlas_images.has(ts):
		_atlas_images[ts] = (ts.get_source(0) as TileSetAtlasSource).texture.get_image()
	return _atlas_images[ts]


static func names() -> Array:
	return JSON.parse_string(FileAccess.get_file_as_string(LEVELS_DIR + "index.json"))


## v2's data files (res://v2/*.json) name a tile "id" for gfx set 0 or "id@set" for
## another: the same tile number is a different picture in each set. Their lookups use
## this key, made from either form.
static func tile_key(id: int, gfx_set: int) -> int:
	return id | gfx_set << 16


static func parse_tile_key(k: String) -> int:
	var parts := k.split("@")
	return tile_key(int(parts[0]), int(parts[1]) if parts.size() > 1 else 0)


## The gfx set of one of this level's tile sets (they are made per palette).
func gfx_set_of(ts: TileSet) -> int:
	var i := tile_sets.find(ts)
	return int(data.palettes[i][1]) if i >= 0 else 0


static func load_level(level_name: String) -> LevelData:
	var l := LevelData.new()
	l.name = level_name
	var dir := LEVELS_DIR + level_name + "/"
	l.data = JSON.parse_string(FileAccess.get_file_as_string(dir + "level.json"))
	l.tiles = JSON.parse_string(FileAccess.get_file_as_string(dir + "tiles.json")).tiles
	if FileAccess.file_exists(dir + "routines.json"):
		var r: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "routines.json"))
		for k in r.routines:
			l.routines[Memory.addr(k)] = Memory.addr(r.routines[k])
		for k in r.addresses:
			l.addresses[Memory.addr(k)] = Memory.addr(r.addresses[k])
	for i in l.data.palettes.size():
		l.tile_sets.append(l._make_tile_set(load(dir + "tiles_%d.png" % i)))
	return l


## Where level 1's address `a` (a table or routine) is in this level.
func at(a: int) -> int:
	return addresses.get(a, a)


## The level 1 routine that routine `a` of this level is (or `a` itself).
func level1_routine(a: int) -> int:
	return routines.get(a, a)


func screen(n: int) -> Dictionary:
	return data.screens[n]


func screen_count() -> int:
	return data.screens.size()


func _make_tile_set(texture: Texture2D) -> TileSet:
	var source := TileSetAtlasSource.new()
	source.texture = texture
	source.texture_region_size = TILE_SIZE
	for n in int(data.tile_count):
		source.create_tile(_atlas_coords(n))
	var tile_set := TileSet.new()
	tile_set.tile_size = TILE_SIZE
	tile_set.add_source(source, 0)
	return tile_set


## The playfield charset of gfx set `g` (2KB).
func charset(g: int) -> PackedByteArray:
	if not _charsets.has(g):
		_charsets[g] = String(data.charsets[g]).hex_decode()
	return _charsets[g]


func atlas_coords(n: int) -> Vector2i:
	return _atlas_coords(n)


func _atlas_coords(n: int) -> Vector2i:
	var cols := int(data.atlas_columns)
	return Vector2i(n % cols, n / cols)


## Draws screen `n` into a TileMapLayer.
func fill(layer: TileMapLayer, n: int) -> void:
	var s := screen(n)
	layer.tile_set = tile_sets[int(s.palette)]
	layer.clear()
	for row in s.tiles.size():
		for col in s.tiles[row].size():
			layer.set_cell(Vector2i(col, row), 0, _atlas_coords(int(s.tiles[row][col])))
