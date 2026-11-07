class_name Debris
extends Node2D
## v2: when something breaks, the pixels that vanish from its tiles fall out as shards
## (glass from a smashed screen, bricks from a broken wall). They burst out, drop, bounce
## on the screen's floor lines and fade. Drawn only: the game never sees them.

const BLOCK := 2            # shards are 2x2 pixels (a C64 multicolour pixel is 2 wide)
const GRAVITY := 0.22
const LIFE := 90            # frames before a shard is gone
const FADE := 25            # the last frames fade out
const MAX_SHARDS := 400

var floors: Array = []      # the screen's floor lines (level.json walls.floors)
## Whether a screen point is on a computer screen's glass (Displays.is_glass): those
## shards come out as glass, pale and glinting, whatever colour the screen showed.
var glass := func(_p: Vector2) -> bool: return false
## Whether a screen point is on or by electrical equipment (screens, lamps, arcs, the
## engine; set by Game). Fires only start there, never on plain walls.
var electric := func(_p: Vector2) -> bool: return false
## Whether a screen point is open sea outdoors (set by Game). There, and on black (a
## wreck's silhouette, deep shadow), blows and butts leave no dent or crack.
var open_sea := func(_p: Vector2) -> bool: return false
## Whether a screen point is outdoors, in the ground's boxes (set by Game): rock, no wires.
var outdoors := func(_p: Vector2) -> bool: return false
## Whether a point is on a small fitting, a lamp, that only sparks when broken, never burns
## (set by Game).
var sparks_only := func(_p: Vector2) -> bool: return false
var _shards: Array = []     # [pos, vel, colour, age, resting, (how far in front of the floor line it lands)]
var _images := {}           # tile set -> Image of its atlas
var _bodies := []           # people falling: [sprite, age, direction, width, feet y]
## What is left smouldering where things broke, per screen: [position, kind, age, seed],
## kind "fire" (a small flame that dies down to smoke) or "sparks" (crackles now and then).
var _spots := {}
var screen := 0
var organic: Array = []     # screens whose broken things bleed (v2/screens.json)
var monsters: Array = []    # the monsters' screens (screens.json hires): smashed, they splatter goo
var level_name := ""
## The monsters' goo (owner): level 1's plant and level 2's sea monster green slime,
## level 3's beetle green and brown gunge, level 4's last monster blood (and sparks).
const GOO := {
	"level1": [Color(0.36, 0.66, 0.12), Color(0.5, 0.78, 0.18), Color(0.24, 0.48, 0.08)],
	"level2": [Color(0.36, 0.66, 0.12), Color(0.5, 0.78, 0.18), Color(0.24, 0.48, 0.08)],
	"level3": [Color(0.36, 0.62, 0.12), Color(0.44, 0.29, 0.1), Color(0.3, 0.2, 0.07), Color(0.5, 0.72, 0.16)],
	"level4": [Color(0.62, 0.05, 0.04), Color(0.45, 0.02, 0.02), Color(0.75, 0.1, 0.07)],
}
var map: TileMapLayer       # the scenery (set by Game): which pixels are bare wall
const BLOOD := Color(0.42, 0.85, 0.22)
const BLOOD_DARK := Color(0.16, 0.42, 0.08)
## The smouldering spots are part of the scenery: drawn on `back`, which Game puts
## behind the sprites (the flying pieces stay in front).
var back := Node2D.new()
var _glow := Node2D.new()
## What is drawn on `back` (fires, smoke, scorch marks, dents, wires) is on `_art`, cut
## off at the edges of the playfield (`field`, set by Game): `back` only draws its shape.
var _art := Node2D.new()
## The props (v2/props: level 4's crates, level 3's bricks) are scenery redrawn: on `under`,
## which Game puts over the tiles but under the lifts, monitors, lights and sprites.
var under := Node2D.new()
## The walls redrawn (level 4's panels, the grime, the rust, the floors' tread): on `walls`,
## under the sprites (Game). On `back`, over everything, they hid a sprite standing behind
## the scenery in one of the screen's boxes (level 4 screen 2's cage: the player vanished),
## where only the C64's foreground pixels (LevelState's copy) should cover it.
var walls := Node2D.new()
var _wall_art := Node2D.new()
var _smoke_art := Node2D.new()
## The sea seen through windows (Water.mask, set by Game each frame): smoke stops there,
## and over the window frames in it (a few pixels round each sea pixel count as sea).
var sea_mask := func() -> Texture2D: return null
var sea_origin := Vector2.ZERO
const SMOKE_SHADER := """
shader_type canvas_item;
uniform sampler2D sea : filter_nearest;
uniform bool has_sea = false;
uniform vec2 origin;
varying vec2 world;
void vertex() { world = VERTEX; }
void fragment() {
	float wet = 0.0;
	if (has_sea) {
		vec2 p = world - origin;
		for (int dy = -3; dy <= 3; dy++)
			for (int dx = -3; dx <= 3; dx++) {
				vec2 q = floor(p) + vec2(float(dx), float(dy));
				if (q.x >= 0.0 && q.y >= 0.0 && q.x < 320.0 && q.y < 160.0) {
					vec4 m = texelFetch(sea, ivec2(q), 0);
					if (m.r > 0.9 && m.g < 0.1 && m.b > 0.9 && m.a > 0.9)
						wet = max(wet, 1.0 - length(vec2(float(dx), float(dy))) / 4.5);
				}
			}
	}
	COLOR.a *= 1.0 - smoothstep(0.0, 0.5, wet);
}
"""
var field := Rect2(0, 0, 320, 160)
const FIRE_LIFE := 1500     # frames a fire burns at most (each picks its own, shorter or not)
## Loose wires hanging out of broken equipment, per screen: [anchor, length, angle, swing,
## colour, seed, tail angle]. The blast sets them swinging; they slow to a stop.
var _wires := {}
const WIRE_CHANCE := 0.45       # how often something that breaks leaves wires at all
const WIRE_SHORTEST := 2.0
const WIRE_LONGEST := 7.0
const WIRE_COLOURS := [Color(0.85, 0.2, 0.15), Color(0.95, 0.8, 0.2), Color(0.55, 0.6, 0.7),
	Color(0.25, 0.6, 0.3), Color(0.2, 0.35, 0.8)]
const COPPER := Color(0.95, 0.6, 0.3)
var blasts: Blasts          # v2: smashed machinery explodes (set by Game)
const WRECK_SIZE := 16.0    # what broke must be this big each way to explode
var _chunks := []           # robot pieces: [sprite, velocity, spin, age, resting]


func _ready() -> void:
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow.material = add
	_glow.draw.connect(_draw_glow)
	back.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	back.draw.connect(func(): back.draw_rect(field, Color.WHITE))
	back.add_child(_art)
	_art.draw.connect(_draw_spots)
	walls.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	walls.draw.connect(func(): walls.draw_rect(field, Color.WHITE))
	walls.add_child(_wall_art)
	_wall_art.draw.connect(_draw_walls)
	var sm := ShaderMaterial.new()
	sm.shader = Shader.new()
	sm.shader.code = SMOKE_SHADER
	_smoke_art.material = sm
	_smoke_art.draw.connect(_draw_smoke)
	back.add_child(_smoke_art)
	under.draw.connect(_draw_under)
	back.add_child(_glow)


## Leave something burning or crackling at `at` (screen pixels) on this screen; fires
## come in all sizes, mostly small, now and then a big one (which smokes).
func smoulder(at: Vector2, kind: String) -> void:
	if not _spots.has(screen):
		_spots[screen] = []
	var inside := field.grow(-8)
	at = at.clamp(inside.position, inside.end)
	var r := randf()
	var size := randf_range(0.5, 1.3) if r < 0.7 \
		else (randf_range(1.5, 2.8) if r < 0.92 else randf_range(3.5, HUGE))
	_add_spot(at, kind, size)


## Test (--fire): a fire of this size at `at`.
func ignite(at: Vector2, size: float) -> void:
	if not _spots.has(screen):
		_spots[screen] = []
	_add_spot(at, "fire", size)


func _add_spot(at: Vector2, kind: String, size: float) -> void:
	_spots[screen].append([at.round(), kind, 0, randi() % 1000, size,
		randi_range(200, FIRE_LIFE)])


const SMOKY := 1.5          # fires this big (smoke from smaller ones only once they're out)
const HUGE := 6.0           # the biggest fire, now and then (a blaze two tiles tall)
## Fires spread to equipment nearby: a burning fire past SPREAD_AGE tries every
## SPREAD_EVERY frames to catch a random spot within its reach (bigger fires reach
## further and catch more often); only electrical kit catches, at most MAX_FIRES burn.
const SPREAD_AGE := 120
const SPREAD_EVERY := 20
const SPREAD_LOOKS := 12
const MAX_FIRES := 30

## Crates and drums a shot can set alight (screens.json "flammable": screen -> map pixel
## boxes [x, y, w, h]); each shot gets one chance per box it crosses.
var flammable := {}
const CATCH := 0.2
var _shot_tried := {}       # boxes this shot has had its chance at
var _shot_last := -100      # the frame the shot was last seen (a gap: a new shot)


## v2: a shot (game coordinates) flying through: a crate in its way may catch fire.
func shot_at(box: Rect2i) -> void:
	if not Smooth.enabled or map == null:
		return
	var now := Engine.get_physics_frames()
	if now - _shot_last > 2:
		_shot_tried.clear()
	_shot_last = now
	var hit := Rect2(Vector2(box.position) - Vector2(280, 51) + Vector2(map.position.x, 0), box.size)
	for b in flammable.get(screen, []):
		var r := Rect2(b[0], b[1], b[2], b[3])
		r.position += map.position
		if _shot_tried.has(r) or not r.intersects(hit):
			continue
		_shot_tried[r] = true
		if randf() < CATCH:
			smoulder(hit.intersection(r).get_center(), "fire")
	for r in _machines():
		if _shot_tried.has(r) or not r.intersects(hit):
			continue
		_shot_tried[r] = true
		if randf() < SHOT_DAMAGE:
			_damage(r, hit.intersection(r).get_center())


## Machines that take damage although the C64 has nothing to break there (screens.json
## "machinery": screen -> map pixel boxes [x, y, w, h]). Every blow on one, and now and
## then a shot through one, throws a shower of sparks; the damage builds with each hit
## on the same machine: dents and crackling, then fires and pieces knocked out, then big
## fires and loose wires.
var machinery := {}
var _machine_hits := {}     # screen -> {box: hits}
const SHOT_DAMAGE := 0.5    # a shot's chance to hurt each machine it crosses
## On a machinery screen everything round is kit that can catch, so it is kept in hand
## (the owner: too wild): fewer fires, slower to spread, lighter smoke.
const TAME_FIRES := 6
const TAME_SMOKE := 0.5
var _sparks := []           # [position, velocity, age, life, colour]
const SPARK_COLOURS := [Color(1, 0.95, 0.7), Color(1, 0.8, 0.3), Color(1, 0.55, 0.15),
	Color(0.8, 0.9, 1.0)]


## v2: a blow (game coordinates) landing: a machine in it takes the hit.
func machine_struck(box: Rect2i) -> void:
	if not Smooth.enabled or map == null or not machinery.has(screen):
		return
	var hit := Rect2(Vector2(box.position) - Vector2(280, 51) + Vector2(map.position.x, 0), box.size)
	for r in _machines():
		if r.intersects(hit):
			_damage(r, hit.intersection(r).get_center())
			return


func _machines() -> Array:
	return machinery.get(screen, []).map(func(b):
		return Rect2(b[0] + map.position.x, b[1] + map.position.y, b[2], b[3]))


func _damage(r: Rect2, at: Vector2) -> void:
	if not _machine_hits.has(screen):
		_machine_hits[screen] = {}
	var hits: int = _machine_hits[screen].get(r, 0) + 1
	_machine_hits[screen][r] = hits
	at = at.round()
	Sound.effect(Sound.HURT)
	sparks(at, 14 + 6 * mini(hits, 6))
	dent(at)
	if hits >= 2:
		smoulder(at + Vector2(randi_range(-4, 4), randi_range(-4, 4)), "sparks")
	if hits >= 3:
		var size := 8 + 2 * mini(hits, 6)
		burst_area(map, Rect2(at - map.position - Vector2(size, size) / 2, Vector2(size, size)), 0.35)
		var spot := at + Vector2(randi_range(-size, size), randi_range(-size, size) / 2)
		spot = spot.clamp(r.position, r.end)
		if randf() < 0.4:
			_add_spot_sized(spot, "fire", randf_range(0.6, 1.2) + 0.15 * mini(hits, 6))
		else:
			smoulder(spot, "sparks")
	if hits >= 6 and hits % 3 == 0:                    # it goes up: a bigger fire
		_add_spot_sized(Vector2(at.x, minf(at.y + 6, r.end.y - 2)), "fire",
			randf_range(1.8, 3.0))
		if randf() < 0.6:
			_add_wire(at + Vector2(randi_range(-6, 6), -4), randf_range(WIRE_SHORTEST, WIRE_LONGEST))


func _add_spot_sized(at: Vector2, kind: String, size: float) -> void:
	if not _spots.has(screen):
		_spots[screen] = []
	_add_spot(at.clamp(field.grow(-8).position, field.grow(-8).end), kind, size)


## A shower of sparks at `at` (screen pixels): hot points that fly out, fall and die.
func sparks(at: Vector2, count: int) -> void:
	for k in mini(count, 300 - _sparks.size()):
		var a := randf_range(-PI, 0.15)                # mostly up and out
		var v := Vector2(cos(a), sin(a)) * randf_range(0.6, 3.2)
		_sparks.append([at, v, 0, randi_range(10, 34), SPARK_COLOURS.pick_random()])


func _tick_sparks() -> void:
	var keep := []
	for p in _sparks:
		p[2] += 1
		if p[2] >= p[3]:
			continue
		p[1].y += GRAVITY * 0.8
		p[1] *= 0.97
		var before: Vector2 = p[0]
		p[0] += p[1]
		var land := _floor_between(before, p[0])
		if land >= 0:                                  # skitter along the floor
			p[0].y = land - 1
			p[1] = Vector2(p[1].x * 0.6, -absf(p[1].y) * 0.35)
		keep.append(p)
	_sparks = keep


## A few random spots of what just broke start to smoulder.
func _smoulder_some(blocks: Array) -> void:
	# on a screen that bleeds (the plant monster's), machines broken there still burn
	var bleeds := screen in organic and not blocks.any(
		func(b): return b.size() > 2 and b[2] and electric.call(b[0]))
	# fires only where electrical equipment broke (screens, lamps, arcs, the engine),
	# never plain walls; a random few of its pieces, at random spots
	# (nor rocks outdoors, under the sea: the cave's glowing spots there pass for lamps)
	var kit := blocks if bleeds else blocks.filter(
		func(b): return b.size() > 2 and b[2] and electric.call(b[0]) and not outdoors.call(b[0]))
	kit.shuffle()
	if not bleeds and randf() < WIRE_CHANCE:             # wires hang from the top of the hole
		var top := kit.duplicate()
		top.sort_custom(func(p, q): return p[0].y < q[0].y)
		top = top.slice(0, maxi(1, top.size() / 5))
		top.shuffle()
		var bottom := 0.0                                # (no lower than what broke)
		for b in kit:
			bottom = maxf(bottom, b[0].y + BLOCK)
		for k in mini(randi_range(1, 2), top.size()):
			_add_wire(top[k][0], bottom - top[k][0].y)
	for k in mini(randi_range(1, 4), kit.size()):
		var b: Array = kit[k]
		var at: Vector2 = b[0] + Vector2(randi_range(0, BLOCK - 1), randi_range(0, BLOCK - 1))
		if bleeds:
			smoulder(at, "blood")
		elif sparks_only.call(at):
			smoulder(at, "sparks")
		else:                                            # screens mostly spark, the rest burn more
			smoulder(at, "fire" if randf() < (0.3 if glass.call(at) else 0.6) else "sparks")
	if bleeds:                                           # a spray of green blood
		var middle: Vector2 = blocks[blocks.size() / 2][0]
		stain(middle + Vector2(BLOCK, BLOCK) / 2, randf_range(5.0, 8.0))
		for k in 40:
			_shards.append([middle + Vector2(randf_range(-6, 6), randf_range(-4, 4)),
				Vector2(randf_range(-1.6, 1.6), randf_range(-2.2, 0.4)),
				BLOOD if randf() < 0.6 else BLOOD_DARK, randi_range(0, 20), false])


## Dents where blows landed on walls, per screen: [position, seed, hits].
var _dents := {}
const DENT := Color(0.05, 0.04, 0.04, 0.8)
const DENT_EDGE := Color(1, 1, 1, 0.35)


## v2: a blow landed on the scenery at `at` (screen pixels): dust and chips fly, and a
## dent with cracks is left; another blow near it makes it worse.
func dent(at: Vector2) -> void:
	if not Smooth.enabled:
		return
	if not _dents.has(screen):
		_dents[screen] = []
	at += Vector2(randi_range(-1, 1), randi_range(-4, 4))     # never quite the same spot
	var d: Array = []
	for o in _dents[screen]:
		if (o[0] as Vector2).distance_to(at) < 3:
			d = o
	if _backdrop(at):
		pass                                                  # (only the chips fly)
	elif d.is_empty():
		_dents[screen].append([at.round(), randi() % 1000, randi_range(0, 2)])
	else:
		d[2] = mini(d[2] + randi_range(1, 2), 5)
	for k in 8:
		var grey := randf_range(0.35, 0.65)
		_shards.append([at, Vector2(randf_range(-1.4, 1.4), randf_range(-2.0, 0.2)),
			Color(grey, grey * 0.95, grey * 0.9, 0.9), randi_range(0, 30), false])


## A dent: a dark pit with a pale lip, and cracks running out from it, longer and more
## of them the more it has been hit. The same shape every frame (from its seed).
func _draw_dents() -> void:
	for d in _dents.get(screen, []):
		var at: Vector2 = d[0]
		var hits: int = d[2]
		var rng := RandomNumberGenerator.new()
		rng.seed = d[1]
		var r := rng.randi_range(0, 1) + (hits + 1) / 2      # the pit grows with each blow
		for y in range(-r, r + 1):
			for x in range(-r, r + 1):
				var q := Vector2(x, y)
				if q.length() > r + 0.3:
					continue
				var c := DENT if q.length() < r - 0.5 else Color(0.12, 0.1, 0.1, 0.7)
				if x + y < -r + 1 and q.length() >= r - 0.5:
					c = DENT_EDGE                            # its lit upper-left lip
				_mark_px(at + q, c)
		for c in rng.randi_range(1, 2) + hits:
			var dir := Vector2.RIGHT.rotated(rng.randf() * TAU)
			var p := at + dir * r
			for step in rng.randi_range(1, 3) + hits * rng.randi_range(1, 3):
				dir = dir.rotated(rng.randf_range(-0.6, 0.6))
				p += dir
				_mark_px(p.floor(), DENT)
				_mark_px(p.floor() + Vector2(0, 1), DENT_EDGE)


## Cracks in the wall behind, from headbutts, per screen: [position, seed, hits, glass].
var _cracks := {}
const CRACK_MAX := 8
const GLASS_CRACK := Color(0.92, 0.97, 1.0, 0.75)
const GLASS_GLINT := Color(1, 1, 1, 0.95)


## v2: a headbutt against the wall behind at `at` (screen pixels): a crack starts, and
## each butt on the same spot makes it bigger, until the plaster falls out in chunks.
## Glass (a screen) cracks in a pale star and web instead.
func crack(at: Vector2) -> void:
	if not Smooth.enabled or _backdrop(at):
		return
	if not _cracks.has(screen):
		_cracks[screen] = []
	var d: Array = []
	for o in _cracks[screen]:
		if (o[0] as Vector2).distance_to(at) < 16:      # (she may stand a step off)
			d = o
	var is_glass: bool = glass.call(at)
	if d.is_empty():
		d = [at.round(), randi() % 1000, 1, is_glass]
		_cracks[screen].append(d)
	else:
		d[2] = mini(d[2] + 1, CRACK_MAX)
	var hits: int = d[2]
	for k in 4 + hits * 2:
		var c: Color
		if d[3]:
			c = GLASS_GLINT if randf() < 0.5 else GLASS_CRACK
		else:
			var grey := randf_range(0.35, 0.65)
			c = Color(grey, grey * 0.95, grey * 0.9, 0.9)
		_shards.append([d[0] + Vector2(randi_range(-hits, hits), randi_range(-hits, hits) / 2),
			Vector2(randf_range(-1.0, 1.0), randf_range(-1.2, 0.4)), c, randi_range(0, 20), false,
			randf_range(1.0, 5.0)])                      # (falls out onto the floor in front)


## A crack: lines running out from where the head hit, more and longer with each butt,
## branching; after a few butts the middle breaks out (a dark hole with a rough edge).
## On glass: straight pale lines with rings joining them, a web. The same every frame.
func _draw_cracks() -> void:
	for d in _cracks.get(screen, []):
		var at: Vector2 = d[0]
		var hits: int = d[2]
		var on_glass: bool = d[3]
		_glass_only = on_glass
		var line := GLASS_CRACK if on_glass else DENT
		var lip := Color(1, 1, 1, 0.2) if on_glass else DENT_EDGE
		var bend := 0.15 if on_glass else 0.6
		var arms := []
		# each arm has its own fixed randomness, so another butt only makes the arms
		# there longer and adds new ones: the same crack, growing
		for c in 3 + hits:
			var arm := RandomNumberGenerator.new()
			arm.seed = d[1] * 131 + c
			var dir := Vector2.RIGHT.rotated(arm.randf() * TAU)
			var grows_from := maxi(0, c - 3)                 # the butt that added this arm
			var length := arm.randf_range(6.0, 10.0) + (hits - grows_from) * arm.randf_range(1.5, 3.0)
			var fork := arm.randi_range(3, 7)                # where its branch comes off
			var fork_turn := arm.randf_range(0.5, 1.0) * (1 if arm.randf() < 0.5 else -1)
			var fork_rng := RandomNumberGenerator.new()
			fork_rng.seed = d[1] * 131 + c + 7919
			var p := at
			var points := [p]
			for st in int(length):
				dir = dir.rotated(arm.randf_range(-bend, bend))
				p += dir
				points.append(p)
				_crack_px(p.floor(), line)
				_crack_px(p.floor() + Vector2(0, 1), lip)
				if st == fork and hits - grows_from >= 3:         # a branch off the side
					var q := p
					var bd := dir.rotated(fork_turn)
					for b in 2 + (hits - grows_from - 3) * 2:
						bd = bd.rotated(fork_rng.randf_range(-bend, bend))
						q += bd
						_crack_px(q.floor(), line)
			arms.append(points)
		if on_glass and hits >= 2:                       # rings across the arms: the web
			for ring in range(1, hits / 2 + 1):
				for i in arms.size():
					var a: Array = arms[i]
					var b: Array = arms[(i + 1) % arms.size()]
					var k := ring * 3
					if k < a.size() and k < b.size():
						_line(a[k], b[k], line)
		var hole := (hits - 3) / 2 if on_glass else hits - 3     # the middle breaks out
		if hole > 0:
			for y in range(-hole - 1, hole + 2):
				for x in range(-hole - 2, hole + 3):
					var q := Vector2(x, y)
					var ragged := hole + 0.6 + absf(_hash(d[1], x, y))
					if Vector2(x * 0.75, y).length() > ragged:
						continue
					var c := Color(0.03, 0.03, 0.04, 0.9) if Vector2(x * 0.75, y).length() < ragged - 1 \
						else Color(0.15, 0.13, 0.12, 0.8)
					if on_glass and Vector2(x * 0.75, y).length() >= ragged - 1:
						c = GLASS_GLINT
					_crack_px(at + q, c)
		if on_glass:                                     # a glint where it was struck
			_mark_px(at + Vector2(-1, -1), GLASS_GLINT)
	_glass_only = false


var _glass_only := false        # a crack in glass stops at its frame


## One pixel of a crack: on the wall, not on a plant in front of it.
func _crack_px(p: Vector2, c: Color) -> void:
	var under := _scenery_at(p)
	if under.a > 0.5 and under.g > under.r and under.g > under.b:
		return
	if _glass_only and not glass.call(p):
		return
	_mark_px(p, c)


## One pixel of a dent or crack, left out where the wall it was made in has gone (a
## boulder broken in front of the sea or a wreck): marks stay only on what is there now.
func _mark_px(p: Vector2, c: Color) -> void:
	if _backdrop(p):
		return
	_art.draw_rect(Rect2(p, Vector2.ONE), c)


func _line(a: Vector2, b: Vector2, c: Color) -> void:
	var n := int(maxf(absf(b.x - a.x), absf(b.y - a.y)))
	for i in n + 1:
		_crack_px(a.lerp(b, float(i) / maxf(n, 1)).floor(), c)


## A wire left hanging from `at` (screen pixels), thrown sideways by the blast; short, and
## a random part of `most` (down to the bottom of the hole), so no two look alike.
func _add_wire(at: Vector2, most: float) -> void:
	if not _wires.has(screen):
		_wires[screen] = []
	var a := randf_range(-1.1, 1.1)
	var length := clampf(most * randf_range(0.15, 0.6), WIRE_SHORTEST, WIRE_LONGEST)
	_wires[screen].append([at.round(), length, a, randf_range(-0.12, 0.12),
		WIRE_COLOURS[randi() % WIRE_COLOURS.size()], randi() % 1000, a])


## Swing: a damped pendulum; the far half trails behind the near one.
func _tick_wires() -> void:
	for w in _wires.get(screen, []):
		var swing: float = w[3] - 0.3 / w[1] * sin(w[2])
		w[3] = swing * 0.985
		w[2] += w[3]
		w[6] += (w[2] - w[6]) * 0.25
		if Smooth.enabled and absf(w[3]) > 0.03 and randf() < 0.04:
			var tip := _wire_tip(w)
			for k in randi_range(2, 4):
				_shards.append([tip, Vector2(randf_range(-0.8, 0.8), randf_range(-1.2, 0.2)),
					Color(1, randf_range(0.75, 1.0), 0.4), LIFE - 18, false])


func _wire_tip(w: Array) -> Vector2:
	var half: float = w[1] / 2
	var knee: Vector2 = w[0] + Vector2(sin(w[2]), cos(w[2])) * half
	return knee + Vector2(sin(w[6]), cos(w[6])) * half


func _draw_wires() -> void:
	for w in _wires.get(screen, []):
		var half: float = w[1] / 2
		var knee: Vector2 = w[0] + Vector2(sin(w[2]), cos(w[2])) * half
		var tip := _wire_tip(w)
		var c: Color = w[4]
		for seg in [[w[0], knee], [knee, tip]]:
			var a: Vector2 = seg[0]
			var b: Vector2 = seg[1]
			var steps := maxi(1, int(a.distance_to(b)))
			for i in steps + 1:                        # one pixel at a time: no blur
				_art.draw_rect(Rect2(a.lerp(b, float(i) / steps).floor(), Vector2.ONE), c)
		_art.draw_rect(Rect2(tip.floor(), Vector2.ONE), COPPER)


## `changes`: [cell, old atlas coords, new atlas coords] for each tile swapped.
func burst(map: TileMapLayer, changes: Array) -> void:
	if not Smooth.enabled or map.tile_set == null:
		return
	var img := _atlas(map.tile_set)
	var blocks := []
	var middle := Vector2.ZERO
	for c in changes:
		var at := map.position + Vector2(c[0] * 32)
		var o: Vector2i = c[1] * 32
		var n: Vector2i = c[2] * 32
		for by in range(0, 32, BLOCK):
			for bx in range(0, 32, BLOCK):
				var was := img.get_pixel(o.x + bx, o.y + by)
				if was == img.get_pixel(n.x + bx, n.y + by) or was.a == 0 or was.v < 0.05:
					continue
				var kit: bool = was.get_luminance() > 0.55        # lamps and bright fittings
				if glass.call(at + Vector2(bx, by)):
					was = Color(0.82, 0.92, 1.0, 0.8) if randf() < 0.75 else Color(1, 1, 1, 0.95)
					kit = true
				blocks.append([at + Vector2(bx, by), was, kit])
				middle += at + Vector2(bx, by)
	if blocks.is_empty():
		return
	_launch(blocks, middle / blocks.size())
	_smoulder_some(blocks)
	# v2: a monster's flesh splatters in its goo (Blasts.goo, GOO: the owner's colours per
	# level); the last monster bleeds and crackles with electricity. Not its lamps and
	# fittings (bright kit, glass): those break as anywhere.
	if blasts and screen in monsters and GOO.has(level_name):
		var kit := blocks.filter(func(b): return b.size() > 2 and b[2]).size()
		var gbox := Rect2(blocks[0][0], Vector2(BLOCK, BLOCK))
		for b in blocks:
			gbox = gbox.expand(b[0] + Vector2(BLOCK, BLOCK))
		# (a small bright thing is a lamp; anything big is the monster, bright or not)
		if kit * 2 < blocks.size() or (gbox.size.x >= WRECK_SIZE and gbox.size.y >= WRECK_SIZE):
			blasts.goo(gbox, GOO[level_name], level_name == "level4")
		return                                       # (never a fireball on a monster's screen)
	# v2: machinery goes up in a fireball (not glass, nor something small like a lamp)
	if blasts:
		var box := Rect2(blocks[0][0], Vector2(BLOCK, BLOCK))
		var glassy := 0
		for b in blocks:
			box = box.expand(b[0] + Vector2(BLOCK, BLOCK))
			if glass.call(b[0]):
				glassy += 1
		if box.size.x >= WRECK_SIZE and box.size.y >= WRECK_SIZE and glassy * 2 < blocks.size():
			blasts.wreck(box)


## Pieces of the scenery in `area` (map pixels) knocked loose: some of its pixels fly out.
func burst_area(map: TileMapLayer, area: Rect2, share := 0.35) -> void:
	if not Smooth.enabled or map.tile_set == null:
		return
	var img := _atlas(map.tile_set)
	var blocks := []
	var middle := Vector2.ZERO
	for by in range(int(area.position.y), int(area.end.y), BLOCK):
		for bx in range(int(area.position.x), int(area.end.x), BLOCK):
			var at := map.get_cell_atlas_coords(Vector2i(bx / 32, by / 32))
			if at.x < 0:
				continue
			var c := img.get_pixel(at.x * 32 + bx % 32, at.y * 32 + by % 32)
			if c.v < 0.15 or randf() > share:
				continue
			blocks.append([map.position + Vector2(bx, by), c])
			middle += map.position + Vector2(bx, by)
	if not blocks.is_empty():
		_launch(blocks, middle / blocks.size())


func _launch(blocks: Array, middle: Vector2) -> void:
	blocks.shuffle()
	for b in blocks.slice(0, MAX_SHARDS - _shards.size()):
		var out: Vector2 = (b[0] - middle).normalized() * randf_range(0.2, 1.2)
		var vel := Vector2(out.x + randf_range(-0.4, 0.4), out.y * 0.5 - randf_range(0.0, 1.6))
		_shards.append([b[0], vel, b[1], randi_range(0, 12), false])


## v2: an enemy's death. A robot breaks into 6x6 chunks that fly apart spinning; a
## person falls over away from the player (`away`), lies there a while and flickers out.
func body(img: Image, at: Vector2, human: bool, away: int, chunk := 6, force := 1.0) -> void:
	var tex := ImageTexture.create_from_image(img)
	if human:
		var s := Sprite2D.new()
		s.texture = tex
		s.centered = false
		s.offset = Vector2(-img.get_width() / 2.0, -img.get_height())   # turn about the feet
		s.position = at + Vector2(img.get_width() / 2.0, img.get_height())
		add_child(s)
		_bodies.append([s, 0, away, img.get_width(), s.position.y])
		return
	var middle := at + Vector2(img.get_size()) / 2
	for y in range(0, img.get_height(), chunk):
		for x in range(0, img.get_width(), chunk):
			var part := img.get_region(Rect2i(x, y, chunk, chunk))
			if part.is_invisible():
				continue
			var piece := AtlasTexture.new()
			piece.atlas = tex
			piece.region = Rect2(x, y, chunk, chunk)
			var s := Sprite2D.new()
			s.texture = piece
			s.position = at + Vector2(x + chunk / 2.0, y + chunk / 2.0)
			add_child(s)
			var out := (s.position - middle).normalized()
			var vel := (out * randf_range(1.0, 2.6) + Vector2(randf_range(-0.5, 0.5), -randf_range(1.0, 2.5))) * force
			_chunks.append([s, vel, randf_range(-0.35, 0.35), 0, false])


## v2: puffs of smoke and dust (a vehicle's exhaust, what its tracks kick up): [position,
## velocity, colour, age, life, size]. They drift, grow a little and fade.
var _puffs := []


func puff(at: Vector2, vel: Vector2, colour: Color, life: int, size := 1.0) -> void:
	if Smooth.enabled and _puffs.size() < 120:
		_puffs.append([at, vel, colour, 0, life, size])


func _tick_puffs() -> void:
	var keep := []
	for p in _puffs:
		p[3] += 1
		if p[3] < p[4]:
			p[0] += p[1]
			p[1] *= 0.96
			keep.append(p)
	_puffs = keep


func tick() -> void:
	_tick_puffs()
	if not _puffs.is_empty():
		queue_redraw()
	_tick_bodies()
	_tick_chunks()
	_tick_spots()
	_tick_wires()
	_tick_sparks()
	_glow.queue_redraw()
	if _shards.is_empty():
		return
	var keep := []
	for s in _shards:
		s[3] += 1
		if s[3] >= LIFE:
			continue
		if not s[4]:
			var before: Vector2 = s[0]
			s[1].y += GRAVITY
			s[0] += s[1]
			# (a crumb from the wall behind may come to rest further forward on the floor)
			var deep: Vector2 = Vector2(0, s[5]) if s.size() > 5 else Vector2.ZERO
			var land := _floor_between(before - deep, s[0] - deep)
			if land >= 0:
				s[0].y = land + deep.y - BLOCK
				if s[1].y > 1.2:
					s[1] = Vector2(s[1].x * 0.5, -s[1].y * 0.3)    # a small bounce
				else:
					s[4] = true                                     # comes to rest
			elif s[0].y > 220:
				continue
		keep.append(s)
	_shards = keep
	queue_redraw()


func clear() -> void:
	_shards.clear()
	_sparks.clear()
	for b in _bodies:
		b[0].queue_free()
	for c in _chunks:
		c[0].queue_free()
	_bodies.clear()
	_chunks.clear()
	queue_redraw()


const FALL := 16            # frames to topple over
const LIE := 70             # frames lying on the floor
const FLICKER := 30         # frames flickering out


func _tick_bodies() -> void:
	var keep := []
	for b in _bodies:
		var s: Sprite2D = b[0]
		b[1] += 1
		var t: int = b[1]
		if t <= FALL:
			var k := float(t) / FALL
			var angle := k * k * PI / 2                         # speeding up as it goes
			if t == FALL - 2:
				angle = PI / 2 * 1.06                           # a small bounce
			s.rotation = angle * b[2]
			s.position.y = b[4] - sin(minf(angle, PI / 2)) * b[3] / 2.0   # lies on the floor, not in it
		elif t > FALL + LIE:
			s.visible = (t / 2) % 2 == 0
			if t > FALL + LIE + FLICKER:
				s.queue_free()
				continue
		keep.append(b)
	_bodies = keep


func _tick_chunks() -> void:
	var keep := []
	for c in _chunks:
		var s: Sprite2D = c[0]
		c[3] += 1
		if c[3] >= LIFE:
			s.queue_free()
			continue
		if not c[4]:
			var before := s.position
			c[1].y += GRAVITY
			s.position += c[1]
			s.rotation += c[2]
			var land := _floor_between(before, s.position)
			if land >= 0:
				s.position.y = land - 3
				if c[1].y > 1.5:
					c[1] = Vector2(c[1].x * 0.5, -c[1].y * 0.35)
					c[2] *= 0.5
				else:
					c[4] = true
					s.rotation = roundf(s.rotation / (PI / 2)) * (PI / 2)   # settles flat
			elif s.position.y > 220:
				s.queue_free()
				continue
		if c[3] > LIFE - FADE:
			s.modulate.a = float(LIFE - c[3]) / FADE
		keep.append(c)
	_chunks = keep


var _burning := 0             # fires alight on this screen now: lots of them, lots of smoke


func _tick_spots() -> void:
	var spots: Array = _spots.get(screen, [])
	var burning := spots.filter(func(s): return s[1] == "fire" and s[2] < _fire_life(s)).size()
	_burning = burning
	var most := TAME_FIRES if machinery.has(screen) else MAX_FIRES
	for s in spots.duplicate():
		s[2] += 1
		if s[1] == "fire" and s[2] < _fire_life(s) and s[2] >= SPREAD_AGE \
				and (s[2] + s[3]) % SPREAD_EVERY == 0 and burning < most and Smooth.enabled:
			if _spread(s):
				burning += 1
		if s[1] == "blood" and (s[2] + s[3]) % 37 == 0 and Smooth.enabled:
			_shards.append([s[0] + Vector2(randi_range(-1, 1), 1), Vector2(0, 0.2),
				BLOOD if randf() < 0.5 else BLOOD_DARK, 20, false])    # a drop falls
		if s[1] == "sparks" and (s[2] + s[3]) % 60 < 1 and randf() < 0.8 and Smooth.enabled:
			for k in randi_range(3, 6):
				_shards.append([s[0], Vector2(randf_range(-1.2, 1.2), randf_range(-1.8, -0.2)),
					Color(1, randf_range(0.7, 1.0), 0.35), LIFE - 22, false])
	back.visible = Smooth.enabled
	back.queue_redraw()
	_art.queue_redraw()
	walls.visible = Smooth.enabled
	walls.queue_redraw()
	_wall_art.queue_redraw()
	var sea: Texture2D = sea_mask.call()
	var sm := _smoke_art.material as ShaderMaterial
	sm.set_shader_parameter("has_sea", sea != null)
	if sea:
		sm.set_shader_parameter("sea", sea)
		sm.set_shader_parameter("origin", sea_origin)
	_smoke_art.queue_redraw()
	under.queue_redraw()


## Stains left on the wall behind where a monster died, per screen: [position, texture,
## age]. Old-looking from the start: soaked in and dried to a dull olive brown, darker
## round the edge (a tide mark), with runs that dripped down and dried, and flecks.
var _stains := {}
const STAIN := Color(0.17, 0.21, 0.04)
const STAIN_EDGE := Color(0.08, 0.1, 0.02)
const STAIN_IN := 120          # frames to soak in


func stain(at: Vector2, size: float) -> void:
	if not Smooth.enabled:
		return
	if not _stains.has(screen):
		_stains[screen] = []
	var img := _stain_image(randi() % 1000, size)        # (an image: no reading back from the GPU)
	var corner := (at - Vector2(img.get_size()) / 2).round()
	# not on the plant, only behind it
	for y in img.get_height():
		for x in img.get_width():
			var c := _scenery_at(corner + Vector2(x, y))
			if c.a < 0.5 or c.v < 0.08 or (c.g > c.r and c.g > c.b) 					or _backdrop(corner + Vector2(x, y)):       # (nor on the sea)
				img.set_pixel(x, y, Color(0, 0, 0, 0))
	_stains[screen].append([corner, ImageTexture.create_from_image(img), 0])


func _stain_image(seed: int, size: float) -> Image:
	var r := int(size)
	var drips := int(size * 1.6)
	var img := Image.create_empty(r * 4 + 1, r * 2 + drips + 1, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var blobs := []                                      # a few overlapping round splashes
	for k in 7:
		blobs.append([Vector2(rng.randf_range(-r, r), rng.randf_range(-r * 0.4, r * 0.4)),
			rng.randf_range(r * 0.25, r * 0.6)])
	var inside := func(x: int, y: int) -> float:
		var best := 9.0
		for b in blobs:
			best = minf(best, (Vector2(x, y) - b[0]).length() / b[1])
		return best + absf(_hash(seed, x, y)) * 0.45
	for y in range(-r, r + 1):
		for x in range(-r * 2, r * 2 + 1):
			var d: float = inside.call(x, y)
			if d > 1.0:
				continue
			var c := STAIN_EDGE if d > 0.82 else STAIN     # the dried edge is darkest
			var a := 0.8 if d > 0.82 else 0.5 + 0.2 * absf(_hash(seed, x + 9, y))
			img.set_pixel(x + r * 2, y + r, Color(c, floorf(a * 8.0) / 8.0))
	for k in rng.randi_range(2, 4):                      # runs down from the lower edge
		var x := rng.randi_range(-r, r)
		var y := r
		while y > -r and inside.call(x, y) > 1.0:
			y -= 1
		if y <= -r:
			continue
		var length := mini(rng.randi_range(2, drips), img.get_height() - (y + r) - 1)
		for i in length:
			img.set_pixel(x + r * 2, y + r + 1 + i, Color(STAIN, 0.65 * (1.0 - 0.5 * i / length)))
		if length > 0:
			img.set_pixel(x + r * 2, y + r + length, Color(STAIN_EDGE, 0.75))   # the bead at its end
	for k in rng.randi_range(4, 8):                      # flecks thrown round it
		var p := Vector2i(rng.randi_range(-r * 2, r * 2), rng.randi_range(-r, r))
		if inside.call(p.x, p.y) > 1.2:
			img.set_pixelv(p + Vector2i(r * 2, r), Color(STAIN_EDGE, 0.7))
	return img


func _draw_stains() -> void:
	for s in _stains.get(screen, []):
		s[2] = mini(s[2] + 1, STAIN_IN)
		_art.draw_texture(s[1], s[0], Color(1, 1, 1, float(s[2]) / STAIN_IN))


## v2: behind the plant monster the wall is filthy: grime over the bare wall in its box
## (screens.json grime; not on the plant, not the vent), fading out a little way past; blotches at
## a few sizes, streaks running down and thicker low down where the muck has built
## up. Made once per screen from its tiles; it stays.
var _grime := {}
var monster: Dictionary = {}   # screen -> Rect2 (map pixels) behind the monster (screens.json grime)
const GRIME_REACH := 20.0      # px past it the grime fades out over
const GRIME := Color(0.09, 0.06, 0.03)
var brown_only := []           # screens (screens.json brown_grime) grimed all over, brown walls only
var weathered := []            # screens (screens.json weathered) whose grey and white walls are stained
const WEATHER := Color(0.16, 0.15, 0.14)
## Floors told apart from the wall behind them (screens.json floors: screen -> map pixel
## boxes [x0, y0, x1, y1]): the wall's colour there becomes a deck, lighter towards the
## front, with seams, a shadow where the wall meets it and a lit front edge; no grime.
var decks := {}
const DECK := Color(0.55, 0.47, 0.24)


func _wall_colour(c: Color) -> bool:
	return c.a > 0.5 and c.r >= c.g and c.r >= c.b and c.v > 0.12


func _backdrop(p: Vector2) -> bool:
	return open_sea.call(p) or _scenery_at(p).v < 0.06


## The scenery's own colour at `p` (screen pixels), from its tiles; clear if none.
func _scenery_at(p: Vector2) -> Color:
	if map == null or map.tile_set == null:
		return Color(0, 0, 0, 0)
	var q := Vector2i((p - map.position).floor())
	var at := map.get_cell_atlas_coords(Vector2i(q.x >> 5, q.y >> 5))
	if at.x < 0 or q.x < 0 or q.y < 0:
		return Color(0, 0, 0, 0)
	return _atlas(map.tile_set).get_pixel(at.x * 32 + (q.x & 31), at.y * 32 + (q.y & 31))


func _grime_texture() -> Texture2D:
	var img := Image.create_empty(int(field.size.x), int(field.size.y), false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.seed = screen * 977 + 13
	noise.frequency = 0.03
	noise.fractal_octaves = 3
	var fine := FastNoiseLite.new()
	fine.seed = screen * 977 + 41
	fine.frequency = 0.15
	var h := field.size.y
	for x in range(0, int(field.size.x), 2):                 # whole C64 pixels, 2 wide
		var streak := absf(_hash(screen, x >> 1, 3))         # this column's runs down
		var start := absf(_hash(screen, x >> 1, 5)) * h
		for y in int(h):
			var near := _monster_near(Vector2(x, y))
			if near <= 0.0:
				continue
			var c := _scenery_at(map.position + Vector2(x, y))
			var grey := screen in weathered
			if grey:
				if c.a < 0.5 or c.s > 0.12 or c.v < 0.2:
					continue
			elif not _wall_colour(c) or (screen in brown_only and c.r < c.b + 0.06):
				continue
			var deck := _floor_box(Vector2(x, y))
			if deck.size.y > 0.0:
				var v := (y - deck.position.y) / maxf(deck.size.y - 1.0, 1.0)   # 0 back .. 1 front
				var col := Color(DECK, 0.18 + 0.3 * v + 0.05 * fine.get_noise_2d(x, y))
				if y - int(deck.position.y) < 2:
					col = Color(0, 0, 0, 0.45)                      # the wall's foot, in shadow
				elif (y - int(deck.position.y)) % 5 == 4:
					col = Color(0.1, 0.08, 0.02, 0.5)               # a seam between plates
				elif y == int(deck.end.y) - 1:
					col = Color(0.85, 0.75, 0.45, 0.7)              # the front edge, catching light
				for dx in 2:
					img.set_pixel(x + dx, y, col)
				continue
			var g := noise.get_noise_2d(x, y * 1.3) * 1.1 + 0.5         # blotches
			var f := fine.get_noise_2d(x, y)
			g += f * 0.35
			g += 0.5 * (float(y) / h) * (float(y) / h)                  # muck builds up low down
			if streak > 0.4 and y > start:                               # runs, fading as they go
				g += 0.45 * (1.0 - minf((y - start) / 60.0, 1.0))
			var a := clampf(g, 0.0, 1.0) * (0.72 if screen in brown_only else 0.6) * near
			if rust.has(screen):
				a *= 0.5                                  # worn walls: lighter (owner: too dark)
			a = floorf(a * 6.0) / 6.0
			if a <= 0.0:
				continue
			for dx in 2:
				img.set_pixel(x + dx, y, Color(WEATHER, a * 0.55) if grey else Color(GRIME, a))
	if screen in brown_only:
		_rivets_out(img)
	return ImageTexture.create_from_image(img)


## Walls of small panels (screens.json panels; level 4's brown lattice), redrawn crisp
## for a pixel game (owner: the grime looked smeared): each panel the C64 draws as a flat
## block gets a lit top and right edge (its lit side, as the C64 has it), a shaded
## bottom and left, its slot sunk in with a lit lip below, and a slight difference of
## shade from panel to panel. Made once per screen from its tiles.
var panels := []
var _panel_art := {}
const PANEL_RAMPS := {           # C64 colour -> [deep, shade, base, light, glint]
	"433900": [Color8(28, 22, 4), Color8(50, 42, 8), Color8(72, 61, 12), Color8(104, 88, 30), Color8(140, 120, 52)],
	"6f4f25": [Color8(58, 38, 18), Color8(88, 62, 30), Color8(116, 84, 42), Color8(150, 112, 62), Color8(186, 146, 92)],
}


func _panel_texture() -> Texture2D:
	var w := int(field.size.x)
	var h := int(field.size.y)
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	# each pixel's panel colour: 1 or 2 (PANEL_RAMPS' keys in order), 0 if not a panel's
	var names: Array = PANEL_RAMPS.keys()
	var rgb := []                                      # their colours as 0xRRGGBB
	for n in names:
		rgb.append(Color.html(n).to_rgba32() >> 8)
	var scene := _scene_image()
	scene.convert(Image.FORMAT_RGBA8)
	var data := scene.get_data()
	var kind := PackedByteArray()
	kind.resize(w * h)
	for i in w * h:
		var c := (data[i * 4] << 16) | (data[i * 4 + 1] << 8) | data[i * 4 + 2]
		if c == rgb[0]:
			kind[i] = 1
		elif c == rgb[1]:
			kind[i] = 2
	var seen := PackedByteArray()
	seen.resize(w * h)
	var mark := PackedInt32Array()                     # which fill reached each pixel last
	mark.resize(w * h)
	var fill := [0]                                    # the last fill's number
	var dead := PackedByteArray()                      # bit 0/1: no panel by fill 1/2 from here
	dead.resize(w * h)
	for y in h:
		for x in w:
			var at := y * w + x
			if seen[at] or kind[at] == 0:
				continue
			# the block: its panel colours joined up, bounded by black (the upper walls); if
			# that runs on, only its own colour (the lower walls, panels bounded by olive)
			var cells := PackedInt32Array()
			if not dead[at] & 1:
				cells = _panel_fill(at, w, h, kind, 0, mark, fill, dead)
			if cells.is_empty() and not dead[at] & 2:
				cells = _panel_fill(at, w, h, kind, kind[at], mark, fill, dead)
			if cells.is_empty():
				continue                                     # not a panel: left as it is
			var id: int = fill[0]
			var lo := Vector2i(w, h)
			var hi := Vector2i(-1, -1)
			var count := [0, 0, 0]
			for i in cells:
				seen[i] = 1
				lo = lo.min(Vector2i(i % w, i / w))
				hi = hi.max(Vector2i(i % w, i / w))
				count[kind[i]] += 1
			var size := hi - lo + Vector2i.ONE
			# its main colour: the one most of it is (the C64's lit edge is the other); on a
			# tie, the colour it was found by
			var main: int = kind[at]
			if count[3 - main] > count[main]:
				main = 3 - main
			var ramp: Array = PANEL_RAMPS[names[main - 1]]
			var tint := 0.06 * _hash(lo.x / 8, lo.y / 8, 7)  # panels differ a little
			for i in cells:
				var p := Vector2i(i % w, i / w)
				var e: Vector2i = p - lo
				var c: Color = ramp[2]
				if e.y == 0 or e.x == size.x - 1:
					c = ramp[3]                              # lit edges
				if e.y == 0 and e.x == size.x - 1:
					c = ramp[4]                              # the corner glints
				if e.y == size.y - 1 or e.x == 0:
					c = ramp[1]                              # shaded edges
				if e.y == size.y - 1 and e.x == 0:
					c = ramp[0]
				if e.y > 1 and mark[i - w] != id:
					c = ramp[3]                              # the lip under the slot, lit
				img.set_pixelv(p, c.lightened(tint) if tint > 0.0 else c.darkened(-tint))
			for y2 in range(lo.y + 1, hi.y):                 # the slot: sunk in, deep
				for x2 in range(lo.x + 1, hi.x):
					if mark[y2 * w + x2] != id:
						img.set_pixel(x2, y2, ramp[0].darkened(0.5))
	return ImageTexture.create_from_image(img)


## The pixels (y * w + x) joined to `seed` of panel colour `want` (0: either), if they
## make one panel (4 to 12 across and down); none otherwise. Each fill takes the next
## number in `fill[0]` and marks the pixels it reaches with it in `mark`. A fill that
## finds no panel finds none from any pixel it reached either: they get `dead`'s bit for
## it (bit 0 for either colour, bit 1 for its own).
func _panel_fill(seed: int, w: int, h: int, kind: PackedByteArray, want: int,
		mark: PackedInt32Array, fill: Array, dead: PackedByteArray) -> PackedInt32Array:
	fill[0] += 1
	var id: int = fill[0]
	var todo := PackedInt32Array([seed])
	var cells := PackedInt32Array()
	mark[seed] = id
	var lo := Vector2i(seed % w, seed / w)
	var hi := lo
	while not todo.is_empty():
		var i: int = todo[todo.size() - 1]
		todo.resize(todo.size() - 1)
		cells.append(i)
		var x := i % w
		var y := i / w
		lo = lo.min(Vector2i(x, y))
		hi = hi.max(Vector2i(x, y))
		if hi.x - lo.x > 11 or hi.y - lo.y > 11:
			_panel_dead(cells, todo, dead, 2 if want else 1)
			return PackedInt32Array()
		for q in [i - 1 if x > 0 else -1, i + 1 if x < w - 1 else -1,
				i - w if y > 0 else -1, i + w if y < h - 1 else -1]:
			if q >= 0 and mark[q] != id and kind[q] != 0 and (want == 0 or kind[q] == want):
				mark[q] = id
				todo.append(q)
	if hi.x - lo.x < 3 or hi.y - lo.y < 3:
		_panel_dead(cells, todo, dead, 2 if want else 1)
		return PackedInt32Array()
	return cells


func _panel_dead(cells: PackedInt32Array, todo: PackedInt32Array, dead: PackedByteArray, bit: int) -> void:
	for i in cells:
		dead[i] |= bit
	for i in todo:
		dead[i] |= bit


## The screen's scenery as one image (field-sized, map pixels), copied from its tiles;
## clear where there are none: what `_scenery_at` gives, without a lookup per pixel.
func _scene_image() -> Image:
	var w := int(field.size.x)
	var h := int(field.size.y)
	var atlas := _atlas(map.tile_set)
	var img := Image.create_empty(w, h, false, atlas.get_format())
	for cy in ceili(h / 32.0):
		for cx in ceili(w / 32.0):
			var at := map.get_cell_atlas_coords(Vector2i(cx, cy))
			if at.x >= 0:
				img.blit_rect(atlas, Rect2i(at * 32, Vector2i(32, 32)), Vector2i(cx, cy) * 32)
	return img


func _floor_box(p: Vector2) -> Rect2:
	for b in decks.get(screen, []):
		var r := Rect2(b[0], b[1], b[2] - b[0], b[3] - b[1])
		if r.has_point(p):
			return r
	return Rect2()


## The little green dots (rivets) on brown walls painted out (owner): a run of green at
## most 4 fat pixels long and 2 high with brown wall above or below becomes that wall,
## under the grime round it.
func _rivets_out(img: Image) -> void:
	var green := Color8(0x58, 0x8d, 0x43)
	var brown := func(c: Color) -> bool:
		return _wall_colour(c) and c.r >= c.b + 0.06
	var is_green := func(x: int, y: int) -> bool:
		return _scenery_at(map.position + Vector2(x, y)).is_equal_approx(green)
	var w := int(field.size.x)
	var h := int(field.size.y)
	for y in range(1, h - 1):
		var x := 0
		while x < w:
			if not is_green.call(x, y):
				x += 2
				continue
			var end := x
			while end < w and is_green.call(end, y):
				end += 2
			if end - x <= 8 and not (is_green.call(x, y - 1) and is_green.call(x, y - 2)) 					and not (is_green.call(x, y + 1) and is_green.call(x, y + 2)):
				var wall := Color.TRANSPARENT
				for dy in [-1, 1, -2, 2]:
					var c := _scenery_at(map.position + Vector2(x, y + dy))
					if brown.call(c):
						wall = c
						break
				if wall.a > 0.0:
					var dirt := img.get_pixel(x, y - 1 if img.get_pixel(x, y - 1).a > 0.0 else y + 1)
					for i in range(x, end):
						img.set_pixel(i, y, wall.lerp(GRIME, dirt.a))
			x = end


## 1 behind the monster, falling to 0 at GRIME_REACH px from there (map pixels).
func _monster_near(p: Vector2) -> float:
	if not monster.has(screen):
		return 0.0
	var r: Rect2 = monster[screen]
	var d := Vector2(maxf(maxf(r.position.x - p.x, p.x - r.end.x), 0.0),
		maxf(maxf(r.position.y - p.y, p.y - r.end.y), 0.0)).length()
	return 1.0 - minf(d, GRIME_REACH) / GRIME_REACH


## v2: brown walls as rusted industrial panels (owner), made ahead by
## tools/v2/rust_walls.py: screen -> [texture, the tiles it was made from (5 rows of 10)].
## Where a tile has changed since (a lamp broken, an animation), that tile's changed
## pixels show through: the rust only covers pixels still as they were.
var rust := {}
var _rust_cells := {}          # [screen, cell, tile] -> Texture2D of that cell, cut


## v2/props (tools/v2/props.py): screen -> [texture, tiles it was drawn over]; props redrawn
## by hand (level 4's crates), drawn over the rust; a changed tile shows its own pixels.
var props := {}
var _prop_cells := {}


func _draw_rust(to: CanvasItem) -> void:
	_draw_baked(rust[screen], _rust_cells, to, true)


var _prop_images := {}


## The prop's colour at map pixel `p` of `s` (clear if none, or if that cell's tile has
## changed since the prop was drawn over it).
func prop_at(s: int, p: Vector2i) -> Color:
	if not props.has(s) or map == null or p.x < 0 or p.y < 0 or p.x >= 320 or p.y >= 160:
		return Color(0, 0, 0, 0)
	var r: Array = props[s]
	var was := int(r[1][p.y / 32][p.x / 32])
	if map.get_cell_atlas_coords(p / 32) != Vector2i(was % 16, was / 16):
		return Color(0, 0, 0, 0)
	if not _prop_images.has(s):
		_prop_images[s] = (r[0] as Texture2D).get_image()
	return (_prop_images[s] as Image).get_pixelv(p)


func _draw_under() -> void:
	if props.has(screen) and Smooth.enabled and map != null:
		_draw_baked(props[screen], _prop_cells, under)   # crates, bricks, redrawn


## A baked 320 x 160 layer [texture, tiles, strict] over the screen, cut per cell where the
## tile is no longer the one it was made from (cut cells kept in `cells`).
## `holes`: (the rust) also left clear where a prop shows in that cell, so a wall baked with
## the switched tiles does not paint over the crates still standing there.
func _draw_baked(r: Array, cells: Dictionary, to: CanvasItem, holes := false) -> void:
	var tex: Texture2D = r[0]
	var tiles: Array = r[1]
	var changed := []
	for cy in 5:
		for cx in 10:
			var at := map.get_cell_atlas_coords(Vector2i(cx, cy))
			var was := int(tiles[cy][cx])
			if at != Vector2i(was % 16, was / 16):
				changed.append([cx, cy, at, was])
	if changed.is_empty():
		to.draw_texture(tex, map.position)
		return
	var skip := {}
	for c in changed:
		skip[Vector2i(c[0], c[1])] = c
	for cy in 5:
		for cx in 10:
			var cell := Vector2i(cx, cy)
			var at := Rect2(cell * 32, Vector2(32, 32))
			if not skip.has(cell):
				to.draw_texture_rect_region(tex, Rect2(map.position + at.position, at.size), at)
				continue
			var c: Array = skip[cell]
			var key := [screen, cell, c[2]]
			if not cells.has(key):
				cells[key] = _rust_cell(tex, cell, c[2], c[3], r.size() > 2 and r[2], holes)
			if cells[key] != null:
				to.draw_texture(cells[key], map.position + at.position)


## The rust of one cell, clear where its tile's pixels differ from the tile it was made
## from (none if the cell is empty now).
func _rust_cell(tex: Texture2D, cell: Vector2i, now: Vector2i, was: int, strict := false, holes := false) -> Variant:
	if now.x < 0:
		return null
	var atlas := _atlas(map.tile_set)
	var img := tex.get_image().get_region(Rect2i(cell * 32, Vector2i(32, 32)))
	img.convert(Image.FORMAT_RGBA8)
	var old := Vector2i(was % 16, was / 16) * 32
	var wall := [Color8(0x43, 0x39, 0x00), Color8(0x6f, 0x4f, 0x25), Color8(0x58, 0x8d, 0x43), Color.BLACK]
	for y in 32:
		for x in 32:
			var c := atlas.get_pixel(now.x * 32 + x, now.y * 32 + y)
			# still wall (its browns, black, the green dots): the rust stays; else it shows
			# (strict, a plain wall painted over whole: every pixel that differs shows)
			if c != atlas.get_pixel(old.x + x, old.y + y) and (strict or c.a < 0.5 or not c in wall):
				img.set_pixel(x, y, Color(0, 0, 0, 0))
			elif holes and prop_at(screen, cell * 32 + Vector2i(x, y)).a > 0.0:
				img.set_pixel(x, y, Color(0, 0, 0, 0))      # a prop stands there
	return ImageTexture.create_from_image(img)


## v2: the C64's flat green floors as level 1's first screen's (owner; first a tread
## plate, which the owner did not want): screens.json
## green_floors. Any run of the floor green at least TREAD_RUN map pixels long is a
## floor; made from the screen's tiles as first seen. Made once per screen: where a cell's tile changes later
## (an animation, a door, something broken) and its floor pixels with it, that cell
## shows its own pixels instead (worked out once per cell and tile).
var green_floors := []
var _tread := {}               # screen -> [first tiles, Texture2D or null, floor mask, {[cell, tile]: keep}]
var _tread_floor := PackedByteArray()   # the floor mask _tread_texture found (map pixels)
const TREAD_RUN := 24
const TREAD_SUB := 1
const TREAD_TALLEST := 12      # map pixels: green any deeper is something else
const TREAD_TALLEST_RED := 14  # level 4's red floors are 13 deep in front of its dark rooms


func _draw_tread(to: CanvasItem) -> void:
	var now := PackedInt32Array()
	for cy in 5:
		for cx in 10:
			var at := map.get_cell_atlas_coords(Vector2i(cx, cy))
			now.append(at.x + at.y * 16)
	if not _tread.has(screen):
		var tex = _tread_texture()
		_tread[screen] = [now, tex, _tread_floor, {}]
	var t: Array = _tread[screen]
	if t[1] == null:
		return
	if t[0] == now:
		to.draw_texture_rect(t[1], Rect2(map.position, field.size), false)
		return
	var s := float(TREAD_SUB)
	for i in now.size():
		var cell := Vector2i(i % 10, i / 10)
		if now[i] != t[0][i]:
			var key := [cell, now[i]]
			if not t[3].has(key):
				t[3][key] = _tread_keeps(cell, t[0][i], now[i], t[2])
			if not t[3][key]:
				continue
		to.draw_texture_rect_region(t[1], Rect2(map.position + Vector2(cell * 32), Vector2(32, 32)),
			Rect2(Vector2(cell * 32) * s, Vector2(32, 32) * s))


## Does the tread stay on `cell` with tile `now` in place of `was`: are its floor
## pixels the same in both?
func _tread_keeps(cell: Vector2i, was: int, now: int, floor: PackedByteArray) -> bool:
	if now < 0:
		return false
	var atlas := _atlas(map.tile_set)
	var a := Vector2i(was % 16, was / 16) * 32
	var b := Vector2i(now % 16, now / 16) * 32
	var w := int(field.size.x)
	for y in 32:
		for x in 32:
			var p := cell * 32 + Vector2i(x, y)
			if p.y * w + p.x < floor.size() and floor[p.y * w + p.x] != 0 \
					and atlas.get_pixel(a.x + x, a.y + y) != atlas.get_pixel(b.x + x, b.y + y):
				return false
	return true


func _tread_texture() -> Variant:
	var src := _scene_image()
	src.convert(Image.FORMAT_RGBA8)
	var w := src.get_width()
	var h := src.get_height()
	var green := Color8(0x58, 0x8d, 0x43)
	var floor := PackedByteArray()
	floor.resize(w * h)
	var any := false
	var red := Color8(0x68, 0x37, 0x2b)              # level 4's red floors too (owner)
	# the green, or the grey it is dithered with on the bigger floors
	var kind := PackedByteArray()                    # 2 green, 1 a grey, 3 red, 0 none
	kind.resize(w * h)
	for y in h:
		for x in w:
			var c := src.get_pixel(x, y)
			if c.is_equal_approx(green):
				kind[y * w + x] = 2
			elif c.is_equal_approx(red):
				kind[y * w + x] = 3
			elif c.a > 0.5 and c.s < 0.15 and c.v > 0.25 and c.v < 0.75:
				kind[y * w + x] = 1
	for y in h:
		var x := 0
		while x < w:
			if kind[y * w + x] == 3:                     # a red floor: a run of the red
				var e := x
				while e < w and kind[y * w + e] == 3:
					e += 1
				if e - x >= TREAD_RUN:
					any = true
					for j in range(x, e):
						floor[y * w + j] = 2
				x = e
				continue
			if kind[y * w + x] != 2:
				x += 1
				continue
			var end := x                             # to the last green with no gap of grey
			var greens := 0                          # longer than a dither's
			var i := x
			while i < w and kind[y * w + i] != 0:
				if kind[y * w + i] == 2:
					greens += 1
					end = i + 1
				elif i - end >= 4:
					break
				i += 1
			if end - x >= TREAD_RUN and greens * 5 >= (end - x) * 2:
				any = true
				for j in range(x, end):
					floor[y * w + j] = 1
			x = maxi(end, x + 1)
	for x in w:                                      # taller than a floor: a screen, a panel
		var y := 0
		while y < h:
			if floor[y * w + x] == 0:
				y += 1
				continue
			var end := y
			while end < h and floor[end * w + x] != 0:
				end += 1
			if end - y > (TREAD_TALLEST_RED if floor[y * w + x] == 2 else TREAD_TALLEST):
				for j in range(y, end):
					floor[j * w + x] = 0
			y = end
	_tread_floor = floor
	if not any:
		return null
	# the look of level 1's first screen's floor (owner): the green, mottled a step
	# lighter and darker, paler patches, faint cracks, a little darker towards the front
	var img := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	var mottle := FastNoiseLite.new()
	mottle.seed = screen * 131 + 7
	mottle.frequency = 0.09
	mottle.fractal_octaves = 2
	var patch := FastNoiseLite.new()
	patch.seed = screen * 131 + 19
	patch.frequency = 0.05
	var crack := FastNoiseLite.new()
	crack.seed = screen * 131 + 29
	crack.frequency = 0.035
	crack.fractal_octaves = 2
	# [base, darker, lighter, pale] for the green floors (1) and the red (2)
	var ramps := [[], [green, Color8(80, 129, 61), Color8(96, 153, 73), Color8(118, 168, 106)],
		[red, Color8(92, 48, 38), Color8(118, 64, 50), Color8(132, 82, 64)]]
	var bayer := [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
	for y in h:
		for x in w:
			if floor[y * w + x] == 0:
				continue
			var t := 0                                   # rows of floor above this one
			while y - t - 1 >= 0 and floor[(y - t - 1) * w + x] != 0:
				t += 1
			var b := 0                                   # and below it
			while y + b + 1 < h and floor[(y + b + 1) * w + x] != 0:
				b += 1
			var d: float = (bayer[(y & 3) * 4 + ((x >> 1) & 3)] + 0.5) / 16.0 - 0.5
			var m: float = mottle.get_noise_2d(x * 0.5, y) + d * 0.5
			var ramp: Array = ramps[floor[y * w + x]]
			var c: Color = ramp[0]
			if m < -0.22:
				c = ramp[1]
			elif m > 0.22:
				c = ramp[2]
			if patch.get_noise_2d(x * 0.5, y * 1.4) + d * 0.3 > 0.42:
				c = ramp[3]                              # paler patches
			if absf(crack.get_noise_2d(x * 0.6, y * 1.6)) < 0.018 and t > 0:
				c = c.darkened(0.28)                     # a faint crack
			var front := 1.0 - float(b) / maxf(t + b, 1.0) if t + b > 1 else 0.0
			c = c.darkened(0.1 * front)                  # darker towards the front
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)


## Does screen `s` have walls redrawn (panels, grime, rust: on `walls`, under the sprites)?
## The floors' tread goes there too on those screens, else on `back` as it always was.
func has_walls(s: int) -> bool:
	return s in panels or monster.has(s) or rust.has(s)


func _draw_walls() -> void:
	draw_walls_on(_wall_art)


## The walls redrawn, drawn on `to` (in this node's coordinates): on `walls`, and again over
## sprites behind the scenery where the C64's foreground covers them (LevelState).
func draw_walls_on(to: CanvasItem) -> void:
	if screen in panels and Smooth.enabled and map != null:
		if not _panel_art.has(screen):
			_panel_art[screen] = _panel_texture()
		to.draw_texture(_panel_art[screen], map.position)
	if monster.has(screen) and Smooth.enabled and map != null:
		if not _grime.has(screen):
			_grime[screen] = _grime_texture()
		to.draw_texture(_grime[screen], map.position)
	if rust.has(screen) and Smooth.enabled and map != null:
		_draw_rust(to)                                   # stains and flaking over the wall
	if screen in green_floors and Smooth.enabled and map != null and has_walls(screen):
		_draw_tread(to)


func _draw_spots() -> void:
	if screen in green_floors and Smooth.enabled and map != null and not has_walls(screen):
		_draw_tread(_art)
	_draw_stains()
	_draw_dents()
	_draw_cracks()
	_draw_wires()
	for s in _spots.get(screen, []):
		var at: Vector2 = s[0]
		if s[1] == "blood":                                  # a wet green glob, glistening
			_art.draw_rect(Rect2(at + Vector2(-1, 0), Vector2(3, 2)), BLOOD_DARK)
			_art.draw_rect(Rect2(at, Vector2(1, 1)), BLOOD)
			var swell: int = (s[2] + s[3]) % 37
			if swell > 24:                                   # the next drop forming
				_art.draw_rect(Rect2(at + Vector2(0, 2), Vector2(1, 1 + (swell - 24) / 7)), BLOOD)
			continue
		var life := _fire_life(s)
		var burning: bool = s[1] == "fire" and s[2] < life
		if s[1] == "fire":
			_soot(s, clampf(float(s[2]) / life, 0.0, 1.0))
		if burning:
			# tongues of flame side by side, each leaping up and dropping back on its own,
			# so the fire's top is all peaks and troughs; the middle ones run tallest.
			# Dying down, the flames shrink and lower, the yellow core going first.
			var flare := _flare(s)
			var size: float = s[4] if s.size() > 4 else 1.0
			var width := int(1 + size * 2.2 * (0.4 + 0.6 * flare))
			for x in range(-width, width + 1):
				var seed: int = s[3] + x * 37
				var middle := 1.0 - absf(x) / (width + 1.0)
				var leap := 0.5 + 0.5 * sin(_t * (0.35 + (seed % 7) * 0.06) + seed)
				var tall := floorf((1.5 + 5.0 * middle * leap + randf() * 1.5) * size * flare)
				# no flat bottom: the outer tongues start higher (the base is rounded), each
				# column flickers a pixel, and the very bottom is a dim deep red, as a real
				# flame is darkest where it meets what burns
				var edge := 1.0 - middle
				# (ragged and never the same two frames: each column's foot jumps about, more on
				# bigger fires, and now and then licks a pixel below the rest)
				var lift := int(edge * edge * (1.0 + size * 1.5) + randf() * (1.0 + size * 0.7))
				if randf() < 0.15:
					lift -= 1
				for row in range(lift, int(tall)):
					var t := row / maxf(tall, 1.0)
					var c := Color(0.9, 0.25, 0.08)
					# the yellow core: a rounded blob just above the base, widest in the middle
					var core := 0.08 + 0.3 * middle
					if row > lift and t < core and absf(x) < width * 0.6 and flare > 0.6:
						c = Color(1, 0.95, 0.6)
					elif t < 0.7 and flare > 0.25:
						c = Color(1, 0.65, 0.15)
					if row == lift:
						c = Color(0.7, 0.16, 0.06, 0.75)
					_art.draw_rect(Rect2(at.x + x, at.y - row, 1, 1), c)
		elif s[1] == "fire" and s[2] < life + EMBERS:
			_embers(s, 1.0 - float(s[2] - life) / EMBERS)


var _puff: Texture2D


## A soft round puff, opaque in the middle fading to nothing at its edge.
func _puff_texture() -> Texture2D:
	if _puff == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 0.85))
		g.set_color(1, Color(1, 1, 1, 0.0))
		g.add_point(0.45, Color(1, 1, 1, 0.6))
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(0.5, 0.0)
		t.width = 32
		t.height = 32
		_puff = t
	return _puff


## v2: the fires' smoke, on its own layer (_smoke_art) so the sea seen through windows
## can stop it (SMOKE_SHADER): smoke in the room rises in front of the wall, not out
## into the water. Soft round puffs, moving and swelling smoothly (fractional positions:
## drawn at the window's own pixels).
func _draw_smoke() -> void:
	for s in _spots.get(screen, []):
		if s[1] == "blood":
			continue
		var at: Vector2 = s[0]
		var life := _fire_life(s)
		var burning: bool = s[1] == "fire" and s[2] < life
		# smoke: off big fires (off every fire once a lot are burning), and thinly once a
		# fire is out, until it stops
		var fire_size: float = s[4] if s.size() > 4 else 1.0
		var crowd := 1.0 + clampf((_burning - 2) / 4.0, 0.0, 2.0)     # lots alight: more
		var tame := machinery.has(screen)
		if tame:
			crowd = 1.0
		if burning and fire_size < SMOKY and _burning < 4:
			continue
		if s[1] == "fire" and s[2] >= life + EMBERS + WISPS:
			continue
		# (bigger blazes: more smoke, wider, rising higher)
		var heavy := maxf(1.0, fire_size / 2.0) * crowd if burning else 1.0
		var puffs := int((5 if burning or s[1] == "sparks" else 3) * heavy * (TAME_SMOKE if tame else 1.0))
		# (lots alight: the smoke climbs further, billows wider and hangs thicker)
		var rise := 45.0 if not burning else 45.0 + 35.0 * (crowd - 1.0)
		for k in puffs:
			var phase := fmod(_t * 0.4 + k * 9.0 + s[3], rise)
			var p := at + Vector2(sin(phase * 0.17 + k + s[3]) * (2.5 + phase * 0.08 * (crowd - 1.0)) * heavy,
				-4 * heavy - phase * 0.7 * (0.6 + 0.4 * heavy))
			var size := 1.0 + phase / 15.0 * heavy
			# (a blaze's smoke is darker and thicker than a wisp off a burnt-out spot)
			var grey := 0.45 if heavy <= 1.0 else (0.28 if crowd <= 1.0 else 0.2)
			var thick := minf(0.3 * heavy, 0.55 + 0.1 * (crowd - 1.0)) * (0.6 if tame else 1.0)
			# fading in as it leaves the flames, out as it thins away at the top
			var a := thick * (1.0 - phase / rise) * minf(1.0, phase / 5.0)
			var c := Color(grey, grey, grey + 0.03)
			# one soft round puff: a quad with a radial falloff texture (two triangles,
			# batched; circles were dozens of triangles each, which slowed big blazes down)
			var r := size * 0.75 + 0.5
			_smoke_art.draw_texture_rect(_puff_texture(), Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0),
				false, Color(c, minf(1.0, a * 1.15)))


## Try to set equipment near the fire `s` alight; true if it caught.
func _spread(s: Array) -> bool:
	var size: float = s[4]
	if randf() > (0.12 + 0.06 * size) * (0.3 if machinery.has(screen) else 1.0):
		return false
	var reach := 8.0 + size * 6.0
	# (a few random spots in reach: the first that is equipment and not alight yet)
	for k in SPREAD_LOOKS:
		var at: Vector2 = s[0] + Vector2.from_angle(randf() * TAU) * randf_range(4.0, reach)
		if not field.grow(-8).has_point(at) or not electric.call(at):
			continue
		if _spots[screen].any(func(o): return (o[0] as Vector2).distance_to(at) < 5.0):
			continue                                     # burning (or burnt) there already
		# lamps only spark; the rest burns, a size or so either way of what spread to it
		var kind := "sparks" if sparks_only.call(at) else "fire"
		var top := 2.0 if machinery.has(screen) else HUGE
		_add_spot(at, kind, clampf(size * randf_range(0.5, 0.9 if top < HUGE else 1.1), 0.5, top))
		return true
	return false


func _fire_life(s: Array) -> int:
	return s[5] if s.size() > 5 else FIRE_LIFE


const EMBERS := 100         # frames embers glow once the flames are gone
const WISPS := 300          # frames the last thin smoke rises after that


## How high a fire burns: 1 at its height, down to 0 over the last 30% of its life
## (at least 80 frames).
func _flare(s: Array) -> float:
	var life := _fire_life(s)
	var die := maxi(80, int(life * 0.3))
	return clampf(float(life - s[2]) / die, 0.0, 1.0)


## After the flames: a few embers at the base, glowing red and orange, going out.
func _embers(s: Array, left: float) -> void:
	var size: float = s[4] if s.size() > 4 else 1.0
	var width := int(1 + size * 1.4)
	for x in range(-width, width + 1):
		var n := _hash(s[3], x, 0)
		if n > left * 0.8:
			continue                                     # (fewer as they go out)
		var c := Color(1, 0.55, 0.1) if (_t / 6 + x * 3 + s[3]) % 5 == 0 else Color(0.7, 0.15, 0.05)
		_art.draw_rect(Rect2(s[0] + Vector2(x, -int(n * 2.0)), Vector2.ONE), c)


## A number 0-1 from a spot's seed and a place, the same every frame.
func _hash(seed: int, x: int, y: int) -> float:
	return ((seed * 7 + x * 13 + y * 31) * 2654435761) % 100 / 100.0


## Soot where a fire burns: a dark ragged patch at its base and streaks up the wall as
## high as the flames reach, fading upwards; it builds up as it burns (`strength` 0-1)
## and stays. Made once per fire (the spot's seventh entry).
func _soot(s: Array, strength: float) -> void:
	if strength <= 0.0:
		return
	if s.size() < 7:
		s.append(_soot_texture(s))
	var tex: Texture2D = s[6]
	var size: float = s[4] if s.size() > 4 else 1.0
	var w := int(2 + size * 2.6)
	_art.draw_texture(tex, s[0] - Vector2(w, int(8.0 * size) + 1), Color(1, 1, 1, strength))


func _soot_texture(s: Array) -> Texture2D:
	var size: float = s[4] if s.size() > 4 else 1.0
	var seed: int = s[3]
	var w := int(2 + size * 2.6)
	var top := int(8.0 * size) + 1                       # the tallest flames' reach
	var img := Image.create_empty(w * 2 + 1, top + 3, false, Image.FORMAT_RGBA8)
	var r := 1.5 + size * 1.5                            # the base patch
	for dx in range(-w, w + 1):
		var middle := 1.0 - absf(dx) / (w + 1.0)
		var streak := top * 0.85 * middle * (0.4 + 0.6 * _hash(seed, dx, 7))
		for dy in range(-top, 3):
			var a := 0.0
			var d := Vector2(dx, dy * 1.4).length() / r
			if d + _hash(seed, dx, dy) * 0.45 <= 1.0:
				a = 0.9 if d < 0.45 else 0.75
			elif dy <= 0 and -dy < streak:
				var up := -dy / maxf(streak, 1.0)
				a = 0.8 * (1.0 - up * 0.7) * (0.7 + 0.3 * _hash(seed, dx, dy))
				if _hash(seed, dx + 50, dy) < up * 0.5:
					a = 0.0                                  # (ragged towards the top)
			if a > 0.0:
				img.set_pixel(dx + w, dy + top, Color(0.05, 0.035, 0.03, floorf(a * 4.0) / 4.0))
	var corner: Vector2 = s[0] - Vector2(w, top)       # soot on walls only, not the sea
	for y in img.get_height():
		for x in img.get_width():
			if img.get_pixel(x, y).a > 0.0 and _backdrop(corner + Vector2(x, y)):
				img.set_pixel(x, y, Color(0, 0, 0, 0))
	return ImageTexture.create_from_image(img)


func _draw_glow() -> void:
	if not Smooth.enabled:
		return
	for p in _sparks:
		var c: Color = p[4]
		c.a = 1.0 - float(p[2]) / p[3]
		var at: Vector2 = (p[0] as Vector2).floor()
		_glow.draw_rect(Rect2(at, Vector2.ONE), c)
		_glow.draw_rect(Rect2((p[0] - p[1] * 0.6).floor(), Vector2.ONE), c * Color(1, 1, 1, 0.5))
		_glow.draw_rect(Rect2(at - Vector2(1, 1), Vector2(3, 3)), Color(c.r, c.g * 0.7, 0.2, c.a * 0.15))
	for s in _spots.get(screen, []):
		var life := _fire_life(s)
		if s[1] == "fire" and s[2] < life + EMBERS:
			# (the glow dies down with the flames, and the embers keep a little)
			var f := (0.7 + 0.3 * randf()) * (maxf(_flare(s), 0.25) if s[2] < life
				else 0.25 * (1.0 - float(s[2] - life) / EMBERS))
			var size: float = s[4] if s.size() > 4 else 1.0
			for g in [6, 4, 2]:
				var gs: float = g * size
				_glow.draw_rect(Rect2(s[0] - Vector2(gs, gs + 2), Vector2(gs * 2 + 1, gs * 2)), Color(1, 0.5, 0.15, 0.05 * f))


var _t := 0


func _draw() -> void:
	_t += 1
	for s in _shards:
		var c: Color = s[2]
		if s[3] > LIFE - FADE:
			c.a *= float(LIFE - s[3]) / FADE
		draw_rect(Rect2(s[0].round(), Vector2(BLOCK, BLOCK)), c)
	for p in _puffs:
		var k: float = float(p[3]) / p[4]
		var size := roundf(p[5] * (1.0 + k * 1.5))
		var c: Color = p[2]
		c.a *= 1.0 - k
		draw_rect(Rect2((p[0] as Vector2).round(), Vector2(size, size)), c)


## The y of a floor line crossed going from `a` down to `b` (screen pixels), or -1.
func _floor_between(a: Vector2, b: Vector2) -> float:
	if b.y <= a.y:
		return -1
	for f in floors:
		var fy := float(f[1]) - 51
		var x0 := float(f[0]) * 2 - 24
		var x1 := float(f[2]) * 2 - 24
		if a.y + BLOCK <= fy and b.y + BLOCK >= fy and b.x >= x0 and b.x < x1:
			return fy
	return -1


func _atlas(ts: TileSet) -> Image:
	if not _images.has(ts):
		var tex := (ts.get_source(0) as TileSetAtlasSource).texture
		_images[ts] = tex.get_image()
	return _images[ts]
