extends Area3D
## Glinting key pickup.

var main: Node
var _mesh: Node3D
var _t := 0.0

func _ready() -> void:
	collision_layer = 16
	collision_mask = 0
	var col := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 0.35
	col.shape = sh
	add_child(col)
	_mesh = Node3D.new()
	add_child(_mesh)
	var brass := StandardMaterial3D.new()
	brass.albedo_color = Color(0.85, 0.65, 0.3)
	brass.metallic = 1.0
	brass.roughness = 0.25
	brass.emission_enabled = true
	brass.emission = Color(1.0, 0.6, 0.2)
	brass.emission_energy_multiplier = 0.6
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.035
	tm.outer_radius = 0.06
	ring.mesh = tm
	ring.material_override = brass
	ring.rotation_degrees.x = 90
	_mesh.add_child(ring)
	var shaft := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.012
	cm.bottom_radius = 0.012
	cm.height = 0.16
	shaft.mesh = cm
	shaft.material_override = brass
	shaft.rotation_degrees.z = 90
	shaft.position.x = 0.13
	_mesh.add_child(shaft)
	var bit := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.025, 0.05, 0.012)
	bit.mesh = bm
	bit.material_override = brass
	bit.position = Vector3(0.19, -0.03, 0)
	_mesh.add_child(bit)
	var l := OmniLight3D.new()
	l.light_color = Color(1, 0.7, 0.35)
	l.light_energy = 0.4
	l.omni_range = 1.5
	add_child(l)

func _process(delta: float) -> void:
	_t += delta
	_mesh.rotation.y += delta
	_mesh.position.y = 0.05 + sin(_t * 2.0) * 0.02

func get_prompt() -> String:
	return "Take key (USE)"

func interact(_p: Node) -> void:
	main.pick_key()
	queue_free()
