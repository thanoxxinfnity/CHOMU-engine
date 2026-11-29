extends RefCounted
const Impl := preload("res://addons/chomu_systems/net/netcode_modes.gd")

func run(t: Node) -> void:
	var client := Impl.SnapshotClient.new()
	var first: Dictionary = {"value": 0.0, "position": Vector3.ZERO, "label": "first", "nested": {"x": 1}}
	client.push_snapshot(0, first)
	client.push_snapshot(4, {"value": 8.0, "position": Vector3(4, 8, 12), "label": "last"})
	var halfway: Dictionary = client.sample(2.0, 0)
	t.check("F-33 halfway interpolation", is_equal_approx(halfway["value"], 4.0) and halfway["position"].is_equal_approx(Vector3(2, 4, 6)) and halfway["label"] == "first", "Float and Vector3 interpolate; discrete fields hold")
	var delayed: Dictionary = client.sample(4.0)
	t.check("F-33 render delay", delayed == halfway, "Default delay samples two ticks behind")
	first["nested"]["x"] = 99
	halfway["nested"]["x"] = 88
	t.check("F-33 snapshot bounds and ownership", client.sample(-10.0, 0)["nested"]["x"] == 1 and client.sample(100.0, 0)["label"] == "last" and client.sample(4.0, 0)["label"] == "last", "Clamped endpoints, exact endpoint, and deep copies")
	client.push_snapshot(2, {"value": 10.0})
	client.push_snapshot(2, {"value": 12.0})
	t.check("F-33 unordered snapshot replacement", is_equal_approx(client.sample(3.0, 0)["value"], 10.0), "Out-of-order ticks bracket correctly; duplicate tick replaces")
	var predicted := Impl.SnapshotClient.new()
	predicted.push_snapshot(10, {"x": 0})
	var movement: Callable = func(previous: Dictionary, input: Dictionary) -> Dictionary:
		previous["x"] += input["dx"]
		input["dx"] = 999
		return previous
	var local_input: Dictionary = {"dx": 2}
	predicted.predict(local_input, movement)
	local_input["dx"] = 100
	predicted.predict({"dx": 3}, movement)
	predicted.predict({"dx": 4}, movement)
	t.check("F-33 immediate ticked prediction", predicted.state["x"] == 9 and predicted.current_tick == 13 and predicted.pending_inputs[11]["dx"] == 2, "Two-argument predict assigns ticks and protects stored input")
	var authority: Dictionary = {"x": 20}
	var reconciled: Dictionary = predicted.reconcile(11, authority, movement)
	reconciled["x"] = -1
	t.check("F-33 reconcile replays pending inputs", predicted.state["x"] == 27 and predicted.current_tick == 13 and predicted.pending_inputs.size() == 2 and not predicted.pending_inputs.has(11) and authority["x"] == 20, "Authoritative 20 plus unacknowledged 3 and 4")
	var simulation: Callable = func(previous: Dictionary, inputs: Dictionary) -> Dictionary:
		previous["x"] += int(inputs.get("local", 0)) + int(inputs.get("remote", 0))
		return previous
	var session := Impl.RollbackSession.new(simulation, {"x": 0})
	var baseline := Impl.RollbackSession.new(simulation, {"x": 0})
	session.add_remote_input(1, "remote", 2)
	var remote_inputs: Array[int] = [2, 7, 7, 7]
	for tick in range(1, 5):
		session.add_local_input(tick, "local", 1)
		baseline.add_local_input(tick, "local", 1)
		baseline.add_remote_input(tick, "remote", remote_inputs[tick - 1])
	for tick in range(1, 5):
		session.advance()
		baseline.advance()
	t.check("F-33 repeat last remote prediction", session.state["x"] == 12 and session.current_tick == 4 and session.rollbacks == 0, "Remote input 2 repeats across three missing ticks")
	session.add_remote_input(2, "remote", 2)
	var matching_rollbacks: int = session.rollbacks
	session.add_remote_input(2, "remote", 7)
	session.add_remote_input(2, "remote", 7)
	t.check("F-33 exactly one divergent rollback", matching_rollbacks == 0 and session.rollbacks == 1 and session.current_tick == 4, "Matching and duplicate inputs do not trigger extra rollback")
	t.check("F-33 rollback matches known-input simulation", session.state == baseline.state and session.state["x"] == 27 and baseline.rollbacks == 0, "Late correction also changes subsequent repeated predictions")
	var historical: Dictionary = session.state_at(2)
	historical["x"] = -100
	t.check("F-33 corrected history and isolation", session.state_at(0)["x"] == 0 and session.state_at(1)["x"] == 3 and session.state_at(2)["x"] == 11 and session.state_at(4) == baseline.state_at(4) and session.state_at(99).is_empty(), "Rollback preserves prior states, replaces later history, and returns copies")
