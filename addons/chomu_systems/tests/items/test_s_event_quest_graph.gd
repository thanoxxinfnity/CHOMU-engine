extends RefCounted
const Impl := preload("res://addons/chomu_systems/sheet/event_quest_graph.gd")

func run(t: Node) -> void:
	var graph = Impl.new()
	var chain: Array = [
		{"id": "hunt", "event": "wolf", "target": 2, "data": {"chapter": 1}},
		{"id": "turnin", "prerequisites": ["hunt"]},
		{"id": "boss", "prerequisites": ["turnin"], "event": "boss_down"}
	]
	t.check("F-35 configure graph", graph.configure(chain), graph.last_error)
	t.check("F-35 start activates roots", graph.start() and graph.get_node_state("hunt")["status"] == Impl.ACTIVE and graph.get_node_state("turnin")["status"] == Impl.LOCKED)
	var completed: Array[String] = graph.dispatch("wolf", 10)
	t.check("F-35 event count caps and unlocks", completed == ["hunt"] and graph.get_node_state("hunt")["count"] == 2 and graph.get_node_state("turnin")["status"] == Impl.ACTIVE and graph.get_node_state("boss")["status"] == Impl.LOCKED)
	t.check("F-35 manual objective gates next node", graph.complete_node("turnin") and graph.get_node_state("boss")["status"] == Impl.ACTIVE)
	graph.dispatch("boss_down")
	t.check("F-35 graph completion", graph.is_completed() and graph.get_node_state("boss")["status"] == Impl.COMPLETED)

	var alternatives = Impl.new()
	var any_graph: Array = [
		{"id": "left"}, {"id": "right"},
		{"id": "either", "prerequisites": ["left", "right"], "mode": "any"}
	]
	alternatives.configure(any_graph)
	alternatives.start()
	alternatives.fail_node("left")
	var any_activated: bool = alternatives.get_node_state("either")["status"] == Impl.LOCKED
	alternatives.complete_node("right")
	t.check("F-35 any prerequisite accepts surviving branch", any_activated and alternatives.get_node_state("either")["status"] == Impl.ACTIVE and alternatives.get_node_state("left")["status"] == Impl.FAILED)

	var restored = Impl.new()
	var parsed_snapshot: Variant = JSON.parse_string(JSON.stringify(graph.save_state()))
	var load_ok: bool = parsed_snapshot is Dictionary and restored.load_state(parsed_snapshot)
	t.check("F-35 JSON save restore", load_ok and restored.is_completed() and restored.get_definitions()[0]["data"]["chapter"] == 1)
	var before: Dictionary = restored.save_state()
	var invalid_snapshot: Dictionary = before.duplicate(true)
	invalid_snapshot["states"]["hunt"]["count"] = 1
	var invalid_rejected: bool = not restored.load_state(invalid_snapshot)
	t.check("F-35 invalid snapshot rejected atomically", invalid_rejected and restored.save_state() == before)

	var invalid_graph = Impl.new()
	var cycle: Array = [{"id": "x", "prerequisites": ["y"]}, {"id": "y", "prerequisites": ["x"]}]
	var bad_edges: Array = [{"id": "x", "prerequisites": ["missing"]}]
	var cycle_rejected: bool = not invalid_graph.configure(cycle)
	var missing_rejected: bool = not invalid_graph.configure(bad_edges)
	t.check("F-35 rejects cycles and missing prerequisites", cycle_rejected and missing_rejected and invalid_graph.get_definitions().is_empty())

	var resumable = Impl.new()
	resumable.configure([{"id": "progress", "event": "collect", "target": 2}])
	resumable.start()
	resumable.dispatch("collect")
	var resume_data: Variant = JSON.parse_string(JSON.stringify(resumable.save_state()))
	var resumed = Impl.new()
	var resumed_ok: bool = resume_data is Dictionary and resumed.load_state(resume_data)
	if resumed_ok:
		resumed.dispatch("collect")
	t.check("F-35 resumes partial objective progress", resumed_ok and resumed.get_node_state("progress")["count"] == 2 and resumed.is_completed())
