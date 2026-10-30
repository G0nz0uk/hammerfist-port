class_name Foreground
extends Node2D
## v2: parts of the scenery drawn again in front of the sprites (the pillars), so the
## player and the enemies pass behind them. Which tiles, and which part of each, is in
## res://v2/foreground.json. The C64 draws every sprite in front of the scenery.

const DATA := "res://v2/foreground.json"
const TILE := 32

var _rects := {}            # LevelData.tile_key -> Array of Rect2i inside the tile
var _level: LevelData
var _columns := 16          # tiles per row in the level's atlas
var _shown := []            # what is drawn now: [tile set, cell, id, ...]
## the tile set's atlas to draw from: Shade's, with level 2's wall dots taken out
var atlas := func(ts: TileSet) -> Texture2D: return (ts.get_source(0) as TileSetAtlasSource).texture


func setup(level: LevelData) -> void:
	_level = level
	_columns = int(level.data.atlas_columns)
	var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	var mine: Dictionary = all.get(level.name, {})
	for k in mine:
		var list: Array[Rect2i] = []
		for r in mine[k]:
			list.append(Rect2i(r[0], r[1], r[2] - r[0], r[3] - r[1]))
		_rects[LevelData.parse_tile_key(k)] = list


## Called every frame: rebuild when the map's tiles have changed (a new screen, a tile
## swapped by a switch or a broken object).
func sync(map: TileMapLayer) -> void:
	visible = Smooth.enabled
	position = map.position
	var now := [map.tile_set]
	var g := _level.gfx_set_of(map.tile_set)
	for cell in map.get_used_cells():
		var at := map.get_cell_atlas_coords(cell)
		var id := at.y * _columns + at.x
		if _rects.has(LevelData.tile_key(id, g)):
			now.append_array([cell, id])
	if now == _shown:
		return
	_shown = now
	for c in get_children():
		c.queue_free()
	if map.tile_set == null:
		return
	var texture: Texture2D = atlas.call(map.tile_set) if Smooth.enabled else 		(map.tile_set.get_source(0) as TileSetAtlasSource).texture
	for i in range(1, now.size(), 2):
		var cell: Vector2i = now[i]
		var id: int = now[i + 1]
		var origin := Vector2i(id % _columns, id / _columns) * TILE
		for r: Rect2i in _rects[LevelData.tile_key(id, g)]:
			var piece := AtlasTexture.new()
			piece.atlas = texture
			piece.region = Rect2(origin + r.position, r.size)
			var s := Sprite2D.new()
			s.centered = false
			s.texture = piece
			s.position = Vector2(cell * TILE + r.position)
			add_child(s)
