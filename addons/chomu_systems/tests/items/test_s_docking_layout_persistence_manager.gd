extends RefCounted

const Impl := preload("res://addons/chomu_systems/sheet/docking_layout_persistence_manager.gd")

func run(t: Node) -> void:
	var manager = Impl.new()
	var events: Array = []
	manager.layout_changed.connect(func(): events.append(true))
	var state: Dictionary = {
		"version": 1,
		"root": {"type": "split", "axis": "horizontal", "ratio": 0.3,
			"first": {"type": "tabs", "panels": ["scene", "assets"], "active": "assets"},
			"second": {"type": "tabs", "panels": ["inspector"], "active": "inspector"}},
		"floating": {"console": [0.25, 0.5, 0.5, 0.25]}, "hidden": ["history"]}
	t.check("S-83 load split, tabs, floating and hidden", manager.load_state(state) and manager.save_state() == state and events.size() == 1, "Complete versioned layout accepted")
	state["root"]["first"]["panels"].append("external")
	var snapshot: Dictionary = manager.save_state()
	snapshot["floating"]["console"][0] = 0.0
	t.check("S-83 snapshot ownership", manager.save_state()["root"]["first"]["panels"].size() == 2 and manager.save_state()["floating"]["console"][0] == 0.25, "Input and output mutations cannot alter saved state")

	var viewport: Rect2 = Rect2(10, 20, 800, 400)
	var plan: Dictionary = manager.build_restore_plan(PackedStringArray(["scene", "assets", "inspector", "console", "history", "zeta", "alpha"]), viewport)
	t.check("S-83 restore geometry and new panels", plan["root"] == manager.save_state()["root"] and plan["floating"]["console"] == Rect2(210, 220, 400, 100) and plan["hidden"] == ["history"] and plan["unplaced"] == ["alpha", "zeta"], "Normalized floating rects scale relative to viewport origin")
	var pruned: Dictionary = manager.build_restore_plan(PackedStringArray(["scene"]), viewport)
	t.check("S-83 missing panels collapse branches", pruned["root"] == {"type": "tabs", "panels": ["scene"], "active": "scene"} and pruned["floating"].is_empty() and manager.save_state()["root"]["type"] == "split", "Fallback active tab; stored layout retained")
	var empty: Dictionary = manager.build_restore_plan(PackedStringArray(), viewport)
	t.check("S-83 empty and invalid restore", empty["root"].is_empty() and manager.build_restore_plan(PackedStringArray(["scene"]), Rect2()).is_empty(), "No available panels and zero viewport handled")

	var selected: bool = manager.set_active_panel("scene")
	manager.set_active_panel("scene")
	manager.load_state(manager.save_state())
	t.check("S-83 active tab and change signals", selected and manager.save_state()["root"]["first"]["active"] == "scene" and not manager.set_active_panel("console") and events.size() == 2, "Idempotent updates emit no extra signals")

	var before: Dictionary = manager.save_state()
	var invalids: Array = []
	var bad: Dictionary = before.duplicate(true)
	bad["hidden"].append("scene")
	invalids.append(bad)
	bad = before.duplicate(true)
	bad["root"]["ratio"] = NAN
	invalids.append(bad)
	bad = before.duplicate(true)
	bad["root"]["first"]["active"] = "missing"
	invalids.append(bad)
	bad = before.duplicate(true)
	bad["floating"]["console"] = [0.9, 0.0, 0.5, 1.0]
	invalids.append(bad)
	bad = before.duplicate(true)
	bad["version"] = 2
	invalids.append(bad)
	invalids.append({"version": 1, "root": {}, "floating": {}, "hidden": [42]})
	var rejected: bool = true
	for invalid in invalids:
		if manager.load_state(invalid):
			rejected = false
	t.check("S-83 invalid data is atomic", rejected and manager.save_state() == before and events.size() == 2, "Duplicate IDs, NaN, missing active tab, out-of-bounds rect, version and ID type")

	var deep: Dictionary = {"type": "tabs", "panels": ["base"], "active": "base"}
	for index in 34:
		var panel_id: String = "panel_%d" % index
		deep = {"type": "split", "axis": "vertical", "ratio": 0.5, "first": deep, "second": {"type": "tabs", "panels": [panel_id], "active": panel_id}}
	var too_many: Array = []
	for index in 257:
		too_many.append("hidden_%d" % index)
	t.check("S-83 bounded validation", not manager.load_state({"version": 1, "root": deep, "floating": {}, "hidden": []}) and not manager.load_state({"version": 1, "root": {}, "floating": {}, "hidden": too_many}) and manager.save_state() == before, "Depth and panel caps protect memory")

	var path: String = "user://s_83_layout_test.json"
	var saved: Error = manager.save_to_file(path)
	var restored = Impl.new()
	var loaded: Error = restored.load_from_file(path)
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string("{invalid json")
	file.close()
	var corrupt: Error = restored.load_from_file(path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	t.check("S-83 JSON file roundtrip and corrupt load", saved == OK and loaded == OK and restored.save_state() == before and corrupt == ERR_INVALID_DATA and not FileAccess.file_exists(path), "JSON number conversion supported; corruption preserves state; file cleaned")
	manager.clear()
	manager.clear()
	t.check("S-83 reset", manager.save_state() == {"version": 1, "root": {}, "floating": {}, "hidden": []} and events.size() == 3, "Reset is reusable and idempotent")
