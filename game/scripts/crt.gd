extends CanvasLayer
## v2: an old TV. Over everything (title and game): the picture bulges like a tube's
## glass, inside a dark set with rounded corners, with scanlines (one per C64 line), a
## shadow mask, a little blur and colour bleed, and darker corners.
## F4, or the pad's View / Back button, switches it on and off; the choice is kept.
## Test: `-- --crt=1` (or 0).

const SETTINGS := "user://settings.cfg"
const GAME := Vector2(320, 200)        # the game's own pixels (project.godot)

const SHADER := """
shader_type canvas_item;
uniform sampler2D screen : hint_screen_texture, filter_linear;
// the game's 320x200 as a part of the window (the window can be wider: stretch expand)
uniform vec2 game = vec2(1.0);
uniform vec2 lines = vec2(320.0, 200.0);

const float INSET = 0.93;      // how much of the set the glass takes
const float CORNER = 0.16;     // the glass's corners, rounded
const vec2 BULGE = vec2(0.035, 0.05);

vec3 tap(vec2 g) { return texture(screen, g * game).rgb; }

void fragment() {
	vec2 g = UV / game;                        // 0-1 across the game
	vec2 c = g * 2.0 - 1.0;
	c /= INSET;
	c += c * c.yx * c.yx * BULGE;              // the glass bulges
	vec2 q = abs(c) - (1.0 - CORNER);
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - CORNER;  // < 0: on the glass
	float aa = fwidth(d) * 1.5;
	vec2 u = c * 0.5 + 0.5;                    // where on the picture

	// blur and colour bleed along the line, as a TV's signal smears
	vec2 dx = vec2(0.45 / lines.x, 0.0);
	vec3 col;
	col.r = (tap(u - dx * 1.6) + tap(u - dx * 0.6) * 2.0 + tap(u + dx * 0.4)).r * 0.25;
	col.g = (tap(u - dx) + tap(u) * 2.0 + tap(u + dx)).g * 0.25;
	col.b = (tap(u - dx * 0.4) + tap(u + dx * 0.6) * 2.0 + tap(u + dx * 1.6)).b * 0.25;
	vec3 glow = (tap(u + vec2(0.0, 1.5 / lines.y)) + tap(u - vec2(0.0, 1.5 / lines.y))
			+ tap(u + dx * 4.0) + tap(u - dx * 4.0)) * 0.25;
	col += glow * glow * 0.25;                 // bright things bloom a little

	// scanlines: one per C64 line, brightest in its middle, bright lines wider
	float y = fract(u.y * lines.y);
	float lum = dot(col, vec3(0.3, 0.59, 0.11));
	float scan = mix(0.55 + 0.3 * lum, 1.0, pow(sin(3.14159 * y), 2.0));
	col *= scan;

	// the shadow mask: red, green and blue stripes across the window's own pixels
	int m = int(mod(FRAGCOORD.x, 3.0));
	vec3 mask = vec3(0.88);
	mask[m] = 1.12;
	col *= mask;

	col *= 1.22;                               // back up to brightness
	col = mix(vec3(dot(col, vec3(0.3, 0.59, 0.11))), col, 0.92);
	float vig = pow(clamp(16.0 * u.x * u.y * (1.0 - u.x) * (1.0 - u.y), 0.0, 1.0), 0.18);
	col *= vig;

	// the set round the glass: black, with a faint rim where the tube meets it
	float rim = smoothstep(0.06, 0.0, d) * 0.9;
	vec3 set = vec3(0.06, 0.07, 0.1) * rim + col * smoothstep(0.03, 0.0, d) * 0.15;
	float on_glass = 1.0 - smoothstep(-aa, aa, d);
	COLOR = vec4(mix(set, col, on_glass), 1.0);
}
"""

var enabled := false
var _rect := ColorRect.new()


func _ready() -> void:
	layer = 100                                # over everything
	process_mode = Node.PROCESS_MODE_ALWAYS
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = SHADER
	_rect.material = mat
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_rect)
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS) == OK:
		enabled = cfg.get_value("video", "crt", false)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--crt="):
			enabled = arg.trim_prefix("--crt=") != "0"
	_rect.visible = enabled


func _process(_delta: float) -> void:
	if enabled:
		var size := get_viewport().get_visible_rect().size
		(_rect.material as ShaderMaterial).set_shader_parameter("game", GAME / size)


func toggle() -> void:
	enabled = not enabled
	_rect.visible = enabled
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	cfg.set_value("video", "crt", enabled)
	cfg.save(SETTINGS)


func _input(event: InputEvent) -> void:
	if (event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F4) \
			or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_BACK):
		toggle()
		get_viewport().set_input_as_handled()   # (the title would start the game on it)
