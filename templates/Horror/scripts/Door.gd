extends StaticBody3D
## Front door: locked until the player has the key, then swings open and ends the level.

var main: Node
var _open := false
var _panel: Node3D

func _ready() -> void:
	collision_layer = 1
	var col := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.15, 2.4, 1.5)
	col.shape = bs
	col.position = Vector3(0, 1.2, 0)
	add_child(col)
	_panel = Node3D.new()
	_panel.position = Vector3(0, 0, -0.75)  # hinge
	add_child(_panel)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.1, 2.4, 1.5)
	mi.mesh = bm
	# Poly Haven "Rough Pine Door" 2K PBR (CC0); BoxMesh packs faces in a 3x2 atlas
	var m := Chomu.pbr("res://assets/tex/rough_pine_door")
	m.albedo_color = Color(0.5, 0.42, 0.38)
	m.uv1_scale = Vector3(3, 2, 1)
	mi.material_override = m
	mi.position = Vector3(0, 1.2, 0.75)
	_panel.add_child(mi)
	var knob := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.05
	sm.height = 0.1
	knob.mesh = sm
	var km := StandardMaterial3D.new()
	km.albedo_color = Color(0.7, 0.55, 0.3)
	km.metallic = 1.0
	km.roughness = 0.3
	knob.material_override = km
	knob.position = Vector3(-0.08, 1.05, 1.3)
	_panel.add_child(knob)
	# (the dark-wood casing around this doorway is added by Main._wall_z)

func get_prompt() -> String:
	if _open:
		return ""
	return "Unlock door (USE)" if main.has_key else "Locked - find the key"

func interact(_p: Node) -> void:
	if _open:
		return
	if not main.has_key:
		main.play_sfx("res://assets/audio/locked.ogg")
		return
	_open = true
	main.play_sfx("res://assets/audio/door_open_1.ogg")
	collision_layer = 0
	var tw := create_tween()
	tw.tween_property(_panel, "rotation:y", deg_to_rad(-100), 1.2).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(main.escaped)
