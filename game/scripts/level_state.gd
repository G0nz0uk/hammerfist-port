class_name LevelState
extends Node2D
## Level progress, rebuilt from the C64 code (level 1 addresses in comments): the switches
## ($1200) that turn wall lines off, destroyed object groups ($0100) whose override tiles
## replace the map, breakable objects hit by attacks (screen handlers, $B1C2), progress
## counters that fire triggers ($B0FA), and doors ($6AAF table) that open and close a row at
## a time, drawn as characters, while their wall lines shrink.
## Wall lists are read live from the memory image so doors and triggers change collision.
## The node draws the door characters (rows 5-24 of the C64 screen).

signal level_complete
## v2: map tiles swapped because something broke: [cell, old atlas coords, new ones].
signal tiles_broken(changes: Array)

const WALL_KINDS := ["left", "right", "floors", "ceilings"]
const SPEED_DOORS := 5          # doors move every 5 frames ($B5E4)

var mem: Memory
var level: LevelData
var player: Player
var actors: Actors
var screen := 0
var clock := 0
var t := {}                     # table addresses found in this level's code
var entrance := 0               # $79: the entrance the player came in by
var first_door := 0             # $99
var end_door := 0               # $9A
var _overlay := {}              # cell -> Sprite2D for characters drawn over the map
var _chars := {}                # cell -> [char, colour] drawn by doors
var _textures := {}
## The scenery's foreground pixels (multicolour bit pairs 10 and 11, hires 1s), drawn over
## sprites that stand in one of the screen's boxes ($9925): the C64's sprite priority.
var _fg := Sprite2D.new()
var _fg_image := Image.create_empty(320, 160, false, Image.FORMAT_RGBA8)
var _fg_dirty := {}             # char cells to redraw in it
var _fg_fine := ShaderMaterial.new()
## v2: on screens whose walls are redrawn (Debris.walls: rust, panels, grime, tread, under
## the sprites), _fg is drawn only over the sprites' own pixels (the C64's sprite priority:
## its foreground pixels cover a sprite's pixels), or it covers v2's walls with the C64's
## picture. Elsewhere it is drawn over all of its boxes, as it always was.
var _fg_clip := Node2D.new()
## ...and a full copy of it under the redrawn walls (Game places it), so away from the
## sprites the screen is drawn as before: the walls over the C64's foreground.
var fg_under := Sprite2D.new()
## ...and over a sprite behind the scenery, where the foreground covers it, v2's walls again
## (and on Ground.slots screens its metal), so it goes behind the same wall as is drawn
## round it, not the C64's (an enemy in a doorway showed as a C64-coloured silhouette).
var _fg_cover := Node2D.new()
var fg_grass := Node2D.new()             # (Game gives it Ground's grass material)
var v2_walls_draw := func(_ci: CanvasItem) -> void: pass
var v2_grass_draw := func(_ci: CanvasItem) -> bool: return false
var _door_clock := 0
var ending := 0                 # $13DC: the level's closing explosions so far (0: not ending)
var level_over := false         # $13DB / $3E: on to the next level
var status: StatusBar
## Tile animations ($C4BA / $C524): up to 24 cells per screen cycle through tiles.
## groups ($02C0, per object group): $E0 while the group is intact, 0 once destroyed;
## an animation linked with bit 6 runs only while its group has bits 6-7 set, one linked
## with bit 7 waits for its group to be non-zero before it starts, and steps flagged $40
## write their position back into the group.
const MAX_ANIMS := 24
var _anims: Array[Dictionary] = []
var _map: TileMapLayer


func setup(level_data: LevelData, memory: Memory, the_player: Player, the_actors: Actors,
		map: TileMapLayer) -> void:
	level = level_data
	mem = memory
	player = the_player
	actors = the_actors
	_map = map
	_fg.centered = false
	_fg_fine.shader = Shader.new()               # v2: in the game's own pixels, like the rest
	_fg_fine.shader.code = Shade.FOREGROUND
	_fg.position = Vector2(0, 40)
	_fg_clip.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	_fg_clip.draw.connect(_draw_fg_clip)
	_fg_clip.add_child(_fg)
	_fg_cover.position = -_fg.position
	_fg_cover.draw.connect(func(): v2_walls_draw.call(_fg_cover))
	_fg.add_child(_fg_cover)
	fg_grass.position = -_fg.position
	fg_grass.draw.connect(func(): v2_grass_draw.call(fg_grass))
	_fg.add_child(fg_grass)
	fg_under.centered = false
	fg_under.position = _fg.position
	map.get_parent().add_child.call_deferred(_fg_clip)     # after the player and the actors
	_find_tables()
	_level_init()


# --- tables ---

func _find(pattern: Array, from: int = 0) -> int:
	var b := mem.bytes
	var at := b.find(pattern[0], from)
	while at >= 0:
		var ok := true
		for k in pattern.size():
			if pattern[k] >= 0 and b[at + k] != pattern[k]:
				ok = false
				break
		if ok:
			return at
		at = b.find(pattern[0], at + 1)
	push_error("signature not found: %s" % [pattern])
	return -1


func _find_tables() -> void:
	# $69CD: LDX #$6F / LDA #0 / STA $0100,X / DEX / BPL / LDX #$1F / STA $1240,X
	var init := _find([0xA2, 0x6F, 0xA9, 0x00, 0x9D, 0x00, 0x01, 0xCA, 0x10, 0xFA, 0xA2, 0x1F,
		0x9D, 0x40, 0x12])
	t.lifts = mem.word(init + 0x19) - 4                 # $6BAA, 17-byte entries
	t.lifts_end = mem.byte(init + 0x15)
	t.breakables = mem.word(init + 0x44)                # $75A2: mask, hp, needs, score|count
	t.breakables_end = mem.byte(init + 0x40)
	t.object_count = mem.word(init + 0x55)              # $7709 holds the count
	t.objects = mem.word(init + 0x5A)                   # $74BE
	t.triggers = mem.word(init + 0xA2) - 2              # $7C7C, 7-byte entries
	t.triggers_end = mem.byte(init + 0x9E)
	# $B1C2: TAX / LDA $BA / AND $75A2,X: the breakable-object handler
	var brk := _find([0xAA, 0xA5, 0xBA, 0x3D])
	t.handler_breakable = brk
	t.break_info = mem.word(brk + 0x37) - 1             # $752A: group, switch, x/2, y
	# $BFE3: CPX #$19 / BCS / JSR / LDA $6AAF,Y: doors of the screen (the count differs)
	var d := _find([0xE0, -1, 0xB0, 0x35, 0x20])
	t.door_count = mem.byte(d + 1)
	t.doors = mem.word(d + 8)                           # $6AAF: 8-byte entries
	t.door_frames = mem.word(d + 0x1B)                  # $B830: rows per door type
	# $B707: LDX $99 / CPX $9A / BNE / RTS / LDA $1240,X / AND #$20: door redraw
	var r := _find([0xA6, 0x99, 0xE4, 0x9A, 0xD0, 0x01, 0x60, 0xBD, 0x40, 0x12, 0x29, 0x20])
	t.door_widths = mem.word(r + 0xA1)                  # $B83C
	t.door_chars = mem.word(r + 0xD2)                   # $6A92
	# $B2BD: LDA $6BB0,X / LSR / PHP / TAY / LDA $1928,Y: draw a lift
	var ld := _find([0xBD, -1, -1, 0x4A, 0x08, 0xA8, 0xB9, -1, -1, 0x18, 0x7D])
	# $B30C: LDY #0 / LDA $6B7A,X / STA ($1C),Y / LDA $6B92,X / STA ($1A),Y / INX / INY /
	# CPY #3: a row of the lift. Levels 3 and 4 have lifts 4 characters wide.
	var row := _find([0xA0, 0x00, 0xBD, -1, -1, 0x91, 0x1C, 0xBD, -1, -1, 0x91, 0x1A, 0xE8,
		0xC8, 0xC0], ld)
	t.lift_width = mem.byte(row + 15)
	t.lift_colours = mem.word(row + 3)                  # $6B7A: 2 frames of 4 rows x width
	t.lift_chars = mem.word(row + 8)                    # $6B92
	# $B27C: LDY #2 / LDA $6B77,Y / STA ($1A),Y / LDA $6B83,Y / STA ($1C),Y / DEY / BPL:
	# the shaft below each lift
	var sh := _find([0xA0, t.lift_width - 1, 0xB9, -1, -1, 0x91, 0x1A, 0xB9, -1, -1, 0x91, 0x1C,
		0x88, 0x10], ld - 0x80)
	t.shaft_chars = mem.word(sh + 3)                    # $6B77
	t.shaft_colours = mem.word(sh + 8)                  # $6B83
	# $7FFE: LDA #0 / STA $34 / STX $2D / LDX $72 / JSR: which floors the player is on
	var on := _find([0xA9, 0x00, 0x85, 0x34, 0x86, 0x2D, 0xA6, 0x72, 0x20])
	t.lift_floor_skip = mem.byte(on + 0x23) | mem.byte(on + 0x29) << 8   # $6F93


## $69C1: what the level resets when it starts.
func _level_init() -> void:
	for i in 0x70:
		mem.put(0x0100 + i, 0)              # destroyed groups
	for i in 0x20:
		mem.put(0x1240 + i, 0)              # doors
		mem.put(0x1260 + i, 0)
		mem.put(0x1280 + i, 0)
	for x in range(0, t.lifts_end, 0x11):
		mem.put(t.lifts + 6 + x, mem.byte(t.lifts + 4 + x))
		mem.put(t.lifts + 7 + x, mem.byte(t.lifts + 5 + x))
	for i in 0x40:
		mem.put(0x1200 + i, 0)              # switches
	for i in 4:
		mem.put(level.at(0xBC30) + i, 0)    # level flags
	for x in range(0, t.breakables_end, 4):
		mem.put(t.breakables + 1 + x, mem.byte(t.breakables + x) & 0x3F)
	for x in range(0, mem.byte(t.object_count), 3):
		var rec := mem.word(t.objects + x)
		for k in 3:
			mem.put(rec + 11 + k, mem.byte(rec + 7 + k))
		mem.put(rec + 14, mem.byte(rec + 10) & 3)
		var flags := mem.byte(rec)
		mem.put(rec, (flags & 0xC7) | (0x08 if flags & 0x04 else 0))
		mem.put(rec + 0x1C, 0)
	for x in range(0, t.triggers_end, 7):
		mem.put(mem.word(t.triggers + 2 + x), mem.byte(t.triggers + 4 + x))
	for i in 8:
		mem.put(0x0194 + i, 0)              # progress counters, one per screen


# --- switches, walls, destroyed groups ---

func switch_on(i: int) -> bool:
	return mem.byte(0x1200 + i) != 0


func solid(flags: int) -> bool:
	return flags & 0x3F == 0 or not switch_on(flags & 0x3F)


func _list_start(kind: int, n: int) -> int:
	var a := int(level.data.tables.walls[kind])
	for s in n:
		while mem.byte(a) != 0xFF:
			a += 4
		a += 1
	return a


## The screen's wall lists as they are now: [x, y0, y1, flags, address] per entry.
func refresh_walls() -> void:
	var walls := {}
	for k in 4:
		var a := _list_start(k, screen)
		var list := []
		while mem.byte(a) != 0xFF:
			list.append([mem.byte(a), mem.byte(a + 1), mem.byte(a + 2), mem.byte(a + 3), a])
			a += 4
		walls[WALL_KINDS[k]] = list
	level.screen(screen).walls = walls
	# zones too: triggers and the level start rewrite their parameters (e.g. a door's
	# terminal that shocks, $40, until the screen's goal is met)
	var range_at := int(level.data.tables.zone_range) + screen
	var base := int(level.data.tables.zones)
	var zones := []
	for i in range(mem.byte(range_at), mem.byte(range_at + 1), 6):
		var a := base + i
		zones.append({"x": [mem.byte(a), mem.byte(a + 2)], "y": [mem.byte(a + 1), mem.byte(a + 3)],
			"type": mem.byte(a + 4), "param": mem.byte(a + 5)})
	level.screen(screen).zones = zones


## A group of the screen's objects is destroyed ($A836): its override tiles go in.
## Returns how many of its tiles were not destroyed before.
func destroy_group(g: int) -> int:
	var s := level.screen(screen)
	var fresh := 0
	set_group(g, 0)
	for o in s.tile_overrides:
		if _group_of(o) == g:
			if mem.byte(0x0100 + int(o.flag)) == 0:
				fresh += 1
			mem.put(0x0100 + int(o.flag), 0xFF)
	draw_overrides(true)
	return fresh


func _group_of(o: Dictionary) -> int:
	return int(o.flag) - mem.byte(int(level.data.tables.ovl_flagbase) + screen)


## Map tiles of destroyed groups (the screen draw at $C68A does the same).
## `broken`: the tiles change because something was just smashed (v2: tiles_broken).
func draw_overrides(broken := false) -> void:
	var changes := []
	for o in level.screen(screen).tile_overrides:
		if mem.byte(0x0100 + int(o.flag)):
			var cell := Vector2i(int(o.col), int(o.row))
			var now := level.atlas_coords(int(o.tile))
			var was := _map.get_cell_atlas_coords(cell)
			if broken and was != now and was != Vector2i(-1, -1):
				changes.append([cell, was, now])
			_put_tile(cell, int(o.tile))
	if not changes.is_empty():
		tiles_broken.emit(changes)


# --- screens ---

func enter_screen(n: int) -> void:
	screen = n
	for cell in _overlay:
		_overlay[cell].queue_free()
	_overlay.clear()
	_chars.clear()
	refresh_walls()
	draw_overrides()
	_groups_enter()
	_anims_enter()
	_doors_enter()
	_on_enter()
	_lifts_enter()                  # after: level 3 puts lifts where the player arrives
	refresh_walls()
	for cell in range(200, 1000):
		_fg_dirty[cell] = true


func tick() -> void:
	clock += 1
	_anims_tick()
	_door_clock += 1
	if _door_clock >= SPEED_DOORS:
		_door_clock = 0
		_doors_move()
	_lifts_tick()
	_on_update()
	_doors_auto_close()
	_doors_redraw()
	_fg_update()


# --- sprites behind the scenery ---

## $9925: a sprite (hardware x / 2, y) inside one of the screen's boxes goes behind the
## scenery's foreground pixels.
func behind(hx: int, y: int) -> bool:
	for b in level.screen(screen).boxes:
		if hx >= b.x[0] and hx < b.x[1] and y >= b.y[0] and y < b.y[1]:
			return true
	return false


func _put_tile(at: Vector2i, tile: int) -> void:
	_map.set_cell(at, 0, level.atlas_coords(tile))
	var cell := 200 + at.y * 160 + at.x * 4
	for r in 4:
		for c in 4:
			_fg_dirty[cell + r * 40 + c] = true


## The shape _fg shows through (v2, walls redrawn): every sprite of the player and the
## actors, drawn as they are this frame (worked out when drawn, after everything has
## moved). Otherwise (and in the C64 look): all of it.
func _draw_fg_clip() -> void:
	if not Smooth.enabled or not v2_walls.call(screen):
		_fg_clip.draw_rect(Rect2(0, 0, 320, 200), Color.WHITE)
		return
	var to_local := _fg_clip.get_global_transform().affine_inverse()
	var todo: Array[Node] = [player, actors]
	while not todo.is_empty():
		var n: Node = todo.pop_back()
		if n is CanvasItem and not (n as CanvasItem).is_visible_in_tree():
			continue
		var sp := n as Sprite2D
		if sp != null and sp.texture != null:
			var r := sp.get_rect()
			var src := sp.region_rect if sp.region_enabled else Rect2(Vector2.ZERO, sp.texture.get_size())
			# mirrored in place, as Sprite2D does (a negative-size rect lands beside it)
			var flip := Transform2D(Vector2(-1 if sp.flip_h else 1, 0), Vector2(0, -1 if sp.flip_v else 1),
				Vector2(r.position.x * 2 + r.size.x if sp.flip_h else 0.0, r.position.y * 2 + r.size.y if sp.flip_v else 0.0))
			_fg_clip.draw_set_transform_matrix(to_local * sp.get_global_transform() * flip)
			_fg_clip.draw_texture_rect_region(sp.texture, r, src)
		todo.append_array(n.get_children())
	_fg_clip.draw_set_transform_matrix(Transform2D.IDENTITY)


func _fg_update() -> void:
	_fg.material = _fg_fine if Smooth.enabled and Shade.shades > 6 else null
	_fg.visible = not level.screen(screen).boxes.is_empty()
	_fg_clip.queue_redraw()
	var cover: bool = Smooth.enabled and v2_walls.call(screen)
	_fg.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW if cover else CanvasItem.CLIP_CHILDREN_DISABLED
	_fg_cover.visible = cover
	fg_grass.visible = cover
	_fg_cover.queue_redraw()
	fg_grass.queue_redraw()
	fg_under.material = _fg.material
	fg_under.visible = _fg.visible and Smooth.enabled and v2_walls.call(screen)
	if not _fg.visible or _fg_dirty.is_empty():
		return
	var s := level.screen(screen)
	# v2: a screen whose spots are made plain keeps the foreground only where a sprite can
	# go behind it (the boxes), so the spots don't come back over the rest of the wall
	var clip: Array[Rect2i] = []
	if v2_plain.call(screen):
		for b in s.boxes:
			clip.append(Rect2i(Vector2i(int(b.x[0]) * 2 - 24, int(b.y[0]) - 91),
				Vector2i((int(b.x[1]) - int(b.x[0])) * 2 + 48, int(b.y[1]) - int(b.y[0]) + 42)))
	var charset: PackedByteArray = level.charset(int(s.gfx_set))
	var pal := C64Sprites.PALETTE
	var clear := Color(0, 0, 0, 0)
	for cell: int in _fg_dirty:
		if cell < 200 or cell >= 1000:
			continue                            # (a lift's shaft can run on past the bottom)
		var v: Array = _char_at(cell)
		var code := int(v[0])
		var colour := int(v[1]) & 15
		var ox := (cell % 40) * 8
		var oy := (cell / 40 - 5) * 8
		for y in 8:
			var bits := charset[code * 8 + y]
			for px in 8:
				var c := clear
				var hidden := not clip.is_empty()
				for r in clip:
					if r.has_point(Vector2i(ox + px, oy + y)):
						hidden = false
				if hidden:
					pass
				elif Smooth.enabled and (v2_lift_cells.has(cell) 						or v2_hires.call(screen, Vector2i((cell % 40) / 4, (cell / 40 - 5) / 4))):
					pass                            # v2: Lifts / Hires draws it
				elif colour & 8:
					var b := (bits >> (6 - (px & 6))) & 3
					if b >= 2:
						c = pal[int(s.colours[2]) if b == 2 else colour & 7]
				elif (bits >> (7 - px)) & 1:
					c = pal[colour]
				if c.a > 0.0 and Smooth.enabled and not _chars.has(cell) 						and v2_plained.call(_map, Vector2i(ox + px, oy + y)):
					c = clear                           # v2: a wall's dot, taken out
				if c.a > 0.0 and Smooth.enabled:
					var pc: Color = v2_prop.call(screen, Vector2i(ox + px, oy + y))
					if pc.a > 0.0:
						c = pc                              # v2: the prop redrawn there
				_fg_image.set_pixel(ox + px, oy + y, c)
	_fg_dirty.clear()
	if _fg.texture:
		(_fg.texture as ImageTexture).update(_fg_image)
	else:
		_fg.texture = ImageTexture.create_from_image(_fg_image)
		fg_under.texture = _fg.texture


## The screen routines (on_enter / on_update in level.json).
func _on_enter() -> void:
	var s := level.screen(screen)
	match [level.name, s.on_enter]:
		["level1", "$7F40"]:
			if mem.byte(0x0140) & mem.byte(0x0141) == 0:
				_door_state(1, _door_state(1) & 0xDF)
		["level1", "$7F53"]:
			set_group(1, 0xE0 if door_open(4) and not switch_on(8) else 0)
		["level2", "$76BF"]:
			# screen 3's tank: swimming up into it (entrance 11) it fills behind the player,
			# otherwise it is full
			if entrance == 0x0B:
				mem.put(Actors.L2_TANK, 0)
				mem.put(Actors.L2_TANK_MODE, 1)
			else:
				mem.put(Actors.L2_TANK, 0x4B)
				mem.put(Actors.L2_TANK_MODE, 0)
				for r in 11:
					for k in 9:
						var cell := (14 + r) * 40 + 2 + k
						_set_char(cell, [_char_at(cell)[0], 0x0E])
		["level3", "$7A62"]:
			if mem.byte(0x013D) == 0:
				_door_state(0, _door_state(0) & 0xDF)
		["level3", "$79F3"]:
			mem.put(t.lifts + 6 * 0x11 + 2, 0x2C)
			_lifts_at_entrance()
		["level3", "$79F8"]:
			_lifts_at_entrance()


## Level 3's $79F8: arriving by some entrances, a lift is waiting there for the player
## (table $7A3A: entrance, direction, position, lift entry).
func _lifts_at_entrance() -> void:
	for x in range(0, 0x28, 5):
		var e := 0x7A3A + x
		if entrance != mem.byte(e):
			continue
		var lift := mem.word(e + 3)
		mem.put(lift + 7, mem.byte(e + 1))
		mem.put(lift + 6, mem.byte(e + 2))
		mem.put(mem.word(lift + 10) + 1, (mem.byte(e + 2) * 4 + 0x3A) & 0xFF)


## Colour RAM row `row` from column `col`, 9 cells from table `src`, keeping each cell's
## multicolour bit (level 2's tank, $9A6A).
func paint_row(row: int, col: int, src: int) -> void:
	for k in 9:
		var cell := row * 40 + col + k
		var old := _char_at(cell)
		_set_char(cell, [old[0], (int(old[1]) & 8) | mem.byte(src + k)])


func _on_update() -> void:
	if level.name == "level3":
		_level3_update()
		return
	if level.name == "level4":
		_level4_update()
		return
	if level.name == "level2":
		# screen 7: the end monster is done for once switch $22 is set ($9809)
		if level.screen(screen).on_update == "$76FC" and switch_on(0x22) and ending == 0:
			start_ending()
		return
	if level.name != "level1":
		return
	var hx := (player.x - 256) >> 1
	var busy := player.action == Player.Act.ENTER or player.action == Player.Act.LEAVE
	match level.screen(screen).on_update:
		"$7F70":
			# screen 0: the door on the right opens once the capsules are gone ($BC30)
			if hx >= 0x87:
				if mem.byte(0xBC30):
					open_door(0)
					mem.put(0x1280 + first_door, 0)
			else:
				close_door(0)
		"$7F89":
			if busy or mem.byte(0x1280 + first_door):
				return
			if player.y >= 0xA0 and hx >= 0x32 and hx < 0x47:
				if mem.byte(0xBC31):
					open_door(0)
			else:
				close_door(0)
		"$7FB6":
			if busy:
				return
			if player.y < 0x70 and hx < 0x44:
				open_door(0)
			else:
				close_door(0)
		"$7FD5":
			# screen 7: the last door stays open; switch 8 ends the level ($A19A)
			if door_open(4) and not switch_on(8):
				mem.put(0x1280 + first_door + 4, 0)
				set_group(1, 0xE0)
			if switch_on(8) and ending == 0:
				start_ending()


## $A19A (level 1; $9809, $A158 in levels 2 and 4): the boss is beaten. The actors go, the
## music stops and the sound is switched to effects ($13B3 = $80) for the closing
## explosions (Actors._blast) and their siren.
func start_ending() -> void:
	for a in actors.actors:
		if a:
			a.state = 0xFF
	ending = 1
	Sound.stop_music()
	Sound.forced_effects = true


## $8852: the last explosion has gone off, or ($AFF5) the player left by an exit while
## the level was ending.
func finish_level() -> void:
	if not level_over:
		level_over = true
		level_complete.emit()


# --- tile animations ---

## $A0AF: every group starts intact, except those already destroyed.
## The groups live at $02C0 in the memory image, where the actor code reads them too.
func group(i: int) -> int:
	return mem.byte(0x02C0 + (i & 0x3F))


func set_group(i: int, v: int) -> void:
	mem.put(0x02C0 + (i & 0x3F), v)


func _groups_enter() -> void:
	for i in 64:
		set_group(i, 0xE0)
	for o in level.screen(screen).tile_overrides:
		if mem.byte(0x0100 + int(o.flag)):
			set_group(_group_of(o) & 0x3F, 0)


func _anims_enter() -> void:
	_anims.clear()
	for a in level.data.anims:
		if int(a.screen) == screen and _anims.size() < MAX_ANIMS:
			_anims.append({"steps": a.steps, "cell": int(a.cell), "link": int(a.link),
				"cur": -1, "timer": clock})


func _anims_tick() -> void:
	for a in _anims:
		var link: int = a.link
		if link & 0x40 and group(link & 0x3F) & 0xC0 == 0:
			continue                                    # its group is gone or paused
		var steps: Array = a.steps
		var hold: int
		if a.cur < 0:
			if link & 0x80 and group(link & 0x3F) == 0:
				continue                                # waiting to be set off
			a.cur = 0
			hold = (clock - a.timer) & 0xFF
		else:
			hold = int(steps[a.cur].delay)
			if (clock - a.timer) & 0xFF < hold:
				continue
			if not _anim_next(a):
				continue
		# steps that last no time are skipped; a last step of no time ends the cycle
		while int(steps[a.cur].delay) == 0:
			if steps[a.cur].last:
				break
			if not _anim_next(a):
				break
		var step: Dictionary = steps[a.cur]
		if int(step.delay) == 0:
			continue
		var cell: int = a.cell
		_put_tile(Vector2i(cell / 5, cell % 5), int(step.tile))
		a.timer = (a.timer + hold) & 0xFFFFFFF
		if step.flag40 and link:
			set_group(link & 0x3F, (a.cur + 1) | (group(link & 0x3F) & 0xE0))


## $C5AA: on to the next step; after the last one the cycle starts again (or waits).
func _anim_next(a: Dictionary) -> bool:
	if a.steps[a.cur].last:
		var link: int = a.link
		if link & 0x80 and group(link & 0x3F) == 0:
			a.cur = -1
			return false
		a.cur = 0
		return true
	a.cur += 1
	return true


# --- breakable objects and progress ---

## An attack probe hit wall entry `address` ($803F..$804B): run the screen's handler for it.
## `code`: $44 punch / kick, $46 flip, $84 shot. Returns true if a handler took the hit.
func hit_entry(address: int, code: int) -> bool:
	for h in level.screen(screen).handlers:
		if Memory.addr(h.key[0]) == address or Memory.addr(h.key[1]) == address:
			var arg := int(h.arg)
			match _handler_kind(Memory.addr(h.handler)):
				"breakable":
					return _breakable(arg, code)
				"kick_door":
					# $AD1D: punching or kicking it opens the door; shots bounce off
					if code & 0x80 == 0:
						open_door(arg)
						door_timer(arg)
					return false
				"open_door":
					open_door(arg)                   # $97BB
					door_timer(arg)
					return false
				"strong_door":
					return _strong_door(Memory.addr(h.handler), arg, code)
				"tank":
					# level 2 $8E5A: full, it opens the screen's second door; otherwise it
					# starts filling
					if mem.byte(Actors.L2_TANK) >= 0x4B:
						open_door(1)
						door_timer(1)
					else:
						mem.put(Actors.L2_TANK_MODE, 1)
					return false
				_:
					push_warning("screen handler %s not ported" % h.handler)
					return false
	return false


## Which of the shared handler routines an address is (their code is the same in every
## level, at different addresses).
func _handler_kind(a: int) -> String:
	if a == t.handler_breakable:
		return "breakable"
	var b := mem.bytes
	if b[a] == 0xA6 and b[a + 1] == 0xBA and b[a + 2] == 0x10:       # LDX $BA / BPL
		return "kick_door"
	if b[a] == 0x18 and b[a + 1] == 0x65 and b[a + 2] == 0x99:       # CLC / ADC $99
		return "open_door"
	if b[a] == 0xAE and b[a + 3] == 0xE0 and b[a + 5] == 0xB0 			and b[a + 7] == 0xA5 and b[a + 8] == 0xBF:               # LDX $BC32 / CPX #$80
		return "strong_door"
	if level.name == "level2" and a == 0x8E5A:
		return "tank"
	return ""


## $9771: blows add up in $BC32 until 128, then the door bursts open. Level 3's ($93E1)
## counts in its own byte up to 48; the counter, the limit and where the sparks show are
## read from the routine at `a`.
func _strong_door(a: int, arg: int, code: int) -> bool:
	var counter := mem.word(a + 1)
	var at_x := mem.byte(a + 0x1F) | mem.byte(a + 0x23) << 8      # LDA #$08 / STA $7D / LDA #$02
	var at_y := mem.byte(a + 0x27)                                # LDA #$AB / STA $7F
	var hits := mem.byte(counter)
	if hits < mem.byte(a + 4):
		if code & 0x80:
			return false
		mem.put(counter, hits + (code & 0x3F))
		player.show_effect(0x0E, at_x, at_y)
		return true
	var x := first_door + arg
	mem.put(0x1240 + x, mem.byte(0x1260 + x) | 0x20)
	player.show_effect(1, at_x, at_y)
	Sound.effect(Sound.SIREN)
	return true


## $B1C2
func _breakable(x: int, code: int) -> bool:
	var b: int = t.breakables + x
	var info: int = t.break_info + x
	if code & mem.byte(b) & 0xC0 == 0:
		return false
	var needs := mem.byte(b + 2)
	if needs < 0x80 and not switch_on(needs):
		player.show_effect(0x0A, mem.byte(info + 2) * 2 + 256, mem.byte(info + 3))
		return true                          # not yet: a spark and nothing else
	var at_x := mem.byte(info + 2) * 2 + 256
	var at_y := mem.byte(info + 3)
	var hp := mem.byte(b + 1) - (code & 0x3F)
	if hp > 0:
		mem.put(b + 1, hp)
		player.show_effect(0x0A, at_x, at_y)         # a spark: not broken yet
		Sound.effect(Sound.HURT)
		return true
	mem.put(b + 1, 0)
	player.show_effect(1, at_x, at_y)                # $B22D: it bursts
	Sound.effect(Sound.BREAK)
	mem.put(0x1200 + mem.byte(info + 1), 0xFF)
	destroy_group(mem.byte(info))
	player.add_score((mem.byte(b + 3) >> 4) * 100)
	add_progress((mem.byte(b + 3) & 0x0F) * 2)
	refresh_walls()
	return true


## $B0FA: add to this screen's counter; triggers fire as it passes their threshold.
func add_progress(amount: int) -> void:
	var old := mem.byte(0x0194 + screen)
	var now := mini(old + amount, 0xFF)
	mem.put(0x0194 + screen, now)
	for x in range(0, t.triggers_end, 7):
		var e: int = t.triggers + x
		if mem.byte(e) != screen:
			continue
		var at := mem.byte(e + 1)
		if now >= at and old < at:
			mem.put(mem.word(e + 2), mem.byte(e + 5))
			if mem.byte(e + 6) < 0x80 and status:
				status.show_message(StatusBar.SECURITY_BREACHED, 0x29)     # $B145
	refresh_walls()


# --- zones and panels ---

## The zone at the player's position ($AF7E): with `doors` the ones with type bit 7 set
## (doors, terminals), otherwise the exits. `leave` matches the door zones but means the
## exit they lead to.
func zone_at(px: int, py: int, doors: bool, leave: bool = false) -> Dictionary:
	var hx := (px - 256) >> 1
	if px < 256:
		hx = 0
	for z in level.screen(screen).zones:
		var door := int(z.type) & 0x80 != 0
		if door != (doors or leave):
			continue
		if hx >= z.x[0] and hx < z.x[1] and py >= z.y[0] and py < z.y[1]:
			return z
	return {}


## $A8B1: a panel under the player (level.json "triggers"): it destroys its group,
## which counts towards the screen's progress. Returns true if a panel was used.
func use_panel(px: int, py: int) -> bool:
	var hx := (px - 256) >> 1
	for p in level.data.triggers:
		if int(p.screen) != screen or hx < p.x[0] or hx >= p.x[1] or py < p.y[0] or py >= p.y[1]:
			continue
		if int(p.action) & 0x80:
			player.charging = true              # $A904: the energy machine
			return false
		if destroy_group(int(p.action)):
			Sound.effect(Sound.BREAK)
			add_progress(int(p.param))
			if screen == 0:
				mem.put(0x1240, mem.byte(0x1240) | 0x20)
			return true
		Sound.effect(Sound.THUD)
		return false
	return false


## $90C2: a terminal opens its door (and keeps it open for a while).
func terminal_door(param: int) -> bool:
	var d := param & 0x3F
	if level.name == "level1" and first_door + d == 0x13 \
			and mem.byte(0x0140) & mem.byte(0x0141) == 0:
		return true
	if level.name == "level3" and first_door + d == 3 and mem.byte(0x013D) == 0:
		return false                           # $8D3D: the wall over it is the panel ($A52B)
	if level.name == "level2" and first_door + d == 1:
		# $8751: screen 3's terminal drains the tank; its door opens once it is empty.
		# With no water surface about, every actor blows up instead.
		mem.put(Actors.L2_TANK_MODE, 2)
		if actors.slots.size() < 2 or actors.slots[1].actor < 0:
			actors.blow_up_all()
			return true
		if mem.byte(Actors.L2_TANK):
			return true
	door_timer(d)
	open_door(d)
	return true


# --- lifts ---
## Lifts ($6BAA, 17 bytes each): screen, top and bottom position, colour, start position
## and direction, position (half rows) and direction (0 down, 1 up, bit 7 held), screen
## address, the floor and two wall lines that move with it, and a flag for the somersault.
## Standing on one sends it down with Hammerfist and up with Metalisis.

var _lift_clock := 0            # $13BA
## v2: the cells of the lifts and their shafts on this screen (they are drawn by Lifts,
## sliding smoothly, so the C64's characters there are hidden).
var v2_lift_cells := {}
## v2: whether Hires redraws a map cell on this screen (screen, 32-pixel cell): its
## foreground isn't drawn over it, or it would hide the in-between frames.
var v2_hires := func(_s: int, _c: Vector2i) -> bool: return false
## v2: whether Shade makes this screen's spotty walls plain (screen) -> bool: the
## foreground isn't drawn then, its spots are in it.
var v2_plain := func(_s: int) -> bool: return false
## v2: does the screen have its walls redrawn (Debris.has_walls)? There _fg shows only over
## the sprites (_draw_fg_clip).
var v2_walls := func(_s: int) -> bool: return false
var v2_plained := func(_m: TileMapLayer, _p: Vector2i) -> bool: return false   # Shade.plained_at
## v2: a prop's colour at a map pixel (Debris.prop_at; clear where there is none), so a
## sprite behind the scenery goes behind the redrawn crates and bricks, not the C64's
var v2_prop := func(_s: int, _p: Vector2i) -> Color: return Color(0, 0, 0, 0)


func _lifts() -> Array[int]:
	var out: Array[int] = []
	for x in range(0, t.lifts_end, 0x11):
		if mem.byte(t.lifts + x) == screen:
			out.append(t.lifts + x)
	return out


## $B24B (screen entry): each lift and its shaft below.
func _lifts_enter() -> void:
	_lift_clock = clock
	v2_lift_cells.clear()
	for l in v2_lifts():
		var r: Rect2i = l.cells
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				v2_lift_cells[y * 40 + x] = true
	for e in _lifts():
		var cell := _lift_draw(e)
		var p := mem.byte(e + 6) & 0xFE
		while p + 2 < mem.byte(e + 2) and cell < 0x400:
			p += 2
			for k in t.lift_width:
				_set_char(cell + k, [mem.byte(t.shaft_chars + k), mem.byte(t.shaft_colours + k)])
			cell += 40


## $B2BD: the lift's 4 rows of 3 characters (4 on levels 3 and 4), a second frame for
## half rows. Returns the cell under it.
func _lift_draw(e: int) -> int:
	var w: int = t.lift_width
	var pos := mem.byte(e + 6)
	var cell := (pos >> 1) * 40 + mem.word(e + 8) - 0x0400
	var src := 4 * w if pos & 1 else 0
	for r in 4:
		if cell >= 1000:
			break
		if cell >= 200:
			for k in w:
				_set_char(cell + k, [mem.byte(t.lift_chars + src + k),
					mem.byte(t.lift_colours + src + k)])
		src += w
		cell += 40
	return cell


## v2: this screen's lifts, in map pixels: x, width, top (of the lift, now), highest and
## lowest top, the shaft's bottom, whether the player rides it, and its cells (Rect2i,
## in screen cells: columns, and rows from its highest top to the shaft's bottom).
func v2_lifts() -> Array:
	var out := []
	for e in _lifts():
		var at := mem.word(e + 8) - 0x0400
		var col := at % 40
		var row := at / 40
		var top_of := func(pos: int) -> int: return (row + (pos >> 1) - 5) * 8 + (pos & 1) * 4
		var hi := mem.byte(e + 1)
		var p := hi & 0xFE
		var rows := 0
		while p + 2 < mem.byte(e + 2):
			p += 2
			rows += 1
		var last := mini(row + (hi >> 1) + 4 + rows, 25)
		out.append({"x": col * 8, "w": t.lift_width * 8, "y": top_of.call(mem.byte(e + 6)),
			"high": top_of.call(hi), "low": top_of.call(mem.byte(e + 2)),
			"bottom": (last - 5) * 8, "ridden": _on_lift(e) & 1 == 1,
			"cells": Rect2i(col, row + (hi >> 1), t.lift_width, last - row - (hi >> 1))})
	return out


## v2: F6 switched: show or hide the C64's lift characters.
func v2_lifts_refresh() -> void:
	for cell in v2_lift_cells:
		if _overlay.has(cell):
			_overlay[cell].visible = not Smooth.enabled
		_fg_dirty[cell] = true


## $7FFE: bit 0 when the player stands on the lift's floor, bit 1 on another floor.
func _on_lift(e: int) -> int:
	var on := 0
	for f in player.floors_under():
		if f[4] == mem.word(e + 10):
			on |= 1
		elif f[4] != t.lift_floor_skip:
			on |= 2
	return on


## $9A31: a somersault from a lift keeps it where it is until the player lands.
func lifts_flip_start() -> void:
	for e in _lifts():
		if _on_lift(e) & 1:
			mem.put(e + 16, 0xFF)


## $B349: every 4 frames each lift moves a half row, turning at its ends.
func _lifts_tick() -> void:
	if (clock - _lift_clock) & 0xFF < 4:
		return
	_lift_clock = clock
	var moved := false
	for e in _lifts():
		var on := _on_lift(e)
		var dir := mem.byte(e + 7)
		var flipping := player.action == Player.Act.FLIP
		if flipping and (on & 1 or mem.byte(e + 16)):
			mem.put(e + 16, 0xFF)
			dir |= 0x80
		else:
			if not flipping:
				mem.put(e + 16, 0)
			if on == 3:
				dir |= 0x80                     # on the lift and a floor: it waits
			elif on == 1:
				dir = 0x80 if player.morph >= 1 else player.character
			else:
				dir &= 0x7F
		mem.put(e + 7, dir)
		if dir & 0x80:
			continue
		var pos := mem.byte(e + 6)
		var down := dir == 0
		if dir != 0:
			if pos <= mem.byte(e + 1):
				dir = 0                         # at the top: turns
			elif on == 1:
				if not player.ceiling_above(4):
					pos -= 1                    # carries the player up, unless a ceiling
			elif _under_lift(e):
				dir = 0                         # $B42F: someone in the way: back down
				down = true
			else:
				pos -= 1
		if down:
			if pos < mem.byte(e + 2):
				pos += 1
			else:
				dir = 1                         # at the bottom: turns
		mem.put(e + 6, pos)
		mem.put(e + 7, dir)
		# $B442: the lift's lines follow it, and so does the player standing on it
		var y := (pos * 4 + 0x3A) & 0xFF
		for k in [10, 12, 14]:
			mem.put(mem.word(e + k) + 1, y)
		if on == 1:
			player.y = (y - 0x2A) & 0xFF
		_lift_draw(e)
		moved = true
	if moved:
		refresh_walls()
		player.screen = level.screen(screen)


## Is the player's box across the lift's floor line (in the way of it going up)?
func _under_lift(e: int) -> bool:
	var f := mem.word(e + 10)
	var b := player.body_box()
	return b.end.x >= mem.byte(f) and b.position.x < mem.byte(f + 2) 		and b.end.y >= mem.byte(f + 1) and b.position.y < mem.byte(f + 1)


# --- doors ---

func door_state(i: int) -> int:
	return _door_state(i)


func door_open(i: int) -> bool:
	return _door_state(i) & 0x1F == mem.byte(0x1260 + first_door + i)


func door_timer(i: int) -> void:
	mem.put(0x1280 + first_door + i, clock & 0xFF if clock & 0xFF else 0xFF)

func _door_state(i: int, v: int = -1) -> int:
	var a := 0x1240 + first_door + i
	if v >= 0:
		mem.put(a, v)
	return mem.byte(a)


## $87A2
func open_door(i: int) -> void:
	var s := _door_state(i)
	if s & 0x1F == 0 and s & 0x40 == 0:
		Sound.effect(Sound.DOOR)
	_door_state(i, (s & 0x1F) | 0x60)


## $87B6
func close_door(i: int) -> void:
	var s := _door_state(i)
	var f := s & 0x1F
	if f != 0 and f == mem.byte(0x1260 + first_door + i):
		if f >= 4:
			Sound.effect(Sound.DOOR)
		_door_state(i, f | 0xA0)


## $BFE1: the screen's doors (sorted by screen in the table) get their size and a redraw.
func _doors_enter() -> void:
	var x := 0
	while x < t.door_count and mem.byte(t.doors + x * 8) < screen:
		x += 1
	first_door = x
	while x < t.door_count and mem.byte(t.doors + x * 8) == screen:
		var type := mem.byte(t.doors + x * 8 + 1)
		mem.put(0x1260 + x, mem.byte(t.door_frames + type))
		mem.put(0x1240 + x, mem.byte(0x1240 + x) | 0x20)
		x += 1
	end_door = x


## $B5E4: a closing door that someone stands in opens again; others move a row.
func _doors_move() -> void:
	for x in range(first_door, end_door):
		var s := mem.byte(0x1240 + x)
		var mode := s & 0xC0
		if mode == 0x80:
			if _doorway_busy(x):
				var timer := (mem.byte(0x1280 + x) + 0x32) & 0xFF
				mem.put(0x1280 + x, timer if timer else 0xFF)
				mem.put(0x1240 + x, (s & 0x1F) | 0x60)
				continue
			var f := s & 0x1F
			if f == 0:
				mem.put(0x1240 + x, 0)
			else:
				f -= 1
				if f == 0:
					mem.put(0x1280 + x, 0)
				mem.put(0x1240 + x, f | 0xA0)
		elif mode == 0x40:
			var f := s & 0x1F
			if f != mem.byte(0x1260 + x):
				mem.put(0x1240 + x, (f + 1) | 0x60)


## Is the player or an actor in the doorway (box from the door's wall entry)?
func _doorway_busy(x: int) -> bool:
	var e: int = t.doors + x * 8
	var off := mem.byte(e + 6)
	if off == 0xFF:
		return false
	var w := _list_start(1, screen) + off
	var x0 := mem.byte(w)
	var x1 := x0 + 2
	var y0 := mem.byte(w + 1)
	var y1 := (mem.byte(w + 2) + 8) & 0xFF
	var p := player.probe_box(player.current_probe())
	var px0 := (p.position.x - 256) >> 1
	var px1 := (p.end.x - 256) >> 1
	if px1 >= x0 and px0 < x1 and p.end.y >= y0 and p.position.y < y1:
		return true
	for a in actors.actors:
		if a and a.bottom >= y0 and a.top < y1 and a.left < x1 * 2 + 256 \
				and a.right >= x0 * 2 + 256:
			return true
	return false


## $B899: an open door shuts by itself after 150 frames.
func _doors_auto_close() -> void:
	for x in range(first_door, end_door):
		var timer := mem.byte(0x1280 + x)
		if timer and mem.byte(0x1240 + x) & 0xC0 == 0x40 and (clock - timer) & 0xFF >= 0x96:
			close_door(x - first_door)


## $B707: redraw changed doors as characters and resize their wall lines.
func _doors_redraw() -> void:
	var changed := false
	for x in range(first_door, end_door):
		var s := mem.byte(0x1240 + x)
		if s & 0x20 == 0:
			continue
		mem.put(0x1240 + x, s & 0xDF)
		changed = true
		var e: int = t.doors + x * 8
		var type := mem.byte(e + 1)
		var ch := mem.byte(e + 2)
		var colour := mem.byte(e + 3)
		var cell := mem.word(e + 4) - 0x0400 - 1
		var rows := mem.byte(0x1260 + x)
		var frame := s & 0x1F
		var v := ((6 - frame) * 8) & 0xFF
		for pair in [[mem.byte(e + 6), 1], [mem.byte(e + 7), 0]]:
			if pair[0] != 0xFF:
				var w: int = _list_start(pair[1], screen) + pair[0]
				mem.put(w + 2, mem.byte(w + 1) + v)
		var width := mem.byte(t.door_widths + type)
		var src := -1
		if type in [3, 6, 8, 11]:
			src = ch + width * frame
		for r in rows:
			var remaining := rows - r
			if frame >= remaining:
				if type < 2:
					_set_char(cell + 1, _char_at(cell))
				else:
					for k in width:
						_set_char(cell + 1 + k, [0, _char_at(cell + 1 + k)[1]])
			else:
				for k in width:
					var code := ch
					if src >= 0:
						code = mem.byte(t.door_chars + src)
						src += 1
					_set_char(cell + 1 + k, [code, colour])
			cell += 40
	if changed:
		refresh_walls()


## v2: the characters drawn over the map tile `tile` (doors, level 2's tank in its colour
## RAM colours; not the lifts, which v2 draws anew), as [cell, char, colour]: Ground
## leaves them out, so its grass doesn't cover the tank's blue.
func recoloured(tile: Vector2i) -> Array:
	var out := []
	for r in 4:
		for c in 4:
			var cell := (tile.y * 4 + r + 5) * 40 + tile.x * 4 + c
			if _chars.has(cell) and not v2_lift_cells.has(cell):
				out.append([cell, _chars[cell][0], _chars[cell][1]])
	return out


## The character at a screen cell: a door's, or the map's.
func _char_at(cell: int) -> Array:
	if _chars.has(cell):
		return _chars[cell]
	var row := cell / 40 - 5
	var col := cell % 40
	if row < 0:
		return [0, 0]
	var tile := _map.get_cell_atlas_coords(Vector2i(col / 4, row / 4))
	var n := tile.y * int(level.data.atlas_columns) + tile.x
	var td: Dictionary = level.tiles[n]
	return [int(td.chars[row % 4][col % 4]), int(td.colours[row % 4][col % 4])]


func _set_char(cell: int, value: Array) -> void:
	_chars[cell] = value
	if cell >= 200:
		_fg_dirty[cell] = true
	if not _overlay.has(cell):
		var sp := Sprite2D.new()
		sp.centered = false
		sp.position = Vector2((cell % 40) * 8, (cell / 40) * 8)
		add_child(sp)
		_overlay[cell] = sp
	_overlay[cell].texture = _char_texture(int(value[0]), int(value[1]) & 15)
	_overlay[cell].visible = not (Smooth.enabled and v2_lift_cells.has(cell))


func _char_texture(code: int, colour: int) -> Texture2D:
	var s := level.screen(screen)
	var key := "%d_%d_%d" % [int(s.gfx_set) * 1000 + int(s.palette), code, colour]
	if _textures.has(key):
		return _textures[key]
	var charset: PackedByteArray = level.charset(int(s.gfx_set))
	var bg := [int(s.colours[0]), int(s.colours[1]), int(s.colours[2])]
	var img := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
	var pal := C64Sprites.PALETTE
	for y in 8:
		var bits := charset[code * 8 + y]
		for px in 8:
			var c: Color
			if colour & 8:
				var v := (bits >> (6 - (px & 6))) & 3
				c = pal[[bg[0], bg[1], bg[2], colour & 7][v]]
			else:
				c = pal[colour] if (bits >> (7 - px)) & 1 else pal[bg[0]]
			img.set_pixel(px, y, c)
	var tex := ImageTexture.create_from_image(img)
	_textures[key] = tex
	return tex


# --- level 3: jets in the scenery, screen 7's lifts ---

func _level3_update() -> void:
	match level.screen(screen).on_update:
		"$7A72":
			_jet(0)
		"$7A77":
			_jet(1)
			_jet(2)
		"$7A81":
			_jet(3)
		"$7A86":
			# screen 7: lift 6 is held at its top while group 0 stands; lifts 7 and 8 reach
			# higher as switches $20, $21 and $1F come on
			var l6: int = t.lifts + 6 * 0x11
			if group(0) & 0xE0:
				mem.put(l6 + 7, 0x81)
				mem.put(l6 + 2, mem.byte(l6 + 1))
			else:
				mem.put(l6 + 2, 0x2C)
			mem.put(t.lifts + 7 * 0x11 + 1, 0x12 if switch_on(0x20) else 0x22)
			var top := 0x2A
			if switch_on(0x21):
				top = 0x04 if switch_on(0x1F) else 0x1A
			mem.put(t.lifts + 8 * 0x11 + 1, top)
			for x in range(3, -1, -1):
				_jet_screen7(x)


## $B170: a jet whose tile animation has just fired (its group's low bits) burns a player
## standing under it (table $B1B6: group, then half-x from and to), throwing them away
## from its middle.
func _jet(x: int) -> void:
	var g := mem.byte(0xB1B6 + x)
	if group(g) & 0x1F == 0:
		return
	set_group(g, group(g) & 0xE0)
	var lo := mem.byte(0xB1BA + x)
	var hi := mem.byte(0xB1BE + x)
	var px := ((player.x - 256) >> 1) & 0xFF
	if px < lo or px >= hi or player.hit_steps:
		return
	player.scorched(1 if (lo + hi) >> 1 < px else 0, 8)


## $7AC9: screen 7's jets (table $7B11: group, half-x from, to, and the line the player
## must be above); crouching ducks them; Metalisis is changed into Hammerfist.
func _jet_screen7(x: int) -> void:
	var g := mem.byte(0x7B11 + x)
	if group(g) & 0x1F == 0:
		return
	set_group(g, group(g) & 0xE0)
	var px := ((player.x - 256) >> 1) & 0xFF
	if px < mem.byte(0x7B15 + x) or px >= mem.byte(0x7B19 + x):
		return
	if player.y >= mem.byte(0x7B1D + x) or player.hit_steps or player.action == Player.Act.CROUCH:
		return
	player.scorched((player.hit_dir ^ 1) & 1, 8)
	if player.character == Player.METALISIS:
		player.force_morph()


# --- level 4: screen 3's lift, the end ---

var _final := 0                 # $13DD: the game is won, the player beams away


func _level4_update() -> void:
	match level.screen(screen).on_update:
		"$7D0E":
			# screen 3: left of $226 the lift waits at the top for a player above line
			# $78, at the bottom otherwise
			if player.x < 0x226:
				var l: int = t.lifts
				var up := player.y < 0x78
				var pos := mem.byte(l + (1 if up else 2))
				mem.put(l + 7, 0x81 if up else 0x80)
				if mem.byte(l + 6) != pos:
					mem.put(l + 6, pos)
					var y := (pos * 4 + 0x3A) & 0xFF
					mem.put(0x6EE2, y)
					mem.put(0x6E22, y)
					refresh_walls()
					player.screen = level.screen(screen)
		"$7D3F":
			# screen 7: the four switches $23-$26 together set $28; switch $27 finishes
			# the boss ($A158), and then the energy machine takes the player away
			if switch_on(0x23) and switch_on(0x24) and switch_on(0x25) and switch_on(0x26):
				mem.put(0x1228, 0xFF)
			if switch_on(0x27) and ending == 0:
				start_ending()
				mem.put(0x7301, 0x40)
				refresh_walls()
			# the closing explosions start over until the player is at the energy machine;
			# there the game is won ($13DD) and the explosions run out
			if ending >= 0x10 and _final == 0:
				if player.charging:
					_final = 1
				else:
					ending = 1
	if _final:
		# $887C: the player stands still at the machine while the explosions run out
		# (then game.gd: Hammerfist and Metalisis part, $A0DD, and the closing text)
		player.view.visible = (clock >> 2) & 1 == 0
