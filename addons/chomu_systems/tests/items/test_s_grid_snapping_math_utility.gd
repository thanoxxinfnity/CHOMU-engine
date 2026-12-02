extends RefCounted
const Impl := preload("res://addons/chomu_systems/sheet/grid_snapping_math_utility.gd")

func run(t: Node) -> void:
	var utility := Impl.new()
	t.check("S-97 nearest world grid", utility.snap_position(Vector3(1.2, -2.8, 0.1)) == Vector3(1, -3, 0), "Positive and negative coordinates")
	var configured: bool = utility.configure(Vector3(2, 4, 0.5), Vector3(1, -1, 0.25))
	var sample: Vector3 = Vector3(4.1, -4.2, -0.6)
	var expected: Vector3 = Vector3(5, -5, -0.75)
	t.check("S-97 anisotropic grid and origin", configured and utility.snap_position(sample) == expected and utility.snap_position(expected) == expected, "Offset grid is idempotent")
	t.check("S-97 displacement ignores origin", utility.snap_delta(Vector3(3.1, -3.1, 0.6)) == Vector3(4, -4, 0.5), "Group movement uses zero-relative increments")
	utility.configure(Vector3(2, 3, 0), Vector3(1, 100, 20), Impl.AXIS_X | Impl.AXIS_Z)
	t.check("S-97 masks and zero steps", utility.snap_position(Vector3(4.1, 8.125, -9.25)) == Vector3(5, 8.125, -9.25) and utility.snap_delta(Vector3(4.1, 8.125, -9.25)) == Vector3(4, 8.125, -9.25), "Disabled coordinates stay exact")
	utility.configure(Vector3.ZERO)
	var passthrough: bool = utility.snap_position(sample) == sample
	utility.configure(Vector3.ONE, Vector3.ZERO, 0)
	t.check("S-97 disabled grid passthrough", passthrough and utility.snap_position(sample) == sample, "Both zero steps and empty masks supported")
	utility.configure(Vector3(2, 2, 2))
	var started: bool = utility.begin_drag(Vector3(4, 2, -2), Vector3(5, 3, -1))
	var dragged: Vector3 = utility.drag_to(Vector3(8.1, 5.2, -4.2))
	t.check("S-97 drag preserves grab offset", started and utility.is_dragging() and dragged == Vector3(8, 4, -6) and utility.drag_to(Vector3(8.1, 5.2, -4.2)) == dragged, "Repeated pointer updates do not accumulate drift")
	var saved: Dictionary = utility.save_state()
	var restored := Impl.new()
	var loaded: bool = restored.load_state(saved)
	saved["step"] = Vector3(99, 99, 99)
	t.check("S-97 active state round trip", loaded and restored.is_dragging() and restored.drag_to(Vector3(8.1, 5.2, -4.2)) == dragged and utility.save_state() == restored.save_state(), "Independent snapshots resume active dragging")
	var before: Dictionary = restored.save_state()
	var rejected: bool = not restored.configure(Vector3(-1, 1, 1))
	rejected = not restored.configure(Vector3(INF, 1, 1)) and rejected
	rejected = not restored.configure(Vector3.ONE, Vector3(NAN, 0, 0)) and rejected
	rejected = not restored.configure(Vector3.ONE, Vector3.ZERO, 8) and rejected
	rejected = not restored.begin_drag(Vector3(INF, 0, 0), Vector3.ZERO) and rejected
	for field: String in before:
		var incomplete: Dictionary = before.duplicate()
		incomplete.erase(field)
		rejected = not restored.load_state(incomplete) and rejected
	for patch: Dictionary in [{"version": 2}, {"axes": 1.0}, {"step": Vector3(-2, 1, 1)}, {"grab_offset": Vector3(NAN, 0, 0)}, {"dragging": false}]:
		var invalid: Dictionary = before.duplicate()
		invalid.merge(patch, true)
		rejected = not restored.load_state(invalid) and rejected
	t.check("S-97 invalid changes are atomic", rejected and restored.save_state() == before, "Malformed state and invalid configuration preserve the active drag")
	restored.end_drag()
	var ended: bool = not restored.is_dragging() and restored.drag_to(Vector3(8.1, 5.2, -4.2)) == Vector3(8, 6, -4)
	var idle_copy := Impl.new()
	var idle_loaded: bool = idle_copy.load_state(restored.save_state())
	restored.begin_drag(Vector3.ONE, Vector3.ZERO)
	restored.configure(Vector3.ONE)
	t.check("S-97 drag lifecycle and idle save", ended and idle_loaded and not idle_copy.is_dragging() and not restored.is_dragging(), "End and reconfiguration clear the grab offset")
