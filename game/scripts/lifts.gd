class_name Lifts
extends Node2D
## v2: the lifts, drawn anew and sliding smoothly. The C64 moves a lift half a row (4
## pixels) every 4 frames; here it glides a pixel a frame to where the game has it (and
## the player riding it with it). Each is a deck with a handrail on posts, on a polished
## rod that slides into a ribbed housing fixed in the floor below, shaded across like a
## cylinder in the colours of the C64's lift, a glint running up and down the rod.
## The C64's characters for the lifts and their shafts are hidden while it shows.

const SPEED := 1.0              # pixels a frame the drawn lift follows the game's at

var state: LevelState
var player: Player
var _shown := {}                # lift x -> the top it is drawn at
var _smooth := true
var _clock := 0

## Dark to light, then the highlight and the lamp colour of the C64's lift.
const RAMP := [Color8(0x14, 0x10, 0x30), Color8(0x24, 0x1d, 0x52), Color8(0x35, 0x28, 0x79),
	Color8(0x4c, 0x40, 0x9a), Color8(0x6c, 0x5e, 0xb5), Color8(0x8e, 0x84, 0xd0),
	Color8(0xb8, 0xb2, 0xea), Color8(0xe4, 0xe2, 0xff)]
const LAMP := Color8(0xb8, 0xc7, 0x6f)


func tick(map: TileMapLayer) -> void:
	_clock += 1
	if Smooth.enabled != _smooth:
		_smooth = Smooth.enabled
		state.v2_lifts_refresh()
	visible = Smooth.enabled
	position = map.position
	var lifts := state.v2_lifts()
	var seen := {}
	for l in lifts:
		var y := float(l.y)
		var was: float = _shown.get(l.x, y)
		if absf(was - y) > 8.0:
			was = y                     # a jump (a new screen): no glide
		was = move_toward(was, y, SPEED)
		_shown[l.x] = was
		seen[l.x] = true
		if l.ridden and visible:
			# the player rides the drawn deck, not the C64's: feet locked to it. The lift
			# moves the player after Player.tick placed its node (a frame late) and the
			# player's own glide would trail behind, so the height comes from the game's
			# y now, the deck's glide alone.
			var feet := float(player.y - 51) + roundf(was - y)
			player.view.position.y = feet - player.position.y
			player.ride_drawn(feet)
	for k in _shown.keys():
		if not seen.has(k):
			_shown.erase(k)
	if visible:
		queue_redraw()


func _draw() -> void:
	for l in state.v2_lifts():
		_lift(l, roundf(_shown.get(l.x, float(l.y))))


## A band across a cylinder `w` wide at `x`: the shade of each column (lit from the left).
func _cylinder(x: float, y: float, w: int, h: float, dark: int, light: int) -> void:
	if h <= 0:
		return
	for i in w:
		var f := (i + 0.5) / w
		var v := 1.0 - absf(f - 0.32) / 0.68           # brightest a third across
		draw_rect(Rect2(x + i, y, 1, h), RAMP[clampi(dark + roundi(v * (light - dark)), 0, RAMP.size() - 1)])


func _lift(l: Dictionary, top: float) -> void:
	var x: float = l.x
	var w: int = l.w
	var low_top: float = l.low
	var bottom: float = l.bottom
	# the housing, fixed: from where the rod's foot is with the deck at its lowest, ribbed
	var rod_w := roundi(w * 0.42)
	var house_w := roundi(w * 0.66)
	var hx := x + (w - house_w) / 2
	var house_top := minf(low_top + 14, bottom - 12)
	_cylinder(hx, house_top, house_w, bottom - house_top, 0, 5)
	var ry := house_top + 3
	while ry < bottom:
		draw_rect(Rect2(hx, ry, house_w, 1), RAMP[1])         # ribs
		draw_rect(Rect2(hx + 2, ry + 1, house_w - 5, 1), RAMP[4].darkened(0.1))
		ry += 4
	draw_rect(Rect2(hx - 1, house_top, house_w + 2, 2), RAMP[5])   # its collar
	draw_rect(Rect2(hx - 1, house_top + 2, house_w + 2, 1), RAMP[1])
	# the rod: polished, from under the deck into the housing, a glint sliding on it
	var rx := x + (w - rod_w) / 2
	var rod_top := top + 9
	_cylinder(rx, rod_top, rod_w, house_top - rod_top, 1, 5)
	draw_rect(Rect2(rx + rod_w - 1, rod_top, 1, house_top - rod_top), RAMP[0])
	draw_rect(Rect2(rx, rod_top, rod_w, 1), RAMP[0])          # in the deck's shadow
	var glint := fposmod(_clock * 0.6, 40.0)
	if rod_top + glint < house_top - 1:
		draw_rect(Rect2(rx + roundi(rod_w * 0.3), rod_top + glint, 1, 2), Color(1, 1, 1, 0.8))
	# the deck: a lit edge, its face, the shadow under it, and a lamp at each end
	draw_rect(Rect2(x, top + 5, w, 1), RAMP[7])
	draw_rect(Rect2(x, top + 6, w, 2), RAMP[4])
	draw_rect(Rect2(x, top + 8, w, 1), RAMP[1])
	draw_rect(Rect2(x + 2, top + 9, w - 4, 1), Color(0, 0, 0, 0.5))
	var blink := 1.0 if (_clock / 25) % 2 == 0 else 0.55
	draw_rect(Rect2(x, top + 6, 2, 2), LAMP * Color(blink, blink, blink))
	draw_rect(Rect2(x + w - 2, top + 6, 2, 2), LAMP * Color(blink, blink, blink))
	# the handrail on its posts
	draw_rect(Rect2(x + 1, top, w - 2, 1), RAMP[6])
	var px := x + 1
	while px < x + w - 1:
		draw_rect(Rect2(px, top + 1, 1, 4), RAMP[3])
		px += 4
	draw_rect(Rect2(x + w - 2, top + 1, 1, 4), RAMP[3])
