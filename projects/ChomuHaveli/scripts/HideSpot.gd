extends StaticBody3D
## Almirah (cupboard) the player can hide inside. Solid for the player and the navmesh.
## Its doors face local -Z.

@export var size := Vector3(1.1, 2.0, 0.65)
var visual: Node3D

func _ready() -> void:
	collision_layer = Game.L_WORLD
	collision_mask = 0
	set_meta("interact", self)
	set_meta("surface", "wood")
	add_to_group("hide_spots")
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.position.y = size.y * 0.5
	add_child(cs)

func is_hide_spot() -> bool:
	return true

func get_prompt() -> String:
	return "Almirah mein chhupo (HIDE)"

func interact(player: Node3D) -> void:
	player.enter_hide(self)

func forward_dir() -> Vector3:
	return -global_transform.basis.z

func hide_position() -> Vector3:
	return global_position

## In front of the doors; falls back to the sides if that spot is blocked.
func exit_position() -> Vector3:
	var f := forward_dir()
	var r := f.cross(Vector3.UP)
	var cands := [f * (size.z * 0.5 + 0.45), r * (size.x * 0.5 + 0.45), -r * (size.x * 0.5 + 0.45)]
	for c in cands:
		var p: Vector3 = global_position + c
		if _free(p):
			return p
	return global_position + cands[0]

func _free(p: Vector3) -> bool:
	if not is_inside_tree():
		return true
	var q := PhysicsShapeQueryParameters3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.34
	cap.height = 1.7
	q.shape = cap
	q.transform = Transform3D(Basis(), p + Vector3(0, 0.9, 0))
	q.collision_mask = Game.L_WORLD | Game.L_DOORS
	return get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()
