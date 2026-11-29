extends Node
class_name ChomuDiagnostics

## Per-system CPU timing, restarts and the latest eight trap reasons.
## Memory is global: GDScript cannot measure individual system allocations.
## CPU uses an exponential rolling average (alpha 0.1) and a lifetime maximum.

var _systems: Dictionary = {}
var _monitors: Array[StringName] = []
var _panel_ref: WeakRef

func register_system(p_name: String, _node_or_callable: Variant = null) -> void:
	if _systems.has(p_name):
		return
	_systems[p_name] = {
		"avg_usec": 0.0,
		"max_usec": 0,
		"calls": 0,
		"restarts": 0,
		"errors": []
	}
	_register_monitor(p_name)

func measure(p_name: String, p_fn: Callable) -> Variant:
	if not _systems.has(p_name):
		return p_fn.call()
	var started: int = Time.get_ticks_usec()
	var result: Variant = p_fn.call()
	var duration: int = Time.get_ticks_usec() - started
	var stats: Dictionary = _systems[p_name]
	stats["calls"] += 1
	stats["max_usec"] = maxi(stats["max_usec"], duration)
	if stats["calls"] == 1:
		stats["avg_usec"] = float(duration)
	else:
		stats["avg_usec"] = float(stats["avg_usec"]) * 0.9 + float(duration) * 0.1
	return result

func report_restart(p_name: String) -> void:
	if _systems.has(p_name):
		_systems[p_name]["restarts"] += 1

func report_error(p_name: String, p_reason: String) -> void:
	if _systems.has(p_name):
		var reasons: Array = _systems[p_name]["errors"]
		reasons.append(p_reason)
		if reasons.size() > 8:
			reasons.pop_front()

func snapshot() -> Dictionary:
	var result: Dictionary = _systems.duplicate(true)
	var global_mem: int = int(Performance.get_monitor(Performance.MEMORY_STATIC))
	for system_name: String in result:
		result[system_name]["static_mem"] = global_mem
	return result

func build_panel() -> Control:
	var panel := VBoxContainer.new()
	panel.name = "ChomuDiagnosticsPanel"
	_panel_ref = weakref(panel)
	refresh_panel(panel)
	return panel

## Omit the argument to refresh the most recently built panel.
func refresh_panel(p_panel: Control = null) -> void:
	if p_panel == null and _panel_ref != null:
		p_panel = _panel_ref.get_ref() as Control
	if not p_panel is VBoxContainer:
		return
	for child: Node in p_panel.get_children():
		p_panel.remove_child(child)
		child.free()
	var data: Dictionary = snapshot()
	for system_name: String in data:
		var stats: Dictionary = data[system_name]
		var label := Label.new()
		label.text = "[%s] Avg: %.2fus Max: %dus Calls: %d Restarts: %d Errors: %d Global memory: %d bytes" % [
			system_name, stats["avg_usec"], stats["max_usec"], stats["calls"],
			stats["restarts"], stats["errors"].size(), stats["static_mem"]
		]
		if not stats["errors"].is_empty():
			label.text += " (Last trap: %s)" % stats["errors"][-1]
		p_panel.add_child(label)

func _monitor_value(p_name: String) -> float:
	return float(_systems[p_name]["avg_usec"])

func _register_monitor(p_name: String) -> void:
	var monitor_name := StringName("chomu/%s_usec" % p_name)
	if not Performance.has_custom_monitor(monitor_name):
		Performance.add_custom_monitor(monitor_name, Callable(self, "_monitor_value").bind(p_name))
		_monitors.append(monitor_name)

func _enter_tree() -> void:
	for system_name: String in _systems:
		_register_monitor(system_name)

func _remove_monitors() -> void:
	for monitor_name: StringName in _monitors:
		Performance.remove_custom_monitor(monitor_name)
	_monitors.clear()

func _exit_tree() -> void:
	_remove_monitors()

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_remove_monitors()
