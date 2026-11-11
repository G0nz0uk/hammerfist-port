class_name Actors
extends Node2D
## Enemies and objects, rebuilt from the C64 actor code (level 1 addresses in comments).
## Up to 4 actors at once ($12DE-$1340, one byte per actor per field), spawned from the
## screen's object records, which live in the level's memory image. Each record names an
## init routine (bytes 1-2), an AI routine run every frame (bytes 3-4), a hitbox (5-6) and an
## animation list ($16-$17). Coordinates are the same as the player's.

const MAX_ACTORS := 4
const MAX_SLOTS := 8
const SPRITE_BUDGET := 5     # hardware sprites 0-4 are the actors'

## Other levels run the same routines from other addresses: level.at() finds level 1's
## tables there, and AIs are dispatched by the level 1 routine they are.

var mem: Memory
var sprites: C64Sprites
var level: LevelData
var player: Player
var tables: Dictionary
var screen := 0
var actors: Array[Actor] = []        # index = actor number, null when free
var order: Array[int] = []           # $12D9: draw order, first = frontmost
var slots: Array[Dictionary] = []    # $12A0: the screen's objects waiting to (re)spawn
var clock := 0                       # $3A/$3B
var state: LevelState                # switches, live wall lists
var enabled := true                  # tests can switch spawning off
var last_hit_from_left := false      # $B5: the last actor the player ran into was on the left


func setup(level_data: LevelData, mem_image: Memory, sprite_data: C64Sprites,
		the_player: Player) -> void:
	level = level_data
	mem = mem_image
	sprites = sprite_data
	player = the_player
	var pose := level.at(0xAA3F)
	tables = {"explode": [level.at(0xAAD3), level.at(0xAB03), level.at(0xAAC1),
			level.at(0xAAB8)], "pickup_anim": level.at(0xAAF4), "pickup_box": level.at(0xA557),
		"item_colours": [level.at(0xA547), level.at(0xA54F)],
		"pickup_pose": [pose + 4, pose + 8, pose + 12, pose + 16, pose]}
	# $8801: LDY $13DC / BEQ / CPY #count: the level's closing explosions
	var b := mem.bytes
	var i := b.find(0xAC)
	while not (b[i + 1] == 0xDC and b[i + 2] == 0x13 and b[i + 3] == 0xF0):
		i = b.find(0xAC, i + 1)
	var j := i + 0x22                                      # STA $1A
	tables.blasts = {"count": b[i + 6], "rec": b[j - 1] | b[j + 3] << 8,
		"x": mem.word(j + 7), "y": mem.word(j + 0x15)}
	actors.resize(MAX_ACTORS)


## Screen entry ($A0F3): forget the actors, queue the screen's objects.
func enter_screen(n: int) -> void:
	screen = n
	for a in actors:
		if a:
			a.free_view()
	actors.fill(null)
	order.clear()
	slots.clear()
	for o in level.screen(n).objects:
		if slots.size() == MAX_SLOTS:
			break
		var rec := Memory.addr(o.address)
		var slot := {"actor": -1, "rec": rec, "delay": mem.byte(rec + 0x1D),
			"param": int(o.param), "time": clock}
		if mem.byte(rec) & 0x08 == 0:
			slot.time -= 0x8000     # not a respawn: due at once
		slots.append(slot)


## One 50 Hz frame: spawn, then run every actor ($87D3, $8377).
func tick() -> void:
	clock += 1
	_spawn()
	for i in order.duplicate():
		var a := actors[i]
		if a == null:
			continue
		if a.state == 0xFF:
			_remove(a)
			continue
		if a.state >= 0xF0:
			_dying(a)
		elif a.state >= 0xC0 and a.state < 0xC4:
			_through_door(a)
		elif a.state == 0xC4:
			_drop_in(a)
		else:
			if a.flags & 0x20 and not _knocked_back(a):
				continue
			_run_ai(a)
		if a.state == 0xFF:
			_remove(a)
	for a in actors:
		if a:
			a.present()
			if a.ai_routine in VEHICLES.get(level.name, []):
				_v2_vehicle(a)
			elif a.ai_routine in SHADED.get(level.name, []):
				_v2_shade(a)


# --- spawning ($87D3, $A38F, $A920) ---

func _used_sprites() -> int:
	var n := 0
	for a in actors:
		if a:
			n += a.size & 0x0F
	return n


func _spawn() -> void:
	if not enabled or state.level_over:
		return
	if state.ending:
		_blast()
		return
	var used := _used_sprites()
	if used >= 4:
		return
	var free := actors.find(null)
	if free < 0:
		return
	for slot in slots:
		if slot.actor >= 0 or slot.delay == 0xFF:
			continue
		if slot.delay != 0 and mini((clock - slot.time) >> 3, 0xFF) < slot.delay:
			continue
		var rec: int = slot.rec
		if (mem.byte(rec + 15) & 0x0F) + used >= SPRITE_BUDGET:
			continue
		if mem.byte(rec) & 9 == 9:
			slot.delay = 0xFF
			continue
		var a := Actor.new(self, free, slot, rec)
		if a.deaths >= mem.byte(rec + 27):
			slot.delay = 0xFF
			a.view.free()
			continue
		actors[free] = a
		slot.actor = free
		if not _run_init(a):
			actors[free] = null
			slot.actor = -1
			a.view.free()
			continue
		a.flags &= ~0x08
		order.append(free)
		add_child(a.view)
		_sort_views()
		return


## $8804: while the level ends, every 8 frames an explosion goes off at the next place in
## the level's table ($7CC1 / $7CCB in level 1: x / 2, y), with the siren; after the last
## one the level is over.
var _blast_time := -8


func _blast() -> void:
	var free := actors.find(null)
	if free < 0:
		return
	var t: Dictionary = tables.blasts
	var n: int = state.ending
	if n >= t.count:
		state.finish_level()
		return
	if clock - _blast_time < 8:
		return
	_blast_time = clock
	Sound.effect(Sound.SIREN)
	var slot := {"actor": free, "rec": t.rec, "delay": 0xFF, "param": 0, "time": clock}
	var a := Actor.new(self, free, slot, t.rec)
	a.x = mem.byte(t.x + n) * 2 + 256
	a.y = mem.byte(t.y + n)
	a.deaths = 0
	a.state = 0xF0
	state.ending = n + 1
	actors[free] = a
	order.append(free)
	add_child(a.view)
	_sort_views()


func _remove(a: Actor) -> void:
	a.write_back()
	a.slot.actor = -1
	actors[a.index] = null
	order.erase(a.index)
	a.free_view()


func _sort_views() -> void:
	# lower hardware sprite numbers are in front, so the first in the order draws last
	for k in range(order.size() - 1, -1, -1):
		move_child(actors[order[k]].view, -1)


# --- shared routines ---

func rand() -> int:
	return PlayRng.next() & 0xFF          # $C0D3 mixes the CIA timer into a table walk


## $AD9D: advance the animation. Returns 0 when not yet due, 1 when it moved on,
## 2 when it moved on and wrapped back to the first entry.
func animate(a: Actor) -> int:
	var e := a.anim + a.anim_i
	var length := mem.byte(e + 2) & 0x7F
	var elapsed := (clock - a.anim_time) & 0xFF
	if elapsed < length:
		return 0
	a.anim_time = clock - (elapsed - length)
	var next := a.anim_i + 3
	if mem.byte(e + 2) & 0x80:
		next = 0
	a.anim_i = next
	return 2 if next == 0 else 1


## $A993
func set_anim(a: Actor, list: int) -> void:
	a.anim = list
	a.anim_i = 0
	a.anim_time = clock


## $B05A: move by the velocity, bouncing off walls, floors and the record's limits.
func move(a: Actor) -> void:
	var ox := a.x
	var oy := a.y
	a.y = (a.y + a.vy) & 0xFF
	a.x += a.vx
	a.update_box()
	var walls: Dictionary = level.screen(screen).walls
	if a.vx > 0:
		if _hits_wall(a, walls.right) or a.x > a.xmax:
			a.x = ox
			a.update_box()
			reverse_x(a)
	elif a.vx < 0:
		if _hits_wall(a, walls.left) or a.x < a.xmin:
			a.x = ox
			a.update_box()
			reverse_x(a)
	if a.vy > 0:
		if _hits_line(a, walls.floors) or a.y >= a.ymax:
			a.y = oy
			a.update_box()
			reverse_y(a)
	elif a.vy < 0:
		if _hits_line(a, walls.ceilings) or a.y < a.ymin:
			a.y = oy
			a.update_box()
			reverse_y(a)


## $AA0B: turn round horizontally (the facing follows the direction of travel).
func reverse_x(a: Actor) -> void:
	a.vx = -a.vx
	a.facing = 0 if a.vx < 0 else 1


## $A9FF
func reverse_y(a: Actor) -> void:
	a.vy = -a.vy


func _solid(flags: int) -> bool:
	return state.solid(flags)


## $1431 with the actor's box ($9865): a wall line inside the box's width.
func _hits_wall(a: Actor, list: Array) -> bool:
	var l := a.half_left()
	var r := a.half_right()
	for w in list:
		if l < w[0] and w[0] <= r and a.bottom >= w[1] and a.top < w[2] and _solid(w[3]):
			return true
	return false


## $1483: a floor or ceiling line inside the box.
func _hits_line(a: Actor, list: Array) -> bool:
	var l := a.half_left()
	var r := a.half_right()
	for f in list:
		if r >= f[0] and l < f[2] and a.bottom >= f[1] and a.top < f[1] and _solid(f[3]):
			return true
	return false


## Player box in full x coordinates ($7E69 + $AE25): Rect2i(left, top, w, h) as the
## C64 compares it (right and bottom inclusive).
func player_box(probe: int) -> Rect2i:
	return player.probe_box(probe)


func _overlaps(a: Actor, b: Rect2i) -> bool:
	return b.end.y >= a.top and b.position.y < a.bottom and b.end.x >= a.left \
			and b.position.x < a.right


## $9732: does the actor's box overlap the player?
func touches_player(a: Actor) -> bool:
	a.update_box()
	return _overlaps(a, player_box(player.current_probe()))


## $7DC8 / $B5C7: horizontal distance from the player's box centre to the actor's,
## positive when the player is to the left.
func player_dx(a: Actor) -> int:
	a.update_box()
	var b := player_box(player.current_probe())
	return (a.left + a.right) - (b.position.x + b.end.x)


# --- AI dispatch: level 1 routines by address ---

func _run_init(a: Actor) -> bool:
	if not _speed_setup(a.init_routine).is_empty():
		return _setup_speed(a, a.init_routine)
	var own := -1
	match level.name:
		"level2":
			own = _level2_init(a)
		"level3":
			own = _level3_init(a)
		"level4":
			own = _level4_init(a)
	if own >= 0:
		return own == 1
	match level.level1_routine(a.init_routine):
		0x7E50:
			if not _place(a):
				return false
			a.state = 0x81                       # sparks first, then the drone/tank
			return true
		0x8435:
			return _path_init(a)
		0x8744:
			return _crate_init(a, _player_column())
		0x875C:
			return _crate_init(a, rand() & 7)
		0x94E3:
			_speed(a, 3, 2)
			return true
		0x97C2:
			return _thrown_init(a)
		0x9559:
			if mem.byte(0x02C3) & mem.byte(0x02C4) & 0x80:
				return false
			return _place(a) and _speed(a, 2, 0)
		_:
			push_warning("actor init $%04X not ported" % a.init_routine)
			return false


## The speed setups ($94E3-$9539 and the like in every level): an optional JSR $80AC
## (place; BCS: give up if it fails), LDA #vx / PHA / LDA #vy, branching into the shared
## STA $1366,X. Returns [place, must place, vx, vy], or [] for any other routine.
var _speed_setups := {}

func _speed_setup(r: int) -> Array:
	if _speed_setups.has(r):
		return _speed_setups[r]
	var out := []
	var a := r
	var place := false
	var must := false
	if mem.byte(a) == 0x20 and mem.word(a + 1) == level.at(0x80AC):
		place = true
		a += 3
		if mem.byte(a) == 0xB0:
			must = true
			a += 2
	var acc := -1
	var pushed := -1
	for i in 12:
		var op := mem.byte(a)
		if op == 0xA9:
			acc = mem.byte(a + 1)
			a += 2
		elif op == 0x48:
			pushed = acc
			a += 1
		elif op == 0xD0:
			a += 2 + mem.sbyte(a + 1)
		else:
			if op == 0x9D and mem.word(a + 1) == 0x1366 and pushed >= 0:
				out = [place, must, pushed, acc]
			break
	_speed_setups[r] = out
	return out


## Runs the speed setup at `r` (see _speed_setup).
func _setup_speed(a: Actor, r: int) -> bool:
	var sp := _speed_setup(r)
	if sp[0] and not _place(a) and sp[1]:
		return false
	return _speed(a, sp[2], sp[3])


func _speed(a: Actor, vx: int, vy: int) -> bool:
	a.vy = vy
	a.vx = vx if a.facing & 1 else -vx
	a.update_box()
	return true


func _run_ai(a: Actor) -> void:
	if a.ai_routine == level.at(0x7DE1):
		_chase(a)                            # the spark spawners' body on its own (level 2)
		return
	match level.name:
		"level2":
			if _level2_ai(a):
				return
		"level3":
			if _level3_ai(a):
				return
		"level4":
			if _level4_ai(a):
				return
	match level.level1_routine(a.ai_routine):
		0x7D42:
			_spark_spawner(a, 0x7B72)
		0x7D49:
			_spark_spawner(a, 0x7BA2)
		0x7DBD:
			_mover(a)
		0x7DAE:
			if a.hp < 4:
				_faller(a, 4)
			else:
				_mover(a)
		0x9566:
			_soldier(a)
		0x84AD:
			_path(a)
		0xA20E:
			_faller(a, 2)
		_:
			_mover(a)


## $80AC: where a (re)spawning actor appears. First time: its start position, unless the
## player is standing on it. Respawns come in through the entrance in the slot's parameter
## (bits 0-5), from a door (modes 0-2) or dropping from the top (mode 3).
func _place(a: Actor) -> bool:
	if a.flags & 0x08 == 0:
		if not touches_player(a):
			return true
		if a.x != a.start_x or a.y != a.start_y:
			a.reset_to_start()
			if not touches_player(a):
				return true
	var param: int = a.slot.param
	if param == 0:
		a.slot.delay = 0xFF
		a.flags &= ~0x08
		return false
	var e: Dictionary = level.data.entrances[param & 0x3F]
	var adjust := mem.byte(int(level.data.tables.entrances) + 3 + (param & 0x3F) * 4)
	a.y = (int(e.y) - adjust) & 0xFF
	a.x = int(e.x)
	a.facing = 1 if a.x < 512 else 0
	if touches_player(a):
		return false
	var mode := param >> 6
	if mode == 3:
		if a.y >= 0x31:
			return true
		a.state = 0xC4
		return true
	# $8141: open door `mode` of the screen and wait in it; it shuts again after a while
	var door := state.first_door + mode
	if mem.byte(0x1240 + door):
		return false
	mem.put(0x1240 + door, 0x40)
	var t := (clock - 0x64) & 0xFF
	mem.put(0x1280 + door, t if t else 0xFF)
	a.state = 0xC0 | mode
	return true


## $96D3: wait for the door, then step out ($970E puts the feet back on the floor).
func _through_door(a: Actor) -> void:
	var door := state.first_door + (a.state & 3)
	if mem.byte(0x1240 + door) & 0x1F != mem.byte(0x1260 + door):
		a.view.visible = false
		return
	var e := int(level.data.tables.entrances) + (int(a.slot.param) & 0x3F) * 4
	a.y = (a.y + mem.byte(e + 3)) & 0xFF
	a.state = 0
	a.anim_time = clock
	a.view.visible = true
	draw_actor(a)


## $AB62: drop in from the top of the screen: on each step of its animation it falls 8
## lines, or as many as it can before a floor (or its lowest point); none left: landed.
func _drop_in(a: Actor) -> void:
	if animate(a) != 0:
		var walls: Dictionary = level.screen(screen).walls
		var oy := a.y
		var step := 8
		while step > 0:
			a.y = oy + step
			a.update_box()
			if not _hits_line(a, walls.floors) and a.y < a.ymax:
				break
			a.y = oy
			step -= 1
		if step == 0:
			a.state = 0
		a.update_box()
	draw_actor(a)


## $7D4D: sparkle until the sequence ends, then become a drone or tank heading for
## the player at a random 1-2 pixel speed per axis.
func _spark_spawner(a: Actor, body_anim: int) -> void:
	if a.state & 0x80:
		if animate(a) == 2:
			a.state = 1
			a.v2_arrive = 8
			a.update_box()
			set_anim(a, body_anim)
			while true:
				a.vx = (rand() & 1) + 1
				a.vy = (rand() & 1) + 1
				if a.vx + a.vy != 4:
					break
			if a.y >= player.y:
				reverse_y(a)
			if a.x >= player.x:
				reverse_x(a)
			move(a)
		draw_actor(a)
		return
	_chase(a)


## $7DE1: animate, steering towards the player (unless flag 2), and move.
func _chase(a: Actor) -> void:
	if animate(a) != 0:
		if not player.riding and a.flags & 0x02 == 0:
			_steer(a)
		move(a)
	draw_actor(a)


## $7DFA: every 20 frames, turn towards the player if within reach.
func _steer(a: Actor) -> void:
	a.counter += 1
	if a.counter < 20:
		return
	a.counter = 0
	var dy := player.y - a.y
	if dy >= 50 or dy < -50:
		return
	var dx := player.x - a.x
	if dx >= 0x50 or dx < -0x50:
		return
	if (dx < 0) != (a.vx < 0):
		reverse_x(a)
	if a.vy != 0 and (dy < 0) != (a.vy < 0):
		reverse_y(a)


## $7DBD: animate and keep moving.
func _mover(a: Actor) -> void:
	if animate(a) != 0:
		move(a)
	draw_actor(a)


## $A215: fall `speed` lines per animation step until a floor; then it is gone
## (a crate dropped from the shelves; clears the shelf's flag in $6BAA).
func _faller(a: Actor, speed: int) -> void:
	if a.state == 0:
		a.state = 1
	if animate(a) != 0:
		var oy := a.y
		a.y += speed
		a.update_box()
		var hit := _floor_hit(a)
		if hit:
			a.y = oy
			for e in range(0, state.t.lifts_end, 0x11):
				var t: int = state.t.lifts + e
				if mem.word(t + 10) == hit.address:
					mem.put(t + 7, mem.byte(t + 7) & 0xFE)
			a.item = 0
			die(a)
			return
	draw_actor(a)


## The floor line under the actor and its address in the level's floor list.
func _floor_hit(a: Actor) -> Dictionary:
	var l := a.half_left()
	var r := a.half_right()
	for f in level.screen(screen).walls.floors:
		if r >= f[0] and l < f[2] and a.bottom >= f[1] and a.top < f[1] and _solid(f[3]):
			return {"address": f[4]}
	return {}


func _player_column() -> int:
	var hx := ((player.x - 256) >> 1) - 0x14
	if hx < 0 or hx >> 4 >= 8:
		return -1
	return hx >> 4


## $875F: a crate drops from the shelf above column `col` if that shelf still has one.
## `shelves` / `xs`: per column, the shelf's offset in the lift table and the x.
func _crate_init(a: Actor, col: int, shelves := 0x8792, xs := 0x879A) -> bool:
	if col < 0:
		return false
	var shelf := mem.byte(shelves + col)
	if mem.byte(state.t.lifts + shelf) < 0x1C:
		return false
	a.y = (rand() & 0x0F) + 0x36
	a.x = mem.byte(xs + col) + 0x37 + 256
	a.update_box()
	return true


## $97C2: now and then the actor in the screen's first slot throws something.
func _thrown_init(a: Actor) -> bool:
	if rand() >= 0x10:
		return false
	var thrower := -1
	if not slots.is_empty():
		thrower = slots[0].actor
	if thrower < 0 or actors[thrower] == null or actors[thrower].y >= 0x90:
		return false
	var t := actors[thrower]
	a.facing = t.facing ^ 1
	_speed(a, 3, 2)
	a.x = t.x
	a.y = t.y
	a.update_box()
	return true


## $8435: the record's list holds alternatives (first whose switch is clear): start
## position, speeds, path and animation.
func _path_init(a: Actor) -> bool:
	var p := mem.word(a.rec + 0x16)
	while mem.byte(p) != 0xFF:
		if not state.switch_on(mem.byte(p)):
			a.x = mem.byte(p + 1) * 2 + 256
			a.y = mem.byte(p + 2)
			a.path_vx = mem.byte(p + 3)
			a.path_vy = mem.byte(p + 4)
			a.path = mem.word(p + 5)
			if a.path & 0xFF00 == 0:
				return false
			set_anim(a, mem.word(p + 7))
			a.facing = mem.byte(a.rec + 10) & 3
			a.path_i = 0
			a.path_n = 0
			a.update_box()
			return true
		p += 9
	return false


## $84AD: follow the path: pairs of (frames, direction bits: 1-2 vertical, 4-8 horizontal,
## 2/8 negative); $FF ends (the object dies), $FE loops.
func _path(a: Actor) -> void:
	if animate(a) != 0:
		while true:
			var b := mem.byte(a.path + a.path_i)
			if b == 0xFF:
				a.item = 0xFF
				die(a)
				return
			if b == 0xFE:
				# $8533: gone (no explosion); the slot brings it back later ($9810)
				a.state = 0xFF
				a.flags |= 0x08
				a.deaths = mini(a.deaths + 1, 0x7F)
				a.slot.time = clock
				a.write_back()
				return
			if a.path_n >= b:
				a.path_i += 2
				a.path_n = 0
				continue
			break
		a.path_n += 1
		var dirs := mem.byte(a.path + a.path_i + 1)
		if dirs == 0:
			draw_actor(a)
			return
		var vy := 0
		if dirs & 3:
			vy = -a.path_vy if dirs & 3 >= 2 else a.path_vy
		var vx := 0
		if (dirs >> 2) & 3:
			vx = -a.path_vx if (dirs >> 2) & 3 >= 2 else a.path_vx
		a.vx = vx
		a.vy = vy
		var ox := a.x
		var oy := a.y
		move(a)
		if a.x == ox and a.y == oy:
			a.path_n = 0xFF
	draw_actor(a)


## $9566: the soldier. Walks the floor; close to the player it punches or kicks, and it
## ducks or blocks when the player's shot comes at it.
func _soldier(a: Actor) -> void:
	if animate(a) == 0:
		draw_actor(a)
		return
	var dx := player_dx(a)                   # difference of box sums: twice the centre gap
	var dist := mini(absi(dx) >> 2, 0xFF)    # $957B: two shifts, so half the centre gap
	var away := ((1 if dx < 0 else 0) ^ a.facing) != 0
	if a.state == 0 and _sees_shot(a):
		set_anim(a, mem.word(level.at(0x960E) + (a.state & 0x3F) * 2))
		_soldier_move(a)
		draw_actor(a)
		return
	if a.state == 0:
		if dist >= 0x64:
			move(a)
		elif dist >= 0x0C or away or absi(a.y - player.y) >= 0x1E:
			_steer(a)
			move(a)
		else:
			a.state = 0x40 | (rand() & 1)
			a.counter = 0
			set_anim(a, mem.word(level.at(0x960E) + (a.state & 0x3F) * 2))
			_soldier_move(a)
		draw_actor(a)
		return
	if a.anim_i == 0:
		a.state = 0
		set_anim(a, level.at(0x7B24))
		draw_actor(a)
		return
	_soldier_move(a)
	draw_actor(a)


## $961E: a shot coming at the soldier across the floor makes him duck ($42) or jump
## ($43) when it is 24-56 pixels away.
func _sees_shot(a: Actor) -> bool:
	if player.shot_y == 0 or player.shot_effect or player.shot_dir >= 4:
		return false
	var d := player.shot_x - a.x
	var from_left := d < 0
	d = mini(absi(d), 0xFF)
	if (0 if from_left else 1) ^ (player.shot_dir & 1) == 0:
		return false                       # flying away from him
	if d < 0x18 or d >= 0x38:
		return false
	var dy := a.y + 0x15 - player.shot_y
	if dy < 0:
		if dy < -0x15:
			return false
		a.state = 0x43
	elif dy < 0x23:
		a.state = 0x42
	else:
		return false
	a.counter = 0
	return true


func _soldier_move(a: Actor) -> void:
	var step := a.counter
	a.counter += 1
	match a.state & 0x3F:
		0:
			if step == 1:
				enemy_attack(a, 0)
		1:
			if step == 1:
				enemy_attack(a, 1)
		2:
			a.hitbox = mem.word(level.at(0x96BF) + step * 2)
		3:
			a.hitbox = mem.word(level.at(0x96BF) + 8 + step * 2)


# --- level 2's own routines (level 2 addresses) ---

const L2_TANK := 0xB2EB        # screen 3's tank: water height, 0 empty .. $4B full
const L2_TANK_MODE := 0xB2EC   # 0 still, 1 filling, 2 draining
const L2_CART := 0xB2ED        # 1: the cart was pushed off screen 0 into screen 1


## Returns 1 (placed), 0 (not now) or -1 (not one of level 2's).
func _level2_init(a: Actor) -> int:
	var ok := false
	match a.init_routine:
		0x750C:
			# a drip, when the tile animation of group 6 lets one go
			var g := state.group(6)
			if g & 0x1F:
				state.set_group(6, g & 0xE0)
				a.x = 0x138
				a.update_box()
				ok = true
		0x8C1E:
			ok = state.switch_on(8) and _setup_speed(a, 0x8BFE)
		0x8C28:
			ok = state.group(4) & 0xE0 == 0 and _setup_speed(a, 0x8BC2)
		0x8C34, 0x8C49:
			# $8C3A: come in through the entrance if the player swam up into the tank
			if state.entrance == 0x0B:
				a.flags |= 0x08
			ok = _setup_speed(a, 0x8BC2 if a.init_routine == 0x8C34 else 0x8BFE)
		0x98E2:
			# now and then something drops from a random place along the top
			if rand() < 0x10:
				a.y = (rand() & 0x3F) + 1
				a.x = 0x100 + rand() + 0x37
				a.update_box()
				ok = true
		0x99B5:
			ok = mem.byte(L2_TANK_MODE) == 1
		0x99D0:
			if mem.byte(L2_TANK_MODE):
				a.y = 0xDF - mem.byte(L2_TANK)
				ok = true
		0x9A9E:
			ok = mem.byte(L2_CART) == 0 and _setup_speed(a, 0x8BDA)
		0x9AA8:
			ok = mem.byte(L2_CART) != 0 and _setup_speed(a, 0x8BDA)
		_:
			return -1
	return 1 if ok else 0


## Returns false when the AI is not one of level 2's.
func _level2_ai(a: Actor) -> bool:
	match a.ai_routine:
		0x752C:
			# a drip: gone when its animation ends
			if animate(a) == 2:
				a.state = 0xFF
				return true
			draw_actor(a)
		0x8B80:
			# drops in at 2 lines a step down to line $87, then chases the player
			if a.y < 0x87:
				var keep := [a.vx, a.vy]
				a.vx = 0
				a.vy = 2
				_mover(a)
				a.vx = keep[0]
				a.vy = keep[1]
			else:
				_chase(a)
		0x9882:
			_faller(a, 4)
		0x99C0:
			# bubbles while the tank fills
			if mem.byte(L2_TANK) >= 0x4B:
				a.state = 0xFF
				return true
			animate(a)
			draw_actor(a)
		0x99E2:
			_tank_surface(a)
		0x9AB2:
			_cart(a)
		_:
			return false
	return true


## $99E2: the water's surface in screen 3's tank. Filling, it rises a line a step (while the
## screen's first door is shut) and colours the row it reaches as water; draining, it sinks
## and gives the rows their own colours back ($6D0A, 9 a row). Full: it splashes and goes.
func _tank_surface(a: Actor) -> void:
	var step := animate(a)
	if step == 0:
		draw_actor(a)
		return
	if a.state == 2:
		if step == 2:
			a.state = 0xFF
			mem.put(L2_TANK_MODE, 0)
			return
		draw_actor(a)
		return
	var level_now := mem.byte(L2_TANK)
	match mem.byte(L2_TANK_MODE):
		1:
			if state.door_state(0) & 0x1F == 0:
				if level_now >= 0x4B:
					a.state = 2
					set_anim(a, 0x72C6)
					draw_actor(a)
					return
				mem.put(L2_TANK, level_now + 1)
		2:
			if level_now:
				mem.put(L2_TANK, level_now - 1)
			else:
				mem.put(L2_TANK_MODE, 0)
		_:
			draw_actor(a)
			return
	a.y = 0xDF - mem.byte(L2_TANK)
	var row := (a.y - 0x8E) >> 3
	match mem.byte(L2_TANK_MODE):
		1:
			state.paint_row(14 + row, 2, 0x6D0A + 0x63)
		2:
			if row >= 1:
				state.paint_row(14 + row - 1, 2, 0x6D0A + (row - 1) * 9)
	draw_actor(a)


## $9AB2: the cart on screens 0 and 1 creeps right; punched off the left of screen 0 it
## turns up in screen 1, and pushed off the right of screen 1 it is back in screen 0.
func _cart(a: Actor) -> void:
	if animate(a) != 0:
		if a.x >= 0x264:
			mem.put(L2_CART, 0)
			a.state = 0xFF
			return
		if a.x < 0xDC:
			mem.put(L2_CART, 1)
			a.state = 0xFF
			return
		move(a)
		if a.vx < 0:
			reverse_x(a)
	draw_actor(a)


## $9EBF (level 3) / $A236 (level 4): appear at the top, straight above the player.
func _above_player(a: Actor) -> bool:
	a.x = player.x
	a.y = 0x30
	a.update_box()
	return true


# --- level 3's own routines (level 3 addresses) ---

func _level3_init(a: Actor) -> int:
	var ok := false
	match a.init_routine:
		0x91B8:
			ok = state.switch_on(0x04) and _setup_speed(a, 0x9198)
		0x91C2:
			ok = not state.switch_on(0x0C) and _setup_speed(a, 0x9198)
		0x91CC:
			ok = state.switch_on(0x18) and _setup_speed(a, 0x9198)
		0x9EBF:
			ok = _above_player(a)
		0x9CBD:
			# once any of groups 3-9's tiles on screen 5 is destroyed ($013C-$0142)
			for i in range(0x3C, 0x43):
				if mem.byte(0x0100 + i):
					ok = _above_player(a)
					break
		0x83DE:
			ok = _crate_init(a, rand() & 3, 0x842F, 0x8433)
		0x8414:
			if state.switch_on(0x1F):
				a.x = 0x21C
				a.y = 0x48
				a.update_box()
				ok = true
		0x9EEC:
			ok = _place(a) and state.switch_on(0x10) and _speed(a, 3, 2)
		_:
			return -1
	return 1 if ok else 0


func _level3_ai(a: Actor) -> bool:
	match a.ai_routine:
		0x9E4B:
			_faller(a, 2 if a.y < 0x5A else 8)
		0x9E5F:
			_faller(a, 4)
		_:
			return false
	return true


# --- level 4's own routines (level 4 addresses) ---

const L4_DROP := 0x13CD        # x lo, x hi, y: where the dropper let go (y 0: nothing)


func _level4_init(a: Actor) -> int:
	var ok := false
	match a.init_routine:
		0x853E:
			# $853E: what the dropper ($86E2) let go of follows its path from there
			if mem.byte(L4_DROP + 2) and _path_init(a):
				a.x = mem.word(L4_DROP)
				a.y = mem.byte(L4_DROP + 2)
				a.update_box()
				mem.put(L4_DROP + 2, 0)
				ok = true
		0x879B:
			ok = state.switch_on(0x07) and _above_player(a)
		_:
			return -1
	return 1 if ok else 0


func _level4_ai(a: Actor) -> bool:
	match a.ai_routine:
		0x7EB1:
			_chase(a)
		0x86E2:
			# the dropper: within 8 pixels of the player it lets go ($853E picks it up)
			if animate(a) != 0:
				if absi(a.x - player.x) < 8:
					mem.put(L4_DROP, a.x & 0xFF)
					mem.put(L4_DROP + 1, a.x >> 8)
					mem.put(L4_DROP + 2, a.y)
				else:
					mem.put(L4_DROP + 2, 0)
				move(a)
			draw_actor(a)
		0xA1D6:
			_faller(a, 4)
		0xA24A:
			# screen 0's beast: unhurtable while it is right of the player; it comes at
			# the player, and backs off while they change character
			if a.x >= player.x:
				a.hp = 0xFE
			if animate(a) != 0:
				if player.morph:
					a.vx = 2
					a.facing = 1
					a.anim = 0x7BCE
				else:
					a.vx = -2
					a.facing = 0
					a.anim = 0x7BC5
				move(a)
			draw_actor(a)
		_:
			return false
	return true


## Level 2's $8763: every actor blows up, leaving nothing.
func blow_up_all() -> void:
	for a in actors:
		if a:
			a.item = 0xFF
			a.state = 0xF0


# --- combat ---

## $A485: an enemy's punch or kick: attack box (table $A4E7) against the player.
func enemy_attack(a: Actor, which: int) -> void:
	var t := level.at(0xA4E7) + which * 5
	var saved := a.hitbox
	a.hitbox = mem.word(t)
	a.update_box()
	var hit := _overlaps(a, player_box(player.current_probe()))
	a.hitbox = saved
	a.update_box()
	if hit and player.can_be_hit():
		player.knocked(a.facing & 1 | mem.byte(t + 2), 12)


## Checks the player's attack box against every actor ($A5F0 with $B4 = 0).
## Returns the number of actors hit.
func player_attack(box: Rect2i, damage: int) -> int:
	return _player_overlap(box, damage, false)


## The player walking into actors ($A564): returns true when something hurt.
func player_contact(box: Rect2i) -> bool:
	return _player_overlap(box, 1, true) > 0


func _player_overlap(box: Rect2i, damage: int, contact: bool) -> int:
	var hits := 0
	for a in actors:
		if a == null:
			continue
		if a.state & 0x80 and a.state != 0xC4:
			if a.state != 0xFC:
				continue
			if (a.item >= 8) == contact:
				continue
		a.update_box()
		if not _overlaps(a, box):
			continue
		if a.state == 0xFC:
			if a.item >= 8:
				a.item -= 8              # punching a crate releases what is inside
				Sound.effect(Sound.THUD)
				a.counter = 12
				a.hit_time = 3
				hits += 1
			else:
				_collect(a)
			continue
		hits += 1
		last_hit_from_left = a.left + a.right < box.position.x + box.end.x
		_hurt(a, damage, box)
		# $A7EF: twice the damage in points while the enemy still counts
		if mem.byte(a.rec + 27) & 0x7F >= a.deaths:
			player.add_score(2 * damage)
	return hits


## $A72D
func _hurt(a: Actor, damage: int, box: Rect2i) -> void:
	var from_left := (box.position.x + box.end.x) < (a.left + a.right)
	if blasts and Smooth.enabled:           # v2: where the blow lands
		var body := Rect2(a.left, a.top, a.right - a.left, a.bottom - a.top)
		var hit := body.intersection(Rect2(box))
		var mid := (hit if hit.has_area() else body).get_center()
		blasts.impact(mid - Vector2(280, 51), damage >= 2, _soft(a))
	a.hit_count += 1 if damage >= 2 else -1
	if a.hp != 0xFF:
		if a.hp < damage:
			a.hp = 0
			Sound.effect(Sound.EXPLODE)
			die(a)
			# $A7C1: a kill counts towards the screen's goal while the enemy still counts
			if mem.byte(a.rec + 27) & 0x7F >= a.deaths:
				state.add_progress(1)
			return
		a.hp -= damage
	Sound.effect(Sound.HURT)
	if a.flags & 0x20 == 0:
		a.saved_vx = a.vx
		a.saved_vy = a.vy
	a.knock_time = a.knock_length
	a.flags = (a.flags & 0xCF) | 0x20 | (0x10 if from_left else 0)
	a.hit_time = 3


## $A4F1: pushed away for a while after a hit, then back to the old speed.
## Returns true when the AI should still run this frame.
func _knocked_back(a: Actor) -> bool:
	if a.knock_time & 0x0F == 0:
		a.vx = a.saved_vx
		a.vy = a.saved_vy
		a.flags &= 0xCF
		return true
	a.knock_time -= 1
	var push := a.knock_time
	if push >= 0x10:
		push >>= 4
	push = mini(push, 6)
	a.vx = push if a.flags & 0x10 else -push
	a.vy = 0
	move(a)
	draw_actor(a)
	return false


## $9802: start dying; the slot can respawn the actor later.
func die(a: Actor) -> void:
	a.state = 0xF0
	a.flags |= 0x08
	a.deaths = mini(a.deaths + 1, 0x7F)
	a.slot.time = clock
	a.write_back()


## $9E55: explode (size from the record), then leave a pickup unless the item says not.
func _dying(a: Actor) -> void:
	var explode: Array = tables.explode
	match a.state:
		0xF0:
			_v2_death(a)
			match a.size & 0xF0:
				0x00:
					a.size = 1
					a.state = 0xF4
					set_anim(a, explode[0])
				0x10:
					a.size = 1
					a.state = 0xF5
					set_anim(a, explode[1])
				0x20:
					a.size = 2
					a.state = 0xF6
					set_anim(a, explode[2])
				_:
					a.size = 2
					a.state = 0xF7
					set_anim(a, explode[3])
			draw_actor(a)
		0xF4:
			if animate(a) == 2:
				if a.item & 0x80:
					a.state = 0xFF
					return
				_become_pickup(a)
			draw_actor(a)
		0xF5, 0xF6, 0xF7:
			# the big explosions finish with the small one, moved to their middle
			if animate(a) == 2:
				if a.state == 0xF5:
					a.y += 11
				elif a.state == 0xF6:
					a.x += 12
				else:
					a.y += 11
					a.x += 12
				a.size = 1
				a.state = 0xF4
				set_anim(a, explode[0])
			draw_actor(a)
		0xFC:
			_pickup(a)


func _become_pickup(a: Actor) -> void:
	if a.item != 0 and a.hit_count < 0:
		a.item += 8
	a.size = 1
	a.state = 0xFC
	a.counter = 12
	a.hitbox = tables.pickup_box
	a.fall = (rand() & 1) + 2
	set_anim(a, tables.pickup_anim)


## $9F59: a pickup falls to the floor and flickers for a while, then goes.
func _pickup(a: Actor) -> void:
	if animate(a) != 0:
		var oy := a.y
		a.y += a.fall
		a.update_box()
		if _hits_line(a, level.screen(screen).walls.floors):
			a.y = oy
		if a.counter != 1 and a.anim_i >= 6:
			a.anim_i = 0
		if a.anim_i == 0:
			a.counter -= 1
			if a.counter == 0:
				a.state = 0xFF
				return
	# $9FEE: the pickup pose takes the item's colours and icon frame
	var item := a.item - 8 if a.item >= 8 else a.item
	var colour := mem.byte(tables.item_colours[0] + item)
	var pose: Array = tables.pickup_pose
	mem.put(pose[0], colour)
	for k in range(1, 4):
		mem.put(pose[k], colour & 0xEF)
	mem.put(pose[4], mem.byte(tables.item_colours[1] + item))
	a.facing &= 0xFE
	draw_actor(a)
	if Smooth.enabled:
		_v2_bubble(a)


## v2: a pickup is an energy bubble: a glossy see-through sphere in the item's colour,
## lit from the upper left, with a crisp letter in it, wobbling, sparks swirling inside;
## on its last flicker ($9F59: the counter at 1, past the cycle) it pops. Drawn in place
## of the C64's flat disc and star frames; where it is and when it goes don't change.
const BUBBLE_R := 8.0
const BUBBLE_SIZE := Vector2i(25, 23)
## The letter on each item ($A28C/$A29E: 0 the skull, the bad one; 1-4 E; 5 L; 6 P; 7 !).
const BUBBLE_GLYPHS := {
	"skull": [".###.", "#####", "#.#.#", "#####", ".###.", ".###.", ".#.#."],
	"E": ["#####", "#....", "#....", "####.", "#....", "#....", "#####"],
	"L": ["#....", "#....", "#....", "#....", "#....", "#....", "#####"],
	"P": ["####.", "#...#", "#...#", "####.", "#....", "#....", "#...."],
	"!": ["..#..", "..#..", "..#..", "..#..", "..#..", ".....", "..#.."],
}
const BUBBLE_LETTERS := ["skull", "E", "E", "E", "E", "L", "P", "!"]
const BUBBLE_FRAMES := 8
var _bubbles := {}


func _v2_bubble(a: Actor) -> void:
	var item := a.item - 8 if a.item >= 8 else a.item
	var colour := mem.byte(tables.item_colours[0] + item) & 0x0F
	var pose := mem.word(a.anim)                       # where the disc is: its first piece
	var dx := 0
	var dy := 0
	if mem.byte(pose + 2) & 0x40 == 0:
		dx = mem.sbyte(pose + 3)
		dy = mem.byte(pose + 4)
	var middle := Vector2(a.x + dx - 280 + 12, ((a.y + dy) & 0xFF) - 51 + 10)
	var pop := -1
	if a.counter == 1 and a.anim_i >= 6:
		pop = mini((a.anim_i - 6) / 2, 3)
	var k := (clock / 3 + a.rec) % BUBBLE_FRAMES if pop < 0 else BUBBLE_FRAMES + pop
	var key := [item, colour, k]
	if not _bubbles.has(key):
		_bubbles[key] = C64Sprites.texture_of(_bubble_image(item, colour, k))
	var z := 0 if state and state.behind((a.x + dx - 256) >> 1, (a.y + dy) & 0xFF) else 1
	a.show_piece(0, _bubbles[key], middle - Vector2(BUBBLE_SIZE) / 2, false, z, -1, 0)
	a.hide_pieces(1)


func _bubble_image(item: int, colour: int, k: int) -> Image:
	var img := Image.create_empty(BUBBLE_SIZE.x, BUBBLE_SIZE.y, false, Image.FORMAT_RGBA8)
	var c: Color = C64Sprites.PALETTE[colour]
	var o := Vector2(BUBBLE_SIZE) / 2 - Vector2(0.5, 0.5)
	var rim := c.darkened(0.55)
	if k >= BUBBLE_FRAMES:                              # popping: a ring thrown out, thinning
		var stage := k - BUBBLE_FRAMES
		var r := BUBBLE_R + 1.5 + stage * 1.5
		for y in BUBBLE_SIZE.y:
			for x in BUBBLE_SIZE.x:
				var d := (Vector2(x, y) - o).length()
				if absf(d - r) < 0.6 and (x + y + stage) % (stage + 2) != 0:
					img.set_pixel(x, y, Color(c.lightened(0.5), 0.9 - stage * 0.2))
		for i in 6:                                     # droplets flying off
			var p := o + Vector2.RIGHT.rotated(i * TAU / 6 + 0.3) * (r + 2)
			if Rect2i(Vector2i.ZERO, BUBBLE_SIZE).has_point(Vector2i(p)):
				img.set_pixelv(Vector2i(p), Color(1, 1, 1, 0.9 - stage * 0.2))
		return img
	var wob := sin(k * TAU / BUBBLE_FRAMES) * 0.45      # a soap bubble's wobble
	var rx := BUBBLE_R + wob
	var ry := BUBBLE_R - wob
	var light := Vector2(-0.6, -0.7).normalized()
	for y in BUBBLE_SIZE.y:
		for x in BUBBLE_SIZE.x:
			var q := (Vector2(x, y) - o) / Vector2(rx, ry)
			var d := q.length()
			if d > 1.0:
				continue
			var n := q                                   # the sphere's slope here
			var lit := clampf(-n.dot(light), -1.0, 1.0)
			var px: Color
			if d > 0.86:                                 # the rim, darker away from the light
				px = Color(rim.lerp(c, 0.35 + 0.35 * lit), 1.0)
			else:
				# see-through middle, more colour towards the edge (as glass does), a
				# brighter core where the energy is
				var body := c.lightened(0.15).lerp(c.darkened(0.2), 0.5 - 0.5 * lit)
				body = body.lerp(c.lightened(0.6), maxf(0.0, 0.6 - d) * 1.4)
				px = Color(body, 0.7 + 0.3 * d * d)
			img.set_pixel(x, y, Color(floorf(px.r * 16) / 16, floorf(px.g * 16) / 16,
				floorf(px.b * 16) / 16, floorf(px.a * 8) / 8))
	# the window's reflection: a bright curved highlight top left, and a faint one opposite
	for p in [Vector2(-4, -5), Vector2(-5, -4), Vector2(-3, -5), Vector2(-5, -3), Vector2(-4, -4)]:
		img.set_pixelv(Vector2i(o + p), Color(1, 1, 1, 0.95))
	for p in [Vector2(-2, -6), Vector2(-6, -2)]:
		img.set_pixelv(Vector2i(o + p), Color(1, 1, 1, 0.6))
	for p in [Vector2(4, 5), Vector2(5, 4)]:
		img.set_pixelv(Vector2i(o + p), Color(c.lightened(0.6), 0.8))
	# energy sparks swirling round inside
	for i in 2:
		var angle := k * TAU / BUBBLE_FRAMES + i * PI
		var sp := Vector2i((o + Vector2(cos(angle) * 5.0, sin(angle) * 3.0)).round())
		img.set_pixelv(sp, Color(1, 1, 0.85, 0.9))
	# the letter: white with a dark edge, crisp, in the middle
	var glyph: Array = BUBBLE_GLYPHS[BUBBLE_LETTERS[item % BUBBLE_LETTERS.size()]]
	var top := Vector2i(o) - Vector2i(2, 3)
	var ink := c.darkened(0.8)
	for gy in glyph.size():
		for gx in 5:
			if glyph[gy][gx] != "#":
				continue
			for e in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1), Vector2i(1, 1)]:
				var q: Vector2i = top + Vector2i(gx, gy) + e
				var gq: Vector2i = Vector2i(gx, gy) + e
				var inside: bool = gq.x >= 0 and gq.x < 5 and gq.y >= 0 and gq.y < glyph.size() 					and glyph[gq.y][gq.x] == "#"
				if not inside:
					img.set_pixelv(q, Color(ink, 1.0))
	for gy in glyph.size():
		for gx in 5:
			if glyph[gy][gx] == "#":
				img.set_pixelv(top + Vector2i(gx, gy), Color.WHITE)
	return img


## $A65C: what a pickup gives.
func _collect(a: Actor) -> void:
	player.collect(a.item, 50 if mem.byte(a.rec + 27) & 0x7F >= a.deaths else 1)
	a.state = 0xFF


# --- drawing ($AB0F, $AC42) ---

## $A01D: on its first frame a pickup gets its item's letter (E, L, B ...) drawn into the
## sprite: 12 rows of the middle byte (and, for item 0, of the left byte too) are masked
## ($A2F2) and filled from the letter table ($A29E), starting at $A28C[item].
var _letters := -1


func _lettered(frame: int, item: int) -> Dictionary:
	if _letters < 0:
		var b := mem.bytes
		var at := b.find(0xBE)
		while at >= 0:
			if b[at + 3] == 0xA0 and b[at + 4] == 0x10 and b[at + 5] == 0xB1 and b[at + 6] == 0x1E 					and b[at + 7] == 0x3D and b[at + 10] == 0x1D:
				break
			at = b.find(0xBE, at + 1)
		_letters = at
	var code := _letters
	var start := mem.word(code + 1)
	var masks := mem.word(code + 8)
	var glyphs := mem.word(code + 11)
	var src: Dictionary = sprites.data.frames_a[frame]
	var data: PackedByteArray = String(src.data).hex_decode()
	var x := mem.byte(start + item)
	var y := 0x10
	while true:
		while y < 0x32:
			if y < data.size():
				data[y] = (data[y] & mem.byte(masks + x)) | mem.byte(glyphs + x)
			x += 1
			y += 3
		if x == 0x0C:
			x = 0x48
			y = 0x0F
			continue
		break
	return {"multi": src.multi, "data": data.hex_encode()}


func draw_actor(a: Actor) -> void:
	a.update_box()
	# v2: the C64's explosion sprites hidden; Blasts draws the explosion instead
	var boom := a.state >= 0xF4 and a.state <= 0xF7
	var v2 := Smooth.enabled and blasts != null
	var v2_boom := boom and v2 and not a.v2_body  # (people and sea life: faded, no fireball)
	var v2_sparkle := v2 and a.state == 0x81     # arriving: Blasts' portal instead
	var v2_fire: bool = v2 and a.state < 0xF0 and a.anim in FIREBALLS.get(level.name, [])
	if a.state < 0xF0:
		a.v2_blasted = false
		a.v2_body = false
	var pose := mem.word(a.anim + a.anim_i)
	var mirror := a.facing & 1 == 1 and a.flags & 0x80 == 0
	var width := mem.byte(pose)
	var p := pose + 1
	var n := 0
	while mem.byte(p) != 0xFF and n < 6:
		var frame := mem.byte(p)
		var attr := mem.byte(p + 1)
		p += 2
		var dx := 0
		var dy := 0
		if attr & 0x40 == 0:
			dx = mem.sbyte(p)
			dy = mem.byte(p + 1)
			p += 2
		var below := -1
		if attr & 0x80:
			below = mem.byte(p)
			p += 1
		if mirror:
			dx = (width - dx) & 0xFF
			if dx >= 0x80:
				dx -= 256
		var colour := attr & 0x0F
		if a.hit_time > 0 and not v2:
			colour = 1                       # (v2: it flares in its own colours instead)
		var at := Vector2(a.x + dx - 280, ((a.y + dy) & 0xFF) - 51)
		a.view.visible = not (boom and (a.v2_body or v2_boom)) and not v2_sparkle and not v2_fire
		var tex := sprites.texture("a", frame, colour)
		if a.state == 0xFC and a.anim_i == 0 and n == 0 and tex:
			var item := a.item - 8 if a.item >= 8 else a.item
			tex = sprites.texture_from(_lettered(frame, item), colour, "a%d_item%d" % [frame, item])
		# $9925: in one of the screen's boxes the piece goes behind the scenery
		var z := 0 if state and state.behind((a.x + dx - 256) >> 1, (a.y + dy) & 0xFF) else 1
		var lettered := a.state == 0xFC and a.anim_i == 0 and n == 0
		# (hidden, v2 drawing its own explosion: no in-betweens, 15 ms each the first time)
		var blend := not lettered and a.view.visible
		a.show_piece(n * 2, tex, at, mirror, z, frame if blend else -1, colour)
		a.show_piece(n * 2 + 1, sprites.texture("a", below, colour) if below >= 0 else null,
			at + Vector2(0, 21), mirror, z, below if a.view.visible else -1, colour)
		n += 1
	a.hide_pieces(n * 2)
	a.glide(clock, mirror)
	if v2_fire:                               # a fireball: Blasts draws it burning
		var fbox := a.pieces_box()
		if fbox.size != Vector2.ZERO:
			blasts.flame(a.get_instance_id(), fbox)
	if v2_sparkle:
		var pbox := a.pieces_box()
		if pbox.size != Vector2.ZERO:
			blasts.portal(a.get_instance_id(), pbox)
	# v2: hit, it flares bright for its 3 frames; just arrived, it fades in from bright
	var flare := 0.0
	if v2 and a.hit_time > 0:
		flare = [0.0, 0.35, 0.8, 1.3][mini(a.hit_time, 3)]
	if v2 and a.v2_arrive > 0:
		flare = maxf(flare, a.v2_arrive * 0.15)
		a.v2_arrive -= 1
	a.view.modulate = Color(1 + flare, 1 + flare * 0.92, 1 + flare * 0.8)
	if v2_boom and not a.v2_body and not a.v2_blasted:
		a.v2_blasted = true                  # once: the big ones' last small puff is part of it
		var box := a.pieces_box()
		if box.size != Vector2.ZERO:
			blasts.start(box)
	if a.hit_time > 0:
		a.hit_time -= 1


## v2: creatures given light and shade (owner: level 4's yellow blobs "look better"):
## the blob on its path ($84B3) and the dropper ($86E2).
const SHADED := {"level4": [0x84B3, 0x86E2]}
var _shaded := {}           # a frame -> it shaded


func _v2_shade(a: Actor) -> void:
	if not Smooth.enabled or not is_instance_valid(a.view) or a.state >= 0xF0:
		return
	for sp in a.view.get_children():
		var s := sp as Sprite2D
		if s != null and s.visible and s.texture != null:
			s.texture = _shade_frame(s.texture)


## Lit from above: each patch of one colour lighter along its top edge and darker along
## its bottom, the whole a little lighter high up and darker low down, its rim against
## the outside darkened, a glint where the light catches the top of a big patch.
func _shade_frame(base: Texture2D) -> Texture2D:
	if _shaded.has(base):
		return _shaded[base]
	var img := C64Sprites.image_of(base)
	img.convert(Image.FORMAT_RGBA8)
	var out := img.duplicate() as Image
	var h := img.get_height()
	var w := img.get_width()
	var used := img.get_used_rect()
	# the black between its stripes inside it becomes its body, dark and rounded (the
	# outline stays black): the C64's stripes read as ridges on a solid creature
	var body := Color(0.24, 0.26, 0.08)
	var solid := func(x: int, y: int) -> bool:
		return x >= 0 and y >= 0 and x < w and y < h and img.get_pixel(x, y).a > 0.5
	for y in range(used.position.y, used.end.y):
		for x in range(used.position.x, used.end.x):
			var c := img.get_pixel(x, y)
			if c.a < 0.5 or c.v >= 0.12:
				continue
			var inside := true
			for d in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1),
					Vector2i(-2, 0), Vector2i(2, 0)]:
				if not solid.call(x + d.x, y + d.y):
					inside = false
					break
			if inside:
				var hi := float(y - used.position.y) / maxf(used.size.y - 1, 1)
				var across := absf(float(x - used.position.x) / maxf(used.size.x - 1, 1) - 0.45)
				var k := clampf(1.25 - 0.6 * hi - 0.9 * across, 0.45, 1.25)
				out.set_pixel(x, y, Color(body.r * k, body.g * k, body.b * k, c.a))
	for y in range(used.position.y, used.end.y):
		for x in range(used.position.x, used.end.x):
			var c := img.get_pixel(x, y)
			if c.a < 0.5 or c.v < 0.12:
				continue
			var up := img.get_pixel(x, y - 1) if y > 0 else Color.TRANSPARENT
			var up2 := img.get_pixel(x, y - 2) if y > 1 else Color.TRANSPARENT
			var down := img.get_pixel(x, y + 1) if y + 1 < h else Color.TRANSPARENT
			var left := img.get_pixel(x - 1, y) if x > 0 else Color.TRANSPARENT
			var right := img.get_pixel(x + 1, y) if x + 1 < w else Color.TRANSPARENT
			var hi := float(y - used.position.y) / maxf(used.size.y - 1, 1)
			var v := 1.08 - 0.2 * hi                         # lighter high up
			if up.a < 0.5 or not up.is_equal_approx(c):
				v += 0.2                                     # the patch's top, lit
				if up2.a > 0.5 and not up2.is_equal_approx(c):
					v -= 0.06
			elif down.a < 0.5 or not down.is_equal_approx(c):
				v -= 0.22                                    # its bottom, in shade
			if left.a < 0.5 or right.a < 0.5 or down.a < 0.5:
				v -= 0.12                                    # the rim
			var o := c * v
			o.a = c.a
			out.set_pixel(x, y, o)
	# a glint: the topmost pixel pair of the lightest colour, near the middle
	var best := Vector2i(-1, -1)
	var lightest := 0.0
	for y in range(used.position.y, used.end.y):
		for x in range(used.position.x + used.size.x / 4, used.end.x - used.size.x / 4):
			var c := img.get_pixel(x, y)
			if c.a > 0.5 and c.v > lightest + 0.05:
				lightest = c.v
				best = Vector2i(x, y)
	if best.x >= 0 and best.y + 1 < h:
		var g := img.get_pixel(best.x, best.y + 1)
		if g.a > 0.5:
			out.set_pixel(best.x, best.y + 1, g.lightened(0.55))
	var tex := C64Sprites.texture_of(out)
	_shaded[base] = tex
	_shaded[tex] = tex
	return tex


## v2: vehicles (level 4 screen 0's tank, $A24A): the C64 slides one picture along. v2
## rolls its tracks (the bottom rows of its picture shift as it goes), rocks it a pixel
## on the move, and puffs exhaust from the back and dust from the tracks.
const VEHICLES := {"level4": [0xA24A]}
const TREAD_ROWS := 6
var _treads := {}           # [texture, phase, first row, last row, mirrored] -> texture
var _tread_base := {}       # a rolled or armoured texture -> the frame's own
var _armour := {}           # a frame -> it with texture on its plates (owner)


func _v2_vehicle(a: Actor) -> void:
	if not Smooth.enabled or not is_instance_valid(a.view) or a.state >= 0xF0 or not a.view.visible:
		return
	var x := a.x + a.v2_glide_x()
	var d := 0.0 if is_nan(a.v2_last_x) else x - a.v2_last_x
	a.v2_last_x = x
	if absf(d) > 8:
		d = 0.0                                       # a jump, not a roll
	a.v2_travel += d
	var moving := absf(d) > 0.01
	var phase := posmod(int(floorf(a.v2_travel)), 4)
	var box := Rect2()
	var any := false
	for sp in a.view.get_children():
		var s := sp as Sprite2D
		if s == null or not s.visible or s.texture == null:
			continue
		var base: Texture2D = _tread_base.get(s.texture, s.texture)
		var used := _used_rect(base)
		if used.size == Vector2.ZERO:
			continue
		var r := Rect2(s.global_position + used.position, used.size)
		box = r if not any else box.merge(r)
		any = true
	if not any:
		return
	var bottom := box.end.y
	for sp in a.view.get_children():
		var s := sp as Sprite2D
		if s == null or not s.visible or s.texture == null:
			continue
		var base: Texture2D = _armoured(_tread_base.get(s.texture, s.texture))
		var y0 := clampi(int(bottom - TREAD_ROWS - s.global_position.y), 0, base.get_height())
		var y1 := clampi(int(bottom - s.global_position.y), 0, base.get_height())
		s.texture = base if y0 >= y1 else _tread(base, phase, y0, y1, s.flip_h)
	if moving and (a.v2_travel as float) - floorf(a.v2_travel / 6.0) * 6.0 < 3.0:
		a.view.position.y -= 1                        # rocking on its tracks
	if debris == null:
		return
	var back := box.end.x - 6 if a.facing & 1 == 0 else box.position.x + 6
	var out := 1.0 if a.facing & 1 == 0 else -1.0
	if clock % 9 == 0:
		debris.puff(Vector2(back, box.position.y + 8), Vector2(out * 0.2, -0.4),
			Color(0.14, 0.13, 0.13, 0.75), 60, 3.0)
	if moving and clock % 3 == 0:
		debris.puff(Vector2(randf_range(box.position.x + 4, box.end.x - 4), bottom - 1),
			Vector2(randf_range(-0.3, 0.3), -0.15), Color(0.45, 0.42, 0.34, 0.6), 22)


## A frame's used rect, kept: get_image() reads the texture back from the GPU, and doing
## that for every piece every frame ran level 4 screen 1 at ~30 fps (14 ms a frame).
var _used_rects := {}
func _used_rect(tex: Texture2D) -> Rect2:
	if not _used_rects.has(tex):
		if _used_rects.size() > 512:
			_used_rects.clear()
		_used_rects[tex] = Rect2(C64Sprites.image_of(tex).get_used_rect())
	return _used_rects[tex]


## Rows y0..y1 of a frame shifted along by `phase` within their own pixels: the track rolls.
func _tread(base: Texture2D, phase: int, y0: int, y1: int, mirrored: bool) -> Texture2D:
	var key := [base, phase, y0, y1, mirrored]
	if _treads.has(key):
		return _treads[key]
	var img := C64Sprites.image_of(base)
	img.convert(Image.FORMAT_RGBA8)
	var out := img.duplicate() as Image
	var shift := -phase if mirrored else phase
	for y in range(y0, y1):
		var l := -1
		var r := -1
		for x in img.get_width():
			if img.get_pixel(x, y).a > 0.5:
				if l < 0:
					l = x
				r = x
		if l < 0 or r - l < 3:
			continue
		var n := r - l + 1
		for x in range(l, r + 1):
			out.set_pixel(x, y, img.get_pixel(l + posmod(x - l - shift, n), y))
	var tex := C64Sprites.texture_of(out)
	_treads[key] = tex
	_tread_base[tex] = _tread_base.get(base, base)
	return tex


## The frame with texture on its armour (owner: "a little texture"): each patch of one
## colour lit along its top and shaded along its bottom, mottled, scuffed light here and
## there, and dirtier towards the tracks. Black (its outlines) stays as it is.
func _armoured(base: Texture2D) -> Texture2D:
	if _armour.has(base):
		return _armour[base]
	var img := C64Sprites.image_of(base)
	img.convert(Image.FORMAT_RGBA8)
	var out := img.duplicate() as Image
	var w := img.get_width()
	var h := img.get_height()
	var used := img.get_used_rect()
	var mud := Color(0.3, 0.24, 0.14)
	for y in range(used.position.y, used.end.y):
		for x in range(used.position.x, used.end.x):
			var c := img.get_pixel(x, y)
			if c.a < 0.5 or c.v < 0.12:
				continue
			var up := img.get_pixel(x, y - 1) if y > 0 else Color.TRANSPARENT
			var down := img.get_pixel(x, y + 1) if y + 1 < h else Color.TRANSPARENT
			var n := (((x >> 1) * 73856093) ^ (y * 19349663)) & 0xffff
			var k := float(n % 1000) / 1000.0
			var v := 1.0 + (k - 0.5) * 0.12                # mottled, a C64 pixel at a time
			if up.a < 0.5 or not up.is_equal_approx(c):
				v += 0.16                                   # the plate's top edge, lit
			elif down.a < 0.5 or not down.is_equal_approx(c):
				v -= 0.18                                   # its bottom, in shade
			var o := c * v
			var low := float(y - used.position.y) / maxf(used.size.y - 1, 1)
			if low > 0.55:                                 # dirt thrown up from the tracks
				o = o.lerp(mud, (low - 0.55) * 0.6 * (0.6 + 0.4 * k))
			if k > 0.965:
				o = c.lightened(0.3)                        # a scuff, bare metal
			elif k < 0.03:
				o = c.darkened(0.35)                        # a pit
			o.a = c.a
			out.set_pixel(x, y, o)
	var tex := C64Sprites.texture_of(out)
	_armour[base] = tex
	_armour[tex] = tex
	_tread_base[tex] = base
	return tex


## v2: an enemy's death, from a picture of how it looked as it died. People (the soldier
## routine, $9566) fall over and their explosion isn't shown; everything else breaks up.
var debris: Debris
var blasts: Blasts                  # v2: explosions (set by Game)


func _v2_death(a: Actor) -> void:
	if debris == null or not Smooth.enabled or not is_instance_valid(a.view):
		return
	var shot := a.picture()
	if shot.is_empty():
		return
	if a.ai_routine in GOO_MONSTERS.get(level.name, []) and blasts:
		# a monster that is an actor (level 3's big beetle): it bursts in its gunge
		var img: Image = shot[0]
		var box := Rect2(shot[1] + Vector2(img.get_used_rect().position), Vector2(img.get_used_rect().size))
		blasts.goo(box, Debris.GOO[level.name])
		blasts.goo(box.grow(-box.size.x * 0.25), Debris.GOO[level.name])
		a.v2_body = true
		return
	if a.anim in FIREBALLS.get(level.name, []):
		return                              # a fireball bursts in its explosion: no shards
	if a.ai_routine in SNAKES.get(level.name, []) and blasts:
		# level 3's yellow snakes dropping from the cave ceiling: like the insects, a small
		# spat of green gunge, no explosion (owner)
		var img: Image = shot[0]
		var used := img.get_used_rect()
		blasts.goo(Rect2(shot[1] + Vector2(used.position), Vector2(used.size)), INSECT_GOO, false, 0.5)
		a.v2_body = true
		return
	if _soft(a):
		# people and sea life: no shards, no fireball; Blasts fades them out (the C64's
		# white explosion hidden: v2_body), sea life (and the diver) in bubbles and blood
		if blasts:
			if a.anim in DIVERS.get(level.name, []) and _wet(shot):
				blasts.dissolve(shot[0], shot[1], true, true)  # a diver: bubbles, his air, blood
			elif _sea_life(a):
				if _wet(shot):
					blasts.dissolve(shot[0], shot[1], true)    # in the water: bubbles
				else:
					# out of the water (level 3's dry caves): the insects and creatures
					# splat in small spats of green gunge (owner)
					var img: Image = shot[0]
					var used := img.get_used_rect()
					blasts.goo(Rect2(shot[1] + Vector2(used.position), Vector2(used.size)), INSECT_GOO, false, 0.5)
			else:
				blasts.gore(shot[0], shot[1])              # people: blood and flesh (mock-up)
			a.v2_body = true
		return
	debris.body(shot[0], shot[1], false, 0)
	var size: Vector2 = (shot[0] as Image).get_size()
	debris.stain(shot[1] + size / 2, clampf(size.x / 5.0, 3.0, 8.0))    # and leaves a stain


## v2: is a picture of an actor in the sea (its middle, or just over it: one on the seabed)?
func _wet(shot: Array) -> bool:
	var size := Vector2((shot[0] as Image).get_size())
	for o in [Vector2(0.5, 0.5), Vector2(0.5, 0.0), Vector2(0.5, -0.6), Vector2(0.0, -0.3), Vector2(1.0, -0.3)]:
		if blasts.underwater.call(shot[1] + size * o):
			return true
	return false


## v2: monsters that are actors (by their routine): smashed, they burst in goo
## (Debris.GOO), not fire. Level 3's big beetle.
const GOO_MONSTERS := {"level3": [0x8147]}


## v2: fireballs (by their animation): Blasts draws a burning ball instead of the sprite.
## Level 3 screen 7's (and 6's) balls dropping from the ceiling ($9E5F) too.
const FIREBALLS := {"level4": [0x7BB9, 0x7BBF], "level3": [0x7819, 0x7825, 0x783D]}


## v2: creatures (level 2's seabed, level 3's caves and pools), by their animation (their
## routines are shared with machines): they die as people do, not in a fireball; in
## bubbles when it is under water.
const SEA_LIFE := {"level2": [0x72EA, 0x7302, 0x730E, 0x731A, 0x7323, 0x732F, 0x72AE],
	"level3": [0x7834, 0x784C, 0x7864, 0x787C, 0x7888, 0x7894, 0x78A0]}
## And by routine where only creatures use it there (an animation missed above still
## counts): [routines, screens (all if empty), animations that are machines].
const SEA_ROUTINES := {"level2": [[0x753C, 0x7560, 0x7BAD], [4, 5, 6, 7], [0x7296, 0x734D]],
	"level3": [[0x7B21], [], [0x780D]]}
## v2: snakes, by their routine: level 3's yellow snakes dropping from the ceiling in the
## caves ($9E4B, anim 7870; screens 2 and 5).
const SNAKES := {"level3": [0x9E4B]}
## v2: what creatures out of the water splat in: green gunge.
const INSECT_GOO := [Color(0.36, 0.62, 0.12), Color(0.5, 0.74, 0.16), Color(0.26, 0.46, 0.08), Color(0.6, 0.82, 0.24)]


## v2: people whose routine is not the soldier's, by their animation (level 2's diver,
## level 3's man on the rope).
## (Level 2's 7296 / 734D are the little white floor robot, the same sprites as level 1's
## 7BC3: a machine, it blows up on every level, owner.)
const PEOPLE := {"level2": [0x728D], "level3": [0x77BF]}
## v2: people who swim (level 2's yellow diver, $753C anim 730E on the seabed, screen 3:
## found by his picture; he was on SEA_LIFE): in the sea, bubbles, his air and blood.
const DIVERS := {"level2": [0x730E]}


func _sea_life(a: Actor) -> bool:
	if a.anim in SEA_LIFE.get(level.name, []):
		return true
	var r: Array = SEA_ROUTINES.get(level.name, [])
	return not r.is_empty() and a.ai_routine in r[0] and (r[1].is_empty() or screen in r[1]) \
		and a.anim not in r[2]


## v2: people and creatures: no fireball, no shards, no sparks.
func _soft(a: Actor) -> bool:
	var walker: bool = level.level1_routine(a.ai_routine) == 0x9566
	return walker or _sea_life(a) or a.anim in PEOPLE.get(level.name, [])


## One actor: the C64's per-actor table entries as fields.
class Actor:
	var system: Actors
	var mem: Memory
	var index: int
	var slot: Dictionary
	var rec: int                 # address of the object record
	var flags: int               # $132E: 2 no steering, 8 respawn, $10/$20 knock-back, $80 never mirror
	var init_routine: int        # record bytes 1-2
	var ai_routine: int          # $12E2/$12E6
	var hitbox: int              # $1302/$1306: top, bottom, left, right, width
	var x: int                   # $130A/$130E
	var y: int                   # $1312
	var facing: int              # $1316 bit 0: 1 = right (graphics are mirrored)
	var start_x: int
	var start_y: int
	var state := 0               # $131A
	var anim := 0                # $1322/$1326
	var anim_i := 0              # $132A
	var anim_time := 0           # $131E
	var size: int                # $1336: low nibble sprites used, high nibble explosion size
	var xmin: int                # $136A/$136E
	var xmax: int                # $1372/$1376
	var ymin: int                # $137A
	var ymax: int                # $137E
	var hp: int                  # $133A ($FF: cannot be hurt)
	var item: int                # $133E: what it leaves (bit 7: nothing)
	var knock_length: int        # $1342
	var max_deaths: int          # $1386
	var deaths: int              # $138A
	var vx := 0                  # $1362
	var vy := 0                  # $1366
	var saved_vx := 0            # $134A
	var saved_vy := 0            # $134E
	var knock_time := 0          # $1346
	var hit_count := 0           # $138E
	var counter := 0             # $135A
	var timer := 0
	var fall := 0                # $1352 for pickups
	var hit_time := 0            # $135E: flashes white after a hit
	var path := 0                # $139A/$139E
	var path_i := 0              # $1352
	var path_n := 0              # $1356
	var path_vx := 0             # $1392
	var path_vy := 0             # $1396
	var top := 0                 # $12EA
	var bottom := 0              # $12EE
	var left := 0                # $12F2/$12F6
	var right := 0               # $12FA/$12FE
	var view := Node2D.new()
	var _pieces: Array[Sprite2D] = []
	## v2 (Smooth): the pieces are placed at the C64 position; the view is offset so the
	## actor slides there from where it was drawn, over the time between its updates.
	var _drawn_at := Vector2i(-1, -1)    # x, y of the last draw
	var _drawn_clock := 0                # when it last moved
	var _glide := Vector2.ZERO           # offset at the start of the glide
	var _glide_len := 1
	var _glide_t := 0
	var _off := Vector2.ZERO             # the glide's offset now
	var _mirror := false                 # facing of the last draw
	var _pivot := 0.0                    # screen x of the actor's middle
	var _turn_t := 99                    # frames into a turn (past TURN: none)
	var v2_body := false                 # v2: died as a person; the body falls instead
	var v2_blasted := false              # v2: its explosion has been started (Blasts)
	var v2_arrive := 0                   # v2: frames left of fading in after arriving
	var v2_travel := 0.0                 # v2 vehicles: how far it has rolled (its tracks)
	var v2_last_x := NAN

	func v2_glide_x() -> float:
		return _off.x
	## The squash of a turn, frame by frame: the new facing seen from behind, flattened
	## to a line, then opened out.
	const TURN := [-0.75, -0.5, -0.25, 0.25, 0.5, 0.75]
	## A robot's turn: squash, then a few frames facing out of the screen (a front view
	## made from its own picture), then open out the other way. [squash, front view?]
	const ROBOT_TURN := [[-0.7, false], [-0.4, false], [0.6, true], [0.95, true], [0.95, true],
		[0.95, true], [0.6, true], [0.4, false], [0.7, false]]
	var _steps: Array = []               # the turn going on: [squash, front view?] per frame
	var _faced_at := -999                # when it last changed facing
	const STEADY := 20                   # frames facing one way before a turn is animated
	var _front: Sprite2D = null
	var _hidden: Array[Sprite2D] = []    # pieces hidden behind the front view

	## $A920: copy the record into the actor.
	func _init(owner: Actors, i: int, s: Dictionary, r: int) -> void:
		system = owner
		mem = owner.mem
		index = i
		slot = s
		rec = r
		flags = mem.byte(r)
		if flags & 0x40:
			reset_to_start()
		init_routine = mem.word(r + 1)
		ai_routine = mem.word(r + 3)
		hitbox = mem.word(r + 5)
		start_x = mem.word(r + 7)
		start_y = mem.byte(r + 9)
		x = mem.word(r + 11)
		y = mem.byte(r + 13)
		facing = mem.byte(r + 14)
		size = mem.byte(r + 15)
		xmin = mem.word(r + 16)
		xmax = mem.word(r + 18)
		ymin = mem.byte(r + 20)
		ymax = mem.byte(r + 21)
		hp = mem.byte(r + 24)
		item = mem.byte(r + 25)
		knock_length = mem.byte(r + 26)
		max_deaths = mem.byte(r + 27) & 0x7F
		deaths = mem.byte(r + 28)
		anim = mem.word(r + 0x16)
		anim_time = owner.clock

	## $1517
	func reset_to_start() -> void:
		mem.put(rec + 11, mem.byte(rec + 7))
		mem.put(rec + 12, mem.byte(rec + 8))
		mem.put(rec + 13, mem.byte(rec + 9))
		mem.put(rec + 14, mem.byte(rec + 10) & 3)
		x = mem.word(rec + 11)
		y = mem.byte(rec + 13)
		facing = mem.byte(rec + 14)

	## $A9C8: position and deaths go back into the record.
	func write_back() -> void:
		mem.put(rec, flags & 0xCF)
		mem.put(rec + 11, x & 0xFF)
		mem.put(rec + 12, x >> 8)
		mem.put(rec + 13, y)
		mem.put(rec + 14, facing)
		mem.put(rec + 28, deaths)

	## $ABA6
	func update_box() -> void:
		var h := hitbox
		top = clampi(y + mem.sbyte(h), 0, 255)
		bottom = clampi(y + mem.sbyte(h + 1), 0, 255)
		var mirror := facing & 1 == 1 and flags & 0x80 == 0
		var l := mem.sbyte(h + 2)
		var r := mem.sbyte(h + 3)
		if mirror:
			var w := mem.byte(h + 4)
			var nl := w - r
			r = w - l
			l = nl
		left = x + l
		right = x + r

	func half_left() -> int:
		return clampi((left - 256) >> 1, 0, 255)

	func half_right() -> int:
		return clampi((right - 256) >> 1, 0, 255)

	func show_piece(i: int, tex: Texture2D, at: Vector2, mirror: bool, z := 1, frame := -1,
			colour := 0) -> void:
		while _pieces.size() <= i:
			var s := Sprite2D.new()
			s.centered = false
			view.add_child(s)
			_pieces.append(s)
		var s := _pieces[i]
		_new_frame(i, tex, at, frame, colour)
		s.texture = _piece_texture(i, tex)
		s.visible = tex != null
		s.position = at
		s.flip_h = mirror
		s.z_index = z

	## v2: drawn at a new position: start sliding there from where the view is now. The
	## glide lasts as long as the gap since the last draw (how often this actor moves).
	func glide(now: int, mirror: bool) -> void:
		# everyone flips round at once, as on the C64: squashing through a turn, as often as
		# they turn, made them look like they kept shrinking and growing (owner, 2026-10-28,
		# robots, then people too)
		if false and mirror != _mirror and _drawn_at.x >= 0 and Smooth.enabled:
			# turned round: squash through the middle - unless it was facing the other way
			# only a moment ago or is still turning (bunched up, they flip back and forth)
			if now - _faced_at >= STEADY and _turn_t >= _steps.size():
				_turn_t = 0
				_start_turn()
			else:
				_end_front()
				_turn_t = 99
			_faced_at = now
		_mirror = mirror
		_pivot = (left + right) / 2.0 - 280
		var d := Vector2(x - _drawn_at.x, y - _drawn_at.y)
		if d.y > 128:
			d.y -= 256
		elif d.y < -128:
			d.y += 256
		if d == Vector2.ZERO:
			_set_view()                         # redrawn in place: the glide goes on
			return
		_glide_len = clampi(now - _drawn_clock, 1, 8)
		_drawn_clock = now
		_drawn_at = Vector2i(x, y)
		_glide_t = 0
		if not Smooth.enabled or d.length() > Smooth.MAX_GLIDE:
			_glide = Vector2.ZERO
			_off = Vector2.ZERO
		else:
			_glide = _off - d
			_off = _glide
		_set_view()

	## v2 (Smooth): each piece's frame, for the in-betweens when it changes: piece ->
	## [frame, colour, where, when, in-between textures, the frame's own texture].
	var _frames := {}
	const MAX_TWEEN := 6

	## A piece is shown with frame `frame` (-1: one not to blend): if it was showing another
	## frame of the same colour close by, the frames between the two go first, for as long
	## as the old one was shown (up to MAX_TWEEN frames), so it moves all the time.
	func _new_frame(i: int, tex: Texture2D, at: Vector2, frame: int, colour: int) -> void:
		var old: Array = _frames.get(i, [])
		if not old.is_empty() and old[0] == frame and old[1] == colour:
			return
		var tw := []
		if Smooth.enabled and frame >= 0 and tex != null and not old.is_empty() and old[0] >= 0 				and old[1] == colour and (old[2] as Vector2).distance_to(at) <= 6:
			var span := clampi(system.clock - int(old[3]), 1, MAX_TWEEN)
			tw = system.sprites.tweens(old[0], frame, colour, span)
		_frames[i] = [frame, colour, at, system.clock, tw, tex]

	func _piece_texture(i: int, tex: Texture2D) -> Texture2D:
		var f: Array = _frames.get(i, [])
		if f.is_empty() or (f[4] as Array).is_empty():
			return tex
		var age: int = system.clock - int(f[3])
		return f[4][age] if age >= 0 and age < (f[4] as Array).size() else tex

	## v2: one frame of the glide and the turn.
	func present() -> void:
		for i in _frames:
			var f: Array = _frames[i]
			if i < _pieces.size() and not (f[4] as Array).is_empty() and _pieces[i].visible:
				_pieces[i].texture = _piece_texture(i, f[5])
		if _glide != Vector2.ZERO:
			_glide_t += 1
			var k := minf(1.0, float(_glide_t) / _glide_len)
			_off = _glide * (1.0 - k)
			if k >= 1.0:
				_glide = Vector2.ZERO
		if _turn_t < _steps.size():
			_turn_t += 1
			if _turn_t == _steps.size():
				_end_front()
		_set_view()

	## A person squashes through the middle; a robot turns to face the player on the way.
	func _start_turn() -> void:
		_end_front()
		var human := system.level.level1_routine(ai_routine) == 0x9566
		_steps = TURN.map(func(v): return [v, false]) if human else ROBOT_TURN
		if human:
			return
		var shot := picture()
		if shot.is_empty():
			_steps = TURN.map(func(v): return [v, false])
			return
		_front = Sprite2D.new()
		_front.centered = false
		_front.texture = C64Sprites.texture_of(_facing_out(shot[0]))
		_front.position = view.to_local(shot[1])
		_front.visible = false
		view.add_child(_front)

	## A front view from a side view: the half with more bright detail (the eye side),
	## mirrored onto the other half - about the middle of the robot's own pixels, not of
	## its sprites' box, so it stays the same size.
	static func _facing_out(img: Image) -> Image:
		var used := img.get_used_rect()
		var x0 := used.position.x
		var w := used.size.x
		var h := img.get_height()
		var half := w / 2
		var bright := [0, 0]
		for y in h:
			for x in w:
				var c := img.get_pixel(x0 + x, y)
				if c.a > 0 and c.get_luminance() > 0.55:
					bright[0 if x < half else 1] += 1
		var out := img.duplicate() as Image
		for y in h:
			for x in half:
				if bright[0] >= bright[1]:
					out.set_pixel(x0 + w - 1 - x, y, img.get_pixel(x0 + x, y))
				else:
					out.set_pixel(x0 + x, y, img.get_pixel(x0 + w - 1 - x, y))
		return out

	func _end_front() -> void:
		for p in _hidden:
			if is_instance_valid(p):
				p.visible = true
		_hidden.clear()
		if _front and is_instance_valid(_front):
			_front.queue_free()
		_front = null

	## The view's offset and squash: the glide, and the turn about the actor's middle.
	func _set_view() -> void:
		var s := 1.0
		var front := false
		if _turn_t > 0 and _turn_t <= _steps.size():
			s = _steps[_turn_t - 1][0]
			front = _steps[_turn_t - 1][1]
		if _front and is_instance_valid(_front):
			_front.visible = front
			for p in _pieces:
				if front and p.visible:
					p.visible = false
					if p not in _hidden:
						_hidden.append(p)
				elif not front and p in _hidden:
					p.visible = true
			if not front:
				_hidden.clear()
		view.scale.x = s
		view.position = Vector2(roundf(_off.x + _pivot * (1.0 - s)), roundf(_off.y))

	## v2: what the actor looks like now, as [image, its top left on screen], or [].
	## Where its shown pieces are, on the screen (their whole sprites).
	func pieces_box() -> Rect2:
		var box := Rect2()
		var any := false
		for p in _pieces:
			if not p.visible or p.texture == null:
				continue
			var r := Rect2(p.global_position, p.texture.get_size())
			box = r if not any else box.merge(r)
			any = true
		return box

	func picture() -> Array:
		var box := Rect2()
		var parts := []
		for p in _pieces:
			if not p.visible or p.texture == null:
				continue
			var r := Rect2(p.global_position, p.texture.get_size())
			box = r if parts.is_empty() else box.merge(r)
			parts.append([p, r])
		if parts.is_empty():
			return []
		var img := Image.create_empty(int(box.size.x), int(box.size.y), false, Image.FORMAT_RGBA8)
		for e in parts:
			var piece: Image = C64Sprites.image_of((e[0] as Sprite2D).texture)
			piece.convert(Image.FORMAT_RGBA8)
			if (e[0] as Sprite2D).flip_h:
				piece.flip_x()
			img.blend_rect(piece, Rect2i(Vector2i.ZERO, piece.get_size()), Vector2i(e[1].position - box.position))
		return [img, box.position]

	func hide_pieces(from: int) -> void:
		for k in range(from, _pieces.size()):
			_pieces[k].visible = false

	func free_view() -> void:
		if is_instance_valid(view):
			view.queue_free()
