class_name TouchHUD
extends Control

const RADIUS := 110.0
const CFG := "user://hud.cfg"
# name: [x, y as screen fraction, radius px]
var layout := {
	"fire": [0.86, 0.66, 62.0], "ads": [0.93, 0.44, 44.0], "jump": [0.94, 0.82, 44.0],
	"crouch": [0.83, 0.89, 44.0], "reload": [0.73, 0.82, 36.0], "swap": [0.62, 0.90, 36.0],
	"dash": [0.74, 0.62, 40.0], "fire_left": [0.07, 0.30, 48.0], "assist": [0.50, 0.07, 30.0],
}
const KEYS := {KEY_SPACE: "jump", KEY_C: "crouch", KEY_R: "reload", KEY_Q: "swap", KEY_ALT: "dash", KEY_T: "assist"}

var move := Vector2.ZERO
var sprint := false
var _look := Vector2.ZERO
var _touches := {}  # finger index -> role
var _pressed := {}
var _stick_origin := Vector2.ZERO

func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var cfg := ConfigFile.new()
	if cfg.load(CFG) == OK:
		for id: String in layout:
			var v: Variant = cfg.get_value("hud", id, null)
			if v is Array and v.size() == 3:
				layout[id] = [clampf(float(v[0]), 0.0, 1.0), clampf(float(v[1]), 0.0, 1.0), clampf(float(v[2]), 24.0, 120.0)]
	resized.connect(queue_redraw)

func held(id: String) -> bool:
	if id in _touches.values() or (id == "fire" and "fire_left" in _touches.values()):
		return true
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return false
	return (id == "fire" and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)) \
		or (id == "ads" and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT))

func pressed(id: String) -> bool:
	return _pressed.erase(id)

func take_look() -> Vector2:
	var l := _look
	_look = Vector2.ZERO
	return l

func _process(_delta: float) -> void:
	if "stick" in _touches.values():
		return
	var k := Vector2(
		float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)))
	move = k.limit_length()
	sprint = Input.is_physical_key_pressed(KEY_SHIFT) and k.y < 0.0

func _button_at(p: Vector2) -> String:
	for id: String in layout:
		var b: Array = layout[id]
		if p.distance_to(Vector2(b[0], b[1]) * size) <= b[2]:
			return id
	return ""

func _input(e: InputEvent) -> void:
	if e is InputEventScreenTouch:
		if e.pressed:
			var role := _button_at(e.position)
			if role.is_empty():
				if e.position.x < size.x * 0.45 and not "stick" in _touches.values():
					role = "stick"
					_stick_origin = e.position
				else:
					role = "look"
			_touches[e.index] = role
			_pressed[role] = true
		else:
			_release(e.index)
		queue_redraw()
	elif e is InputEventScreenDrag and _touches.has(e.index):
		if _touches[e.index] == "stick":
			var v: Vector2 = (e.position - _stick_origin) / RADIUS
			sprint = v.length() > 1.35 and v.y < -0.8
			move = v.limit_length()
			queue_redraw()
		elif _touches[e.index] in ["look", "fire", "ads"]:
			_look += e.relative
	elif e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_look += e.relative
	elif e is InputEventMouseButton and e.pressed and e.device != InputEvent.DEVICE_ID_EMULATION:
		if not OS.has_feature("mobile"):
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif e is InputEventKey and e.pressed and not e.echo:
		if e.physical_keycode == KEY_ESCAPE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		elif KEYS.has(e.physical_keycode):
			_pressed[KEYS[e.physical_keycode]] = true

func _release(index: int) -> void:
	if _touches.get(index, "") == "stick":
		move = Vector2.ZERO
		sprint = false
	_touches.erase(index)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		for i: int in _touches.keys():
			_release(i)
		queue_redraw()

func _draw() -> void:
	var font := ThemeDB.fallback_font
	for id: String in layout:
		var b: Array = layout[id]
		var p := Vector2(b[0], b[1]) * size
		draw_circle(p, b[2], Color(1, 1, 1, 0.35 if id in _touches.values() else 0.14))
		draw_string(font, p + Vector2(-b[2], 5), id.get_slice("_", 0).to_upper(), HORIZONTAL_ALIGNMENT_CENTER, b[2] * 2.0, 14)
	if "stick" in _touches.values():
		draw_circle(_stick_origin, RADIUS, Color(1, 1, 1, 0.1))
		draw_circle(_stick_origin + move * RADIUS, 40.0, Color(1, 1, 1, 0.35))
	draw_circle(size * 0.5, 3.0, Color.WHITE)
