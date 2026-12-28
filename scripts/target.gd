class_name Target
extends StaticBody3D
## Practice dummy: flashes on hit, falls when out of health, respawns.

const MAX_HEALTH := 100
var health := MAX_HEALTH
var _mat := StandardMaterial3D.new()

func _ready() -> void:
	collision_layer = 4
	collision_mask = 0
	add_to_group("enemy")
	var shape := CapsuleShape3D.new()
	shape.radius = 0.35
	shape.height = 1.8
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position.y = 0.9
	add_child(col)
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.35
	capsule.height = 1.8
	var mesh := MeshInstance3D.new()
	mesh.mesh = capsule
	mesh.position.y = 0.9
	_mat.albedo_color = Color(0.8, 0.15, 0.15)
	_mat.emission_enabled = true
	_mat.emission = Color.BLACK
	mesh.material_override = _mat
	add_child(mesh)

func hit(damage: int, _direction: Vector3) -> void:
	if health <= 0:
		return
	health -= maxi(damage, 0)
	_mat.emission = Color.WHITE
	create_tween().tween_property(_mat, "emission", Color.BLACK, 0.15)
	if health <= 0:
		_die()

func _die() -> void:
	collision_layer = 0
	var tween := create_tween()
	tween.tween_property(self, "rotation:x", -PI * 0.5, 0.35)
	tween.tween_interval(2.5)
	tween.tween_callback(_revive)

func _revive() -> void:
	rotation.x = 0.0
	health = MAX_HEALTH
	collision_layer = 4
