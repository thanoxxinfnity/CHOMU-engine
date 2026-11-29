extends RefCounted
const Impl := preload("res://addons/chomu_systems/sheet/target_prioritization_matrix.gd")

func run(t: Node) -> void:
	var matrix := Impl.new()
	var targets: Array = [_target(1, 0.8, 10.0, 0.5, 0.2), _target(2, 0.4, 0.0, 0.0, 1.0)]
	var ranked: Array[Dictionary] = matrix.evaluate(targets)
	t.check("S-12 weighted matrix", ranked[0]["id"] == 2 and is_equal_approx(float(ranked[1]["score"]), 0.665), "Threat, distance, health and objective all contribute")
	t.check("S-12 evaluation is stateless", matrix.get_primary_id() == -1, "Scoring alone does not select a target")
	var tied: Array = [_target(9, 0.5), _target(3, 0.5)]
	var first: Array[Dictionary] = matrix.evaluate(tied)
	tied.reverse()
	t.check("S-12 deterministic ties", first == matrix.evaluate(tied) and first[0]["id"] == 3, "Equal scores sort by ID independent of input order")
	var invalid: Array = [null, {}, _target(-1), _target(4, NAN), _target(5, INF)]
	var excluded: Dictionary = _target(6)
	excluded["eligible"] = false
	invalid.append(excluded)
	invalid.append(_target(7, 2.0, -10.0, -1.0, 3.0))
	invalid.append(_target(7, 0.0))
	var filtered: Array[Dictionary] = matrix.evaluate(invalid)
	t.check("S-12 validity and saturation", filtered.size() == 1 and filtered[0]["id"] == 7 and is_equal_approx(float(filtered[0]["score"]), 1.0), "Malformed targets skipped, first valid ID retained, factors clamped")
	var configured: bool = matrix.configure({"weights": {"threat": 1.0, "proximity": 0.0, "vulnerability": 0.0, "objective": 0.0}, "switch_margin": 0.1})
	t.check("S-12 data driven weights", configured and matrix.evaluate(targets)[0]["id"] == 1, "Threat-only configuration changes winner")
	matrix.select_primary([_target(1, 0.5)])
	var held: Dictionary = matrix.select_primary([_target(1, 0.5), _target(2, 0.55)])
	var switched: Dictionary = matrix.select_primary([_target(1, 0.3), _target(2, 0.55)])
	t.check("S-12 switching hysteresis", held["id"] == 1 and switched["id"] == 2, "Uses incumbent's current score to prevent churn and permit switching")
	var snapshot: Dictionary = matrix.save_state()
	var restored := Impl.new()
	var decoded: Dictionary = JSON.parse_string(JSON.stringify(snapshot))
	var loaded: bool = restored.load_state(decoded)
	t.check("S-12 persistence", loaded and restored.get_primary_id() == 2 and restored.select_primary([_target(1, 0.6), _target(2, 0.55)])["id"] == 2, "JSON round trip preserves weights and incumbent hysteresis")
	var before: Dictionary = restored.save_state()
	var broken: Dictionary = before.duplicate(true)
	broken["weights"]["threat"] = -1.0
	var rejected: bool = not restored.load_state(broken)
	var bad_config: bool = not restored.configure({"distance_limit": 0.0})
	t.check("S-12 atomic validation", rejected and bad_config and restored.save_state() == before, "Rejected load/configure preserve the full state")
	var replacement: Dictionary = matrix.select_primary([_target(8, 0.01)])
	var empty: Dictionary = matrix.select_primary([])
	t.check("S-12 target lifecycle", replacement["id"] == 8 and empty.is_empty() and matrix.get_primary_id() == -1, "Missing incumbent replaced immediately; no candidates clears it")
	var proximity := Impl.new()
	proximity.configure({"weights": {"threat": 0.0, "proximity": 3.0, "vulnerability": 0.0, "objective": 0.0}, "distance_limit": 20.0})
	var distances: Array[Dictionary] = proximity.evaluate([_target(1, 0.0, 10.0), _target(2, 0.0, 100.0)])
	proximity.select_primary([_target(1)])
	proximity.clear_selection()
	t.check("S-12 distance normalization and reset", is_equal_approx(float(distances[0]["score"]), 0.5) and distances[1]["score"] == 0.0 and proximity.get_primary_id() == -1, "Weights normalize and distance utility saturates at configured range")

func _target(target_id: int, threat: float = 1.0, distance: float = 0.0, health: float = 1.0, objective: float = 0.0) -> Dictionary:
	return {"id": target_id, "threat": threat, "distance": distance, "health_ratio": health, "objective": objective}
