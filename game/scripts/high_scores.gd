class_name HighScores
## The high score table ($3203, five entries, kept in memory only as on the C64: it lasts
## until the game is closed). Each line is drawn by its own little routine in the
## table: LDA #colour offset / JSR $32B7 / JSR $1CF4 / screen offset / text / 0.
## $32B7 steps a counter ($33) and picks the line's colour from $32CA, so redrawn
## every 2 frames the lines cycle colours; the line being named uses offset 8
## (blue / red).

const CELLS := [0x262, 0x2B2, 0x302, 0x352, 0x3A2]
const PLACES := ["1ST", "2ND", "3RD", "4TH", "5TH"]
const CYCLE := [1, 7, 3, 5, 4, 5, 3, 7, 6, 6, 6, 6, 2, 2, 2, 2]     # $32CA
const HEADING := [0x215, "HIGHEST SCORES", 7]                        # $A358

## [score, name]; names in the game's letters ("[" shows as a dot).
static var table := [[35000, "JAT"], [15000, "NEJ"], [10000, "MAX"], [5000, "AKH"],
	[2000, "JAS"]]
static var _chars := {}


## $8206: where a score goes in the table (it must beat the entry), or -1. The ones
## below move down and the new line gets a blank name.
static func insert(score: int) -> int:
	for i in table.size():
		if score > int(table[i][0]):
			table.insert(i, [score, "   "])
			table.resize(CELLS.size())
			return i
	return -1


## The text of line `i` as $3203 has it: " 1ST...035000...JAT ".
static func line(i: int) -> String:
	return " %s[[[%06d[[[%s " % [PLACES[i], int(table[i][0]), table[i][1]]


## Colour of line `i` on redraw `n` (from 0 after $33 was cleared), `offset` 0 or 8.
static func colour(i: int, n: int, offset := 0) -> int:
	return CYCLE[offset + ((n * CELLS.size() + i + 1) & 7)]


## Draws the table on `ci` for redraw `n`; line `naming` flashes.
static func draw_table(ci: CanvasItem, mem: Memory, n: int, naming := -1) -> void:
	for i in CELLS.size():
		draw_text(ci, mem, CELLS[i], line(i), colour(i, n, 8 if i == naming else 0))


## `text` (the game's letters) from screen cell `cell`, the first `count` characters.
static func draw_text(ci: CanvasItem, mem: Memory, cell: int, text: String, colour: int,
		count := -1) -> void:
	if count < 0:
		count = text.length()
	for k in mini(count, text.length()):
		var code := screen_code(text.unicode_at(k))
		if code:
			var c := cell + k
			ci.draw_texture(char_texture(mem, code, colour), Vector2((c % 40) * 8, (c / 40) * 8))


## $1D26: text bytes to the title character set's codes.
static func screen_code(c: int) -> int:
	if c == 0x20:
		return 0
	return (c + (0xCA if c >= 0x40 else 0xD1)) & 0xFF


## A character of the title / status bar set ($2000), hires in `colour` on black.
static func char_texture(mem: Memory, code: int, colour: int) -> Texture2D:
	var key := code | colour << 8
	if not _chars.has(key):
		var img := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
		for y in 8:
			var bits := mem.byte(0x2000 + code * 8 + y)
			for x in 8:
				if (bits >> (7 - x)) & 1:
					img.set_pixel(x, y, C64Sprites.PALETTE[colour & 15])
		_chars[key] = ImageTexture.create_from_image(img)
	return _chars[key]
