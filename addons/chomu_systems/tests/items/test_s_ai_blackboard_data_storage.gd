extends RefCounted
const Impl := preload("res://addons/chomu_systems/sheet/ai_blackboard_data_storage.gd")

func run(t: Node) -> void:
	var board := Impl.new(3)
	var squadmate = board
	var last_position := Vector3(12.0, 0.0, -8.0)
	var shared_ok: bool = board.set_value(&"player_last_seen", last_position)
	shared_ok = shared_ok and squadmate.get_value(&"player_last_seen") == last_position
	shared_ok = shared_ok and board.set_value(&"unknown", null) and board.has_value(&"unknown")
	shared_ok = shared_ok and not board.has_value(&"absent") and board.get_value(&"absent", 7) == 7
	t.check("S-05 squad shares position and distinguishes null from absence", shared_ok)

	var source: Dictionary = {"path": [Vector3.ONE], "samples": PackedFloat32Array([1.0, 2.0])}
	board.set_value(&"memory", source)
	source["path"].append(Vector3.ZERO)
	var fetched: Dictionary = board.get_value(&"memory")
	fetched["path"].clear()
	var samples: PackedFloat32Array = fetched["samples"]
	samples[0] = 99.0
	fetched["samples"] = samples
	var fresh: Dictionary = board.get_value(&"memory")
	t.check("S-05 nested and packed data cannot mutate stored facts", fresh["path"] == [Vector3.ONE] and fresh["samples"][0] == 1.0)

	var full_ok: bool = not board.set_value(&"overflow", true)
	full_ok = full_ok and board.set_value(&"player_last_seen", Vector3.ZERO)
	full_ok = full_ok and board.get_count() == 3 and board.get_capacity() == 3
	full_ok = full_ok and board.erase(&"unknown") and not board.erase(&"unknown")
	full_ok = full_ok and board.set_value(&"replacement", 42)
	t.check("S-05 capacity rejects inserts but permits updates and slot reuse", full_ok)

	var timed := Impl.new()
	var notifications: Array = []
	timed.value_changed.connect(func(key: StringName, value: Variant, previous: Variant) -> void:
		notifications.append(["set", key, value, previous]))
	timed.value_removed.connect(func(key: StringName, previous: Variant) -> void:
		notifications.append(["remove", key, previous]))
	timed.set_value(&"z", 1, 2.0)
	timed.set_value(&"a", 2, 2.0)
	timed.set_value(&"permanent", true)
	timed.advance_time(1.0)
	var ttl_ok: bool = timed.has_value(&"z")
	timed.set_value(&"z", 3, 2.0)
	timed.advance_time(1.0)
	ttl_ok = ttl_ok and not timed.has_value(&"a") and timed.has_value(&"z")
	timed.advance_time(1.0)
	ttl_ok = ttl_ok and not timed.has_value(&"z") and timed.has_value(&"permanent")
	ttl_ok = ttl_ok and notifications[3] == ["set", &"z", 3, 1]
	ttl_ok = ttl_ok and notifications[4] == ["remove", &"a", 2] and notifications[5] == ["remove", &"z", 3]
	t.check("S-05 logical TTL boundaries refresh and observer payloads", ttl_ok)

	var ordered := Impl.new()
	var removed_keys: Array[StringName] = []
	var all_expired_before_signal: Array[bool] = []
	var observe_order: Callable = func(key: StringName, _previous: Variant) -> void:
		removed_keys.append(key)
		all_expired_before_signal.append(not ordered.has_value(&"a") and not ordered.has_value(&"z"))
	ordered.value_removed.connect(observe_order)
	ordered.set_value(&"z", 1, 1.0)
	ordered.set_value(&"a", 2, 1.0)
	ordered.advance_time(1.0)
	var order_ok: bool = removed_keys == [&"a", &"z"] and not all_expired_before_signal.has(false)
	ordered.set_value(&"z", 0)
	ordered.set_value(&"a", 0)
	order_ok = order_ok and ordered.get_keys() == [&"a", &"z"]
	ordered.clear()
	order_ok = order_ok and ordered.get_count() == 0 and removed_keys == [&"a", &"z", &"a", &"z"]
	ordered.value_removed.disconnect(observe_order)
	t.check("S-05 sorted iteration and atomic sorted expiry and clear", order_ok)

	var persistent := Impl.new(8)
	persistent.set_value(&"player", {"position": last_position, "path": [1, 2] }, 5.0)
	persistent.set_value(&"team", &"red")
	persistent.advance_time(2.0)
	var snapshot: Dictionary = persistent.save_state()
	var restored := Impl.new(1)
	var roundtrip_ok: bool = restored.load_state(bytes_to_var(var_to_bytes(snapshot)))
	roundtrip_ok = roundtrip_ok and restored.save_state() == snapshot and restored.get_capacity() == 8
	snapshot["entries"][0]["value"]["path"].append(99)
	roundtrip_ok = roundtrip_ok and restored.get_value(&"player")["path"] == [1, 2]
	roundtrip_ok = roundtrip_ok and persistent.get_value(&"player")["path"] == [1, 2]
	restored.advance_time(2.5)
	roundtrip_ok = roundtrip_ok and restored.has_value(&"player")
	restored.advance_time(0.5)
	roundtrip_ok = roundtrip_ok and not restored.has_value(&"player") and restored.has_value(&"team")
	t.check("S-05 Variant save load restores owned state clock capacity and TTL", roundtrip_ok)

	var before: Dictionary = persistent.save_state()
	var bad_states: Array = []
	var malformed: Dictionary = before.duplicate(true)
	malformed["version"] = 99
	bad_states.append(malformed)
	malformed = before.duplicate(true)
	malformed["entries"].append(malformed["entries"][0].duplicate(true))
	bad_states.append(malformed)
	malformed = before.duplicate(true)
	malformed["entries"][1]["expires_at"] = 1.0
	bad_states.append(malformed)
	malformed = before.duplicate(true)
	malformed["capacity"] = 1
	bad_states.append(malformed)
	malformed = before.duplicate(true)
	malformed["time"] = NAN
	bad_states.append(malformed)
	malformed = before.duplicate(true)
	malformed["entries"] = [false]
	bad_states.append(malformed)
	var transactional: bool = true
	for bad: Dictionary in bad_states:
		transactional = not persistent.load_state(bad) and persistent.save_state() == before and transactional
	t.check("S-05 malformed snapshots fail atomically", transactional)

	var invalid_ok: bool = not persistent.set_value(&"", 1)
	invalid_ok = not persistent.set_value(&"bad", RefCounted.new()) and invalid_ok
	invalid_ok = not persistent.set_value(&"bad", {"nested": [func() -> void: pass]}) and invalid_ok
	invalid_ok = not persistent.set_value(&"bad", 1, 0.0) and invalid_ok
	invalid_ok = not persistent.set_value(&"bad", 1, -2.0) and invalid_ok
	invalid_ok = not persistent.set_value(&"bad", 1, INF) and invalid_ok
	invalid_ok = not persistent.advance_time(-1.0) and invalid_ok
	invalid_ok = not persistent.advance_time(NAN) and invalid_ok
	var too_deep: Array = []
	for index: int in 18:
		too_deep = [too_deep]
	invalid_ok = not persistent.set_value(&"bad", too_deep) and invalid_ok
	invalid_ok = persistent.save_state() == before and invalid_ok
	t.check("S-05 invalid inputs and excessive nesting leave state unchanged", invalid_ok)
