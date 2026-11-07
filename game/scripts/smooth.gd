class_name Smooth
extends RefCounted
## v2: smoother animation, drawn on top of the C64 timing. Nothing here changes the
## game: poses, delays, positions and collisions stay the C64's. What changes is only
## what is drawn between two of its updates:
##  - glide: the sprite slides to its new position over the pose's delay instead of
##    jumping there when the pose changes;
##  - in-betweens: for the first half of a new pose's delay, a frame between the old and
##    the new pose is shown. A hand-drawn one (see `drawn`) wins; otherwise one is put
##    together from the two poses' halves when both halves change.
## F6 in the game switches it all off, to compare with the original.

static var enabled := true

## Moves longer than this (pixels) are jumps (doors, screen changes, respawns): no glide.
const MAX_GLIDE := 40


## How many frames of a pose's `delay` show the in-between.
static func tween_frames(delay: int) -> int:
	return delay >> 1


## Player poses whose halves can be mixed: standing up (walk, punch, kick), where any top
## sits on any legs. Crouches, the low punch and the handsprings fall apart when mixed;
## they glide only, until they get drawn in-betweens.
const UPRIGHT := [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 0x0A, 0x20, 0x21, 0x22, 0x23, 0x24,
	0x25, 0x26, 0x39]


## The in-between from player pose `from` to `to`, or {} when there is none.
static func player_tween(poses: Array, from: int, to: int) -> Dictionary:
	if from not in UPRIGHT or to not in UPRIGHT:
		return {}
	return tween_pose(poses[from], poses[to])


## A pose part-way from `a` to `b`, or {} when there is nothing to show between them.
## Legs lead and the top follows: the new pose's legs under the old pose's top, at the
## offsets half-way between the two.
static func tween_pose(a: Dictionary, b: Dictionary) -> Dictionary:
	if a.top == b.top or a.legs == b.legs or a.top == null or b.legs == null:
		return {}
	return {
		"dx": (int(a.dx) + int(b.dx)) >> 1, "dy": (int(a.dy) + int(b.dy)) >> 1,
		"top": a.top, "top_colour": a.top_colour,
		"legs": b.legs, "legs_colour": b.legs_colour,
		"effect": a.effect,
	}
