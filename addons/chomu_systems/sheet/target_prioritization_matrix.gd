extends RefCounted
class_name ChomuTargetPrioritizationMatrix
## Weighted utility matrix for tactical enemy selection, independent of scene/rendering APIs.
## Targets are Dictionaries: id (nonnegative int), threat, distance, health_ratio,
## objective (finite numbers), and optional eligible (bool, defaults true).
## Threat/objective/health are clamped to [0, 1]; negative distance becomes zero.
## Invalid rows are skipped; the first valid occurrence of an ID wins.
## Uses packed scalar weights and no retained target references. Scalar arithmetic
## is portable to mobile; no platform-specific SIMD/NEON extension is required.

const FACTORS: Array[String] = ["threat", "proximity", "vulnerability", "objective"]

var _weights := PackedFloat32Array([0.45, 0.25, 0.15, 0.15])
var _distance_limit: float = 50.0
var _switch_margin: float = 0.1
var _primary_id: int = -1

## Atomically updates optional weights, distance_limit (>0), switch_margin ([0,1]).
## Weights is a Dictionary of factor names to finite nonnegative numbers; omitted
## factors keep their current weights. Weights are normalized to sum to one.
## Returns false without changing anything if a supplied setting is invalid.
func configure(settings: Dictionary) -> bool:
	var proposed: PackedFloat32Array = _weights.duplicate()
	var supplied: Variant = settings.get("weights", {})
	if not supplied is Dictionary:
		return false
	for key: Variant in supplied:
		if not key in FACTORS:
			return false
	for index: int in FACTORS.size():
		var value: Variant = supplied.get(FACTORS[index], proposed[index])
		if not _is_number(value) or float(value) < 0.0:
			return false
		proposed[index] = float(value)
	var total: float = 0.0
	for value: float in proposed:
		total += value
	var limit_value: Variant = settings.get("distance_limit", _distance_limit)
	var margin_value: Variant = settings.get("switch_margin", _switch_margin)
	if not is_finite(total) or total <= 0.0:
		return false
	if not _is_number(limit_value) or float(limit_value) <= 0.0:
		return false
	if not _is_number(margin_value) or float(margin_value) < 0.0 or float(margin_value) > 1.0:
		return false
	for index: int in proposed.size():
		proposed[index] /= total
	_weights = proposed
	_distance_limit = float(limit_value)
	_switch_margin = float(margin_value)
	return true

## Returns fresh {id: int, score: float} rows, highest score first; ties use the
## lowest ID. Proximity = 1-clamp(distance/distance_limit); vulnerability =
## 1-clamp(health_ratio). All scores are in [0,1]. Does not change selection.
func evaluate(targets: Array) -> Array[Dictionary]:
	var ranked: Array[Dictionary] = []
	var seen: Dictionary = {}
	for item: Variant in targets:
		if not item is Dictionary:
			continue
		var target: Dictionary = item
		var target_id: Variant = target.get("id")
		if not target_id is int or int(target_id) < 0 or seen.has(target_id):
			continue
		var eligible: Variant = target.get("eligible", true)
		if not eligible is bool or not eligible:
			continue
		if not _valid_factors(target):
			continue
		seen[target_id] = true
		var score: float = _weights[0] * clampf(float(target["threat"]), 0.0, 1.0)
		score += _weights[1] * (1.0 - clampf(float(target["distance"]) / _distance_limit, 0.0, 1.0))
		score += _weights[2] * (1.0 - clampf(float(target["health_ratio"]), 0.0, 1.0))
		score += _weights[3] * clampf(float(target["objective"]), 0.0, 1.0)
		ranked.append({"id": int(target_id), "score": clampf(score, 0.0, 1.0)})
	ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["score"] == b["score"]:
			return int(a["id"]) < int(b["id"])
		return float(a["score"]) > float(b["score"])
	)
	return ranked

## Selects and returns {id, score}, or {} and clears selection when none qualify.
## Keeps an eligible incumbent unless a challenger exceeds its CURRENT score by
## more than switch_margin. Missing/ineligible incumbents are replaced immediately.
func select_primary(targets: Array) -> Dictionary:
	var ranked: Array[Dictionary] = evaluate(targets)
	if ranked.is_empty():
		clear_selection()
		return {}
	var chosen: Dictionary = ranked[0]
	for candidate: Dictionary in ranked:
		if int(candidate["id"]) == _primary_id:
			if float(chosen["score"]) <= float(candidate["score"]) + _switch_margin:
				chosen = candidate
			break
	_primary_id = int(chosen["id"])
	return chosen

## Returns the current primary ID, or -1 when no target has been selected.
func get_primary_id() -> int:
	return _primary_id

## Forgets the incumbent without changing scoring configuration.
func clear_selection() -> void:
	_primary_id = -1

## Returns an independent, JSON-compatible snapshot; target rows are not retained.
func save_state() -> Dictionary:
	var weights: Dictionary = {}
	for index: int in FACTORS.size():
		weights[FACTORS[index]] = _weights[index]
	return {"version": 1, "weights": weights, "distance_limit": _distance_limit,
		"switch_margin": _switch_margin, "primary_id": _primary_id}

## Restores a version-1 snapshot atomically, including JSON-decoded numeric IDs.
## Returns false for missing/invalid fields and leaves the existing state intact.
func load_state(state: Dictionary) -> bool:
	for key: String in ["version", "weights", "distance_limit", "switch_margin", "primary_id"]:
		if not state.has(key):
			return false
	if not _is_number(state["version"]) or float(state["version"]) != 1.0:
		return false
	var saved_id: Variant = state["primary_id"]
	if not _is_number(saved_id) or float(saved_id) < -1.0:
		return false
	# Int snapshots preserve all 64 bits; JSON numbers must fit exactly in a double.
	if saved_id is float:
		if float(saved_id) > 9007199254740991.0 or float(saved_id) != floorf(float(saved_id)):
			return false
	if not state["weights"] is Dictionary:
		return false
	for factor: String in FACTORS:
		if not state["weights"].has(factor):
			return false
	if not configure(state):
		return false
	_primary_id = int(saved_id)
	return true

func _valid_factors(target: Dictionary) -> bool:
	for key: String in ["threat", "distance", "health_ratio", "objective"]:
		if not _is_number(target.get(key)):
			return false
	return true

func _is_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))
