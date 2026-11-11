class_name PlayRng
## Gameplay's own random numbers (md branch): the v2 effects (arcs, blasts, debris, water)
## draw from Godot's global ones, so with them in the same stream a replay's knock-back
## pose depended on the effects shown. The Mega Drive ROM (md/src/rng.c) copies this stream.

static var rng := RandomNumberGenerator.new()


static func next() -> int:
	return rng.randi()
