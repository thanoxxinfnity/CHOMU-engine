extends RefCounted
const Impl := preload("res://addons/chomu_systems/sheet/playtest_analytics.gd")

func run(t: Node) -> void:
	var analytics = Impl.new()
	var schema: Dictionary = {"checkpoint": {"required": ["area"], "metrics": ["seconds"]}, "death": {}}
	var configured: bool = analytics.configure(schema, 2)
	schema.clear()
	var metadata: Dictionary = {"build": "golden", "assisted": false}
	var started: bool = analytics.begin_session("run-1", metadata)
	metadata["build"] = "mutated"
	t.check("S-47 schema and session lifecycle", configured and started and not analytics.begin_session("nested") and not analytics.configure({}, 4), "allowlist copied; active session cannot be replaced")
	var before: Dictionary = analytics.save_state()
	var rejected: bool = not analytics.record("unknown") and not analytics.record("checkpoint", {}) and not analytics.record("checkpoint", {"area": "A", "seconds": "bad"}) and not analytics.record("death", {"nested": []}) and not analytics.advance(-1.0) and not analytics.advance(INF) and not analytics.record("death", {"bad": NAN})
	t.check("S-47 invalid input is atomic", rejected and before == analytics.save_state())
	analytics.advance(0.5)
	var properties: Dictionary = {"area": "A", "seconds": 2.0}
	analytics.record("checkpoint", properties)
	properties["seconds"] = 999.0
	analytics.advance(0.25)
	analytics.record("checkpoint", {"area": "B", "seconds": 4.0})
	analytics.record("death")
	var events: Array = analytics.get_events()
	var expected: Array = [
		{"sequence": 2, "session_id": "run-1", "elapsed": 0.75, "event": "checkpoint", "properties": {"area": "B", "seconds": 4.0}, "metadata": {"build": "golden", "assisted": false}},
		{"sequence": 3, "session_id": "run-1", "elapsed": 0.75, "event": "death", "properties": {}, "metadata": {"build": "golden", "assisted": false}}
	]
	var summary: Dictionary = analytics.get_summary()
	t.check("S-47 golden event buffer", events == expected and summary["dropped"] == 1 and summary["accepted"] == 3, "oldest event dropped, explicit timestamps and sequences")
	var metric: Dictionary = summary["metrics"]["checkpoint"]["seconds"]
	t.check("S-47 golden lifetime metric summary", summary["counts"] == {"checkpoint": 2, "death": 1} and metric == {"count": 2, "sum": 6.0, "min": 2.0, "max": 4.0, "mean": 3.0, "m2": 2.0, "variance": 1.0}, "summaries retain evicted samples")
	events[0]["metadata"]["build"] = "external"
	summary["counts"].clear()
	var checkpoint: Dictionary = analytics.save_state()
	checkpoint["events"][0]["properties"]["area"] = "external"
	t.check("S-47 snapshots own their data", analytics.get_events() == expected and analytics.get_summary()["counts"].size() == 2)
	var restored = Impl.new()
	var parsed: Dictionary = JSON.parse_string(JSON.stringify(analytics.save_state()))
	var loaded: bool = restored.load_state(parsed)
	analytics.advance(1.25)
	restored.advance(1.25)
	analytics.record("checkpoint", {"area": "C", "seconds": -3.0})
	restored.record("checkpoint", {"area": "C", "seconds": -3.0})
	t.check("S-47 JSON restore deterministic continuation", loaded and restored.save_state() == analytics.save_state())
	var saved: Dictionary = restored.save_state()
	var invalid: Array = [{}, saved.duplicate(true), saved.duplicate(true), saved.duplicate(true), saved.duplicate(true)]
	invalid[1]["events"][0]["sequence"] = 0
	invalid[2]["metrics"]["checkpoint"]["seconds"]["count"] = 99
	invalid[3]["capacity"] = 1
	invalid[4]["events"][1]["properties"] = {"area": "X", "seconds": "bad"}
	var atomic: bool = true
	for candidate in invalid:
		var rejected_state: bool = not restored.load_state(candidate)
		atomic = rejected_state and restored.save_state() == saved and atomic
	t.check("S-47 corrupt restore is rejected atomically", atomic)
	var drained: Array = analytics.drain_events()
	var ended: Dictionary = analytics.end_session()
	var restarted: bool = analytics.begin_session("run-2") and analytics.record("death")
	t.check("S-47 drain and multi-session accounting", drained.size() == 2 and ended == {"session_id": "run-1", "duration": 2.0, "event_count": 4, "metadata": {"build": "golden", "assisted": false}} and restarted and analytics.get_events()[0]["sequence"] == 5 and analytics.get_events()[0]["elapsed"] == 0.0 and analytics.get_summary()["accepted"] == 5)
	analytics.set_enabled(false)
	var purged: bool = analytics.get_events().is_empty() and analytics.get_summary()["accepted"] == 0 and analytics.save_state()["metadata"].is_empty() and not analytics.begin_session("blocked") and not analytics.record("death")
	analytics.set_enabled(true)
	t.check("S-47 opt out purges telemetry", purged and not analytics.record("death") and analytics.begin_session("fresh") and analytics.record("death") and analytics.get_events()[0]["sequence"] == 1)
	var invalid_schema: bool = not restored.configure({"oops": {"metrics": ["x", "x"]}}, 4)
	restored.end_session()
	invalid_schema = invalid_schema and not restored.configure({"oops": {"metrics": ["x", "x"]}}, 4) and not restored.configure({}, 0)
	var overflow_before: Dictionary = restored.save_state()
	var overflow_rejected: bool = restored.begin_session("overflow") and restored.record("checkpoint", {"area": "A", "seconds": 1.0e308}) == false
	# Overflowing arithmetic must not poison existing summaries or the event queue.
	t.check("S-47 schema and numeric overflow safeguards", invalid_schema and overflow_rejected and restored.get_events() == overflow_before["events"] and restored.get_summary()["accepted"] == 4)
