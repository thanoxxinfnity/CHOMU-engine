extends RefCounted
const Impl := preload("res://addons/chomu_systems/sheet/audio_occlusion_obstruction.gd")

func run(t: Node) -> void:
	var instant: Dictionary = {"attack_seconds": 0.0, "release_seconds": 0.0, "ray_count": 1}
	var audio = Impl.new(instant)
	var blocked: Array[Dictionary] = [{"blocked": true, "loss_db": 12.0, "cutoff_hz": 1200.0}]
	var clear: Array[Dictionary] = []
	var state: Dictionary = audio.advance(clear, 0.1)
	t.check("S-59 clear path", state["gain"] == 1.0 and is_equal_approx(state["cutoff_hz"], 20000.0) and state["occlusion"] == 0.0, "Neutral amplitude and bandwidth")
	var mixed: Array[Dictionary] = [blocked[0], {"blocked": false}]
	state = audio.advance(mixed, 0.1)
	t.check("S-59 parallel transmission", is_equal_approx(state["gain"], (1.0 + db_to_linear(-12.0)) * 0.5) and state["occlusion"] == 0.5 and state["obstruction"] == 1.0 and state["cutoff_hz"] > 1200.0 and state["cutoff_hz"] < 20000.0, "Partial visibility mixes amplitudes and bandwidth")
	var smooth = Impl.new({"attack_seconds": 0.1, "release_seconds": 0.2})
	var split = Impl.new({"attack_seconds": 0.1, "release_seconds": 0.2})
	state = smooth.advance(blocked, 0.1)
	split.advance(blocked, 0.04)
	var partition: Dictionary = split.advance(blocked, 0.06)
	var expected: float = lerpf(1.0, db_to_linear(-12.0), 1.0 - exp(-1.0))
	var attack_ok: bool = is_equal_approx(state["gain"], expected) and is_equal_approx(state["gain"], partition["gain"]) and is_equal_approx(state["cutoff_hz"], partition["cutoff_hz"])
	var frozen: Dictionary = smooth.advance(clear, -1.0)
	var released: Dictionary = smooth.advance(clear, 0.2)
	t.check("S-59 temporal envelope", attack_ok and frozen == state and is_equal_approx(released["gain"], lerpf(float(state["gain"]), 1.0, 1.0 - exp(-1.0))), "Analytic attack/release, partition invariance and frozen invalid delta")
	var snapshot: Dictionary = JSON.parse_string(JSON.stringify(split.save_state()))
	var restored = Impl.new()
	var loaded: bool = restored.load_state(snapshot)
	var continued: Dictionary = restored.advance(blocked, 0.03)
	var original: Dictionary = split.advance(blocked, 0.03)
	var rejected: bool = not restored.load_state({"version": 99})
	var before: Dictionary = restored.get_state()
	var corrupt: Dictionary = restored.save_state()
	corrupt["current"]["gain"] = -1.0
	rejected = rejected and not restored.load_state(corrupt) and restored.get_state() == before
	t.check("S-59 state round trip", loaded and rejected and is_equal_approx(continued["gain"], original["gain"]) and is_equal_approx(continued["cutoff_hz"], original["cutoff_hz"]), "JSON save/load resumes smoothing; malformed snapshots are transactional")
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(8.0, 8.0, 0.2)
	shape.shape = box
	wall.add_child(shape)
	wall.set_meta("chomu_acoustics", {"loss_db": 12.0, "cutoff_hz": 1200.0})
	t.add_child(wall)
	await t.physics_frames(3)
	var space: PhysicsDirectSpaceState3D = t.get_world_3d().direct_space_state
	var listener := Vector3(0.0, 0.0, -2.0)
	var emitter := Vector3(0.0, 0.0, 2.0)
	state = audio.sample(space, listener, emitter, 0.1)
	t.check("S-59 physical wall", is_equal_approx(state["gain"], db_to_linear(-12.0)) and is_equal_approx(state["cutoff_hz"], 1200.0) and state["occlusion"] == 1.0, "Real thick collider counted once")
	var wall_two := StaticBody3D.new()
	var shape_two := CollisionShape3D.new()
	shape_two.shape = box
	wall_two.add_child(shape_two)
	wall_two.position.z = 1.0
	wall_two.set_meta("chomu_acoustics", {"loss_db": 6.0, "cutoff_hz": 800.0})
	t.add_child(wall_two)
	await t.physics_frames(3)
	state = audio.sample(space, listener, emitter, 0.1)
	t.check("S-59 layered walls", is_equal_approx(state["gain"], db_to_linear(-18.0)) and is_equal_approx(state["cutoff_hz"], 800.0), "Material losses accumulate across two distinct bodies")
	var excluded: Array[RID] = [wall.get_rid(), wall_two.get_rid()]
	state = audio.sample(space, listener, emitter, 0.1, excluded)
	var exclusion_ok: bool = state["gain"] == 1.0
	audio.configure({"collision_mask": 2})
	state = audio.sample(space, listener, emitter, 0.1)
	t.check("S-59 collision routing", exclusion_ok and state["gain"] == 1.0 and state["occlusion"] == 0.0, "RID exclusions and collision mask bypass walls")
	audio.configure({"collision_mask": 1, "ray_count": 5})
	state = audio.sample(space, Vector3.ZERO, Vector3(0.0, 2.0, 0.0), 0.1)
	t.check("S-59 vertical inside rays", is_finite(state["cutoff_hz"]) and is_equal_approx(state["gain"], db_to_linear(-12.0)) and state["occlusion"] == 1.0, "Vertical basis and rays starting inside a wall")
	audio.advance(blocked, 0.1)
	state = audio.sample(space, listener, listener, 0.0)
	t.check("S-59 zero distance safe", state["gain"] == 1.0 and state["occlusion"] == 0.0 and state["obstruction"] == 0.0 and state["cutoff_hz"] == 20000.0, "Coincident endpoints clear stale filtering even at zero delta")
	state = audio.advance(blocked, 0.1)
	var player := AudioStreamPlayer3D.new()
	var effect := AudioEffectLowPassFilter.new()
	audio.apply_to(player, effect, -3.0)
	audio.apply_to(player, effect, -3.0)
	t.check("S-59 native DSP adapter", is_equal_approx(player.volume_db, -15.0) and is_equal_approx(effect.cutoff_hz, 1200.0), "Native filter and gain apply without cumulative attenuation")
	player.free()
	wall.free()
	wall_two.free()
