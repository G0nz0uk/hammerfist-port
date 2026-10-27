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
