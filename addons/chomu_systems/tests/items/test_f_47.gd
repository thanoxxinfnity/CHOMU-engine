extends RefCounted
const Impl := preload("res://addons/chomu_systems/atmosphere/physics_scares.gd")

class WindowSource:
	extends Node
	signal scare_window_opened(tension: float)

func run(t: Node) -> void:
	var first := Impl.new()
	var replay := Impl.new()
	first.seed = 4701
	replay.seed = 4701
	first.window_delay_ticks = 3
	replay.window_delay_ticks = 3
	t.add_child(first)
	t.add_child(replay)
	first.set_physics_process(false)
	replay.set_physics_process(false)
	var source := WindowSource.new()
	t.add_child(source)
	first.connect_director(source)
	first.connect_director(source)
	replay.connect_director(source)
	var bodies: Array[RigidBody3D] = []
	for index in 6:
		var body := RigidBody3D.new()
		body.gravity_scale = 0.0
		body.linear_damp = 0.0
		body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
		body.can_sleep = false
		body.collision_layer = 0
		body.collision_mask = 0
		var collision := CollisionShape3D.new()
		collision.shape = SphereShape3D.new()
		body.add_child(collision)
		t.add_child(body)
		bodies.append(body)
		if index < 3:
			first.register_prop(body)
		else:
			replay.register_prop(body)
	await t.physics_frames(2)
	for index in 2:
		first.step_tick()
		replay.step_tick()
	t.check("F-47 no event before window", first.events.is_empty() and replay.events.is_empty(), "Idle ticks never schedule a scare")
	source.scare_window_opened.emit(0.75)
	t.check("F-47 window only queues", first.events.is_empty() and bodies[0].linear_velocity == Vector3.ZERO, "Signal does not execute an impulse")
	for index in 2:
		first.step_tick()
		replay.step_tick()
	await t.physics_frames(2)
	var still: bool = true
	for body in bodies:
		still = still and body.linear_velocity == Vector3.ZERO
	t.check("F-47 delay respected", first.current_tick == 4 and first.events.is_empty() and still, "No motion before tick 5")
	first.step_tick()
	replay.step_tick()
	await t.physics_frames(2)
	t.check("F-47 scheduled tick", first.events.size() == 1 and first.events[0]["tick"] == 5, "Repeated connection produces one command")
	var chosen: int = first.events[0]["prop_index"]
	var expected: Vector3 = first.events[0]["impulse"]
	t.check("F-47 impulse changes velocity", bodies[chosen].linear_velocity.is_equal_approx(expected / bodies[chosen].mass), "Velocity %s, expected %s" % [bodies[chosen].linear_velocity, expected / bodies[chosen].mass])
	for window_tension in [0.25, 1.0, 0.5, 0.9]:
		source.scare_window_opened.emit(window_tension)
		for index in 3:
			first.step_tick()
			replay.step_tick()
	t.check("F-47 seeded replay", first.events.size() == 5 and first.events == replay.events, "Same seed, registration and windows yield identical commands")
	var weak_impulse: Vector3 = first.events[1]["impulse"]
	var strong_impulse: Vector3 = first.events[2]["impulse"]
	t.check("F-47 tension scales magnitude", is_equal_approx(strong_impulse.length(), weak_impulse.length() * 4.0), "Window tension is captured per scheduled impulse")
	first.connect_director(null)
	source.scare_window_opened.emit(1.0)
	first.schedule(2)
	first.step_tick()
	var before_manual: int = first.events.size()
	first.step_tick()
	t.check("F-47 explicit schedule", before_manual == 5 and first.events.size() == 6 and first.events[5]["tick"] == first.current_tick, "Manual delay works after disconnecting director")
	first.window_delay_ticks = 0
	first.schedule(0)
	first.step_tick()
	t.check("F-47 zero delay", first.events.size() == 7 and first.events[6]["tick"] == first.current_tick, "Zero delay executes on next physics tick")
	var automatic_tick: int = first.current_tick
	first.set_physics_process(true)
	await t.physics_frames(3)
	t.check("F-47 automatic physics clock", first.current_tick > automatic_tick, "SceneTree physics advances the same clock")
	first.free()
	replay.free()
	source.free()
	for body in bodies:
		body.free()
