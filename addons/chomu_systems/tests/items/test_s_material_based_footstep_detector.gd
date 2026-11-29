extends RefCounted

const Impl := preload("res://addons/chomu_systems/sheet/material_based_footstep_detector.gd")

func _floor(x: float, material_id: StringName, rigid: bool = false) -> PhysicsBody3D:
	var body: PhysicsBody3D
	var material: PhysicsMaterial = PhysicsMaterial.new()
	if material_id != &"":
		material.set_meta(Impl.MATERIAL_ID_META, material_id)
	if rigid:
		var rigid_body: RigidBody3D = RigidBody3D.new()
		rigid_body.freeze = true
		rigid_body.physics_material_override = material
		body = rigid_body
	else:
		var static_body: StaticBody3D = StaticBody3D.new()
		static_body.physics_material_override = material
		body = static_body
	body.position = Vector3(x, -0.1, 0.0)
	var shape_node: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(2.0, 0.2, 2.0)
	shape_node.shape = box
	body.add_child(shape_node)
	return body

func _configured(seed_value: int, clips: Array):
	var detector = Impl.new(seed_value)
	detector.set_bank(&"stone", clips, 0.8, 0.9, 1.1)
	detector.set_bank(&"default", [clips[0]], 0.5, 1.0, 1.0)
	return detector

func run(t: Node) -> void:
	var stone: PhysicsBody3D = _floor(0.0, &"stone")
	var unknown: PhysicsBody3D = _floor(3.0, &"unmapped")
	var untagged: PhysicsBody3D = _floor(6.0, &"")
	var rigid: PhysicsBody3D = _floor(9.0, &"stone", true)
	for body: PhysicsBody3D in [stone, unknown, untagged, rigid]:
		t.add_child(body)
	await t.physics_frames(3)
	var space: PhysicsDirectSpaceState3D = t.get_world_3d().direct_space_state
	var clips: Array = [AudioStreamWAV.new(), AudioStreamWAV.new(), AudioStreamWAV.new()]
	var detector = _configured(42, clips)
	var received: Array[Dictionary] = []
	detector.footstep_detected.connect(func(event: Dictionary) -> void: received.append(event))
	var foot: Vector3 = Vector3(0.0, 0.1, 0.0)
	var step: Dictionary = detector.detect_step(space, foot, 2.0)
	t.check("S-30 ray resolves material and emits playable bank event",
		step.get("material_id") == &"stone" and step.get("bank_id") == &"stone"
		and clips.has(step.get("stream")) and received.size() == 1 and received[0] == step,
		"Real physics material metadata selects a shared AudioStream")
	var position: Vector3 = step.get("position", Vector3.INF)
	var normal: Vector3 = step.get("normal", Vector3.ZERO)
	t.check("S-30 contact data comes from downward physics ray",
		absf(position.y) < 0.002 and normal.dot(Vector3.UP) > 0.99
		and step.get("collider_rid") == stone.get_rid())
	var slow: Dictionary = detector.detect_step(space, foot, 1.0)
	var fast: Dictionary = detector.detect_step(space, foot, 4.0)
	var sprint: Dictionary = detector.detect_step(space, foot, 20.0)
	t.check("S-30 speed scales linear volume and clamps at reference speed",
		is_equal_approx(step.get("volume_linear", -1.0), 0.4)
		and is_equal_approx(slow.get("volume_linear", -1.0), 0.2)
		and is_equal_approx(fast.get("volume_linear", -1.0), 0.8)
		and is_equal_approx(sprint.get("volume_linear", -1.0), 0.8))
	var fallback: Dictionary = detector.detect_step(space, Vector3(3.0, 0.1, 0.0), 4.0)
	var plain: Dictionary = detector.detect_step(space, Vector3(6.0, 0.1, 0.0), 4.0)
	var rigid_step: Dictionary = detector.detect_step(space, Vector3(9.0, 0.1, 0.0), 4.0)
	t.check("S-30 unknown and untagged materials fall back; rigid materials resolve",
		fallback.get("material_id") == &"unmapped" and fallback.get("bank_id") == &"default"
		and fallback.get("stream") == clips[0] and fallback.get("pitch_scale") == 1.0
		and plain.get("material_id") == &"default" and rigid_step.get("bank_id") == &"stone")
	var before: Dictionary = detector.save_state()
	var signals_before: int = received.size()
	var excludes: Array[RID] = [stone.get_rid()]
	var rejected: bool = detector.detect_step(space, foot, 2.0, excludes).is_empty()
	rejected = detector.detect_step(space, Vector3(30.0, 0.1, 0.0), 2.0).is_empty() and rejected
	rejected = detector.detect_step(space, foot, 0.0).is_empty() and rejected
	rejected = detector.detect_step(space, foot, 0.01).is_empty() and rejected
	detector.collision_mask = 2
	rejected = detector.detect_step(space, foot, 2.0).is_empty() and rejected
	detector.collision_mask = 0xFFFFFFFF
	t.check("S-30 exclusions masks misses and quiet steps preserve state",
		rejected and detector.save_state() == before and received.size() == signals_before)
	var first = _configured(12345, clips)
	var second = _configured(12345, clips)
	var deterministic: bool = true
	var previous: int = -1
	for i: int in 32:
		var left: Dictionary = first.detect_step(space, foot, 3.0)
		var right: Dictionary = second.detect_step(space, foot, 3.0)
		var selected: int = left.get("clip_index", -1)
		var pitch: float = left.get("pitch_scale", 0.0)
		deterministic = deterministic and left == right and selected != previous and pitch >= 0.9 and pitch <= 1.1
		previous = selected
	t.check("S-30 seeded selection repeats and avoids consecutive clips", deterministic)
	var saved: Dictionary = first.save_state()
	var restored = _configured(999, clips)
	var resumes: bool = restored.load_state(saved)
	for i: int in 16:
		resumes = first.detect_step(space, foot, 2.0) == restored.detect_step(space, foot, 2.0) and resumes
	var snapshot: Dictionary = restored.save_state()
	var invalid: Dictionary = snapshot.duplicate(true)
	invalid["last_clips"]["stone"] = -1
	resumes = not restored.load_state(invalid) and restored.save_state() == snapshot and resumes
	saved["last_clips"]["stone"] = 100
	t.check("S-30 dictionary state resumes sequence and rejects invalid state atomically",
		resumes and restored.save_state() == snapshot)
	var editable: Array = clips.duplicate()
	var isolated = Impl.new(7)
	var configured: bool = isolated.set_bank(&"stone", editable)
	editable.clear()
	configured = not isolated.set_bank(&"stone", [null]) and configured
	configured = not isolated.set_bank(&"stone", clips, -1.0) and configured
	configured = not isolated.set_bank(&"stone", clips, 1.0, 1.2, 0.8) and configured
	configured = not isolated.detect_step(space, foot, 2.0).is_empty() and configured
	configured = isolated.set_bank(&"stone", [clips[1]], 1.0, 1.0, 1.0) and configured
	var singleton: Dictionary = isolated.detect_step(space, foot, 2.0)
	configured = singleton.get("clip_index") == 0 and singleton.get("stream") == clips[1] and configured
	configured = isolated.remove_bank(&"stone") and configured
	var empty_state: Dictionary = isolated.save_state()
	configured = isolated.detect_step(space, foot, 2.0).is_empty() and isolated.save_state() == empty_state and configured
	t.check("S-30 bank validation replacement and missing-bank silence", configured)
	before = detector.save_state()
	var safe: bool = detector.detect_step(space, foot, NAN).is_empty()
	safe = detector.detect_step(space, Vector3.INF, 2.0).is_empty() and safe
	detector.reference_speed = 0.0
	safe = detector.detect_step(space, foot, 2.0).is_empty() and safe
	detector.reference_speed = 4.0
	detector.up_direction = Vector3.ZERO
	safe = detector.detect_step(space, foot, 2.0).is_empty() and safe
	detector.up_direction = Vector3.RIGHT
	safe = detector.detect_step(space, Vector3(-1.1, -0.1, 0.0), 2.0).is_empty() and safe
	t.check("S-30 invalid inputs and steep contacts are silent without state changes",
		safe and detector.save_state() == before)
	for body: PhysicsBody3D in [stone, unknown, untagged, rigid]:
		body.free()
	await t.physics_frames(1)
