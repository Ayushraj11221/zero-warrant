class_name Weapons
extends Node3D
## Five guns: ammo, reload, swap, hitscan, pooled tracers, muzzle flash, ammo readout.

# grip: hand position in model units (guns are 1.9 long, muzzle toward -X)
const GUNS: Array[Dictionary] = [
	{"id": "rifle", "size": 0.75, "grip": Vector3(0.11, -0.18, 0), "mag": 30, "rate": 0.1, "dmg": 24, "reload": 1.8, "pellets": 1, "spread": 0.0},
	{"id": "smg", "size": 0.6, "grip": Vector3(0.09, -0.04, 0), "mag": 40, "rate": 0.07, "dmg": 15, "reload": 1.5, "pellets": 1, "spread": 0.012},
	{"id": "shotgun", "size": 0.95, "grip": Vector3(0.41, -0.11, 0), "mag": 6, "rate": 0.8, "dmg": 14, "reload": 2.2, "pellets": 8, "spread": 0.05},
	{"id": "marksman", "size": 1.05, "grip": Vector3(0.52, -0.14, 0), "mag": 10, "rate": 0.45, "dmg": 80, "reload": 2.0, "pellets": 1, "spread": -0.01},
	{"id": "pistol", "size": 0.27, "grip": Vector3(0.64, -0.2, 0), "mag": 12, "rate": 0.22, "dmg": 34, "reload": 1.2, "pellets": 1, "spread": 0.0},
]
const RANGE := 120.0
const TRACERS := 16

var player: Player
var index := 0
var ammo: Array[int] = []
var _models: Array[Node3D] = []
var _tracers: Array[MeshInstance3D] = []
var _tracer_time: Array[float] = []
var _next := 0
var _reload_left := 0.0
var _flash := OmniLight3D.new()
var _flash_time := 0.0
var _marker_time := 0.0
var _label := Label.new()
var _marker := Label.new()
var _ray := PhysicsRayQueryParameters3D.new()

func _ready() -> void:
	player = get_parent() as Player
	if player == null:
		push_error("Weapons must be a child of Player")
		set_process(false)
		return
	top_level = true
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.11, 0.12, 0.14)
	metal.metallic = 0.8
	metal.roughness = 0.35
	for gun in GUNS:
		ammo.append(gun.mag)
		var holder := Node3D.new()
		var path := "res://assets/models/%s.obj" % gun.id
		var mesh := load(path) as Mesh
		if mesh == null:
			push_error("Weapons: missing " + path)
		else:
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			mi.material_override = metal
			var s: float = gun.size / 1.9
			var turn := Basis(Vector3.UP, -PI * 0.5)  # muzzle -X -> forward -Z
			mi.transform = Transform3D(turn * Basis.from_scale(Vector3.ONE * s), turn * (-gun.grip * s))
			holder.add_child(mi)
		add_child(holder)
		_models.append(holder)
	_make_effects()
	_ray.exclude = [player.get_rid()]
	_ray.collision_mask = 1 | 4
	player.fired.connect(_on_fired)
	player.reload_requested.connect(reload)
	player.swap_requested.connect(swap)
	_equip(0)

func _make_effects() -> void:
	var box := BoxMesh.new()
	box.size = Vector3(0.015, 0.015, 1.0)
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color(1.0, 0.8, 0.35)
	for i in TRACERS:
		var t := MeshInstance3D.new()
		t.mesh = box
		t.material_override = glow
		t.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		t.visible = false
		add_child(t)
		_tracers.append(t)
		_tracer_time.append(0.0)
	_flash.light_color = Color(1.0, 0.7, 0.3)
	_flash.omni_range = 5.0
	_flash.visible = false
	add_child(_flash)
	var ui := CanvasLayer.new()
	add_child(ui)
	_label.add_theme_font_size_override("font_size", 24)
	_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 24)
	_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(_label)
	_marker.text = "✕"
	_marker.add_theme_font_size_override("font_size", 30)
	_marker.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	_marker.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_marker.grow_vertical = Control.GROW_DIRECTION_BOTH
	_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_marker.visible = false
	ui.add_child(_marker)

func _equip(i: int) -> void:
	index = i
	_reload_left = 0.0
	for k in _models.size():
		_models[k].visible = k == i
	player.fire_interval = GUNS[i].rate
	_refresh()

func swap() -> void:
	_equip((index + 1) % GUNS.size())

func reload() -> void:
	if _reload_left > 0.0 or ammo[index] >= GUNS[index].mag:
		return
	_reload_left = GUNS[index].reload
	player.play_reload(_reload_left)
	_refresh()

func _refresh() -> void:
	var gun := GUNS[index]
	player.can_fire = _reload_left <= 0.0 and ammo[index] > 0
	_label.text = "%s  %s / %d" % [String(gun.id).to_upper(), "RELOADING" if _reload_left > 0.0 else str(ammo[index]), gun.mag]

func _on_fired(origin: Vector3, direction: Vector3) -> void:
	var gun := GUNS[index]
	if ammo[index] <= 0 or _reload_left > 0.0:
		return
	ammo[index] -= 1
	var muzzle := global_transform * Vector3(0, 0.04, -gun.size * 0.6)
	var basis_aim := Basis.looking_at(direction)
	for pellet in int(gun.pellets):
		var spread: float = maxf(gun.spread, 0.0)
		var d: Vector3 = (direction + basis_aim.x * randf_range(-spread, spread) + basis_aim.y * randf_range(-spread, spread)).normalized()
		_ray.from = origin + d * 2.0  # skip anything behind the player
		_ray.to = origin + d * RANGE
		var hit := get_world_3d().direct_space_state.intersect_ray(_ray)
		var end: Vector3 = hit.get("position", _ray.to)
		if not hit.is_empty() and hit.collider.has_method("hit"):
			hit.collider.hit(int(gun.dmg), d)
			_marker_time = 0.12
		_spawn_tracer(muzzle, end)
	_flash.global_position = muzzle
	_flash_time = 0.05
	if ammo[index] <= 0:
		reload()
	else:
		_refresh()

func _spawn_tracer(from: Vector3, to: Vector3) -> void:
	var length := from.distance_to(to)
	if length < 0.5:
		return
	var dir := (to - from) / length
	var up := Vector3.RIGHT if absf(dir.y) > 0.99 else Vector3.UP
	var t := _tracers[_next]
	t.global_transform = Transform3D(Basis.looking_at(dir, up) * Basis.from_scale(Vector3(1, 1, length)), (from + to) * 0.5)
	t.visible = true
	_tracer_time[_next] = 0.05
	_next = (_next + 1) % TRACERS

func _process(delta: float) -> void:
	_follow_hand(delta)
	if _reload_left > 0.0:
		_reload_left -= delta
		if _reload_left <= 0.0:
			ammo[index] = GUNS[index].mag
			_refresh()
	for i in TRACERS:
		_tracer_time[i] -= delta
		if _tracer_time[i] <= 0.0:
			_tracers[i].visible = false
	_flash_time -= delta
	_flash.visible = _flash_time > 0.0
	_marker_time -= delta
	_marker.visible = _marker_time > 0.0

## Position from the right hand; direction from where the player aims (no bone-axis guessing).
func _follow_hand(delta: float) -> void:
	var hand := player.right_hand_position()
	var forward := Vector3.FORWARD.rotated(Vector3.RIGHT, player.pitch + player.recoil).rotated(Vector3.UP, player.yaw)
	if player.relaxed:
		forward = (player.model_forward() + Vector3.DOWN * 0.6).normalized()
	var want := Basis.looking_at(forward)
	var now := global_basis.orthonormalized().slerp(want, 1.0 - exp(-20.0 * delta))
	global_transform = Transform3D(now, hand)
