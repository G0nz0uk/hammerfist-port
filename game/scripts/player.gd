class_name Player
extends Node2D
## The player, rebuilt from the C64 code (update routine $8879 in level 1).
## Coordinates are the game's own: x is 9-bit (screen pixel = x - 280), y is the top
## of the sprite in raster lines (screen pixel = y - 51). tick() runs once per 50 Hz frame.
## Joystick bits are active low, as read from $DC00: 1 up, 2 down, 4 left, 8 right, 16 fire.
## Comments with $xxxx name the routine or variable each part mirrors.

signal exit_zone(entrance: int)
signal out_of_energy
## v2: an attack or a shot reached this box (game coordinates), whatever it hit. Only
## the v2 scenery listens (things the C64 can't break, like level 1's engine).
signal struck(box: Rect2i)
## v2: where a shot is as it flies (game coordinates): crates it passes may catch fire.
signal shot_at(box: Rect2i)
## v2: the game line of solid scenery's underside over a shot's box rising to it, or -1
## (level 1's engine hangs below the C64's ceiling line; set by game.gd).
var underside := Callable()
## v2: a blow landed on a wall or ceiling at this game point (for dents and cracks).
signal wall_struck(at: Vector2i)
## v2: fire + down facing the screen away from any terminal or panel: her head hit the
## wall behind here (for cracks).
signal wall_butted(at: Vector2i)

enum { HAMMERFIST, METALISIS }
enum { LEFT, RIGHT }
enum Act { NONE, CROUCH, KICK, PUNCH, UPPERCUT, LOW_PUNCH, FLIP, HIT, USE, ENTER, LEAVE }

const UP := 1
const DOWN := 2
const JLEFT := 4
const JRIGHT := 8
const FIRE := 16

## Walk cycle, index phase | char << 3 (| $10 stepping back) ($8A9B, $8ACB, $8AEB).
const WALK_POSES := [3, 4, 3, 2, 1, 0, 1, 2, 0x23, 0x24, 0x23, 0x22, 0x21, 0x20, 0x21, 0x22,
	0x1A, 0x1A, 0x1A, 0x1B, 0x1C, 0x1C, 0x1C, 0x1B, 0x33, 0x33, 0x33, 0x32, 0x31, 0x31, 0x31, 0x32,
	0x19, 0x19, 0x19, 0x18, 0x17, 0x17, 0x17, 0x18, 0x2E, 0x2E, 0x2E, 0x2F, 0x30, 0x30, 0x30, 0x2F]
## Rows $10-$2F are the knocked-back poses: $10 when hit from the front, $20 from behind.
## Using a panel ($906A): poses and delays by step + character.
const USE_POSES := [0x50, 0x51, 0x1D, 0x38, 0x13, 0x34, 0x50, 0x51, 0x1D, 0x38, 0x13, 0x34]
const USE_DELAYS := [5, 5, 5, 5, 5, 5, 8, 8, 3, 3, 5, 5]
## Going through a door ($91C3, +$20 for coming back out): by step + character.
const DOOR_POSES := [
	0x14, 0x35, 0x40, 0x44, 0x14, 0x35, 0x13, 0x34, 0x41, 0x45, 0x48, 0x49, 0x48, 0x49, 0x4A,
	0x4B, 0x43, 0x47, 0x15, 0x36, 0x14, 0x35, 0x4C, 0x4D, 0x4C, 0x4D, 0x4E, 0x4F, 0x16, 0x37,
	0x15, 0x36, 0x16, 0x37, 0x42, 0x46, 0x16, 0x37, 0x15, 0x36, 0x43, 0x47, 0x4A, 0x4B, 0x4A,
	0x4B, 0x48, 0x49, 0x41, 0x45, 0x13, 0x34, 0x16, 0x37, 0x4E, 0x4F, 0x4E, 0x4F, 0x4C, 0x4D,
	0x14, 0x35, 0x13, 0x34]
const DOOR_DELAYS := [
	0x08, 0x08, 0x0F, 0x0F, 0x08, 0x08, 0x05, 0x05, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08,
	0x08, 0x08, 0x08, 0x05, 0x05, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08,
	0x05, 0x05, 0x08, 0x08, 0x0F, 0x0F, 0x08, 0x08, 0x05, 0x05, 0x08, 0x08, 0x08, 0x08, 0x08,
	0x08, 0x08, 0x08, 0x08, 0x08, 0x05, 0x05, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08, 0x08,
	0x08, 0x08, 0x05, 0x05]
const WALK_STEP := [4, 4, 2, 6, 4, 5, 2, 6, 4, 6, 8, 4, 8, 5, 6, 8,
	4, 4, 2, 6, 4, 5, 2, 6, 2, 4, 4, 2, 4, 3, 4, 3]
const WALK_DELAY := [4, 5]
const TURN_POSES := [[0x13, 0x34], [0x15, 0x36]]   # [phase & 4][char] ($8CC7)
const CROUCH_POSE := [0x0F, 0x27]                  # $8CCB
const STAND_POSES := [[3, 0x23], [1, 0x21]]        # [phase & 4][char] ($8CCD)

## Fixed sequences: [poses, delays], indexed by step (+1 when phase & 4); step goes up in 2s.
const SEQUENCES := {
	Act.KICK: [[0x39, 0x39, 0x25, 0x25, 0x26, 0x26, 0x26, 0x26, 0x25, 0x25, 0x23, 0x21],
		[3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5]],                                          # $8D69
	Act.PUNCH: [[5, 8, 6, 9, 6, 9, 7, 0x0A, 5, 8, 3, 1],
		[3, 3, 3, 3, 3, 3, 3, 3, 5, 5, 5, 5]],                                          # $8DF5
	Act.UPPERCUT: [[0x10, 0x0B, 0x11, 0x0C, 0x11, 0x0C, 0x10, 0x0B, 3, 1],
		[3, 3, 4, 4, 4, 4, 5, 5, 5, 5]],                                                # $8F02
	Act.LOW_PUNCH: [[5, 8, 0x12, 0x0D, 0x0E, 0x0E, 0x1E, 0x1E, 0x1E, 0x1E, 0x0E, 0x0E, 3, 1],
		[3, 3, 5, 5, 3, 3, 4, 4, 4, 4, 4, 4, 4, 4]],                                    # $8FB6
}

## Metalisis handsprings ($9A52): poses/delays by step (+1 when phase & 4), move per step,
## collision probe per step. Steps 0-16 are two handsprings; holding up at step 10 jumps to
## step 18, a somersault that ends at step 28.
const FLIP_POSES := [0x3A, 0x3A, 0x28, 0x28, 0x29, 0x29, 0x2A, 0x2A, 0x2B, 0x2B, 0x2C, 0x2C,
	0x2D, 0x2D, 0x3B, 0x3B, 0x23, 0x21, 0x2B, 0x2B, 0x2C, 0x2C, 0x2D, 0x2D, 0x2D, 0x2D,
	0x3B, 0x3B, 0x23, 0x21]
const FLIP_DELAYS := [6, 6, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 10, 10, 5, 5,
	4, 4, 5, 5, 5, 5, 3, 3, 10, 10, 5, 5]
const FLIP_MOVE := [[0, 0], [12, 0], [24, -24], [0, 24], [12, 0], [24, -24], [6, 17], [4, 7],
	[0, 0], [10, -15], [22, -25], [6, 7], [8, 17], [0, 16], [0, 0]]
const FLIP_PROBE := [1, 2, 3, 4, 5, 7, 8, 10, 0, 6, 7, 8, 9, 10, 0]

## Collision probe boxes relative to (x / 2 - 128, y) ($7EBC top, $7ED1 bottom,
## $7EE6 left, $7EFB right, in half pixels horizontally).
const PROBE_TOP := [0, 9, -1, 26, 0, 0, 0, 21, 0, 0, 0, 4, 7, 7, 15, 15, -3, -10, 25, 25, 0]
const PROBE_BOTTOM := [41, 41, 17, 41, 41, 11, 15, 41, 41, 41, 41, 16, 16, 16, 22, 22, 16, 16,
	33, 33, 17]
const PROBE_LEFT := [1, 1, 6, -2, 6, 1, 1, -7, 4, 4, 1, 2, 6, 6, 6, 6, 2, 2, 8, 8, 0]
const PROBE_RIGHT := [11, 11, 12, 11, 11, 12, 12, 12, 11, 11, 11, 10, 16, 20, 16, 20, 8, 8,
	14, 17, 12]

const FALL_STEP := 12
## Shot speeds by frames since the last move ($BA1C up, $BA20 down, $BA24 across).
const SHOT_UP := [3, 6, 9, 12]
const SHOT_DOWN := [3, 6, 9, 12]
const SHOT_ACROSS := [4, 8, 12, 14]
const SHOT_FRAMES := [0x65, 0x65, 0x3A, 0x3A, 0x64, 0x64]     # $BA28 (table B) by $84
## Where the spark goes when a shot hits a wall ($BA34 x/2, $BA3A y) by $84.
const SPARK_DX := [-2, 6, 0, 6, 3, 3]
const SPARK_DY := [0, 0, 0, 0, -8, -8]
const FEET := 42

var sprites: C64Sprites:
	set(v):
		sprites = v
		view.sprites = v
var screen: Dictionary        # current screen of level.json (walls, zones)

var x := 416
var y := 184
var character := HAMMERFIST    # $45
var facing := RIGHT            # $4F
var phase := 0                 # $50 walk phase, bit 2 picks the alternate stance
var standing := true           # $51
var backwards := false         # $53
var turning := false           # $54
var stepping_back := 0         # $91
var delay := 5                 # $57
var hold := false              # $58: wait for the delay even when a direction is pressed
var action := Act.NONE         # $59
var step := 0                  # $5A
var morph := 0                 # $52 character change countdown
var falling := false           # $76 != 0
var fall_start := 0            # $76
var energy := [0xC0, 0xC0]     # $0E / $0F, 0-$E0
var state: LevelState          # switches and the live wall lists
var edges := 0                 # $4D presses since last used (bit set = newly pressed)
var actors: Actors
var riding := false            # $93: beaming in at the start of a level
var hit_dir := 0               # $BD: knock-back direction (bit 0), bit 1 picks the pose set
var hit_steps := 0             # $BE: knock-back steps still to go
var ammo := 40                 # $17 (left counter)
var power := 40                # $18 (right counter)
var danger := 0                # $10: the meter under the eyes
var special := 0               # $19
var score := 0                 # $0B-$0D, kept as a plain number
## Dev option (F9 in the game): energy, ammo and power never go down.
static var unlimited_energy := false
var weapon := 0                # $5B: 0 fists, 1 gun (ammo), 2 power punch (power)
## The shot, or the sparkle where something was struck: they share $7D-$84.
var shot_x := 0                # $7D/$7E
var shot_y := 0                # $7F, 0 = nothing
var shot_dir := 0              # $84: bit 0 right, bit 1 falling, 4/5 going up
var shot_effect := 0           # $80: step of the sparkle sequence, 0 = a moving shot
var blasts: Blasts             # v2: draws the sparkle sequences instead (set by Game)
var _shot_time := 0            # $13B6
var _crouch_taps := 0          # $13A8
var facing_screen := 0         # $55: 1 just turned, 2 facing into the screen
var in_doorway := 0            # $56: came out of a door, facing out
var _fire_taps := 0            # $13A7: fire tapped three times turns to face the screen
var _door_param := 0           # $9B: the zone the door action started on
var charging := false          # $13D4: at the energy machine
var status: StatusBar
var joy := 0xFF                # $4E

var _last_joy := 0xFF
var _clock := 0                # $3A
var _last_update := 0          # $13B5
var _probe := 0                # $72 / $73
var _history: Array[Vector2i] = []   # flip positions for bouncing back off walls
var _flip_drop := false              # the first hop is coming down over a drop
var _wall_hit := false               # $A1: this move has struck a wall or an enemy
var _last_wall: Array = []           # the wall entry the last move stopped at
## v2 (Smooth): what is drawn between the C64's updates.
var _drawn := Vector2.ZERO           # where the sprite was drawn last frame
var _glide_from := Vector2.ZERO      # where it was drawn when the pose last changed
var _shown_at := 0                   # _clock of the last _show
var _prev_pose := -1                 # the pose before, for the in-between

@onready var view := PlayerSprite.new()
var shot_view := Sprite2D.new()


func _ready() -> void:
	add_child(view)
	shot_view.centered = false
	shot_view.visible = false
	shot_view.top_level = true
	add_child(shot_view)
	_show(STAND_POSES[0][character], delay)


## One 50 Hz frame. `input` is a $DC00-style joystick byte.
func tick(input: int) -> void:
	_clock += 1
	edges |= ~input & (input ^ _last_joy) & 0x1F   # latched press edges ($676C)
	_last_joy = input
	if _clock & 15 == 0 and energy[character ^ 1] < 0x21:
		energy[character ^ 1] += 1    # the resting character recovers enough to swap ($6750)
	_update(input)
	_shot_update()
	position = Vector2(x - 280, y - 51)
	# $BCE5: in one of the screen's boxes the player goes behind the scenery
	z_index = 0 if state and state.behind((x - 256) >> 1, y) else 1
	_present()
	_check_exits()


## v2: glide the sprite towards the player's position over the pose's delay, and show
## the in-between for the first part of it. The game's own position is not touched.
func _present() -> void:
	var since := _clock - _shown_at
	var at := position
	if Smooth.enabled and delay > 0 and _glide_from.distance_to(position) <= Smooth.MAX_GLIDE:
		at = _glide_from.lerp(position, minf(1.0, float(since + 1) / delay))
	view.position = (at - position).round()
	_drawn = at
	view.tween_from = _prev_pose if Smooth.enabled and since < Smooth.tween_frames(delay) else -1
	view.tween_t = float(since) / maxf(1.0, Smooth.tween_frames(delay))


## v2 (Lifts): riding a lift, the sprite is drawn at height `y` (screen pixels); the
## glide carries on from there, so stepping off doesn't jump.
func ride_drawn(y: float) -> void:
	_drawn.y = y
	_glide_from.y = y


func _update(input: int) -> void:
	# standing still reacts to a direction at once, everything else waits for the delay
	var quick := not hold and standing and morph == 0 and not turning and not falling \
			and (input & 0x0F) != 0x0F
	if not quick and _clock - _last_update < delay:
		return
	joy = input
	if riding and state and state.level.name == "level4":
		# level 4's $8882: the player rises from below the ground, 2 lines every 4
		# frames, until above line $C6; then play starts
		hold = true
		if y >= 0xC6:
			y -= 2
			_show(view.pose, 4)
			return
		riding = false
		hold = false
		delay = 4
	if riding:
		# $8879 / $88FB: hidden, flickering between the two characters, until the
		# first press of the joystick
		if morph == 0:
			morph = 6
		hold = true
		if edges & 0x1F == 0:
			view.visible = false
			if morph == 4:
				character ^= 1
			_show(STAND_POSES[0][character], delay)
			return
		riding = false
		view.visible = true
	if morph == 4 and action != Act.USE:
		character ^= 1                     # $88B8 (not at the energy machine)
	if action != Act.NONE:
		# $88CC: walking into an enemy interrupts anything but the flip and going through
		# a door ($0A / $0B)
		if action not in [Act.FLIP, Act.HIT, Act.ENTER, Act.LEAVE] and _touch_enemy():
			_hurt(12)
			_start(Act.HIT)
		_run_action()
		return
	_check_energy()
	if _touch_enemy():
		_hurt(12)
		_start(Act.HIT)
		_run_action()
		return
	if turning:
		_finish_step()
		return
	if _on_floor() == false or falling:
		_fall()
		return
	if hit_steps:
		_start(Act.HIT)              # an enemy's punch landed ($8946)
		_run_action()
		return
	if (facing_screen or in_doorway) and hit_steps == 0:
		_facing_screen()
		return
	if (joy & 0x0F) != 0x0F:
		_fire_taps = 0
		_direction()
		return
	if joy & FIRE == 0 and edges & FIRE:
		_fire_taps += 1
		if _fire_taps >= 3:
			facing_screen = 1          # $8975
	edges &= ~FIRE
	if phase & 1 == 0:
		_stand()
	elif backwards:
		_walk()
	else:
		_advance()


## No direction pressed and the step is finished ($8A57).
func _stand() -> void:
	if character == HAMMERFIST:
		phase &= ~2
	else:
		phase |= 2
	standing = true
	hold = false
	backwards = false
	_walk()


## A direction is pressed ($8AFE).
func _direction() -> void:
	if joy & FIRE == 0:
		_fire()
		return
	_check_morph()
	_steer()


func _steer() -> void:
	var toward := -1
	if joy & JLEFT == 0:
		toward = LEFT
	elif joy & JRIGHT == 0:
		toward = RIGHT
	if toward == -1:
		# up / down only ($8B65)
		if joy & DOWN == 0 and morph == 0:
			phase = (phase + 1) & 6
			_start(Act.CROUCH)
			_crouch()
		elif phase & 1:
			_continue()
		else:
			standing = true
			backwards = false
			_walk()
	elif toward == facing:
		# $8B1E: forwards; a back step in progress finishes first
		if backwards and phase & 1:
			_walk()
		else:
			_advance()
	elif not backwards and phase & 1:
		_advance()                 # $8B5C: finish the forward step
	elif phase & 1 == 0 and not standing:
		_turn()
	else:
		# $8B3F: step backwards
		standing = false
		backwards = true
		hold = true
		stepping_back = 2
		if character == METALISIS:
			phase &= ~2
		_walk()


func _continue() -> void:
	if backwards:
		_walk()
	else:
		_advance()


## Fire held with a direction ($8B95).
func _fire() -> void:
	if morph:
		_steer()
		return
	if not standing:
		# $8C58: walking + fire towards facing = punch or running flip
		var bit := JLEFT if facing == LEFT else JRIGHT
		if joy & bit:
			_steer()
			return
		edges &= ~(JLEFT | JRIGHT | DOWN)
		standing = true
		if character == HAMMERFIST:
			_start(Act.PUNCH)
		else:
			_start_flip(2)
		if phase & 1:
			_walk_or_stand()
		else:
			_run_action()
		return
	if joy & (JLEFT | FIRE) == 0 and edges & JLEFT:
		_attack(LEFT)
	elif joy & (JRIGHT | FIRE) == 0 and edges & JRIGHT:
		_attack(RIGHT)
	elif joy & (UP | FIRE) == 0 and edges & UP:
		edges &= ~(UP | FIRE)
		if character == HAMMERFIST:
			_start(Act.UPPERCUT)
			_run_action()
		else:
			_start_flip(0)
			_run_action()
	elif joy & (DOWN | FIRE) == 0 and edges & DOWN:
		edges &= ~(DOWN | FIRE)
		if character == HAMMERFIST:
			_start(Act.LOW_PUNCH)
			_run_action()
		else:
			_turn()
	else:
		standing = true
		_finish_step()


func _walk_or_stand() -> void:
	if phase & 1 == 0:
		_stand()
	elif backwards:
		_walk()
	else:
		_advance()


func _attack(dir: int) -> void:
	facing = dir
	_start(Act.KICK if character == METALISIS else Act.PUNCH)
	edges &= ~(JLEFT | JRIGHT | DOWN)
	_run_action()


## Up pressed without fire: change character if the other one has energy ($8C2A).
func _check_morph() -> void:
	if joy & UP or not edges & UP or morph:
		return
	if energy[character ^ 1] >= 0x21:
		morph = 6
		hold = true
		Sound.effect(Sound.MORPH)
	edges &= ~UP


## Turn round ($8C90).
func _turn() -> void:
	turning = true
	standing = true
	hold = true
	facing ^= 1
	phase |= 2
	_show(TURN_POSES[1 if phase & 4 else 0][character], 6)


## $898C: start the next step of the walk cycle.
func _advance() -> void:
	standing = false
	hold = true
	phase = (phase + 1) & 7
	_finish_step()


## $899D
func _finish_step() -> void:
	turning = false
	backwards = false
	_walk()


## $89A3: move by the step distance (when walking) and show the walk pose.
func _walk() -> void:
	var i := phase | character << 3
	if not standing:
		if stepping_back:
			i |= 0x10
		var dir := 1 if (facing == RIGHT) != backwards else -1
		_probe = 0
		if _move_to(x + dir * WALK_STEP[i], y) and _last_wall[3] & 0x40 and action != Act.HIT:
			_harmful_wall(0 if dir > 0 else 1)                       # $89E9 -> $B168
			return
	if backwards:
		phase = (phase - 1) & 7
		i = phase | character << 3
	i &= 0x0F
	var d: int = WALK_DELAY[i >> 3]
	if action == Act.HIT:
		i |= 0x10 if hit_dir & 2 else 0x20
	if stepping_back:
		stepping_back -= 1
	_show(WALK_POSES[i], d)


## $AE3C / $AE6B: drop 12 lines per update until a floor is within reach.
func _fall() -> void:
	_probe = 0
	if not falling:
		falling = true
		fall_start = y
		hold = true
	var floor_y := _floor_below(y + FEET - 1, y + FEET - 1 + 13)
	if floor_y >= 0:
		y = floor_y - FEET
		falling = false
		Sound.effect(Sound.THUD)                # $AEEE
		hold = false
		_start(Act.CROUCH)
		_show(CROUCH_POSE[character], mini(32, (y - fall_start) / 8 + 8))
		return
	y = mini(y + FALL_STEP, 255)
	phase &= ~1
	_show(WALK_POSES[phase | character << 3], 3)


func _start(act: Act) -> void:
	action = act
	step = 0
	hold = true
	_wall_hit = false
	_dented = false


func _start_flip(first_step: int) -> void:
	_start(Act.FLIP)
	step = first_step
	_flip_drop = false
	_history = [Vector2i(x, y)]
	if state:
		state.lifts_flip_start()                 # $9A31


func _run_action() -> void:
	hold = true
	match action:
		Act.CROUCH:
			_crouch()
		Act.FLIP:
			_flip()
		Act.HIT:
			_knocked_back()
		Act.USE:
			_use()
		Act.ENTER, Act.LEAVE:
			_through_door(action == Act.LEAVE)
		_:
			_sequence()


## $8D00: hold the crouch while down is pressed.
func _crouch() -> void:
	if joy & DOWN == 0:
		standing = true
		_probe = 1
		# fire tapped twice while crouching changes weapon ($8D27, $98E1)
		if joy & FIRE == 0 and edges & FIRE:
			edges &= ~FIRE
			_crouch_taps += 1
			if _crouch_taps >= 2:
				_crouch_taps = 0
				weapon = 1 if weapon >= 2 else weapon + 1
		_show(CROUCH_POSE[character], 4)
	else:
		action = Act.NONE
		step = 0
		_probe = 0
		_crouch_taps = 0
		_show(STAND_POSES[1 if phase & 4 else 0][character], 4)


func _sequence() -> void:
	var seq: Array = SEQUENCES[action]
	_attack_step()
	var i := step + (1 if phase & 4 else 0)
	_show(seq[0][i], seq[1][i])
	step += 2
	if step >= seq[0].size():
		action = Act.NONE
		return
	_gun()


func _flip() -> void:
	if _flip_drop:
		_flip_down()
		return
	if step == 10 and joy & UP == 0:
		edges &= ~UP
		step = 18
	var move: Array = FLIP_MOVE[step / 2]
	var dir := 1 if facing == RIGHT else -1
	_probe = FLIP_PROBE[step / 2]
	var target := Vector2i(x + dir * int(move[0]), y + int(move[1]))
	var blocked := false
	var landed := false
	if step == 22 and int(move[1]) > 0:
		# $9D44: this step looks for a floor at the target first; landing there ends the
		# move without testing walls (and skips the next step's move)
		var ox := x
		x = target.x
		var floor_y := _floor_below(y + _bottom(), target.y + _bottom())
		if floor_y >= 0:
			y = floor_y - _bottom() - 1
			landed = true
		else:
			x = ox
	if not landed:
		blocked = _move_to(target.x, target.y)
	if step == 6 and _floor_below(y + _bottom(), y + _bottom() + 1) < 0:
		# $9BDC / $9DD0: the first hop comes down over a drop: she goes down to what is
		# below and lands on her hands there (pose $52, a thud and a spark), and the second
		# hop starts from that height (level 4 screen 5: ledge, box, roof); nothing below,
		# and she just falls. The C64 puts her down there at once; here she comes down
		# FALL_STEP lines an update in the hop's pose first, so it reads as a fall.
		if _floor_below(y + _bottom(), 255) < 0:
			action = Act.NONE
			return
		_flip_drop = true
		_flip_down()
		return
	var i := step + (1 if phase & 4 else 0)
	_show(FLIP_POSES[i], FLIP_DELAYS[i])
	# the handsprings' feet hurt what they land on, and she bounces off it ($A5C2)
	if (step == 2 or step == 4) and blocked and not _last_wall.is_empty() and state:
		state.hit_entry(_last_wall[4], 0x46)          # $804B
	if (step == 2 or step == 4) and actors and actors.player_attack(probe_box(_probe), 6):
		blocked = true
	if blocked and step in [2, 4, 8, 10, 18, 20]:
		# bounce back off the wall to where this handspring started ($9E25, action 13)
		var back: Vector2i = _history[maxi(0, _history.size() - 2)]
		x = back.x
		y = back.y
		action = Act.NONE
		return
	_history.append(Vector2i(x, y))
	# $9D44: landing early on a floor skips the next step's move
	if landed:
		step += 2
	step += 2
	if step == 18 or step == 30:
		action = Act.NONE


## The first hop's way down over a drop (see step 6 in _flip): fall until the floor
## is within reach, then the hand landing, and the second hop goes on from there.
func _flip_down() -> void:
	var dir := 1 if facing == RIGHT else -1
	var floor_y := _floor_below(y + _bottom(), y + _bottom() + FALL_STEP)
	if floor_y < 0:
		y = mini(y + FALL_STEP, 255)
		_show(FLIP_POSES[6 + (1 if phase & 4 else 0)], 2)
		return
	_flip_drop = false
	y = floor_y - _bottom() - 1
	_show(0x52, 5)
	Sound.effect(Sound.THUD)
	show_effect(0x0A, x + dir * 10, y + _bottom() - 8)
	_history.append(Vector2i(x, y))
	step += 2


## Attack boxes are tested on these steps of each move (probe, damage):
## kick $8D69 steps 4 and 6, punch $8DF5 steps 2 and 4, uppercut $8F02 step 2,
## low punch $8FB6 step 6.
const ATTACKS := {
	Act.KICK: {4: [0x0F, 4], 6: [0x0F, 4]},
	Act.PUNCH: {2: [0x0D, 4], 4: [0x0D, 4]},
	Act.UPPERCUT: {2: [0x11, 4]},
	Act.LOW_PUNCH: {6: [0x13, 4]},
}
## Before that, wall probes on these steps (first and last step, probes, upwards):
## a wall struck takes the blow instead (its screen handler may break it).
const WALL_PROBES := {
	Act.KICK: [4, 5, [0x0E, 0x0F], false],
	Act.PUNCH: [2, 7, [0x0C, 0x0D], false],
	Act.UPPERCUT: [2, 7, [0x10, 0x11], true],
	Act.LOW_PUNCH: [6, 9, [0x12, 0x13], false],
}


var _dented := false           # v2: this blow has already marked a wall


## v2: a blow that ends within a few pixels of the wall it faces looks as if it lands, so
## the wall is marked too (the C64 counts it as a miss; nothing else changes).
func _dent_near_wall(b: Rect2i) -> void:
	const REACH := 12                                    # pixels (the box is in game x)
	var list: Array = screen.walls.right if facing == RIGHT else screen.walls.left
	for w in list:
		if not _solid(w[3]) or b.end.y < w[1] or b.position.y >= w[2]:
			continue
		var wx: int = w[0] * 2 + 256
		var gap: int = wx - b.end.x if facing == RIGHT else b.position.x - wx
		if gap >= -1 and gap <= REACH:
			_dented = true
			wall_struck.emit(Vector2i(w[0] * 2 + 256, clampi(b.get_center().y, w[1], w[2])))
			return


func _attack_step() -> void:
	if WALL_PROBES.has(action) and not _wall_hit:
		var w: Array = WALL_PROBES[action]
		if step >= w[0] and step <= w[1]:
			for probe in w[2]:
				var entry := probe_wall(probe, w[3])
				if not entry.is_empty():
					_wall_hit = true
					if entry[3] & 0x40:
						_harmful_wall(facing ^ 1 if w[3] else 0)
					elif state:
						Sound.effect(Sound.THUD)                 # $8D96
						state.hit_entry(entry[4], 0x44)      # $803F / $8043
					_dented = true
					var b := probe_box(probe)
					if w[3]:                                     # a ceiling: [x0, y, x1]
						wall_struck.emit(Vector2i(b.get_center().x, entry[1]))
					else:                                        # a wall: [x, y0, y1]
						wall_struck.emit(Vector2i(entry[0] * 2 + 256,
							clampi(b.get_center().y, entry[1], entry[2])))
					break
	if ATTACKS.get(action, {}).has(step):
		struck.emit(probe_box(ATTACKS[action][step][0]))
		if not _wall_hit and not _dented:
			_dent_near_wall(probe_box(ATTACKS[action][step][0]))
	if _wall_hit or actors == null or not ATTACKS.get(action, {}).has(step):
		return
	var a: Array = ATTACKS[action][step]
	var damage: int = a[1]
	if action == Act.PUNCH and weapon == 2 and power:
		damage = 12                                   # $A59B: power punch
	# $A5EB: once a blow lands, the rest of the move cannot hit again
	if actors.player_attack(probe_box(a[0]), damage):
		_wall_hit = true


## Shots and power punches, checked on the step a move has just reached.
func _gun() -> void:
	var toward := JLEFT if facing == LEFT else JRIGHT
	match action:
		Act.PUNCH:
			if step == 4 and joy & toward == 0 and joy & FIRE == 0 and weapon == 1:
				_fire_shot(facing, 0x0C, -2)                     # $8EB5
			elif step == 8 and weapon == 2 and power and hit_steps == 0 \
					and joy & toward == 0 and joy & FIRE == 0:
				if not unlimited_energy:
					power -= 1                                   # $8E72: the punch repeats
				_wall_hit = false
				step = 4 if power >= 8 else 2
		Act.UPPERCUT:
			if step == 4 and weapon == 1:
				_fire_shot(facing | 4, -1, -12)                  # $8F7A: straight up
		Act.LOW_PUNCH:
			if step == 8 and weapon == 1:
				_fire_shot(facing | 2, 0x0B, 0x0A)               # $9026: low, then falls


## $1553
func _fire_shot(direction: int, dx: int, dy: int) -> void:
	if _wall_hit or ammo == 0 or shot_y != 0:
		return
	if not unlimited_energy:
		ammo -= 1
	Sound.effect(Sound.SHOT)
	shot_dir = direction
	shot_x = x + (dx if direction & 1 else -dx)
	shot_y = (y + dy) & 0xFF
	_shot_time = _clock
	shot_effect = 0


## $B8C2 / $9923: move the shot, or play the sparkle where something was struck.
func _shot_update() -> void:
	if shot_y == 0:
		shot_view.visible = false
		return
	if shot_effect:
		_effect_update()
		return
	var elapsed := _clock - _shot_time
	if elapsed < 2:
		return
	_shot_time = _clock
	var k := mini(elapsed, 3)
	if shot_x < 256 or shot_x >= 600 or shot_y >= 0xFA or shot_y < 0x44:
		shot_y = 0
		shot_view.visible = false
		return
	var nx := shot_x
	var ny := shot_y
	if shot_dir >= 4:
		ny -= SHOT_UP[k]
	else:
		if shot_dir & 2:
			ny += SHOT_DOWN[k]
		nx += SHOT_ACROSS[k] if shot_dir & 1 else -SHOT_ACROSS[k]
	var hit: Array = []
	if shot_dir >= 4 and Smooth.enabled and underside.is_valid():
		# v2: a shot going up stops at the engine's underside, not inside it
		var under: int = underside.call(_shot_box(nx, ny))
		if under >= 0:
			ny = under - PROBE_TOP[0x0B]
			struck.emit(_shot_box(nx, ny))
			_shot_spark(nx, ny)
			return
	if ny != shot_y:
		var line := _shot_line(nx, shot_y, ny)
		if not line.is_empty():
			if ny > shot_y:
				shot_dir &= 1                    # landed: carries on along the floor
			else:
				hit = line
	if hit.is_empty() and nx != shot_x:
		hit = _shot_wall(nx, ny)
	struck.emit(_shot_box(nx, ny))
	shot_at.emit(_shot_box(nx, ny))
	if not hit.is_empty():
		if state and state.hit_entry(hit[4], 0x84):
			return                               # $8047 took it: the sparkle follows
		_shot_spark(nx, ny)
		return
	if actors and actors.player_attack(_shot_box(nx, ny), 4):
		shot_dir &= 1
		_shot_spark(nx, ny)
		return
	shot_x = nx
	shot_y = ny
	shot_view.texture = sprites.texture("b", SHOT_FRAMES[shot_dir], 7)
	shot_view.flip_h = shot_dir & 1 == 0
	shot_view.position = Vector2(shot_x - 280, shot_y - 51)
	shot_view.visible = true


func _shot_box(sx: int, sy: int) -> Rect2i:
	var saved_x := x
	var saved_y := y
	var saved_facing := facing
	x = sx
	y = sy
	facing = RIGHT if shot_dir & 1 else LEFT
	var b := probe_box(0x0B)
	x = saved_x
	y = saved_y
	facing = saved_facing
	return b


func _shot_wall(sx: int, sy: int) -> Array:
	var b := _shot_box(sx, sy)
	var l := (b.position.x - 256) >> 1
	var r := (b.end.x - 256) >> 1
	var list: Array = screen.walls.right if sx > shot_x else screen.walls.left
	for w in list:
		if l < w[0] and w[0] <= r and b.end.y >= w[1] and b.position.y < w[2] and _solid(w[3]):
			return w
	return []


func _shot_line(sx: int, old_y: int, new_y: int) -> Array:
	var b := _shot_box(sx, new_y)
	var l := (b.position.x - 256) >> 1
	var r := (b.end.x - 256) >> 1
	if new_y > old_y:
		var old_bottom := old_y + PROBE_BOTTOM[0x0B]
		for f in screen.walls.floors:
			if r >= f[0] and l < f[2] and old_bottom < f[1] and b.end.y >= f[1] and _solid(f[3]):
				return f
	else:
		for c in screen.walls.ceilings:
			if r >= c[0] and l < c[2] and b.end.y >= c[1] and b.position.y < c[1] and _solid(c[3]):
				return c
	return []


## $B98C: a spark where the shot hit; a shot fired upwards drops back down.
func _shot_spark(sx: int, sy: int) -> void:
	shot_view.visible = false
	Sound.effect(Sound.SHOT_HIT)
	if shot_dir >= 4:
		shot_dir = (shot_dir & 1) | 2
		shot_x = sx
		shot_y = sy
		return
	shot_y = 0


## A struck object's sparkle ($80 set by the handler): a short run of table A frames.
## The attributes ($99AB) are the same in every level. The frames ($999A, read with
## index 1-16; index 17 is the attributes' first byte, 0) are not: level 1 uses
## $88-$98, level 3 $80-$90, level 4 $74-$84, so they are read from the level.
const EFFECT_ATTRS := [0, 0x14, 0x1C, 0x14, 0x14, 0x1C, 0xFF, 0x14, 0x14, 0xFF, 0x14, 0x1C, 0x1C,
	0xFF, 0x14, 0x14, 0x14, 0xFF]
var _effect_frames := PackedByteArray()


func _find_effect_frames() -> void:
	var b: PackedByteArray = actors.mem.bytes
	var attrs := PackedByteArray(EFFECT_ATTRS)
	var at := b.find(EFFECT_ATTRS[1])
	while at >= 0:
		if at > 17 and b.slice(at - 1, at - 1 + attrs.size()) == attrs:
			_effect_frames = b.slice(at - 18, at)
			_effect_frames[0] = 0
			return
		at = b.find(EFFECT_ATTRS[1], at + 1)
	push_error("effect frames not found")


func show_effect(kind: int, ex: int, ey: int) -> void:
	if _effect_frames.is_empty():
		_find_effect_frames()
	shot_effect = kind
	shot_x = ex
	shot_y = ey
	_shot_time = _clock
	if _v2_effects():                      # v2: drawn by Blasts instead of the white sprites
		var mid := Vector2(ex - 280, ey - 51) + Vector2(12, 10)
		match kind:
			1:
				blasts.pop(mid)              # something bursts
			7:
				blasts.glint(mid)            # a panel used
			_:
				blasts.impact(mid, true)     # a blow lands, not broken yet


## v2: the shot's sparkle sequences (hits, bursts) drawn by Blasts.
func _v2_effects() -> bool:
	return Smooth.enabled and blasts != null


func _effect_update() -> void:
	var attr: int = EFFECT_ATTRS[shot_effect]
	if _clock - _shot_time >= attr & 7:
		_shot_time = _clock
		shot_effect += 1
	var frame: int = _effect_frames[shot_effect]
	if frame == 0:
		shot_y = 0
		shot_effect = 0
		shot_view.visible = false
		return
	attr = EFFECT_ATTRS[shot_effect]
	shot_view.texture = sprites.texture("a", frame, attr >> 4)
	shot_view.flip_h = false
	shot_view.position = Vector2(shot_x - 280, shot_y - 51)
	shot_view.visible = not _v2_effects()


## The wall entry probe `probe` touches at the player's position: a wall in the facing
## direction ($BA61 / $BA76), or a ceiling above when `up` ($BB26 / $BB65). [] if none.
func probe_wall(probe: int, up: bool) -> Array:
	var saved := _probe
	_probe = probe
	var b := _box(x, y)
	_probe = saved
	if up:
		for c in screen.walls.ceilings:
			if b.end.x >= c[0] and b.position.x < c[2] and b.end.y >= c[1] \
					and b.position.y < c[1] and _solid(c[3]):
				return c
		return []
	var list: Array = screen.walls.right if facing == RIGHT else screen.walls.left
	for w in list:
		if b.position.x < w[0] and w[0] <= b.end.x and b.end.y >= w[1] \
				and b.position.y < w[2] and _solid(w[3]):
			return w
	return []


## $B168: touching an electrified wall (flag $40) hurts and throws the player back.
func _harmful_wall(side: int) -> void:
	Sound.effect(Sound.KNOCKED)
	hit_dir = (PlayRng.next() & 2) | (side & 1)
	hit_steps = 2
	add_score(-10)
	_hurt(8)
	_start(Act.HIT)


## $A564: is the player's body touching an enemy?
func _touch_enemy() -> bool:
	if actors == null:
		return false
	if actors.player_contact(probe_box(_probe)):
		hit_dir = (PlayRng.next() & 2) | (1 if actors.last_hit_from_left else 0)
		hit_steps = 2
		Sound.effect(Sound.KNOCKED)
		add_score(-10)                 # $17B0
		return true
	return false


## $9724
func _hurt(amount: int) -> void:
	if unlimited_energy:
		return
	energy[character] = maxi(0, energy[character] - amount)


## Hit by an enemy's attack ($A485, $B1B6).
func knocked(direction: int, damage: int) -> void:
	Sound.effect(Sound.KNOCKED)
	hit_dir = direction
	hit_steps = 2
	_hurt(damage)
	add_score(-10)


## Burnt by a jet of the scenery (level 3, $B1B6 then $9724): thrown back, no points lost.
func scorched(direction: int, damage: int) -> void:
	Sound.effect(Sound.KNOCKED)
	hit_dir = direction
	hit_steps = 2
	_hurt(damage)


## Level 3's $88A8: Metalisis is made to change into Hammerfist (if he has the energy).
func force_morph() -> void:
	if morph:
		return
	if energy[character ^ 1] >= 0x21:
		morph = 6
		hold = true
		Sound.effect(Sound.MORPH)
	edges &= ~UP


## $178D / $17B0 (BCD there, capped at 0 and 999999).
func add_score(points: int) -> void:
	score = clampi(score + points, 0, 999999)


func can_be_hit() -> bool:
	return true          # not while on a ladder or lift (actions 10/11, not ported yet)


## $8A79: out of energy: swap to the other character if they can carry on.
func _check_energy() -> void:
	if morph or energy[character]:
		return
	if energy[character ^ 1] < 0x20:
		out_of_energy.emit()
		return
	morph = 6
	hold = true


## $8A57: both spent: the player stands still in the first walk pose to die.
func stand_to_die() -> void:
	action = Act.NONE
	morph = 0
	phase = 0
	standing = true
	falling = false
	shot_view.visible = false
	_show(WALK_POSES[character << 3], 0)


## $945F: stagger back (or forwards) a couple of steps with the hit poses.
func _knocked_back() -> void:
	_probe = 0
	standing = false
	turning = false
	_check_energy()
	if not _on_floor():
		action = Act.NONE
		_fall()
		return
	if phase & 1 == 0 and hit_steps == 0:
		backwards = false
		action = Act.NONE
		standing = true
		return
	if hit_steps < 2 and joy & (UP | FIRE) != UP | FIRE:
		hit_steps = 0
	backwards = (hit_dir ^ facing) & 1 == 1
	var p := phase & 3
	var count := false
	if not backwards:
		if p == 0:
			phase ^= 2
		count = p == 0 or p == 2
	else:
		if p == 2:
			phase ^= 2
		count = p == 0 or p == 2
	if count and hit_steps:
		hit_steps -= 1
	if backwards:
		_walk()
	else:
		_advance()


## Space on the keyboard ($98EF) turns to face the screen, like three taps of fire.
func face_screen() -> void:
	if not riding and facing_screen == 0:
		facing_screen = 1


## $855C: facing the screen. Fire + up goes through a door, fire + down uses what is
## there, fire + left / right attacks, left / right walks away.
func _facing_screen() -> void:
	hold = true
	standing = true
	phase &= ~4
	_fire_taps = 0
	if phase & 1:
		_finish_step()
		return
	if facing_screen == 1:
		facing_screen = 2
		_face_pose()
		return
	if joy & FIRE:
		_check_morph()
		if joy & JLEFT == 0:
			_leave_screen(LEFT)
			_steer()
		elif joy & JRIGHT == 0:
			_leave_screen(RIGHT)
			_steer()
		else:
			_face_pose()
		return
	if morph:
		_face_pose()
		return
	var sides := (~joy) & edges & (JLEFT | JRIGHT)
	if sides:
		_leave_screen(LEFT if sides & JLEFT else RIGHT)
		_fire()
		return
	if joy & UP == 0 and edges & UP:
		edges &= ~UP
		_start(Act.LEAVE if in_doorway else Act.ENTER)
		_through_door(action == Act.LEAVE)
		return
	if in_doorway == 0 and joy & DOWN == 0 and edges & DOWN:
		edges &= ~DOWN
		_start(Act.USE)
		_use()
		return
	_face_pose()


func _face_pose() -> void:
	hold = false
	var poses := TURN_POSES[0] if facing_screen else TURN_POSES[1]
	_show(poses[character], 5)


## Turning away from the screen shuts the door the player was standing at ($A175).
func _leave_screen(dir: int) -> void:
	facing = dir
	if state:
		var z := state.zone_at(x, y, true)
		if not z.is_empty() and int(z.param) & 0x80 == 0:
			state.close_door(int(z.param) & 0x3F)
	facing_screen = 0
	in_doorway = 0


var _butting := false          # v2: this use is against plain wall: it cracks
const BUTT_STEP := 0           # the step her head meets it (a terminal thuds then too)


## $906A: fire + down facing the screen: a terminal opens its door (or shocks), a panel
## switches something over.
func _use() -> void:
	hold = true
	var i := step + character
	_show(USE_POSES[i], USE_DELAYS[i])
	if step == 0 and state:
		var z := state.zone_at(x, y, true)
		var door := false
		if not z.is_empty() and int(z.param) & 0x80 == 0:
			var p := int(z.param)
			if p < 0x40:
				Sound.effect(Sound.THUD)
				door = state.terminal_door(p)
			if p >= 0x40:
				if status:
					status.show_message(StatusBar.SECURITY_ACTIVE, 9)
				add_score(-10)                       # an electric terminal: thrown back
				hit_dir = facing
				hit_steps = 2
				action = Act.NONE
				facing_screen = 0
				return
		if not door and state.use_panel(x, y):
			add_score(150)
			show_effect(7, x, y - 4)
			step = 6
			return
		_butting = z.is_empty() and not charging and Smooth.enabled
	if step == BUTT_STEP and _butting:            # v2: her head meets the wall
		_butting = false
		wall_butted.emit(Vector2i(x + 12, y - 4))   # (just above it, so it shows)
		Sound.effect(Sound.THUD)
	if step == 2 and charging:
		if joy & (UP | JLEFT | JRIGHT) != UP | JLEFT | JRIGHT:
			edges &= ~UP
			charging = false
		else:
			_charge()
			return                               # holds on this step while charging
	step += 2
	if step == 6 or step >= 12:
		action = Act.NONE


## $91C3 / $91BF: walk into the doorway, the door shuts behind, the zone takes the player
## to the next screen's door, which opens to let them out.
func _through_door(back: bool) -> void:
	hold = true
	var off := 0x20 if back else 0
	if step == 0:
		var z: Dictionary = state.zone_at(x, y, true) if state else {}
		if z.is_empty():
			if _floor_flags() & 0x80:
				action = Act.NONE
				return
		else:
			_door_param = int(z.param)
			if _door_param & 0x80 or state.door_open(_door_param & 0x3F):
				step = 0x14 if screen.screen >= 3 and screen.screen < 7 else 8
	var i := step + off + character
	_show(DOOR_POSES[i], DOOR_DELAYS[i])
	step += 2
	if step == 8 or step == 0x14 or step == 0x20:
		action = Act.NONE
		return
	if step == 0x0E or step == 0x1A:
		view.visible = false
		if _door_param & 0x80 == 0 and state.door_state(_door_param & 0x3F) & 0xDF:
			state.close_door(_door_param & 0x3F)
			step -= 2
			return
		var z := state.zone_at(x, y, false, true)
		if not z.is_empty():
			var t := facing_screen
			facing_screen = in_doorway
			in_doorway = t
			exit_zone.emit(int(z.type) & 0x3F)
	elif step == 0x10 or step == 0x1C:
		view.visible = false
		var z := state.zone_at(x, y, true)
		if not z.is_empty() and int(z.param) & 0x80 == 0:
			var d := int(z.param) & 0x3F
			if not state.door_open(d):
				state.open_door(d)
				state.door_timer(d)
				step -= 2
	elif step == 0x12 or step == 0x1E:
		view.visible = true


## $9135: the energy machine: both characters gain energy (and the score pays for it);
## charge the active one past full and it burns out, swapping to the other.
func _charge() -> void:
	if morph < 1:
		morph = 4
		Sound.effect(Sound.CHARGE)
	add_score(-2)
	var other := character ^ 1
	if energy[other] < 0x21:
		energy[other] += 2
	var e: int = energy[character] + 2
	if e >= 0xE1:
		Sound.effect(Sound.EXPLODE)
		show_effect(1, x, y + 8)
		character ^= 1
		energy[other ^ 1] = 0
		charging = false
		return
	energy[character] = e


func _floor_flags() -> int:
	var b := _box(x, y)
	var feet := y + PROBE_BOTTOM[0] + 1
	for f in screen.walls.floors:
		if b.end.x >= f[0] and b.position.x < f[2] and f[1] == feet:
			return f[3]
	return 0


## $A65C: what a pickup gives.
func collect(item: int, points: int = 1) -> void:
	add_score(points)
	Sound.effect(Sound.DRAIN if item == 0 else Sound.COLLECT)
	var other := character ^ 1
	match item:
		0:
			_hurt(0x14)
		1:
			energy[character] = mini(energy[character] + 6, 0xE0)
		2:
			energy[other] = mini(energy[other] + 6, 0xE0)
		3:
			energy[character] = mini(energy[character] + 6, 0xE0)
			energy[other] = mini(energy[other] + 6, 0xE0)
		4:
			energy[character] = mini(energy[character] + 18, 0xE0)
		5:
			ammo = mini(ammo + 6, 99)
		6:
			power = mini(power + 10, 99)


## The collision probe `probe` at the player's position, in full x coordinates
## (left/top inclusive, right/bottom inclusive as the C64 compares them).
func probe_box(probe: int) -> Rect2i:
	var saved := _probe
	_probe = probe
	var b := _box(x, y)
	_probe = saved
	return Rect2i(b.position.x * 2 + 256, b.position.y, b.size.x * 2, b.size.y)


func current_probe() -> int:
	return _probe


## $14CF: the floor lines the player stands on (current probe).
func floors_under() -> Array:
	if not screen.has("walls"):
		return []                      # no screen yet (straight in from the level viewer)
	var b := _box(x, y)
	var out := []
	for f in screen.walls.floors:
		if b.end.x >= f[0] and b.position.x < f[2] and f[1] == b.end.y + 1 and _solid(f[3]):
			out.append(f)
	return out


## The current probe's box in half-x units ($7E5C: $69-$6D).
func body_box() -> Rect2i:
	return _box(x, y)


## $BB65 with probe 0: would the player hit a ceiling `dy` lines higher up?
func ceiling_above(dy: int) -> bool:
	var saved := _probe
	_probe = 0
	var b := _box(x, y - dy)
	_probe = saved
	for c in screen.walls.ceilings:
		if b.end.x >= c[0] and b.position.x < c[2] and b.end.y >= c[1] 				and b.position.y < c[1] and _solid(c[3]):
			return true
	return false


## Pose number of the player table and the delay before the next update ($8D40).
func _show(pose: int, frames: int) -> void:
	_last_update = _clock
	delay = frames
	var flash := morph
	if morph:
		morph -= 1
	view.outline_colour = 7 if flash >= 3 else 0
	view.flash_fill = flash == 4 or flash == 5
	var left := facing == LEFT
	_prev_pose = view.pose if pose != view.pose and left == view.facing_left else -1
	_glide_from = _drawn
	_shown_at = _clock
	view.tween_from = -1
	view.facing_left = left
	view.pose = pose


# --- collision against the screen's wall lists ($BA76, $BB61, $14CF) ---

func _box(px: int, py: int) -> Rect2i:
	var hx := (px - 256) >> 1
	var left: int = PROBE_LEFT[_probe]
	var right: int = PROBE_RIGHT[_probe]
	if facing == LEFT:
		var l := left
		left = 12 - right
		right = 12 - l
	return Rect2i(hx + left, py + PROBE_TOP[_probe], right - left,
		PROBE_BOTTOM[_probe] - PROBE_TOP[_probe])


func _solid(flags: int) -> bool:
	return state == null or state.solid(flags)


## Moves towards (nx, ny), stopping at walls, floors and ceilings. Returns true if a wall
## stopped the horizontal move.
func _move_to(nx: int, ny: int) -> bool:
	var blocked := false
	_last_wall = []
	var b := _box(nx, ny)                  # $BA40 tests walls at the target height
	var lo := b.position.x
	var hi := b.end.x
	if nx > x:
		for w in screen.walls.right:
			if lo < w[0] and w[0] <= hi and b.end.y >= w[1] and b.position.y < w[2] and _solid(w[3]):
				nx = (w[0] - (hi - ((nx - 256) >> 1)) - 1) * 2 + 256
				blocked = true
				_last_wall = w
				break
	elif nx < x:
		for w in screen.walls.left:
			if lo < w[0] and w[0] <= hi and b.end.y >= w[1] and b.position.y < w[2] and _solid(w[3]):
				nx = (w[0] - (lo - ((nx - 256) >> 1))) * 2 + 256
				blocked = true
				_last_wall = w
				break
	x = nx
	if ny > y:
		var floor_y := _floor_below(y + _bottom(), ny + _bottom())
		if floor_y >= 0:
			ny = floor_y - _bottom() - 1
	elif ny < y or action == Act.FLIP:
		# $BB61: CMP sets carry for a level move too, so the handsprings' level steps
		# test ceilings as well (their taller boxes can reach one); walking ($BA61) doesn't
		b = _box(x, ny)
		for c in screen.walls.ceilings:
			if b.end.x >= c[0] and b.position.x < c[2] and b.end.y >= c[1] \
					and b.position.y < c[1] and _solid(c[3]):
				ny = c[1] - PROBE_TOP[_probe]
				break
	y = ny
	return blocked


func _bottom() -> int:
	return PROBE_BOTTOM[_probe]


## The highest floor line with old_feet < line <= new_feet under the probe, or -1.
func _floor_below(old_feet: int, new_feet: int) -> int:
	var b := _box(x, y)
	var best := -1
	for f in screen.walls.floors:
		if b.end.x >= f[0] and b.position.x < f[2] and old_feet < f[1] and f[1] <= new_feet \
				and _solid(f[3]) and (best < 0 or f[1] < best):
			best = f[1]
	return best


func _on_floor() -> bool:
	var saved := _probe
	_probe = 0
	var b := _box(x, y)
	var feet := y + PROBE_BOTTOM[0] + 1
	var found := false
	for f in screen.walls.floors:
		if b.end.x >= f[0] and b.position.x < f[2] and f[1] == feet and _solid(f[3]):
			found = true
			break
	_probe = saved
	return found


## Exit zones: type < $80 is the entrance to go to ($AF7E with A = 0).
## Only checked near the edges of the screen ($AF36); doors go through _through_door.
func _check_exits() -> void:
	if action == Act.ENTER or action == Act.LEAVE:
		return
	if x >= 264 and x < 594 and y >= 44 and y < 212:
		return
	var hx := (x - 256) >> 1
	for z in screen.zones:
		if int(z.type) < 0x80 and hx >= z.x[0] and hx < z.x[1] and y >= z.y[0] and y < z.y[1]:
			exit_zone.emit(int(z.type))
			return
