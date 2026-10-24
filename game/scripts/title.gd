extends Node2D
## Title screen: alternates the credits and high score pages like the original.
## Any key or click goes to the level viewer.

const PAGES := ["res://title/credits.png", "res://title/scores.png"]
const PAGE_SECONDS := 6.0
const NEXT_SCENE := "res://level_viewer.tscn"

var page := 0

@onready var picture: Sprite2D = $Picture
@onready var timer: Timer = $Timer


func _ready() -> void:
	timer.wait_time = PAGE_SECONDS
	timer.timeout.connect(_next_page)
	timer.start()
	_show(0)


func _show(n: int) -> void:
	page = posmod(n, PAGES.size())
	picture.texture = load(PAGES[page])


func _next_page() -> void:
	_show(page + 1)


func _unhandled_input(event: InputEvent) -> void:
	if (event is InputEventKey or event is InputEventMouseButton or event is InputEventJoypadButton) \
			and event.pressed:
		get_tree().change_scene_to_file(NEXT_SCENE)
