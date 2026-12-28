class_name Player
extends CharacterBody3D

signal fired(origin: Vector3, direction: Vector3)
signal reload_requested
signal swap_requested

const MODEL := "res://assets/models/veteran.glb"
const WALK := 4.5
const SPRINT := 7.0
const CROUCH := 2.2
const SLIDE := 9.0
const DASH := 12.0
const JUMP := 5.0
const GRAVITY := 15.0
const LOOPS: Array[String] = ["Rifle Idle", "Rifle Aim", "Jog Forward", "Jog Forward Left",
	"Jog Forward Right", "Sprint", "Crouch Forward", "Crouch Backward", "Crouch Left", "Crouch Right"]

@export var hud_path: NodePath
@export var look_sensitivity := 0.004
@export var aim_assist := true
@export var fire_interval := 0.11

var yaw := 0.0
var pitch := 0.0
var recoil := 0.0
var can_fire := true
var relaxed := false
var _skeleton: Skeleton3D
var _hand := -1
var crouched := false
var _slide := 0.0
var _dash := 0.0
var _dash_cooldown := 0.0
var _cooldown := 0.0
var _action_dir := Vector3.ZERO
var _anim_key := ""

var _hud: TouchHUD
var _anim: AnimationPlayer
var _model: Node3D
var _pivot := Node3D.new()
var _arm := SpringArm3D.new()
var _camera := Camera3D.new()
var _shape := CapsuleShape3D.new()
var _collider := CollisionShape3D.new()
var _ray := PhysicsRayQueryParameters3D.new()

func _ready() -> void:
	_hud = get_node_or_null(hud_path) as TouchHUD
	if _hud == null:
		push_error("Player: hud_path must point to a TouchHUD")
		set_physics_process(false)
		return
	collision_layer = 2
	collision_mask = 1 | 4
	_shape.radius = 0.35
	_collider.shape = _shape
	add_child(_collider)
	_set_height(1.85)
	add_child(_pivot)
	_arm.spring_length = 2.6
	_arm.margin = 0.2
	_arm.collision_mask = 1
	_arm.position.x = 0.55
	_arm.add_excluded_object(get_rid())
	_pivot.add_child(_arm)
	_camera.fov = 72.0
	_arm.add_child(_camera)
	_camera.make_current()
	_ray.exclude = [get_rid()]
	_load_model()
	add_child(Weapons.new())

func _load_model() -> void:
	var scene := load(MODEL) as PackedScene
	if scene == null:
		push_error("Player: missing " + MODEL)
		return
	_model = Node3D.new()
	add_child(_model)
	var body := scene.instantiate() as Node3D
	body.scale = Vector3.ONE * 0.925  # model is 2 units tall, feet at origin
	_model.add_child(body)
	var skeletons := body.find_children("*", "Skeleton3D", true, false)
	if not skeletons.is_empty():
		_skeleton = skeletons[0]
		for i in _skeleton.get_bone_count():
			if _skeleton.get_bone_name(i).ends_with("RightHand"):
				_hand = i
	var players := body.find_children("*", "AnimationPlayer", true, false)
	if players.is_empty():
		push_error("Player: model has no AnimationPlayer")
		return
	_anim = players[0]
	for clip in LOOPS:
		if _anim.has_animation(clip):
			_anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR

func right_hand_position() -> Vector3:
	if _skeleton == null or _hand < 0:
		return global_position + Vector3.UP * 1.2
	return _skeleton.global_transform * _skeleton.get_bone_global_pose(_hand).origin

func model_forward() -> Vector3:
	return _model.global_basis.z.normalized() if _model != null else Vector3.FORWARD

func play_reload(seconds: float) -> void:
	_play("Reload", 1.8 / maxf(seconds, 0.1), true)

func _set_height(h: float) -> void:
	_shape.height = h
	_collider.position.y = h * 0.5

func _cast(from: Vector3, to: Vector3, mask := 1) -> Dictionary:
	_ray.from = from
	_ray.to = to
	_ray.collision_mask = mask
	return get_world_3d().direct_space_state.intersect_ray(_ray)

func _physics_process(delta: float) -> void:
	var ads := _hud.held("ads")
	_look(delta, ads)
	var input := _hud.move
	var dir := Basis(Vector3.UP, yaw) * Vector3(input.x, 0.0, input.y)
	var forward := Basis(Vector3.UP, yaw) * Vector3.FORWARD
	var sprinting := _hud.sprint and not ads and not crouched and not _hud.held("fire")
	_dash_cooldown -= delta
	_cooldown -= delta
	_slide -= delta
	_dash -= delta

	if _hud.pressed("crouch"):
		if sprinting and is_on_floor():
			_slide = 0.7
			_action_dir = dir.normalized()
			crouched = true
			_set_height(1.2)
		elif crouched:
			_try_stand()
		else:
			crouched = true
			_set_height(1.2)
	if _hud.pressed("jump") and is_on_floor():
		if crouched:
			_try_stand()
		if not crouched:
			_jump(forward)
	if _hud.pressed("dash") and _dash_cooldown <= 0.0 and not crouched:
		_dash = 0.25
		_dash_cooldown = 1.2
		_action_dir = dir.normalized() if dir.length() > 0.1 else forward

	var speed := CROUCH if crouched else (SPRINT if sprinting else WALK)
	var target := dir * speed * (0.6 if ads else 1.0)
	if _slide > 0.0:
		target = _action_dir * SLIDE * clampf(_slide / 0.7, 0.3, 1.0)
	elif _dash > 0.0:
		target = _action_dir * DASH
	var accel := 40.0 if is_on_floor() else 8.0
	velocity.x = move_toward(velocity.x, target.x, accel * delta)
	velocity.z = move_toward(velocity.z, target.z, accel * delta)
	velocity.y -= GRAVITY * delta
	move_and_slide()

	_shoot(ads)
	if _hud.pressed("reload"):
		reload_requested.emit()
	if _hud.pressed("swap"):
		swap_requested.emit()
	if _hud.pressed("assist"):
		aim_assist = not aim_assist
	_animate(input, dir, sprinting, ads, delta)

func _try_stand() -> void:
	if _cast(global_position + Vector3.UP, global_position + Vector3.UP * 1.9).is_empty():
		crouched = false
		_slide = 0.0
		_set_height(1.85)

func _jump(forward: Vector3) -> void:
	var feet := global_position
	var low := _cast(feet + Vector3.UP * 0.5, feet + Vector3.UP * 0.5 + forward)
	var high := _cast(feet + Vector3.UP * 1.4, feet + Vector3.UP * 1.4 + forward * 1.3)
	velocity.y = JUMP
	if not low.is_empty() and high.is_empty():  # vault over low cover
		velocity = forward * 5.0 + Vector3.UP * 6.0
	_play("Jump", 1.3, true)

func _look(delta: float, ads: bool) -> void:
	var sens := look_sensitivity * (0.55 if ads else 1.0)
	var look := _hud.take_look() * sens
	if aim_assist and (ads or _hud.held("fire")):
		var assist := _assist_offset()
		if assist != Vector2.ZERO:
			look *= 0.7
			yaw += assist.x * 2.0 * delta
			pitch += assist.y * 2.0 * delta
	yaw = wrapf(yaw - look.x, -PI, PI)
	pitch = clampf(pitch - look.y, -1.2, 1.1)
	recoil = lerpf(recoil, 0.0, 1.0 - exp(-9.0 * delta))
	_pivot.rotation = Vector3(pitch + recoil, yaw, 0.0)
	_pivot.position.y = lerpf(_pivot.position.y, 1.2 if crouched else 1.6, 1.0 - exp(-12.0 * delta))
	_camera.fov = lerpf(_camera.fov, 52.0 if ads else 72.0, 1.0 - exp(-14.0 * delta))

## Yaw/pitch offset toward the closest visible enemy inside a 6 degree cone.
func _assist_offset() -> Vector2:
	var best := Vector2.ZERO
	var best_angle := deg_to_rad(6.0)
	var eye := _camera.global_position
	var aim := -_camera.global_basis.z
	for node in get_tree().get_nodes_in_group("enemy"):
		var enemy := node as Node3D
		if enemy == null:
			continue
		var point := enemy.global_position + Vector3.UP * 1.2
		var to := point - eye
		var angle := aim.angle_to(to)
		if angle < best_angle and _cast(eye, point, 1).is_empty():
			best_angle = angle
			var flat := Vector2(to.x, to.z).length()
			best = Vector2(wrapf(atan2(-to.x, -to.z) - yaw, -PI, PI), atan2(to.y, flat) - pitch)
	return best

func _shoot(ads: bool) -> void:
	if not _hud.held("fire") or not can_fire or _cooldown > 0.0 or _slide > 0.0:
		return
	_cooldown = fire_interval
	var spread := 0.004 if ads else 0.018
	var direction := (-_camera.global_basis.z
		+ _camera.global_basis.x * randf_range(-spread, spread)
		+ _camera.global_basis.y * randf_range(-spread, spread)).normalized()
	fired.emit(_camera.global_position, direction)
	recoil = minf(recoil + (0.012 if ads else 0.02), 0.12)

func _animate(input: Vector2, dir: Vector3, sprinting: bool, ads: bool, delta: float) -> void:
	if _model == null:
		return
	var moving := input.length() > 0.15
	relaxed = sprinting or _slide > 0.0 or _dash > 0.0
	var face := yaw + PI
	if (sprinting or _slide > 0.0) and dir.length() > 0.1:
		face = atan2(dir.x, dir.z)
	_model.rotation.y = lerp_angle(_model.rotation.y, face, 1.0 - exp(-15.0 * delta))
	if _anim == null:
		return
	if _anim.current_animation in ["Jump", "Reload"] and _anim.is_playing() and _slide <= 0.0 and _dash <= 0.0:
		return
	var side := "Left" if input.x < 0.0 else "Right"
	var sideways := absf(input.x) > absf(input.y)
	if _slide > 0.0:
		_play("Slide", 2.0)
	elif _dash > 0.0:
		_play("Dodge " + side, 2.5)
	elif crouched:
		var clip := "Crouch Forward"
		if moving:
			clip = "Crouch " + (side if sideways else ("Backward" if input.y > 0.0 else "Forward"))
		_play(clip, 1.0 if moving else 0.0)
	elif not moving:
		_play("Rifle Aim" if ads or _hud.held("fire") else "Rifle Idle")
	elif sprinting:
		_play("Sprint")
	elif absf(input.x) > 0.35:
		_play("Jog Forward " + side, -1.0 if input.y > 0.35 else 1.0)
	else:
		_play("Jog Forward", -1.0 if input.y > 0.35 else 1.0)

func _play(clip: String, speed := 1.0, restart := false) -> void:
	var key := "%s|%.1f" % [clip, speed]
	if _anim == null or not _anim.has_animation(clip) or (key == _anim_key and not restart):
		return
	_anim_key = key
	if restart:
		_anim.stop()
	_anim.play(clip, 0.15, speed, speed < 0.0)
