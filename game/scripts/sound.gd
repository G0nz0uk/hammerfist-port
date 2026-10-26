extends Node
## Music and sound effects (autoload "Sound"), as the C64 plays them:
## - one mode at a time ($13B3): music, effects or silence; F1 cycles them. The title
##   plays its tune in effects mode too (bit 0 of $13B3).
## - effects go on one of three voices ($32DA): a free one, else the first whose effect
##   has no higher priority than the new one; otherwise the new effect is dropped.
## The audio is rendered from the game's own players by export_sound.py.

enum Mode { MUSIC, EFFECTS, OFF }

const DIR := "res://sound/level1/"
const VOICES := 3

## Effect numbers the game uses (its JSR $32DA calls).
const SHOT_HIT := 0x00        # $B9AA: a shot sparks off a wall
const THUD := 0x01            # blows on walls, landing, an already used panel
const SHOT := 0x02            # $1584: the gun
const EXPLODE := 0x04         # an enemy dies, the energy machine overloads
const BREAK := 0x06           # a breakable object or panel group goes
const HURT := 0x07            # an enemy is hit, a breakable sparks
const KNOCKED := 0x08         # $B1BE: the player is thrown back
const DOOR := 0x09            # $87A9 / $87C7
const MORPH := 0x0A           # $8C4C: changing character
const COLLECT := 0x0B         # $A722: a pickup
const DRAIN := 0x0C           # $A6AA: the bad pickup
const CHARGE := 0x0D          # $913F: the energy machine
const SIREN := 0x0E           # effects mode switched on, the strong door bursts

var mode := Mode.MUSIC
var on_title := false
## The level's end overrides F1 ($13B3): the closing explosions always sound ($80), and
## the end screen's tune plays as well ($81).
var forced_effects := false
var forced_music := false
var _info: Dictionary
var _music := AudioStreamPlayer.new()
var _tune := ""
var _voices: Array[AudioStreamPlayer] = []
var _priority := [0, 0, 0]
var _effects: Array[AudioStream] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_info = JSON.parse_string(FileAccess.get_file_as_string(DIR + "sound.json"))
	add_child(_music)
	for i in VOICES:
		var v := AudioStreamPlayer.new()
		add_child(v)
		_voices.append(v)
	for e in _info.sfx:
		_effects.append(load(DIR + e.file))


## Start a tune: "title", "game" or "level_end" ($8740: LDA #n / STA $EEAF).
func music(tune: String) -> void:
	_tune = tune
	_start_music()


func stop_music() -> void:
	_tune = ""
	_music.stop()


func _music_allowed() -> bool:
	return mode == Mode.MUSIC or (mode == Mode.EFFECTS and on_title) or forced_music


func _start_music() -> void:
	_music.stop()
	if _tune == "" or not _music_allowed():
		return
	var t: Dictionary = _info.music[_tune]
	var stream: AudioStreamWAV = load(DIR + t.file)
	if t.loop_start != null:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		# a loop end past the last sample never loops: the tune would just stop
		var frames := int(stream.get_length() * stream.mix_rate) - 1
		stream.loop_begin = int(t.loop_start)
		stream.loop_end = mini(int(t.loop_end), frames)
	else:
		stream.loop_mode = AudioStreamWAV.LOOP_DISABLED
	_music.stream = stream
	_music.play()


## $32DA: play effect `n` on a voice.
func effect(n: int) -> void:
	if (mode != Mode.EFFECTS and not forced_effects) or n >= _effects.size():
		return
	var p := int(_info.sfx[n].priority)
	var voice := -1
	for x in range(VOICES - 1, -1, -1):
		if not _voices[x].playing:
			voice = x
			break
	if voice < 0:
		for x in range(VOICES - 1, -1, -1):
			if p >= _priority[x]:
				voice = x
				break
	if voice < 0:
		return
	_priority[voice] = p
	_voices[voice].stream = _effects[n]
	_voices[voice].play()


## F1 ($98FC): music -> effects -> silence -> music.
func cycle_mode() -> void:
	mode = (mode + 1) % 3 as Mode
	for v in _voices:
		v.stop()
	_start_music()
	if mode == Mode.EFFECTS:
		effect(SIREN)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F1:
		cycle_mode()
		get_viewport().set_input_as_handled()
