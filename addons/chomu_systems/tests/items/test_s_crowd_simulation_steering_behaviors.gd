extends RefCounted
const Impl := preload("res://addons/chomu_systems/sheet/crowd_simulation_steering_behaviors.gd")

func run(t: Node) -> void:
	var flow = Impl.new(75)
	flow.configure({"max_speed": 3.0, "max_acceleration": 2.0})
	flow.add_agent(Vector2.ZERO)
	flow.set_direction(Vector2(10.0, 0.0))
	flow.step(0.1)
	var capped: bool = flow.get_velocities()[0].is_equal_approx(Vector2(0.2, 0.0))
	for i in 150:
		flow.step(0.1)
	t.check("S-75 flow and physical limits", capped and flow.get_positions()[0].x > 30.0 and flow.get_velocities()[0].length() <= 3.0, "Normalized flow, acceleration cap, speed cap")

	var arrival = Impl.new()
	arrival.add_agent(Vector2(-8.0, 0.0))
	arrival.set_goal(Vector2.ZERO)
	for i in 300:
		arrival.step(0.05)
	t.check("S-75 goal arrival", arrival.get_positions()[0].length() < 0.01 and arrival.get_velocities()[0].length() < 0.01, "Reaches goal and slows to rest")

	var separation = Impl.new()
	separation.configure({"flow_weight": 0.0, "alignment_weight": 0.0, "cohesion_weight": 0.0})
	separation.add_agent(Vector2.ZERO)
	separation.add_agent(Vector2.ZERO)
	separation.step(0.1)
	var velocities: PackedVector2Array = separation.get_velocities()
	t.check("S-75 coincident separation", velocities[0].x > 0.0 and velocities[1].x < 0.0 and velocities[0].is_equal_approx(-velocities[1]), "Stable ties and symmetric snapshot update")

	var alignment = Impl.new()
	alignment.configure({"flow_weight": 0.0, "separation_weight": 0.0, "cohesion_weight": 0.0, "alignment_weight": 1.0})
	alignment.add_agent(Vector2.ZERO)
	alignment.add_agent(Vector2(1.0, 0.0), Vector2(0.0, 2.0))
	alignment.step(0.1)
	velocities = alignment.get_velocities()
	t.check("S-75 velocity alignment", velocities[0].is_equal_approx(Vector2(0.0, 0.2)) and velocities[1].is_equal_approx(Vector2(0.0, 1.8)), "Neighbors exchange velocity from previous frame")

	var cohesion = Impl.new()
	cohesion.configure({"flow_weight": 0.0, "separation_weight": 0.0, "alignment_weight": 0.0, "cohesion_weight": 1.0})
	# Straddles zero: negative floor and adjacent hash cells must work.
	cohesion.add_agent(Vector2(-0.5, 0.0))
	cohesion.add_agent(Vector2(0.5, 0.0))
	cohesion.add_agent(Vector2(100.0, 0.0))
	cohesion.step(0.1)
	velocities = cohesion.get_velocities()
	t.check("S-75 spatial neighbor cohesion", velocities[0].x > 0.0 and velocities[1].x < 0.0 and velocities[2] == Vector2.ZERO, "Adjacent cells interact; distant agents do not")

	var seeded_a = Impl.new(123)
	var seeded_b = Impl.new(123)
	seeded_a.spawn_disk(24, Vector2(3.0, -2.0), 5.0)
	seeded_b.spawn_disk(24, Vector2(3.0, -2.0), 5.0)
	var same: bool = seeded_a.get_positions() == seeded_b.get_positions()
	var inside: bool = true
	for position in seeded_a.get_positions():
		inside = inside and position.distance_to(Vector2(3.0, -2.0)) <= 5.0
	for i in 15:
		seeded_a.step(0.05)
		seeded_b.step(0.05)
	t.check("S-75 seeded deterministic simulation", same and inside and seeded_a.get_positions() == seeded_b.get_positions(), "Local RNG, disk bounds, fixed-step reproducibility")

	seeded_a.set_goal(Vector2(25.0, 10.0))
	var checkpoint: Dictionary = seeded_a.save_state()
	var restored = Impl.new(999)
	var loaded: bool = restored.load_state(checkpoint)
	seeded_a.spawn_disk(4, Vector2.ZERO, 2.0)
	restored.spawn_disk(4, Vector2.ZERO, 2.0)
	for i in 20:
		seeded_a.step(0.05)
		restored.step(0.05)
	t.check("S-75 checkpoint continuation", loaded and seeded_a.get_positions() == restored.get_positions() and seeded_a.get_velocities() == restored.get_velocities(), "Restores settings, goal, agents, and exact RNG continuation")

	var before: Dictionary = restored.save_state()
	var bad: Dictionary = restored.save_state()
	bad["velocities"] = PackedVector2Array()
	var rejects: bool = not restored.load_state(bad)
	rejects = rejects and not restored.configure({"max_speed": -1.0}) and not restored.configure({"candidate_limit": 1.5})
	rejects = rejects and not restored.step(-0.1) and not restored.step(0.3) and not restored.step(NAN)
	rejects = rejects and restored.add_agent(Vector2(INF, 0.0)) == -1
	var detached: PackedVector2Array = restored.get_positions()
	detached[0] = Vector2(999.0, 999.0)
	t.check("S-75 validation and isolation", rejects and restored.save_state() == before, "Rejected inputs preserve state; snapshots are detached")

	var lifecycle = Impl.new()
	lifecycle.add_agent(Vector2.ZERO)
	lifecycle.add_agent(Vector2.ONE)
	lifecycle.add_agent(Vector2(2.0, 2.0))
	var removed: bool = lifecycle.remove_agent(1)
	removed = removed and lifecycle.get_positions() == PackedVector2Array([Vector2.ZERO, Vector2(2.0, 2.0)])
	removed = removed and not lifecycle.remove_agent(-1) and not lifecycle.remove_agent(2)
	lifecycle.remove_agent(1)
	lifecycle.remove_agent(0)
	removed = removed and lifecycle.step(0.1) and lifecycle.get_agent_count() == 0
	lifecycle.add_agent(Vector2.ZERO)
	t.check("S-75 dense lifecycle", removed and lifecycle.step(0.1) and lifecycle.get_positions()[0].x > 0.0, "Swap removal, empty step, and reuse")

	var crowd = Impl.new(75)
	crowd.spawn_disk(3000, Vector2.ZERO, 20.0)
	var initial: PackedVector2Array = crowd.get_positions()
	for i in 10:
		crowd.step(0.05)
	var bounded: bool = true
	var displacement := Vector2.ZERO
	var final_positions: PackedVector2Array = crowd.get_positions()
	velocities = crowd.get_velocities()
	for i in crowd.get_agent_count():
		bounded = bounded and final_positions[i].is_finite() and velocities[i].is_finite() and velocities[i].length() <= 5.00001
		displacement += final_positions[i] - initial[i]
	t.check("S-75 thousands swarm headless", bounded and displacement.x / 3000.0 > 0.1, "3,000 agents advance in shared direction with bounded finite motion")
