extends StaticBody3D
## Key / note / battery pickup. Interacted through the player's interact ray.

@export var kind := "key"          # key | note | battery | item
var id := ""
var item_id := ""
@export var title := ""
@export_multiline var text := ""
var on_picked: Callable
var _t := 0.0
var _visual: Node3D
var _base_y := 0.0

func _ready() -> void:
	collision_layer = Game.L_PICKUP
	collision_mask = 0
	set_meta("interact", self)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.45, 0.35, 0.45)
	cs.shape = bs
	cs.position.y = 0.12
	add_child(cs)
	_visual = _build_visual()
	add_child(_visual)
	_base_y = _visual.position.y
	if kind == "key" or kind == "item":
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.8, 0.4)
		l.light_energy = 0.35
		l.omni_range = 0.9
		l.position.y = 0.2
		add_child(l)

func _build_visual() -> Node3D:
	var n := Node3D.new()
	match kind:
		"key":
			var brass := StandardMaterial3D.new()
			brass.albedo_color = Color(0.78, 0.58, 0.22)
			brass.metallic = 1.0
			brass.roughness = 0.35
			brass.emission_enabled = true
			brass.emission = Color(0.3, 0.2, 0.05)
			var ring := MeshInstance3D.new()
			var tm := TorusMesh.new()
			tm.inner_radius = 0.025
			tm.outer_radius = 0.045
			ring.mesh = tm
			ring.material_override = brass
			ring.rotation_degrees.x = 90
			n.add_child(ring)
			var shaft := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.008
			cm.bottom_radius = 0.008
			cm.height = 0.14
			shaft.mesh = cm
			shaft.material_override = brass
			shaft.rotation_degrees.z = 90
			shaft.position.x = 0.11
			n.add_child(shaft)
			for i in 2:
				var tooth := MeshInstance3D.new()
				var bm := BoxMesh.new()
				bm.size = Vector3(0.012, 0.03, 0.01)
				tooth.mesh = bm
				tooth.material_override = brass
				tooth.position = Vector3(0.15 + i * 0.025, -0.018, 0)
				n.add_child(tooth)
			n.position.y = 0.08
		"note":
			var paper := StandardMaterial3D.new()
			paper.albedo_color = Color(0.82, 0.76, 0.6)
			paper.roughness = 1.0
			paper.emission_enabled = true
			paper.emission = Color(0.08, 0.07, 0.05)
			var q := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.21, 0.004, 0.28)
			q.mesh = bm
			q.material_override = paper
			q.rotation_degrees.y = randf_range(-30, 30)
			n.add_child(q)
			n.position.y = 0.01
		"item":
			var gm := StandardMaterial3D.new()
			gm.albedo_color = Color(0.85, 0.12, 0.08) if item_id == "sindoor" else Color(0.9, 0.85, 0.75)
			gm.metallic = 0.3 if item_id == "sindoor" else 0.9
			gm.roughness = 0.4
			gm.emission_enabled = true
			gm.emission = gm.albedo_color * 0.25
			var mi := MeshInstance3D.new()
			if item_id == "sindoor":
				var cm2 := CylinderMesh.new()
				cm2.top_radius = 0.035
				cm2.bottom_radius = 0.04
				cm2.height = 0.05
				mi.mesh = cm2
				mi.position.y = 0.025
			else:
				var tm2 := TorusMesh.new()
				tm2.inner_radius = 0.03 if item_id == "kangan" else 0.07
				tm2.outer_radius = 0.04 if item_id == "kangan" else 0.08
				mi.mesh = tm2
				mi.position.y = 0.01
				if item_id == "mangalsutra":
					gm.albedo_color = Color(0.1, 0.08, 0.06)
					gm.metallic = 0.2
					var bead := MeshInstance3D.new()
					var sm := SphereMesh.new()
					sm.radius = 0.018
					sm.height = 0.036
					bead.mesh = sm
					var gold := StandardMaterial3D.new()
					gold.albedo_color = Color(0.85, 0.65, 0.2)
					gold.metallic = 1.0
					bead.material_override = gold
					bead.position = Vector3(0, 0.015, 0.075)
					n.add_child(bead)
			mi.material_override = gm
			n.add_child(mi)
		"battery":
			var m := StandardMaterial3D.new()
			m.albedo_color = Color(0.1, 0.35, 0.15)
			m.metallic = 0.4
			m.roughness = 0.4
			for i in 2:
				var b := MeshInstance3D.new()
				var cm := CylinderMesh.new()
				cm.top_radius = 0.016
				cm.bottom_radius = 0.016
				cm.height = 0.07
				b.mesh = cm
				b.material_override = m
				b.rotation_degrees.z = 90
				b.position = Vector3(0, 0.016, i * 0.035)
				n.add_child(b)
	return n

func get_prompt() -> String:
	match kind:
		"key": return "Uthao: " + title
		"item": return "Uthao: " + title
		"note": return "Chitthi padho"
		"battery": return "Battery uthao"
	return "Uthao"

func _process(delta: float) -> void:
	if kind == "key" or kind == "item":
		_t += delta
		_visual.rotation.y += delta * 1.2
		_visual.position.y = _base_y + sin(_t * 2.0) * 0.02

func interact(player: Node3D) -> void:
	if id != "":
		Game.taken.append(id)
	match kind:
		"key", "item":
			Game.add_item(item_id)
			Game.play_2d("res://assets/audio/pickup_key.ogg", 0.0, 0.9 if kind == "item" else 1.0)
			if Game.hud:
				Game.hud.subtitle("Mil gaya: " + title, 3.0)
		"note":
			Game.play_2d("res://assets/audio/note_paper.ogg", 0.0)
			if not Game.notes_read.has(id):
				Game.notes_read.append(id)
			if Game.hud:
				Game.hud.show_note(title, text)
		"battery":
			Game.play_2d("res://assets/audio/pickup_key.ogg", -4.0, 1.4)
			if player.has_method("add_battery"):
				player.add_battery(35.0)
			if Game.hud:
				Game.hud.subtitle("Torch battery +35%", 2.0)
	if on_picked.is_valid():
		on_picked.call()
	queue_free()
