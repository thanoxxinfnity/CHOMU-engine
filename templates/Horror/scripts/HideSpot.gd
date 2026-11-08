extends StaticBody3D
## Wardrobe the player can hide inside (USE to enter / leave). Doors face local -Z.

var main: Node
var size := Vector3(1.1, 2.0, 0.65)
var model_yaw := 180.0   # the glTF front faces +Z; the hide spot's doors face local -Z

func _ready() -> void:
	collision_layer = 1
	# Poly Haven "Gothic Cabinet 01" (CC0) scaled to a 2.1 m wardrobe; collider fits the model.
	var scn: PackedScene = load("res://assets/models/GothicCabinet_01/GothicCabinet_01.gltf")
	if scn:
		var v: Node3D = scn.instantiate()
		add_child(v)
		v.rotation_degrees.y = model_yaw
		var ab := ChomuFx._aabb(v, Transform3D.IDENTITY)
		if ab.size.y > 0.01:
			var s := 2.1 / ab.size.y
			v.scale = Vector3.ONE * s
			ab = ChomuFx._aabb(v, Transform3D.IDENTITY)
			v.position = Vector3(-ab.get_center().x, -ab.position.y, -ab.get_center().z)
			size = ab.size
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.position.y = size.y * 0.5
	add_child(cs)

func get_prompt() -> String:
	return "Leave wardrobe (USE)" if main.player.hidden_in == self else "Hide (USE)"

func interact(p: Node) -> void:
	main.play_sfx("res://assets/audio/hide_cloth.ogg")
	if p.hidden_in == self:
		p.exit_hide()
	else:
		p.enter_hide(self)
		main.on_player_hid(self)

func forward_dir() -> Vector3:
	return -global_basis.z

func hide_position() -> Vector3:
	return global_position + forward_dir() * 0.05

func exit_position() -> Vector3:
	return global_position + forward_dir() * (size.z * 0.5 + 0.5)
