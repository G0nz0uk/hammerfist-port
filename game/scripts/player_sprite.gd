class_name PlayerSprite
extends Node2D
## Draws one player pose the way the game builds it from hardware sprites:
## a multicolour fill with a hires outline in front, two frames tall (top + legs),
## plus an optional effect sprite (fist flash etc.) behind them.
## The node's position is the player's anchor. Facing left mirrors each sprite and
## subtracts the x offsets instead of adding them, as the C64 code does.

const FRAME_H := 21

var sprites: C64Sprites:
	set(v):
		sprites = v
		_update()
var pose := 0:
	set(v):
		pose = v
		_update()
var facing_left := false:
	set(v):
		facing_left = v
		_update()
## Outline colour; the game sets 7 (yellow) while the player flashes after a hit.
var outline_colour := 0:
	set(v):
		outline_colour = v
		_update()
## Fill both halves with colour 7 too (middle of a character change).
var flash_fill := false:
	set(v):
		flash_fill = v
		_update()

## v2: the pose this one is changing from, -1 for none. While set, an in-between of the
## two is drawn when there is one (Smooth.tween_pose).
var tween_from := -1:
	set(v):
		if v != tween_from:
			tween_from = v
			_update()

## Dying ($8167): the figure's rows from this one down are wiped (0-20 top, 21-41 legs).
var cut := 2 * FRAME_H:
	set(v):
		cut = v
		_update()

var _parts: Array[Sprite2D] = []   # effect, top fill, top outline, legs fill, legs outline


func _init() -> void:
	for i in 5:
		var s := Sprite2D.new()
		s.centered = false
		add_child(s)
		_parts.append(s)


func _update() -> void:
	if sprites == null:
		return
	var p: Dictionary = sprites.player_poses()[pose]
	if tween_from >= 0:
		var t := Smooth.player_tween(sprites.player_poses(), tween_from, pose)
		if not t.is_empty():
			p = t
	var dir := -1 if facing_left else 1
	var origin := Vector2(dir * int(p.dx), int(p.dy))
	var effect = p.effect
	if effect == null or cut < 2 * FRAME_H:
		_place(_parts[0], null, Vector2.ZERO)
	else:
		var at := origin + Vector2(dir * int(effect.dx), int(effect.dy))
		_place(_parts[0], sprites.texture("b", int(effect.frame), int(effect.colour)), at)
	_set_pair(1, p.top, 7 if flash_fill else int(p.top_colour), origin)
	_set_pair(3, p.legs, 7 if flash_fill else int(p.legs_colour), origin + Vector2(0, FRAME_H))
	for i in range(1, 5):
		var rows := clampi(cut - (FRAME_H if i >= 3 else 0), 0, FRAME_H)
		var s := _parts[i]
		s.region_enabled = rows < FRAME_H and s.texture != null
		if s.region_enabled:
			s.region_rect = Rect2(0, 0, s.texture.get_width(), rows * s.texture.get_height() / FRAME_H)


func _set_pair(i: int, frames, colour: int, at: Vector2) -> void:
	if frames == null:
		_place(_parts[i], null, at)
		_place(_parts[i + 1], null, at)
		return
	_place(_parts[i], sprites.texture("b", int(frames[1]), colour), at)
	_place(_parts[i + 1], sprites.texture("b", int(frames[0]), outline_colour), at)


func _place(s: Sprite2D, tex: Texture2D, at: Vector2) -> void:
	s.texture = tex
	s.position = at
	s.flip_h = facing_left
