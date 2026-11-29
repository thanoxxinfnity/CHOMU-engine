extends RefCounted
const Impl := preload("res://addons/chomu_systems/sheet/animation_event_trigger_system.gd")

func run(t: Node) -> void:
	var timeline = Impl.new()
	var markers: Array = [
		{"frame": 3, "id": "land"},
		{"frame": 0, "id": "start", "payload": {"surface": ["stone"]}},
		{"frame": 1, "id": "left"},
		{"frame": 1, "id": "sound"},
	]
	var configured: bool = timeline.configure(4, markers, 8.0, true, 41)
	var initial: Array = timeline.play()
	var idle: Array = timeline.advance_frames(0)
	var first: Array = timeline.advance_frames(1)
	t.check("S-41 Frame boundaries and stable ordering", configured and _ids(initial) == ["start"] and idle.is_empty() and _ids(first) == ["left", "sound"], "Zero is immediate; exact crossings preserve authored order")

	var boundary: Array = timeline.advance_frames(3)
	t.check("S-41 Loop reset trigger", _ids(boundary) == ["land", "start"] and boundary[1]["loop_index"] == 1 and timeline.save_state()["frame"] == 0, "Frame-zero marker fires again at the exact loop boundary")
	var skipped: Array = timeline.advance_frames(9)
	t.check("S-41 Skipped frames and multiple loops", _ids(skipped) == ["left", "sound", "land", "start", "left", "sound", "land", "start", "left", "sound"] and skipped[3]["loop_index"] == 2 and skipped[7]["loop_index"] == 3, "Every marker fires in chronological loop order")

	var clocked = Impl.new()
	clocked.configure(8, [{"frame": 1, "id": "step"}], 8.0)
	clocked.play()
	var partial: Array = clocked.advance(0.0625)
	var crossed: Array = clocked.advance(0.0625)
	var before_invalid: Dictionary = clocked.save_state()
	clocked.advance(-1.0)
	clocked.advance(INF)
	clocked.advance_frames(-1)
	t.check("S-41 Fractional clock and invalid deltas", partial.is_empty() and _ids(crossed) == ["step"] and before_invalid == clocked.save_state(), "Subframes accumulate; invalid time does not alter state")

	var finite = Impl.new()
	var completions: Array = []
	finite.finished.connect(func() -> void: completions.append(true))
	finite.configure(4, [{"frame": 0, "id": "zero"}, {"frame": 3, "id": "last"}], 8.0, false)
	finite.play()
	finite.advance_frames(1)
	finite.stop()
	var stopped: Array = finite.advance_frames(8)
	var resumed: Array = finite.play(false)
	var final_events: Array = finite.advance_frames(20)
	finite.advance_frames(20)
	finite.play(false)
	var restored_end = Impl.new()
	var end_loaded: bool = restored_end.load_state(finite.save_state())
	t.check("S-41 Stop resume and finite completion", stopped.is_empty() and resumed.is_empty() and _ids(final_events) == ["last"] and completions.size() == 1 and end_loaded and restored_end.save_state()["frame"] == 4, "Pause preserves cursor; terminal state emits completion once and restores")

	var random_markers: Array = [
		{"frame": 0, "id": "never", "probability": 0.0},
		{"frame": 1, "id": "variant", "probability": 0.5},
		{"frame": 2, "id": "always"},
	]
	var seeded_a = Impl.new()
	var seeded_b = Impl.new()
	seeded_a.configure(4, random_markers, 8.0, true, 9876)
	seeded_b.configure(4, random_markers, 8.0, true, 9876)
	seeded_a.play()
	seeded_b.play()
	var sequence_a: Array = seeded_a.advance_frames(400)
	var sequence_b: Array = seeded_b.advance_frames(400)
	var ids: Array = _ids(sequence_a)
	var variants: int = ids.count("variant")
	t.check("S-41 Seeded probabilities", sequence_a == sequence_b and not ids.has("never") and ids.count("always") == 100 and variants > 0 and variants < 100, "Real seeded rolls include certain events, exclude impossible events, and vary optional events")

	seeded_a.advance(0.0625)
	var snapshot: Dictionary = seeded_a.save_state()
	var restored = Impl.new()
	var loaded: bool = restored.load_state(snapshot)
	var continuation_a: Array = seeded_a.advance(12.5625)
	var continuation_b: Array = restored.advance(12.5625)
	t.check("S-41 Save load deterministic continuation", loaded and continuation_a == continuation_b and seeded_a.save_state() == restored.save_state(), "Snapshot preserves configuration, RNG state, loop count and half-frame residue")

	var isolated = Impl.new()
	isolated.configure(4, markers)
	markers[1]["payload"]["surface"][0] = "mud"
	var callback_attempts: Array = []
	var isolation_handler: Callable = func(event: Dictionary) -> void:
		callback_attempts.append(isolated.stop())
		if event["id"] == &"start":
			event["payload"]["surface"][0] = "changed by consumer"
	isolated.event_triggered.connect(isolation_handler)
	var isolated_events: Array = isolated.play()
	isolated_events[0]["payload"]["surface"][0] = "changed by caller"
	var wrapped: Array = isolated.advance_frames(4)
	isolated.event_triggered.disconnect(isolation_handler)
	t.check("S-41 Payload isolation and callback guard", wrapped[3]["payload"]["surface"][0] == "stone" and not callback_attempts.has(true) and isolated.save_state()["playing"], "Input, signal, returned events and stored payloads have separate ownership")

	var valid_state: Dictionary = isolated.save_state()
	var invalid_state: Dictionary = valid_state.duplicate(true)
	invalid_state["fraction"] = NAN
	var refused_load: bool = not isolated.load_state(invalid_state)
	var refused_marker: bool = not isolated.configure(4, [{"frame": 4, "id": "outside"}])
	var refused_chance: bool = not isolated.configure(4, [{"frame": 1, "id": "bad", "probability": 1.1}])
	var refused_fps: bool = not isolated.configure(4, [], 0.0)
	t.check("S-41 Transactional validation", refused_load and refused_marker and refused_chance and refused_fps and valid_state == isolated.save_state(), "Malformed state and configuration leave the running timeline intact")

	var replay_before: Array = seeded_b.play()
	replay_before.append_array(seeded_b.advance_frames(400))
	var replay_after: Array = seeded_b.play()
	replay_after.append_array(seeded_b.advance_frames(400))
	var empty = Impl.new()
	var empty_ok: bool = empty.configure(10, [])
	empty.play()
	var empty_events: Array = empty.advance_frames(100)
	t.check("S-41 Restart reseeds and empty timeline loops", replay_before == replay_after and empty_ok and empty_events.is_empty() and empty.save_state()["loop_index"] == 10, "Restart replays probabilities; empty marker lists remain valid")

func _ids(events: Array) -> Array:
	var result: Array = []
	for event: Dictionary in events:
		result.append(str(event["id"]))
	return result
