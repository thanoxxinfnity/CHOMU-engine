extends RefCounted

const Impl := preload("res://addons/chomu_systems/debug/diagnostics.gd")

func run(t: Node) -> void:
	var diag := Impl.new()
	t.add_child(diag)
	var busy_fn: Callable = func() -> int:
		var total: int = 0
		for index: int in range(10000):
			total += index
		return total
	diag.register_system("f65_cpu", busy_fn)
	var returned: Variant = diag.measure("f65_cpu", busy_fn)
	var data: Dictionary = diag.snapshot()["f65_cpu"]
	t.check("F-65 measures CPU and returns result", returned == 49995000 and data["avg_usec"] > 0.0 and data["max_usec"] == data["avg_usec"], "First sample initializes average and maximum")
	for index: int in range(9):
		diag.measure("f65_cpu", busy_fn)
	diag.register_system("f65_cpu", t)
	data = diag.snapshot()["f65_cpu"]
	t.check("F-65 accumulates timing and preserves registration", data["calls"] == 10 and data["max_usec"] >= data["avg_usec"] and data["avg_usec"] > 0.0, "Repeated registration preserves statistics")
	t.check("F-65 custom monitor exposes average", Performance.has_custom_monitor("chomu/f65_cpu_usec") and is_equal_approx(float(Performance.get_custom_monitor("chomu/f65_cpu_usec")), data["avg_usec"]), "Monitor reads live timing")
	diag.report_restart("f65_cpu")
	diag.report_restart("f65_cpu")
	for index: int in range(10):
		diag.report_error("f65_cpu", "Trap %d" % index)
	data = diag.snapshot()["f65_cpu"]
	t.check("F-65 restarts and trap history", data["restarts"] == 2 and data["errors"].size() == 8 and data["errors"][0] == "Trap 2" and data["errors"][-1] == "Trap 9", "Keeps the eight latest reasons in order")
	data["errors"].clear()
	data["restarts"] = 99
	t.check("F-65 snapshots are independent", diag.snapshot()["f65_cpu"]["errors"].size() == 8 and diag.snapshot()["f65_cpu"]["restarts"] == 2, "Mutating a snapshot cannot alter internal state")
	diag.register_system("f65_idle", t)
	var snap: Dictionary = diag.snapshot()
	t.check("F-65 memory is a global integer", typeof(snap["f65_cpu"]["static_mem"]) == TYPE_INT and snap["f65_cpu"]["static_mem"] > 0 and snap["f65_cpu"]["static_mem"] == snap["f65_idle"]["static_mem"], "Both systems share the global static memory reading")
	var panel: Control = diag.build_panel()
	t.add_child(panel)
	t.check("F-65 panel has one label per system", panel is VBoxContainer and panel.get_child_count() == 2 and panel.get_child(0) is Label and panel.get_child(1) is Label, "Includes idle systems")
	diag.report_error("f65_cpu", "Latest trap")
	diag.refresh_panel()
	diag.refresh_panel(panel)
	var first_label: Label = panel.get_child(0) as Label
	t.check("F-65 panel refresh updates without duplicate rows", panel.get_child_count() == 2 and first_label.text.contains("Latest trap") and first_label.text.contains("Restarts: 2") and first_label.text.contains("Global memory:"), "Both refresh forms show current diagnostics immediately")
	t.remove_child(diag)
	var removed_on_exit: bool = not Performance.has_custom_monitor("chomu/f65_cpu_usec") and not Performance.has_custom_monitor("chomu/f65_idle_usec")
	t.add_child(diag)
	var restored: bool = Performance.has_custom_monitor("chomu/f65_cpu_usec") and Performance.has_custom_monitor("chomu/f65_idle_usec")
	diag.free()
	t.check("F-65 monitor lifecycle", removed_on_exit and restored and not Performance.has_custom_monitor("chomu/f65_cpu_usec") and not Performance.has_custom_monitor("chomu/f65_idle_usec"), "Exit removes monitors, reentry restores them, free removes them")
	panel.free()
	var detached := Impl.new()
	detached.register_system("f65_detached")
	var registered_detached: bool = Performance.has_custom_monitor("chomu/f65_detached_usec")
	detached.free()
	t.check("F-65 detached monitor cleanup", registered_detached and not Performance.has_custom_monitor("chomu/f65_detached_usec"), "Free also cleans up a node that never entered the tree")
