class_name Player
extends Node2D
## The player, rebuilt from the C64 code (update routine $8879 in level 1).
## Coordinates are the game's own: x is 9-bit (screen pixel = x - 280), y is the top
## of the sprite in raster lines (screen pixel = y - 51). tick() runs once per 50 Hz frame.
## Joystick bits are active low, as read from $DC00: 1 up, 2 down, 4 left, 8 right, 16 fire.
## Comments with $xxxx name the routine or variable each part mirrors.

signal exit_zone(entrance: int)
signal out_of_energy

enum { HAMMERFIST, METALISIS }
enum { LEFT, RIGHT }
enum Act { NONE, CROUCH, KICK, PUNCH, UPPERCUT, LOW_PUNCH, FLIP, HIT }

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
var switches := {}             # $1200: level switches; a set switch disables flagged walls
var edges := 0                 # $4D presses since last used (bit set = newly pressed)
var actors: Actors
var riding := false            # $93: on a lift or carried
var hit_dir := 0               # $BD: knock-back direction (bit 0), bit 1 picks the pose set
var hit_steps := 0             # $BE: knock-back steps still to go
var ammo := 40                 # $17 (left counter)
var power := 40                # $18 (right counter)
var danger := 0                # $10: the meter under the eyes
var special := 0               # $19
var score := 0                 # $0B-$0D, kept as a plain number
var joy := 0xFF                # $4E

var _last_joy := 0xFF
var _clock := 0                # $3A
var _last_update := 0          # $13B5
var _probe := 0                # $72 / $73
var _history: Array[Vector2i] = []   # flip positions for bouncing back off walls

@onready var view := PlayerSprite.new()


func _ready() -> void:
	add_child(view)
	_show(STAND_POSES[0][character], delay)


## One 50 Hz frame. `input` is a $DC00-style joystick byte.
func tick(input: int) -> void:
	_clock += 1
	edges |= ~input & (input ^ _last_joy) & 0x1F   # latched press edges ($676C)
	_last_joy = input
	if _clock & 15 == 0 and energy[character ^ 1] < 0x21:
		energy[character ^ 1] += 1    # the resting character recovers enough to swap ($6750)
	_update(input)
	position = Vector2(x - 280, y - 51)
	_check_exits()


func _update(input: int) -> void:
	# standing still reacts to a direction at once, everything else waits for the delay
	var quick := not hold and standing and morph == 0 and not turning and not falling \
			and (input & 0x0F) != 0x0F
	if not quick and _clock - _last_update < delay:
		return
	joy = input
	if morph == 4:
		character ^= 1
	if action != Act.NONE:
		# $88CC: walking into an enemy interrupts anything but the flip
		if action != Act.FLIP and action != Act.HIT and _touch_enemy():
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
	if (joy & 0x0F) != 0x0F:
		_direction()
		return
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
		_move_to(x + dir * WALK_STEP[i], y)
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


func _start_flip(first_step: int) -> void:
	_start(Act.FLIP)
	step = first_step
	_history = [Vector2i(x, y)]


func _run_action() -> void:
	hold = true
	match action:
		Act.CROUCH:
			_crouch()
		Act.FLIP:
			_flip()
		Act.HIT:
			_knocked_back()
		_:
			_sequence()


## $8D00: hold the crouch while down is pressed.
func _crouch() -> void:
	if joy & DOWN == 0:
		standing = true
		_probe = 1
		_show(CROUCH_POSE[character], 4)
	else:
		action = Act.NONE
		step = 0
		_probe = 0
		_show(STAND_POSES[1 if phase & 4 else 0][character], 4)


func _sequence() -> void:
	var seq: Array = SEQUENCES[action]
	_attack_step()
	var i := step + (1 if phase & 4 else 0)
	_show(seq[0][i], seq[1][i])
	step += 2
	if step >= seq[0].size():
		action = Act.NONE


func _flip() -> void:
	if step == 10 and joy & UP == 0:
		edges &= ~UP
		step = 18
	var move: Array = FLIP_MOVE[step / 2]
	var dir := 1 if facing == RIGHT else -1
	_probe = FLIP_PROBE[step / 2]
	var target := Vector2i(x + dir * int(move[0]), y + int(move[1]))
	var blocked := _move_to(target.x, target.y)
	var i := step + (1 if phase & 4 else 0)
	_show(FLIP_POSES[i], FLIP_DELAYS[i])
	# the handsprings' feet hurt what they land on, and she bounces off it ($A5C2)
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
	step += 2
	if step == 18 or step == 30:
		action = Act.NONE


## Attack boxes are tested on these steps of each move (probe, damage):
## kick $8D69 steps 4 and 6, punch $8DF5 steps 2 and 4, uppercut $8F02 step 2,
## low punch $8FB6 step 6. (Breakable walls the probes can also hit are not ported yet.)
const ATTACKS := {
	Act.KICK: {4: [0x0F, 4], 6: [0x0F, 4]},
	Act.PUNCH: {2: [0x0D, 4], 4: [0x0D, 4]},
	Act.UPPERCUT: {2: [0x11, 4]},
	Act.LOW_PUNCH: {6: [0x13, 4]},
}


func _attack_step() -> void:
	if actors == null or not ATTACKS.get(action, {}).has(step):
		return
	var a: Array = ATTACKS[action][step]
	actors.player_attack(probe_box(a[0]), a[1])


## $A564: is the player's body touching an enemy?
func _touch_enemy() -> bool:
	if actors == null:
		return false
	if actors.player_contact(probe_box(_probe)):
		hit_dir = (randi() & 2) | (1 if actors.last_hit_from_left else 0)
		hit_steps = 2
		add_score(-10)                 # $17B0
		return true
	return false


## $9724
func _hurt(amount: int) -> void:
	energy[character] = maxi(0, energy[character] - amount)


## Hit by an enemy's attack ($A485, $B1B6).
func knocked(direction: int, damage: int) -> void:
	hit_dir = direction
	hit_steps = 2
	_hurt(damage)
	add_score(-10)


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


## $A65C: what a pickup gives.
func collect(item: int, points: int = 1) -> void:
	add_score(points)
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


## Pose number of the player table and the delay before the next update ($8D40).
func _show(pose: int, frames: int) -> void:
	_last_update = _clock
	delay = frames
	var flash := morph
	if morph:
		morph -= 1
	view.outline_colour = 7 if flash >= 3 else 0
	view.flash_fill = flash == 4 or flash == 5
	view.facing_left = facing == LEFT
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
	return flags & 0x3F == 0 or not switches.get(flags & 0x3F, false)


## Moves towards (nx, ny), stopping at walls, floors and ceilings. Returns true if a wall
## stopped the horizontal move.
func _move_to(nx: int, ny: int) -> bool:
	var blocked := false
	var b := _box(nx, y)
	var lo := b.position.x
	var hi := b.end.x
	if nx > x:
		for w in screen.walls.right:
			if lo < w[0] and w[0] <= hi and b.end.y >= w[1] and b.position.y < w[2] and _solid(w[3]):
				nx = (w[0] - (hi - ((nx - 256) >> 1)) - 1) * 2 + 256
				blocked = true
				break
	elif nx < x:
		for w in screen.walls.left:
			if lo < w[0] and w[0] <= hi and b.end.y >= w[1] and b.position.y < w[2] and _solid(w[3]):
				nx = (w[0] - (lo - ((nx - 256) >> 1))) * 2 + 256
				blocked = true
				break
	x = nx
	if ny > y:
		var floor_y := _floor_below(y + _bottom(), ny + _bottom())
		if floor_y >= 0:
			ny = floor_y - _bottom() - 1
	elif ny < y:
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
## Only checked near the edges of the screen ($AF36).
func _check_exits() -> void:
	if x >= 264 and x < 594 and y >= 44 and y < 212:
		return
	var hx := (x - 256) >> 1
	for z in screen.zones:
		if int(z.type) < 0x80 and hx >= z.x[0] and hx < z.x[1] and y >= z.y[0] and y < z.y[1]:
			exit_zone.emit(int(z.type))
			return
