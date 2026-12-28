class_name Arena
extends Node3D
## Rain-slicked transit plaza, built in code. Boxes sharing a material are one MultiMesh.

const HALF := 45.0

const GROUND_SHADER := """
shader_type spatial;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1)), f.x), f.y);
}
void fragment() {
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float wet = smoothstep(0.45, 0.65, noise(wp.xz * 0.17));
	vec2 tile = abs(fract(wp.xz / 3.0) - 0.5);
	float seam = step(0.49, max(tile.x, tile.y));
	ALBEDO = vec3(0.09, 0.1, 0.12) * (1.0 - 0.45 * wet - 0.3 * seam) + noise(wp.xz * 6.0) * 0.015;
	ROUGHNESS = mix(0.75, 0.08, wet);
	METALLIC = 0.35 * wet;
}
"""

const TOWER_SHADER := """
shader_type spatial;
void fragment() {
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 cell = vec2(floor((wp.x + wp.z) / 1.6), floor(wp.y / 2.2));
	float lit = step(0.86, fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453));
	vec2 f = fract(vec2((wp.x + wp.z) / 1.6, wp.y / 2.2));
	lit *= step(0.2, f.x) * step(f.x, 0.8) * step(0.3, f.y) * step(f.y, 0.75);
	ALBEDO = vec3(0.03, 0.035, 0.05);
	EMISSION = vec3(0.3, 0.6, 0.9) * lit;
}
"""

var _mats := {}
var _batches := {}  # material name -> Array[Transform3D]
var _body := StaticBody3D.new()
var _signs: Array[Label3D] = []
var _rng := RandomNumberGenerator.new()
var _time := 0.0

func _ready() -> void:
	_rng.seed = 1147  # same layout every run
	_body.collision_layer = 1
	_body.collision_mask = 0
	add_child(_body)
	_make_materials()
	_make_environment()
	_make_ground_and_walls()
	_make_lanes()
	_make_catwalk()
	_make_cover()
	_make_skyline()
	_make_billboards()
	_commit()
	for at: Vector3 in [Vector3(-3, 0, 12), Vector3(3, 0, 6), Vector3(0, 0, -12), Vector3(-22, 0, 6), Vector3(22, 0, 8)]:
		var target := Target.new()
		target.position = at
		add_child(target)

func _mat(id: String, color: Color, rough := 0.7, metal := 0.0, glow := 0.0) -> void:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = glow
	_mats[id] = m

func _shader(id: String, code: String) -> void:
	var s := Shader.new()
	s.code = code
	var m := ShaderMaterial.new()
	m.shader = s
	_mats[id] = m

func _make_materials() -> void:
	_mat("concrete", Color(0.23, 0.24, 0.27), 0.85)
	_mat("dark", Color(0.08, 0.09, 0.11), 0.5, 0.4)
	_mat("metal", Color(0.3, 0.33, 0.37), 0.35, 0.7)
	_mat("rust", Color(0.32, 0.17, 0.09), 0.8, 0.2)
	_mat("crate", Color(0.29, 0.25, 0.13), 0.75)
	_mat("cyan", Color(0.1, 0.9, 1.0), 0.4, 0.0, 2.2)
	_mat("pink", Color(1.0, 0.15, 0.55), 0.4, 0.0, 2.2)
	_mat("amber", Color(1.0, 0.55, 0.08), 0.4, 0.0, 1.8)
	_shader("ground", GROUND_SHADER)
	_shader("tower", TOWER_SHADER)

## Queues a box. `solid` adds a matching collision shape.
func _box(mat: String, size: Vector3, pos: Vector3, solid := true, rot := Basis.IDENTITY) -> void:
	if not _batches.has(mat):
		_batches[mat] = []
	_batches[mat].append(Transform3D(rot * Basis.from_scale(size), pos))
	if solid:
		var shape := BoxShape3D.new()
		shape.size = size
		var col := CollisionShape3D.new()
		col.shape = shape
		col.transform = Transform3D(rot, pos)
		_body.add_child(col)

func _commit() -> void:
	var cube := BoxMesh.new()
	for id: String in _batches:
		var xforms: Array = _batches[id]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = cube
		mm.instance_count = xforms.size()
		for i in xforms.size():
			mm.set_instance_transform(i, xforms[i])
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		node.material_override = _mats[id]
		if id in ["ground", "tower", "cyan", "pink", "amber"]:
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)

func _make_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.035, 0.045, 0.085)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.35, 0.45, 0.68)
	env.ambient_light_energy = 0.9
	env.glow_enabled = true
	env.glow_intensity = 0.6
	env.fog_enabled = true
	env.fog_light_color = Color(0.08, 0.1, 0.18)
	env.fog_density = 0.01
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52.0, 35.0, 0.0)
	sun.light_color = Color(0.72, 0.8, 1.0)
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 35.0
	add_child(sun)

func _make_ground_and_walls() -> void:
	_box("ground", Vector3(HALF * 2.0, 1.0, HALF * 2.0), Vector3(0, -0.5, 0))
	for side in 4:
		var r := Basis(Vector3.UP, side * PI * 0.5)
		_box("dark", Vector3(HALF * 2.0, 7.0, 1.0), r * Vector3(0, 3.5, HALF), true, r)
		_box("cyan" if side % 2 == 0 else "pink", Vector3(HALF * 1.6, 0.12, 0.1), r * Vector3(0, 5.5, HALF - 0.56), false, r)

## Two broken building rows split the plaza into three lanes; the gaps are flanking alleys.
func _make_lanes() -> void:
	for x: float in [-13.0, 13.0]:
		for z: float in [-22.0, 0.0, 22.0]:
			var length := 7.0 if z == 0.0 else 9.0
			var height := _rng.randf_range(4.0, 6.5)
			_box("concrete", Vector3(3.0, height, length), Vector3(x, height * 0.5, z))
			_box("dark", Vector3(3.4, 0.35, length + 0.4), Vector3(x, height + 0.17, z), false)
			var neon := "cyan" if x < 0.0 else "pink"
			for face: float in [-1.0, 1.0]:
				_box(neon, Vector3(0.08, 0.18, length * 0.7), Vector3(x + face * 1.55, 2.9, z), false)
				for i in 2:  # AC units
					_box("metal", Vector3(0.5, 0.6, 0.9), Vector3(x + face * 1.75, 3.6, z - 2.0 + i * 3.5), false)

func _make_catwalk() -> void:
	const R := 41.0
	const H := 3.2
	for side in 4:
		var r := Basis(Vector3.UP, side * PI * 0.5)
		_box("metal", Vector3(R * 2.0 - 3.0, 0.3, 3.0), r * Vector3(-1.5, H - 0.15, R), true, r)
		_box("dark", Vector3(R * 2.0, 0.1, 0.1), r * Vector3(0, H + 1.0, R + 1.45), false, r)
		_box("metal", Vector3(R * 2.0, 1.0, 0.08), r * Vector3(0, H + 0.5, R + 1.5), true, r)
		for i in 9:
			_box("dark", Vector3(0.3, H - 0.3, 0.3), r * Vector3(-36.0 + i * 9.0, (H - 0.3) * 0.5, R + 1.2), true, r)
		var slope := r * Basis(Vector3.RIGHT, -atan2(H, 7.0))
		_box("rust", Vector3(3.0, 0.3, sqrt(49.0 + H * H)), r * Vector3(18.0, H * 0.5 - 0.16, R - 5.0), true, slope)

func _make_cover() -> void:
	for p: Vector2 in [Vector2(-5, 20), Vector2(5, 10), Vector2(-6, -6), Vector2(5, -18),
			Vector2(-24, 14), Vector2(-27, -2), Vector2(-22, -18), Vector2(-30, 26),
			Vector2(24, 18), Vector2(27, 2), Vector2(22, -14), Vector2(30, -27)]:
		_cluster(Vector3(p.x, 0, p.y))
	# central transit kiosk
	_box("dark", Vector3(3.0, 2.6, 2.0), Vector3(0, 1.3, -1))
	_box("amber", Vector3(3.2, 0.15, 2.2), Vector3(0, 2.7, -1), false)
	for side: float in [-9.0, 9.0]:
		for i in 6:  # bollards
			_box("metal", Vector3(0.3, 0.9, 0.3), Vector3(side, 0.45, -12.5 + i * 5.0))

## One low barrier to vault or hide behind, plus one themed prop beside it.
func _cluster(at: Vector3) -> void:
	var rot := Basis(Vector3.UP, _rng.randf_range(-0.25, 0.25) + (PI * 0.5 if _rng.randf() < 0.25 else 0.0))
	_box("concrete", Vector3(3.2, 1.05, 0.55), at + Vector3(0, 0.52, 0), true, rot)
	_box("amber", Vector3(3.0, 0.07, 0.58), at + Vector3(0, 0.85, 0), false, rot)
	var side := at + rot * Vector3(2.4, 0, -0.3)
	match _rng.randi_range(0, 2):
		0:  # crate stack
			_box("crate", Vector3(1.1, 1.1, 1.1), side + Vector3(0, 0.55, 0), true, rot)
			_box("crate", Vector3(0.7, 0.7, 0.7), side + Vector3(0.1, 1.45, 0), true, rot * Basis(Vector3.UP, 0.5))
		1:  # server kiosk
			_box("dark", Vector3(0.9, 2.0, 0.7), side + Vector3(0, 1.0, 0), true, rot)
			_box("cyan", Vector3(0.7, 0.5, 0.05), side + rot * Vector3(0, 1.5, 0.36), false, rot)
		2:  # vending stall
			_box("rust", Vector3(1.6, 1.0, 0.9), side + Vector3(0, 0.5, 0), true, rot)
			_box("pink", Vector3(1.8, 0.1, 1.2), side + Vector3(0, 2.2, 0), false, rot)
			for x: float in [-0.75, 0.75]:
				_box("metal", Vector3(0.08, 1.2, 0.08), side + rot * Vector3(x, 1.6, 0), false, rot)

func _make_skyline() -> void:
	for i in 48:
		var a := TAU * i / 48.0
		var d := _rng.randf_range(72.0, 92.0)
		var h := _rng.randf_range(14.0, 48.0)
		_box("tower", Vector3(_rng.randf_range(6, 11), h, _rng.randf_range(6, 11)),
			Vector3(cos(a) * d, h * 0.5 - 1.0, sin(a) * d), false)

func _make_billboards() -> void:
	for data: Array in [[Vector3(0, 9, -46), 0.0], [Vector3(-46, 9, 0), PI * 0.5], [Vector3(46, 9, 0), -PI * 0.5]]:
		var turn := Basis(Vector3.UP, data[1])
		_box("dark", Vector3(17, 6, 0.3), data[0], false, turn)
		var label := Label3D.new()
		label.text = "WANTED\n████████\nBOUNTY TIER I\nREASON: CLASSIFIED"
		label.font_size = 160
		label.pixel_size = 0.0065
		label.modulate = Color(1.0, 0.2, 0.25)
		label.position = data[0] + turn * Vector3(0, 0, 0.25)
		label.basis = turn
		add_child(label)
		_signs.append(label)

func _process(delta: float) -> void:
	_time += delta
	for i in _signs.size():
		_signs[i].modulate.a = 0.35 if sin(_time * 23.0 + i * 2.0) * sin(_time * 3.1 + i) > 0.8 else 1.0
